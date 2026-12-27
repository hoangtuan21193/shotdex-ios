import Foundation
import PencilKit
import ShotDexKit

/// Which way Image › Rotate turns a photo (FS-18.01b §2, AC-20): ⌘R is
/// Rotate Counterclockwise and ⌥⌘R Rotate Clockwise, as in Photos for Mac.
enum PhotoRotationDirection: Sendable, Equatable {
    case counterclockwise, clockwise

    var isClockwise: Bool { self == .clockwise }

    /// What Edit › Undo Rotate turns: the other way.
    var inverse: PhotoRotationDirection { self == .clockwise ? .counterclockwise : .clockwise }
}

/// Image › Rotate on photos in the grid or the viewer (FS-18.01b §2, AC-20):
/// a quarter turn of the photo's edit, never of its file.
///
/// A photo with a file copy (or none in Photos at all) keeps its edit as a
/// recipe in `photo_recipes`, so the turn is a recipe change there. A photo
/// whose only copy is in Photos keeps its edit in Photos, so the turn is a
/// PhotoKit edit of that asset — the same recipe change, written through the
/// editor's Done. Videos are left alone: a quarter turn of a video is not a
/// photo recipe.
enum PhotoRotation {
    /// Where one photo's turn is written.
    enum Route: Equatable, Sendable {
        /// The recipe in `photo_recipes` (file copies, servers, the demo).
        case recipe
        /// A PhotoKit edit: Photos is the photo's only copy.
        case photoKit
        /// Not rotated.
        case video
    }

    /// One photo as the menu found it: its copies' kinds (`photo_copies.kind`
    /// of the copies still there) and whether it is a video.
    struct Item: Equatable, Sendable {
        var id: String
        var copyKinds: [String]
        var isVideo: Bool
    }

    /// What one Rotate does, split by where it is written.
    struct Plan: Equatable, Sendable {
        var recipeIds: [String] = []
        var photoKitIds: [String] = []
        /// Videos in the selection, left as they were.
        var skippedVideos = 0

        /// Nothing to turn: no Undo Rotate is registered.
        var isEmpty: Bool { recipeIds.isEmpty && photoKitIds.isEmpty }
    }

    static func route(copyKinds: [String], isVideo: Bool) -> Route {
        if isVideo { return .video }
        // The Mac's own test (`MacPhotoFiles.isPhotosOnly`): Photos only when every copy is.
        return !copyKinds.isEmpty && copyKinds.allSatisfy { $0 == "photos" } ? .photoKit : .recipe
    }

    /// Each photo once, in the order given.
    static func plan(_ items: [Item]) -> Plan {
        var plan = Plan(), seen = Set<String>()
        for item in items where seen.insert(item.id).inserted {
            switch route(copyKinds: item.copyKinds, isVideo: item.isVideo) {
            case .recipe: plan.recipeIds.append(item.id)
            case .photoKit: plan.photoKitIds.append(item.id)
            case .video: plan.skippedVideos += 1
            }
        }
        return plan
    }

    /// The recipe a quarter turn the given way: the turn count, the crop frame
    /// and its ratio, and every layer turned with the photo.
    static func rotated(_ recipe: PhotoEditRecipe, _ direction: PhotoRotationDirection) -> PhotoEditRecipe {
        var recipe = recipe
        // The renderer turns, then mirrors: on a mirrored photo the turn runs the other way.
        let addsTurn = direction.isClockwise != recipe.crop.flippedHorizontally
        recipe.crop.quarterTurns = (recipe.crop.quarterTurns + (addsTurn ? 1 : 3)) % 4
        recipe.crop.rect = turned(recipe.crop.rect, clockwise: direction.isClockwise)
        if let swapped = recipe.crop.aspect.swapped { recipe.crop.aspect = swapped }
        recipe.overlays = recipe.overlays.map { turned($0, clockwise: direction.isClockwise) }
        return recipe
    }

    /// A crop frame turned with the photo a quarter turn, y down.
    static func turned(_ rect: NormalizedRect, clockwise: Bool) -> NormalizedRect {
        clockwise
            ? NormalizedRect(x: 1 - (rect.y + rect.height), y: rect.x, width: rect.height, height: rect.width)
            : NormalizedRect(x: rect.y, y: 1 - (rect.x + rect.width), width: rect.height, height: rect.width)
    }

