import Foundation
import GRDB
import Testing
@testable import ShotDex

/// FS-19.05 §6 — albums across sources.
@Suite struct ShotDexAlbumTests {
    /// AC-61: a folder source, 3 file photos and 2 Photos photos. New Album
    /// "Kyoto" is a ShotDex album that takes all 5 — no album appears in
    /// Photos. For a photo only on file, the Photos album "Trip" is dimmed
    /// with "Photos albums can only hold Photos Library items."
    @Test func spansSources() throws {
        let database = try AppDatabase.makeEmpty()
        let albums = ShotDexAlbumStore(database: database)
        #expect(try albums.newAlbumKind() == .photos)
        let folder = try SourceStore(database: database).addFolder(name: "2026 Japan", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        #expect(try albums.newAlbumKind() == .shotDex)
        let ids = try database.writer.write { db in
            let ids = try MixedDeletionPlanTests.addPhotos(db, count: 3, sourceId: folder, kind: "file", prefix: "F")
                + MixedDeletionPlanTests.addPhotos(db, count: 2, sourceId: PhotoLibrarySource.id, kind: "photos", prefix: "P")
            for id in ids {
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus) VALUES (?, 1, 0, 1, 'indexed')",
                               arguments: [id])
            }
            return ids
        }

        let kyoto = try albums.create(name: "Kyoto")
        try albums.add(photoIds: ids, to: kyoto)
        #expect(try albums.photoIds(in: kyoto) == ids)
        // Nothing of this reaches Photos: the album is ShotDex's own rows.
        #expect(try database.reader.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM shotdex_albums") } == 1)

        #expect(try albums.photosOnlyOutside([ids[0]]) == [ids[0]])
        #expect(try albums.photosOnlyOutside([ids[3]]).isEmpty)
        #expect(ShotDexAlbumStore.photosAlbumLimit == "Photos albums can only hold Photos Library items.")

