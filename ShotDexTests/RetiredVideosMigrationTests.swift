import Foundation
import GRDB
import Testing
@testable import ShotDex

/// ShotDex stopped making videos (2026-12-27): `v71-dropVideoCreations`
/// deletes the saved projects from `creations` and touches nothing else.
@Suite struct RetiredVideosMigrationTests {
    private func database(upTo version: String) throws -> (DatabaseQueue, DatabaseMigrator) {
        let queue = try DatabaseQueue()
        var migrator = AppDatabase.migrator
        // The debug erase-on-change guard would wipe the rows written between
        // the two migrate calls.
        migrator.eraseDatabaseOnSchemaChange = false
        try migrator.migrate(queue, upTo: version)
        return (queue, migrator)
    }

    /// Every row of every table except `skipping`, with its rowid where it
    /// has one, as SQL literals: equal dumps are byte-equal contents.
    private func dump(_ db: Database, skipping: Set<String> = ["grdb_migrations"]) throws -> [String: [String]] {
        let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
        var result: [String: [String]] = [:]
        for table in tables where !skipping.contains(table) {
            let columns = try String.fetchAll(db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
            let literals = columns.map { "quote(\"\($0)\")" }.joined(separator: " || '|' || ")
            result[table] = try String.fetchAll(db, sql: "SELECT \(literals) FROM \"\(table)\" ORDER BY 1")
        }
        return result
    }

    private func seed(_ db: Database) throws {
        // Odd bytes in the collage's recipe: whatever is stored must stay as is.
        try db.execute(sql: """
            INSERT INTO creations (id, kind, assetId, createdAt, updatedAt, recipeJSON, exportedAt) VALUES
                ('collage-1', 'collage', 'out-1', 10, 20, '{"cells":[{"assetID":"A","caption":"video 京都 "}]}', 20),
                ('video-draft', 'video', NULL, 30, 40, '{"clips":[]}', NULL),
                ('collage-2', 'collage', NULL, 50, 60, 'not json', 60),
                ('video-exported', 'video', 'movie-1', 70, 80, '{"clips":[]}', 80)
            """)
        try db.execute(sql: """
            INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, originalFilename)
            VALUES ('A', ?, 1, 0, 'indexed', 'IMG_1.JPG'), ('movie-1', ?, 0, 0, 'indexed', 'MOVIE.MP4')
            """, arguments: [MediaKind.photo.storedValue, MediaKind.video.storedValue])
        try db.execute(sql: "INSERT INTO photo_flag (assetId, flag, flaggedAt) VALUES ('movie-1', 'pick', 2)")
        try db.execute(sql: "INSERT INTO photo_caption (assetId, caption, foldKey) VALUES ('A', 'Kyoto', 'kyoto')")
        try db.execute(sql: "INSERT INTO event_album_assets (eventKey, assetId) VALUES ('e', 'movie-1')")
    }

    /// The video rows go — drafts and exported ones — and the collages, the
    /// exported movie's own photo rows and every other table stay as they were.
    @Test func deletesVideoProjectsAndNothingElse() throws {
        let (queue, migrator) = try database(upTo: "v70-eventAlbums")
        try queue.write { try seed($0) }
        let schemaSQL = "SELECT group_concat(sql, ';') FROM (SELECT sql FROM sqlite_master ORDER BY name)"
        let (before, schemaBefore) = try queue.read { (try dump($0), try String.fetchOne($0, sql: schemaSQL)) }
        #expect(before["creations"]?.count == 4)
        #expect(before["photo_metadata"]?.count == 2)

        try migrator.migrate(queue)

        let (after, schemaAfter) = try queue.read { (try dump($0), try String.fetchOne($0, sql: schemaSQL)) }
        var expected = before
        expected["creations"] = before["creations"]?.filter { !$0.contains("|'video'|") }
        #expect(expected["creations"]?.count == 2)
        #expect(after == expected)
        #expect(schemaAfter == schemaBefore)
        #expect(try queue.read { try $0.checkForeignKeys(); return true })
    }

    /// With the app's own migrator, erase-on-change and all: an edited or
    /// unknown migration would make GRDB wipe the database, collages included.
    @Test func theAppsMigratorDoesNotEraseTheDatabase() throws {
        let (queue, _) = try database(upTo: "v70-eventAlbums")
        try queue.write { try seed($0) }

        let store = CreationStore(database: try AppDatabase(queue))

        #expect(try store.fetchAllOrdered().map(\.id) == ["collage-2", "collage-1"])
        #expect(try store.count(kind: .collage) == 2)
        #expect(try queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM photo_metadata") } == 2)
    }

    @Test func aDatabaseWithoutVideosIsUnchanged() throws {
        let (queue, migrator) = try database(upTo: "v70-eventAlbums")
        try queue.write { db in
            try seed(db)
            try db.execute(sql: "DELETE FROM creations WHERE kind = 'video'")
        }
        let before = try queue.read { try dump($0) }
        try migrator.migrate(queue)
        #expect(try queue.read { try dump($0) } == before)
    }

    /// `v29-creationDrafts`: every row a build before it wrote came from an
    /// export, so each collage gets its edit date as its export date.
    @Test func oldCollagesBecomeExported() throws {
        let (queue, migrator) = try database(upTo: "v28-captionKeywordMirror")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO creations (id, kind, assetId, createdAt, updatedAt, recipeJSON)
                VALUES ('old-video', 'video', 'asset-1', 10, 20, '{}'),
                       ('old-collage', 'collage', NULL, 30, 40, '{}')
                """)
        }
        try migrator.migrate(queue)
        let rows = try queue.read { try Creation.fetchAll($0) }
        #expect(rows.map(\.id) == ["old-collage"])
        #expect(rows.first?.exportedAt == 40)
    }
}
