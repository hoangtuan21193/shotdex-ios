import Foundation
import ShotDexKit
import Testing
@testable import ShotDex

/// FS-18 AC-20 (Image › Rotate ⌘R / ⌥⌘R with Undo Rotate) and AC-27 (drag
/// to Finder): the shared planners behind `MacPhotoRotator` and
/// `MacFinderDrag` (loop rows 24h2, 24h3).
struct PhotoRotationAndFinderDragTests {

    // MARK: AC-20 — Rotate

    /// ⌘R turns a quarter counterclockwise, ⌥⌘R clockwise; Undo (the inverse) lands back on 0°.
    @Test func counterclockwiseThenUndoIsBackToZero() {
        let start = PhotoEditRecipe.identity
        let turned = PhotoRotation.rotated(start, .counterclockwise)
        #expect(turned.crop.quarterTurns == 3)
        #expect(PhotoRotation.displayTurns(turned) == 3)
        let undone = PhotoRotation.rotated(turned, PhotoRotationDirection.counterclockwise.inverse)
        #expect(undone.crop.quarterTurns == 0)
        #expect(undone == start)
        #expect(undone.isIdentity)
        #expect(PhotoRotation.rotated(start, .clockwise).crop.quarterTurns == 1)
    }

    /// Four turns either way are a full circle; the crop frame and its ratio turn with the photo.
    @Test func fourTurnsAreTheSamePhotoAndTheFrameTurnsWithIt() {
        var recipe = PhotoEditRecipe.identity
        recipe.crop.rect = NormalizedRect(x: 0.1, y: 0.2, width: 0.5, height: 0.3)
        var turned = recipe
        for _ in 0..<4 { turned = PhotoRotation.rotated(turned, .clockwise) }
        #expect(turned.crop.quarterTurns == 0)
        #expect(abs(turned.crop.rect.x - 0.1) < 1e-9 && abs(turned.crop.rect.y - 0.2) < 1e-9)
        let once = PhotoRotation.rotated(recipe, .clockwise)
        #expect(abs(once.crop.rect.width - 0.3) < 1e-9 && abs(once.crop.rect.height - 0.5) < 1e-9)
    }

    /// Four turns of a crop frame, or one each way, bring it back.
    @Test func quarterTurnsComeBackRound() {
        let rect = NormalizedRect(x: 0.1, y: 0.2, width: 0.3, height: 0.5)
        var turned = rect
        for _ in 0..<4 { turned = PhotoRotation.turned(turned, clockwise: true) }
        #expect(abs(turned.x - rect.x) < 1e-9 && abs(turned.y - rect.y) < 1e-9)
        let back = PhotoRotation.turned(PhotoRotation.turned(rect, clockwise: true), clockwise: false)
        #expect(abs(back.x - rect.x) < 1e-9 && abs(back.width - rect.width) < 1e-9)
    }

    /// A turn swaps the crop's named ratio for its other side.
    @Test func swappedAspectsPairUp() {
        for aspect in CropAspect.allCases {
            guard let swapped = aspect.swapped else { continue }
            #expect(swapped.swapped == aspect)
            #expect(abs((aspect.ratio ?? 0) * (swapped.ratio ?? 0) - 1) < 1e-9)
        }
    }

    /// A turn keeps the edit's look and turns its frame.
    @Test func aTurnKeepsTheLook() {
        var recipe = PhotoEditRecipe.identity
        recipe.adjustments.exposure = 0.65
        let grid = PhotoRotation.rotated(recipe, .clockwise)
        #expect(grid.adjustments.exposure == 0.65)
        #expect(grid.crop.rect == PhotoRotation.turned(recipe.crop.rect, clockwise: true))
    }

    /// Photos-only photos are a PhotoKit edit, anything with a file (or no copy) a recipe,
    /// videos are left; each photo once.
    @Test func planSplitsRoutesAndSkipsVideos() {
        let plan = PhotoRotation.plan([
            .init(id: "photos", copyKinds: ["photos"], isVideo: false),
            .init(id: "file", copyKinds: ["folder"], isVideo: false),
            .init(id: "both", copyKinds: ["photos", "folder"], isVideo: false),
            .init(id: "demo", copyKinds: [], isVideo: false),
            .init(id: "clip", copyKinds: ["photos"], isVideo: true),
            .init(id: "file", copyKinds: ["folder"], isVideo: false),
        ])
        #expect(plan.photoKitIds == ["photos"])
        #expect(plan.recipeIds == ["file", "both", "demo"])
        #expect(plan.skippedVideos == 1)
        #expect(!plan.isEmpty)
        #expect(PhotoRotation.plan([.init(id: "clip", copyKinds: [], isVideo: true)]).isEmpty)
    }

