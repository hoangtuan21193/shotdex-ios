import Foundation
import GRDB

/// Reads and writes user-created smart albums (saved `FilterCriteria`).
struct SmartAlbumStore: Sendable {
    let database: AppDatabase

    /// All smart albums, newest first. A `Source is <server>` condition comes
    /// back as Also on Server (FS-19.07 §7).
    func fetchAllOrdered() throws -> [SmartAlbum] {
        try database.reader.read { db in
            let serverIds = try Set(String.fetchAll(db, sql: "SELECT id FROM sources WHERE kind = 'server'"))
            return try SmartAlbum
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { album in
                    var album = album
                    album.query = AlsoOnServerMigration.rewrite(album.query, serverIds: serverIds)
                    return album
                }
        }
    }

    /// Inserts or updates a smart album (keyed by `id`).
    func upsert(_ album: SmartAlbum) throws {
        try Self.failIfAskedTo()
        try database.writer.write { db in
            try album.upsert(db)
        }
    }

    /// `upsert` without holding the caller's thread while the writer is busy
    /// (an index batch): for a click on the main actor.
    func save(_ album: SmartAlbum) async throws {
        try Self.failIfAskedTo()
        try await database.writer.write { db in
            try album.upsert(db)
        }
    }

    /// Deletes the smart album and its Show in Photos App link; the album in
    /// Photos stays (FS-06.12 §4).
    func delete(id: String) throws {
        _ = try database.writer.write { db in
            try SmartAlbumPhotosAlbum.deleteOne(db, key: id)
            return try SmartAlbum.deleteOne(db, key: id)
        }
    }

    /// DEBUG launch argument `-SmartAlbumSaveFails`: every save throws, so
    /// the editor's *Couldn't Save Smart Album* alert can be driven and
    /// photographed (FS-06.08 AC-27). Release builds never read it.
    static func failIfAskedTo() throws {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SmartAlbumSaveFails") {
            throw DatabaseError(resultCode: .SQLITE_READONLY, message: "attempt to write a readonly database")
        }
        #endif
    }

    // MARK: Rename / Duplicate (FS-06.08 §3c D5)

    enum NameError: LocalizedError, Equatable {
        case empty
        case taken(String)

        /// The alert's title — says what is wrong, not "Something Went Wrong".
        var alertTitle: String {
            switch self {
            case .empty: String(localized: "Name Required", comment: "Alert title: a smart album was given an empty name")
            case .taken: String(localized: "Name Already Used", comment: "Alert title: another smart album has this name")
            }
        }

        /// The name as the user typed it (trimmed), never the stored or
        /// lowercased form the comparison uses.
        var errorDescription: String? {
            switch self {
            case .empty: String(localized: "A smart album needs a name.", comment: "Rename smart album: empty name")
            case .taken(let name): Self.takenMessage(name)
            }
        }

        /// Also the editor's inline line under Name, so both say the same.
        static func takenMessage(_ name: String) -> String {
            String(localized: "Another smart album is already called “\(name)”. Choose a different name.",
                   comment: "Smart album name already used by another smart album; the name as typed")
        }
    }

    /// Title and message for an alert after a rename, duplicate or delete
    /// failed: a name problem says so; anything else gets `fallbackTitle`.
    static func failureAlert(for error: Error, fallbackTitle: String) -> (title: String, message: String) {
        if let nameError = error as? NameError {
            return (nameError.alertTitle, nameError.localizedDescription)
        }
        return (fallbackTitle, error.localizedDescription)
    }

    func fetch(id: String) throws -> SmartAlbum? {
        try database.reader.read { db in try SmartAlbum.fetchOne(db, key: id) }
    }

    /// Renames, refusing an empty name or one another smart album already has
    /// (case-insensitive, as the editor's check). Returns the renamed album.
    @discardableResult
    func rename(id: String, to newName: String) throws -> SmartAlbum? {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw NameError.empty }
        return try database.writer.write { db in
            guard var album = try SmartAlbum.fetchOne(db, key: id) else { return nil }
            let others = try SmartAlbum.fetchAll(db).filter { $0.id != id }
            if others.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == name.lowercased() }) {
                throw NameError.taken(name)
            }
            album.name = name
            try album.update(db)
            return album
        }
    }

    /// A copy named "<name> copy" ("… copy 2", …), same conditions and
    /// groups, Show in Photos App **on** like every smart album (user
    /// 2026-11-22) — written with its link in one transaction. A query with
    /// no condition gets no link, as in `addDefaultLinks`.
    @discardableResult
    func duplicate(id: String, now: Date = Date()) throws -> SmartAlbum? {
        try database.writer.write { db in
            guard let source = try SmartAlbum.fetchOne(db, key: id) else { return nil }
            let taken = Set(try SmartAlbum.fetchAll(db).map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
            let copy = SmartAlbum(
                id: UUID().uuidString,
                name: Self.copyName(of: source.name, taken: taken),
                query: source.query,
                createdAt: Int(now.timeIntervalSince1970)
            )
            try copy.insert(db)
            if SmartAlbumPhotosAlbumStore.canKeep(copy.query) {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO smart_album_photos_album (smartAlbumId, isEnabled, assetCount, state)
                    VALUES (?, 1, 0, 'idle')
                    """, arguments: [copy.id])
            }
            return copy
        }
    }

    /// "Night copy", then "Night copy 2", "Night copy 3"… — the first not in
    /// `taken` (lowercased names).
    static func copyName(of name: String, taken: Set<String>) -> String {
        let base = String(localized: "\(name.trimmingCharacters(in: .whitespacesAndNewlines)) copy",
                          comment: "Duplicated smart album name, e.g. Night copy")
        guard taken.contains(base.lowercased()) else { return base }
        var n = 2
        while taken.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }
}
