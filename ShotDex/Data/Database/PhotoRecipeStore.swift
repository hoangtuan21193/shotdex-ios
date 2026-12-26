import Foundation
import GRDB
import ShotDexKit

/// The recipe of a photo edited through a file copy (FS-19.02 §8): saved as
/// it changes, under the photo's id, so every copy shows the same edit and
/// the sidecars carry it on (D16). A Photos copy keeps its edit in Photos.
struct PhotoRecipeStore: Sendable {
    let database: AppDatabase

    /// The photo has an edit this version cannot read, or not all of it.
    struct UnreadableRecipe: Error {}

    /// Rotate: turns the photo's edit a quarter turn and returns it as saved.
    /// Throws `UnreadableRecipe`, and writes nothing, when the row does not
    /// decode, or decodes without one of its layers — saving over it would lose that.
    func turn(photoId: String, _ direction: PhotoRotationDirection, now: Date = Date()) throws -> PhotoEditRecipe {
        let turned = PhotoRotation.rotated(try wholeRecipe(photoId: photoId) ?? .identity, direction)
        try save(turned, photoId: photoId, now: now)
        return turned
    }

    /// Nil when the photo was never edited. Throws `UnreadableRecipe` when it
    /// was and any part of the edit does not read: for a command that writes
    /// over the edit, or a copy that may outlive the photo.
    func wholeRecipe(photoId: String) throws -> PhotoEditRecipe? {
        guard let data = try storedData(photoId: photoId) else { return nil }
        guard let recipe = PhotoEditRecipe.whole(from: data) else { throw UnreadableRecipe() }
        return recipe
    }

    /// Nil when the photo was never edited, or its row does not decode.
    func recipe(photoId: String) throws -> PhotoEditRecipe? {
        try storedData(photoId: photoId).flatMap { try? JSONDecoder().decode(PhotoEditRecipe.self, from: $0) }
    }

    /// Whether the photo has an edit to revert. A row that does not decode
    /// counts — it is an edit, just not one this version reads; an identity
    /// recipe (one brought in by a sidecar) does not.
    func hasEdit(photoId: String) throws -> Bool {
        guard let data = try storedData(photoId: photoId) else { return false }
        return (try? JSONDecoder().decode(PhotoEditRecipe.self, from: data))?.isIdentity != true
    }

    private func storedData(photoId: String) throws -> Data? {
        try database.reader.read { db in
            try Data.fetchOne(db, sql: "SELECT recipe FROM photo_recipes WHERE photoId = ?", arguments: [photoId])
        }
    }

    /// Saves `recipe`; an identity recipe removes the row, so the photo
    /// reads as unedited again.
    func save(_ recipe: PhotoEditRecipe, photoId: String, now: Date = Date()) throws {
        if recipe.isIdentity {
            try database.writer.write { db in
                try db.execute(sql: "DELETE FROM photo_recipes WHERE photoId = ?", arguments: [photoId])
            }
            return
        }
        let data = try JSONEncoder().encode(recipe)
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO photo_recipes (photoId, recipe, updatedAt) VALUES (?, ?, ?)
                ON CONFLICT(photoId) DO UPDATE SET recipe = excluded.recipe, updatedAt = excluded.updatedAt
                """, arguments: [photoId, data, Int(now.timeIntervalSince1970)])
        }
    }
}