        // A hidden member stays in the album's rows but leaves its grid.
        try HiddenCopyStore(database: database).hide(photoIds: [ids[1]])
        #expect(try albums.photoIds(in: kyoto) == ids.filter { $0 != ids[1] })
    }

    /// Collections and Add to Album: the albums in order, each with the
    /// count and cover the library shows; rename, remove, delete.
    @Test func listsRenamesRemovesAndDeletes() async throws {
        let database = try AppDatabase.makeEmpty()
        let albums = ShotDexAlbumStore(database: database)
        let folder = try SourceStore(database: database).addFolder(name: "2026 Japan", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        let ids = try await database.writer.write { db in
            let ids = try MixedDeletionPlanTests.addPhotos(db, count: 2, sourceId: folder, kind: "file", prefix: "F")
                + MixedDeletionPlanTests.addPhotos(db, count: 1, sourceId: PhotoLibrarySource.id, kind: "photos", prefix: "P")
            for (offset, id) in ids.enumerated() {
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, creationDate) VALUES (?, 1, 0, 1, 'indexed', ?)",
                               arguments: [id, 1_000 + offset])
            }
            return ids
        }
        #expect(try albums.albums().isEmpty)

        let kyoto = try albums.create(name: "Kyoto")
        let proofs = try albums.create(name: "Client Proofs")
        try albums.add(photoIds: [ids[0]], to: kyoto, at: Date(timeIntervalSince1970: 10))
        try albums.add(photoIds: [ids[2]], to: kyoto, at: Date(timeIntervalSince1970: 20))
        // Adding a member twice is a no-op.
        try albums.add(photoIds: [ids[0]], to: kyoto, at: Date(timeIntervalSince1970: 30))

        var listed = try albums.albums()
        #expect(listed.map(\.name) == ["Kyoto", "Client Proofs"])
        #expect(listed.map(\.count) == [2, 0])
        // The cover is the newest-added member; an empty album has none.
        #expect(listed[0].coverPhotoId == ids[2])
        #expect(listed[1].coverPhotoId == nil)

        // The grid: newest capture first, from both sources.
        #expect(try await albums.gridItems(in: kyoto).map(\.assetId) == [ids[2], ids[0]])

        // A hidden member is not counted and is not the cover.
        try HiddenCopyStore(database: database).hide(photoIds: [ids[2]])
        listed = try albums.albums()
        #expect(listed[0].count == 1)
        #expect(listed[0].coverPhotoId == ids[0])
        #expect(try await albums.gridItems(in: kyoto).map(\.assetId) == [ids[0]])

        try albums.rename(kyoto, to: "Kyoto Autumn")
        #expect(try albums.albums().first?.name == "Kyoto Autumn")

        try albums.remove(photoIds: [ids[0]], from: kyoto)
        #expect(try albums.photoIds(in: kyoto).isEmpty)
        // Removing from an album never touches the photo.
        #expect(try await database.reader.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_metadata") } == 3)

        try albums.add(photoIds: [ids[1]], to: proofs)
        try albums.delete(proofs)
        #expect(try albums.albums().map(\.id) == [kyoto])
        // Its memberships go with it; the photo stays.
        #expect(try await database.reader.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM shotdex_album_members WHERE albumId = ?", arguments: [proofs])
        } == 0)
        #expect(try await database.reader.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_metadata") } == 3)
    }

    /// Review round 1: order by position, blank names refused, create with
    /// photos in one write, remove through an alias and only from one album.
    @Test func orderNamesAliasesAndScope() async throws {
        let database = try AppDatabase.makeEmpty()
        let albums = ShotDexAlbumStore(database: database)
        let folder = try SourceStore(database: database).addFolder(name: "T7", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        let ids = try await database.writer.write { db in
            let ids = try MixedDeletionPlanTests.addPhotos(db, count: 2, sourceId: folder, kind: "file", prefix: "F")
            for id in ids {
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus) VALUES (?, 1, 0, 1, 'indexed')",
                               arguments: [id])
            }
            // "OLD" was merged into F-0: an id from before the merge still finds it.
            try db.execute(sql: "INSERT INTO photo_aliases (loserId, winnerId, mergedAt) VALUES ('OLD', ?, 1)", arguments: [ids[0]])
            return ids
        }
        #expect(throws: ShotDexAlbumStore.BlankNameError.self) { try albums.create(name: "  ") }
        let a = try albums.create(name: " Kyoto ", adding: ids)
        let b = try albums.create(name: "Proofs", adding: [ids[0]])
        let c = try albums.create(name: "Astro")
        #expect(try albums.albums().map(\.name) == ["Kyoto", "Proofs", "Astro"])
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE shotdex_albums SET position = 0 WHERE id = ?", arguments: [c])
            try db.execute(sql: "UPDATE shotdex_albums SET position = 5 WHERE id = ?", arguments: [a])
        }
        #expect(try albums.albums().map(\.name) == ["Astro", "Proofs", "Kyoto"])
        #expect(throws: ShotDexAlbumStore.BlankNameError.self) { try albums.rename(a, to: "") }
        #expect(try albums.albums().last?.name == "Kyoto")

        #expect(try albums.remove(photoIds: [], from: a).isEmpty)
        #expect(try albums.remove(photoIds: ["OLD"], from: a) == [ids[0]])
        #expect(try albums.photoIds(in: a) == [ids[1]])
        // The same photo in another album stays there.
        #expect(try albums.photoIds(in: b) == [ids[0]])
    }

    /// Mac (row 24e2): a ShotDex album opened from the sidebar is a Library
    /// place — its shown members, any source. Add to Album and a sidebar drop
    /// add through `addNew`, which returns only the photos that were new
    /// (after aliases, hidden members counted) — what Undo takes out again.
    @Test func macPlaceAndAddNew() async throws {
        let database = try AppDatabase.makeEmpty()
        let albums = ShotDexAlbumStore(database: database)
        let folder = try SourceStore(database: database).addFolder(name: "T7", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        let ids = try await database.writer.write { db in
            let ids = try MixedDeletionPlanTests.addPhotos(db, count: 2, sourceId: folder, kind: "file", prefix: "F")
                + MixedDeletionPlanTests.addPhotos(db, count: 1, sourceId: PhotoLibrarySource.id, kind: "photos", prefix: "P")
            for id in ids {
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus) VALUES (?, 1, 0, 1, 'indexed')",
                               arguments: [id])
            }
            // "OLD" was merged into P-0.
            try db.execute(sql: "INSERT INTO photo_aliases (loserId, winnerId, mergedAt) VALUES ('OLD', ?, 1)", arguments: [ids[2]])
            return ids
        }
        let kyoto = try albums.create(name: "Kyoto", adding: [ids[0], ids[2]])
        // Another album's members never count as Kyoto's.
        let proofs = try albums.create(name: "Proofs", adding: [ids[1]])
        try HiddenCopyStore(database: database).hide(photoIds: [ids[0]])

        let place = LibraryPlace.shotDexAlbum(kyoto)
        let shown = try await place.assetIds(queries: LibraryQueries(database: database))
        #expect(shown == [ids[2]])
        let filters = try await place.filters()
        #expect(filters.isEmpty)

        // The hidden member and the alias of a member are already in; the twice-dragged one goes in once.
        let added = try albums.addNew(photoIds: [ids[0], "OLD", ids[1], ids[1]], to: kyoto)
        #expect(added == [ids[1]])
        let again = try albums.addNew(photoIds: [ids[1]], to: kyoto)
        #expect(again.isEmpty)
        #expect(try albums.photoIds(in: proofs) == [ids[1]])

        // Undo of an add into an album deleted since leaves no stray rows.
        try albums.delete(proofs)
        let late = try albums.addNew(photoIds: [ids[1]], to: proofs)
        #expect(late.isEmpty)
        let stray = try await database.reader.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM shotdex_album_members WHERE albumId = ?", arguments: [proofs])
        }
        #expect(stray == 0)
    }
}
