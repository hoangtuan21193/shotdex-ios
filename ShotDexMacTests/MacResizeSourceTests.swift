import Foundation
@testable import ShotDex
import GRDB
import ShotDexKit
import Testing

/// FS-18.04 §4a: what the Mac's Resize draws on a photo's file, so the copy
/// is the picture the user sees (Remove originals may leave only the copy).
@Suite struct MacResizeSourceTests {
    private static func recipe(turns: Int) -> PhotoEditRecipe {
        var recipe = PhotoEditRecipe.identity
        recipe.crop.quarterTurns = turns
        return recipe
    }

    @Test func aFolderPhotoIsDrawnWithItsWholeEdit() throws {
        let database = try AppDatabase.makeEmpty()
        var edit = Self.recipe(turns: 1)
        edit.adjustments.exposure = 0.3
        try PhotoRecipeStore(database: database).save(edit, photoId: "p")
        let drawn = try MacPictureSource.recipe("p", fromPhotos: false, turns: 1, database: database)
        #expect(drawn.crop.quarterTurns == 1 && drawn.adjustments.exposure == 0.3)
        #expect(try MacPictureSource.recipe("other", fromPhotos: false, turns: 0, database: database).isIdentity)
    }

    /// An edit this version cannot read fails the photo, so its original
    /// stays: it is never resized as if it had no edit.
    @Test func anUnreadableEditFailsThePhoto() async throws {
        let database = try AppDatabase.makeEmpty()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO photo_recipes (photoId, recipe, updatedAt) VALUES ('p', ?, 1)", arguments: [Data("unreadable".utf8)])
        }
        #expect(throws: PhotoRecipeStore.UnreadableRecipe.self) {
            try MacPictureSource.recipe("p", fromPhotos: false, turns: 0, database: database)
        }
    }

    /// Dragged to Finder it is refused too, with what to do (FS-18.01b §5, AC-298).
    @Test func anUnreadableEditIsNotDraggedOut() async throws {
        let database = try AppDatabase.makeEmpty()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO photo_recipes (photoId, recipe, updatedAt) VALUES ('p', ?, 1)", arguments: [Data("unreadable".utf8)])
        }
        let error = #expect(throws: (any Error).self) { try MacFinderDrag.recipe("p", database: database) }
        #expect(error?.localizedDescription.contains("Revert to Original") == true)
        try PhotoRecipeStore(database: database).save(Self.recipe(turns: 1), photoId: "q")
        #expect(try MacFinderDrag.recipe("q", database: database).crop.quarterTurns == 1)
        #expect(try MacFinderDrag.recipe("never edited", database: database).isIdentity)
    }

    /// Photos' own picture already has its edit: only the turn the app draws
    /// goes on it, not a recipe left from a folder copy since gone.
    @Test func aPhotosPictureTakesOnlyTheTurnShown() throws {
        let database = try AppDatabase.makeEmpty()
        var edit = Self.recipe(turns: 1)
        edit.adjustments.exposure = 0.3
        try PhotoRecipeStore(database: database).save(edit, photoId: "p")
        #expect(try MacPictureSource.recipe("p", fromPhotos: true, turns: 0, database: database).isIdentity)
        #expect(try MacPictureSource.recipe("p", fromPhotos: true, turns: 1, database: database) == Self.recipe(turns: 1))
    }
}