    /// A turned recipe saved and read back keeps its turns; Undo's identity removes the row.
    @Test func recipeStoreKeepsTheTurnAndUndoRemovesTheRow() throws {
        let store = PhotoRecipeStore(database: try AppDatabase.makeEmpty())
        let turned = PhotoRotation.rotated(.identity, .counterclockwise)
        try store.save(turned, photoId: "p")
        #expect(try store.recipe(photoId: "p")?.crop.quarterTurns == 3)
        try store.save(PhotoRotation.rotated(turned, .clockwise), photoId: "p")
        #expect(try store.recipe(photoId: "p") == nil)
    }

    // MARK: AC-27 — Drag to Finder

    /// Edited RAF at No Location → a JPEG render named like the original; ⌥ → the RAF itself.
    @Test func editedRAWRendersAndOptionGivesTheOriginal() {
        let photo = FinderDragExport.Photo(originalFilename: "DSCF4127.RAF", hasRecipe: true)
        let plan = FinderDragExport.plan(photo, level: .noLocation, optionHeld: false)
        #expect(plan == .init(output: .render(.jpeg, .noLocation), fileName: "DSCF4127.jpg"))
        let option = FinderDragExport.plan(photo, level: .noLocation, optionHeld: true)
        #expect(option == .init(output: .original, fileName: "DSCF4127.RAF"))
    }

    /// Unedited at All Metadata: the original bytes, original name (AC-27 third drag).
    @Test func uneditedAtAllMetadataIsTheOriginal() {
        let plan = FinderDragExport.plan(.init(originalFilename: "IMG_3302.HEIC"), level: .all, optionHeld: false)
        #expect(plan == .init(output: .original, fileName: "IMG_3302.HEIC"))
    }

    /// Unedited at a lower level: rewritten; a HEIC at No Metadata leaves as JPEG; a RAW renders.
    @Test func uneditedAtALowerLevelFollowsFS0806() {
        #expect(FinderDragExport.plan(.init(originalFilename: "A.JPG"), level: .noLocation, optionHeld: false)
                == .init(output: .rewrite(.noLocation), fileName: "A.JPG"))
        #expect(FinderDragExport.plan(.init(originalFilename: "A.HEIC"), level: .noMetadata, optionHeld: false)
                == .init(output: .rewrite(.noMetadata), fileName: "A.jpg"))
        #expect(FinderDragExport.plan(.init(originalFilename: "A.ARW"), level: .noLocation, optionHeld: false)
                == .init(output: .render(.jpeg, .noLocation), fileName: "A.jpg"))
    }

    /// An edited HEIC stays HEIC except at No Metadata; Photos' own edit goes as Photos rendered it.
    @Test func editedFormatsAndPhotosEdits() {
        #expect(FinderDragExport.plan(.init(originalFilename: "B.HEIC", hasRecipe: true), level: .all, optionHeld: false).output
                == .render(.heic, .all))
        #expect(FinderDragExport.plan(.init(originalFilename: "B.HEIC", hasRecipe: true), level: .noMetadata, optionHeld: false).output
                == .render(.jpeg, .noMetadata))
        #expect(FinderDragExport.plan(.init(originalFilename: "C.HEIC", hasPhotosEdit: true), level: .all, optionHeld: false)
                == .init(output: .photosEdit(.all), fileName: "C.HEIC"))
    }

    /// Videos leave untouched at every level, edited or not.
    @Test func videosAlwaysGoAsTheyAre() {
        for level in MetadataLevel.allCases {
            #expect(FinderDragExport.plan(.init(originalFilename: "V.MOV", isVideo: true, hasRecipe: true), level: level, optionHeld: false).output
                    == .original)
        }
    }

    /// Names taken in the folder are numbered as Finder numbers a copy.
    @Test func takenNamesAreNumberedLikeFinder() {
        let taken: Set<String> = ["IMG_1.jpg", "IMG_1 2.jpg", "notes"]
        #expect(FinderDragExport.availableName("IMG_2.jpg") { taken.contains($0) } == "IMG_2.jpg")
        #expect(FinderDragExport.availableName("IMG_1.jpg") { taken.contains($0) } == "IMG_1 3.jpg")
        #expect(FinderDragExport.availableName("notes") { taken.contains($0) } == "notes 2")
    }

    /// No plan ever names a sidecar: the recipe stays in ShotDex.
    @Test func neverAnXMP() {
        let names = ["A.RAF", "B.HEIC", "C.JPG", "D.MOV"].flatMap { name in
            MetadataLevel.allCases.flatMap { level in
                [true, false].map { option in
                    FinderDragExport.plan(.init(originalFilename: name, hasRecipe: true), level: level, optionHeld: option).fileName
                }
            }
        }
        #expect(!names.contains { $0.lowercased().hasSuffix(".xmp") })
    }
}