    /// A layer turned with the photo under it. Layers are placed on the cropped
    /// photo and sized by its short edge, so only the place and the angle change.
    private static func turned(_ overlay: PhotoOverlay, clockwise: Bool) -> PhotoOverlay {
        var overlay = overlay
        if overlay.kind == .drawing {
            // Covers the whole frame: the strokes turn, not a box.
            overlay.drawing = overlay.drawing.map { turned($0, clockwise: clockwise) }
            return overlay
        }
        let center = overlay.center
        overlay.center = clockwise
            ? NormalizedPoint(x: 1 - center.y, y: center.x)
            : NormalizedPoint(x: center.y, y: 1 - center.x)
        let degrees = overlay.rotationDegrees + (clockwise ? 90 : -90)
        overlay.rotationDegrees = degrees > 180 ? degrees - 360 : degrees <= -180 ? degrees + 360 : degrees
        return overlay
    }

    /// Strokes this version cannot read are not drawn either, and stay as they are.
    private static func turned(_ drawing: PhotoDrawing, clockwise: Bool) -> PhotoDrawing {
        guard !drawing.isEmpty, var strokes = try? PKDrawing(data: drawing.data) else { return drawing }
        // y runs down: clockwise is (x, y) → (height − y, x).
        strokes.transform(using: clockwise
            ? CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: drawing.canvasHeight, ty: 0)
            : CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: drawing.canvasWidth))
        return PhotoDrawing(data: strokes.dataRepresentation(), canvasWidth: drawing.canvasHeight,
                            canvasHeight: drawing.canvasWidth, isVisible: drawing.isVisible)
    }

    /// The clockwise quarter turns a picture is drawn with in the grid and the
    /// viewer before its edit is rendered: 0…3. A mirrored photo, drawn there
    /// unmirrored, stands the right way up with the turns the other way.
    static func displayTurns(_ recipe: PhotoEditRecipe?) -> Int {
        guard let crop = recipe?.crop else { return 0 }
        let turns = crop.flippedHorizontally ? -crop.quarterTurns : crop.quarterTurns
        return ((turns % 4) + 4) % 4
    }

    /// The photos one Rotate left as they were, by why.
    struct Skipped: Equatable, Sendable {
        /// Their edit is here but does not read.
        var unreadable = 0
        /// Their edit was made in Photos or another app.
        var editedElsewhere = 0
        /// The write did not go through.
        var failed = 0
        var videos = 0

        /// The one line to show, the reason that needs the user first; nil when everything turned.
        var message: String? {
            if unreadable > 0 {
                return unreadable == 1
                    ? String(localized: "1 photo has an edit ShotDex can’t read and wasn’t rotated. Revert to Original first.",
                             comment: "Rotate skipped a photo whose saved edit does not decode")
                    : String(localized: "\(unreadable) photos have edits ShotDex can’t read and weren’t rotated. Revert each to Original first.",
                             comment: "Rotate skipped photos whose saved edits do not decode (more than 1)")
            }
            if editedElsewhere > 0 {
                return editedElsewhere == 1
                    ? String(localized: "1 photo was edited in another app and wasn’t rotated. Rotate it in Photos.",
                             comment: "Rotate skipped a photo whose edit ShotDex did not make")
                    : String(localized: "\(editedElsewhere) photos were edited in another app and weren’t rotated. Rotate them in Photos.",
                             comment: "Rotate skipped photos whose edits ShotDex did not make (plural)")
            }
            if failed > 0 {
                return failed == 1
                    ? String(localized: "1 photo couldn’t be rotated. Try again.", comment: "Rotate failed for one photo")
                    : String(localized: "\(failed) photos couldn’t be rotated. Try again.", comment: "Rotate failed for several photos (more than 1)")
            }
            if videos > 0 {
                return videos == 1
                    ? String(localized: "1 video wasn’t rotated. Only photos turn with Rotate.",
                             comment: "Mac: Image › Rotate on photos and one video")
                    : String(localized: "\(videos) videos weren’t rotated. Only photos turn with Rotate.",
                             comment: "Mac: Image › Rotate on photos and several videos (more than 1)")
            }
            return nil
        }
    }
}
