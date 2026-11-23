import Foundation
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
        // The editor's own test (`MacEditorModel.isPhotosOnly`): Photos only when every copy is.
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

    /// The recipe a quarter turn the given way: the turn count, and the crop
    /// frame and its ratio turned with the photo — exactly the editor's
    /// Rotate Left / Right, so a turn there and a turn from the grid agree.
    static func rotated(_ recipe: PhotoEditRecipe, _ direction: PhotoRotationDirection) -> PhotoEditRecipe {
        var recipe = recipe
        recipe.crop.quarterTurns = (recipe.crop.quarterTurns + (direction.isClockwise ? 1 : 3)) % 4
        recipe.crop.rect = CropFrameEditing.turned(recipe.crop.rect, clockwise: direction.isClockwise)
        if let swapped = recipe.crop.aspect.swapped { recipe.crop.aspect = swapped }
        return recipe
    }

    /// The clockwise quarter turns a picture is drawn with in the grid and the
    /// viewer before its edit is rendered: 0…3.
    static func displayTurns(_ recipe: PhotoEditRecipe?) -> Int {
        guard let turns = recipe?.crop.quarterTurns else { return 0 }
        return ((turns % 4) + 4) % 4
    }
}
