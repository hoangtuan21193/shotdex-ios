import Foundation
import GRDB

/// Albums ShotDex keeps itself (FS-19.05 §6): they hold photos from every
/// source, where a Photos album holds only Photos Library items. New Album
/// makes one as soon as the library has a source other than Photos.
struct ShotDexAlbumStore: Sendable {
    let database: AppDatabase

    /// Which kind New Album makes.
    enum NewAlbumKind: Equatable, Sendable {
        case photos
        case shotDex
    }

    func newAlbumKind() throws -> NewAlbumKind {
        try database.reader.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM sources WHERE kind != 'photos')") == true ? .shotDex : .photos
        }
    }

    /// A new album at the end, holding `photoIds` — one transaction, so a
    /// failed add never leaves an empty album behind. A blank name is refused.
    @discardableResult
    func create(name: String, adding photoIds: [String] = [], at now: Date = Date()) throws -> String {
        let name = try Self.validName(name)
        let id = UUID().uuidString
        try database.writer.write { db in
            let position = (try Int.fetchOne(db, sql: "SELECT MAX(position) FROM shotdex_albums") ?? -1) + 1
            try db.execute(sql: "INSERT INTO shotdex_albums (id, name, position, createdAt) VALUES (?, ?, ?, ?)",
                           arguments: [id, name, position, Int(now.timeIntervalSince1970)])
            try Self.insert(db, photoIds: photoIds, into: id, at: now)
        }
        return id
    }

    struct BlankNameError: LocalizedError {
        var errorDescription: String? {
            String(localized: "Album names can't be blank.", comment: "ShotDex album: create or rename with an empty name")
        }
    }

    private static func validName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BlankNameError() }
        return trimmed
    }

    private static func insert(_ db: Database, photoIds: [String], into albumId: String, at now: Date) throws {
        for id in photoIds {
            try db.execute(sql: "INSERT OR IGNORE INTO shotdex_album_members (albumId, photoId, addedAt) VALUES (?, ?, ?)",
                           arguments: [albumId, try PhotoAliasResolver.photoId(db, for: id), Int(now.timeIntervalSince1970)])
        }
    }

    func add(photoIds: [String], to albumId: String, at now: Date = Date()) throws {
        try database.writer.write { db in
            try Self.insert(db, photoIds: photoIds, into: albumId, at: now)
        }
    }

    /// The album's photos the library shows — a hidden or offline-hidden
    /// photo stays a member but is not listed.
    func photoIds(in albumId: String) throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(db, sql: """
                SELECT m.photoId FROM shotdex_album_members m JOIN photo_metadata ON photo_metadata.assetId = m.photoId
                WHERE m.albumId = ? AND \(PhotoVisibility.condition)
                ORDER BY m.addedAt, m.rowid
                """, arguments: [albumId])
        }
    }

    /// Adds `photoIds` and returns the photo ids (after aliases) that were
    /// not members before — exactly what an Undo must take out again (Mac
    /// Add to Album and sidebar drop). One transaction; an album deleted
    /// meanwhile gets nothing, so a late Undo or Redo leaves no stray rows.
    func addNew(photoIds: [String], to albumId: String, at now: Date = Date()) throws -> [String] {
        try database.writer.write { db in
            guard try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM shotdex_albums WHERE id = ?)", arguments: [albumId]) == true
            else { return [] }
            var added: [String] = []
            for id in photoIds {
                let photoId = try PhotoAliasResolver.photoId(db, for: id)
                try db.execute(sql: "INSERT OR IGNORE INTO shotdex_album_members (albumId, photoId, addedAt) VALUES (?, ?, ?)",
                               arguments: [albumId, photoId, Int(now.timeIntervalSince1970)])
                if db.changesCount > 0 { added.append(photoId) }
            }
            return added
        }
    }

    /// Photos among `photoIds` with no Photos copy: a Photos album cannot
    /// hold them, so its row in Add to Album is dimmed.
    func photosOnlyOutside(_ photoIds: [String]) throws -> [String] {
        guard !photoIds.isEmpty else { return [] }
        return try database.reader.read { db in
            let inPhotos = Set(try String.fetchAll(db, sql: """
                SELECT DISTINCT photoId FROM photo_copies
                WHERE kind = 'photos' AND missingSince IS NULL AND photoId IN (\(databaseQuestionMarks(count: photoIds.count)))
                """, arguments: StatementArguments(photoIds)))
            return photoIds.filter { !inPhotos.contains($0) }
        }
    }

    /// One album as Collections and Add to Album list it.
    struct Album: Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        /// Members the library shows (hidden ones are not counted).
        let count: Int
        /// The newest-added member the library shows — the album's cover.
        let coverPhotoId: String?
    }

    /// Every ShotDex album in the user's order, with what each shows.
    func albums() throws -> [Album] {
        try database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT a.id, a.name,
                       (SELECT COUNT(*) FROM shotdex_album_members m JOIN photo_metadata ON photo_metadata.assetId = m.photoId
                        WHERE m.albumId = a.id AND \(PhotoVisibility.condition)) AS count,
                       (SELECT m.photoId FROM shotdex_album_members m JOIN photo_metadata ON photo_metadata.assetId = m.photoId
                        WHERE m.albumId = a.id AND \(PhotoVisibility.condition)
                        ORDER BY m.addedAt DESC, m.rowid DESC LIMIT 1) AS cover
                FROM shotdex_albums a
                ORDER BY a.position, a.id
                """).map { Album(id: $0["id"], name: $0["name"], count: $0["count"], coverPhotoId: $0["cover"]) }
        }
    }

    /// The album's photos as grid rows, newest capture first — the same order
    /// as a Photos album's grid.
    func gridItems(in albumId: String) async throws -> [LibraryGridItem] {
        try await database.reader.read { db in
            try LibraryGridItem.fetchAll(db, sql: """
                SELECT assetId, creationDate, mediaType, originalFilename,
                       iso, aperture, shutterSpeedDisplay,
                       focalLength, equivalentFocalLength, width, height, fileSize
                FROM shotdex_album_members m JOIN photo_metadata ON photo_metadata.assetId = m.photoId
                WHERE m.albumId = ? AND \(PhotoVisibility.condition)
                ORDER BY COALESCE(creationDate, 0) DESC, assetId
                """, arguments: [albumId])
        }
    }

    func rename(_ albumId: String, to name: String) throws {
        let name = try Self.validName(name)
        try database.writer.write { db in
            try db.execute(sql: "UPDATE shotdex_albums SET name = ? WHERE id = ?", arguments: [name, albumId])
        }
    }

    /// The album and its memberships go; the photos stay where they are.
    func delete(_ albumId: String) throws {
        try database.writer.write { db in
            try db.execute(sql: "DELETE FROM shotdex_album_members WHERE albumId = ?", arguments: [albumId])
            try db.execute(sql: "DELETE FROM shotdex_albums WHERE id = ?", arguments: [albumId])
        }
    }

    /// Returns the ids removed, after aliases: what the grid drops.
    @discardableResult
    func remove(photoIds: [String], from albumId: String) throws -> Set<String> {
        guard !photoIds.isEmpty else { return [] }
        return try database.writer.write { db in
            let ids = try photoIds.map { try PhotoAliasResolver.photoId(db, for: $0) }
            try db.execute(sql: "DELETE FROM shotdex_album_members WHERE albumId = ? AND photoId IN (\(databaseQuestionMarks(count: ids.count)))",
                           arguments: StatementArguments([albumId] + ids))
            return Set(ids)
        }
    }

    static let photosAlbumLimit = String(localized: "Photos albums can only hold Photos Library items.",
                                         comment: "Add to Album: why a Photos album row is dimmed for photos only in folders or on a server")
}
