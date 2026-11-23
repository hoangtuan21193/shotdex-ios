import CryptoKit
import Foundation
import GRDB
import Testing
@testable import ShotDex

/// FS-19.04 §4 — what Duplicates shows beyond Photos Library, and what a
/// Delete in those groups does (row 24d: AC-44, AC-60, AC-72 wired).
@Suite struct DuplicateSourceSideTests {
    /// A group of similar photos on T7 and one in Photos, plus one photo
    /// with two identical copies on T7 and a third on the NAS.
    private static func library() throws -> (database: AppDatabase, t7: String, nas: String, files: [String], photos: [String], copied: String) {
        let database = try AppDatabase.makeEmpty()
        let sources = SourceStore(database: database)
        let t7 = try sources.addFolder(name: "T7 RAW Archive", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true, kind: "drive")
        let nas = try sources.addServer(name: "NAS Home", connectionId: "C1")
        let (files, photos, copied) = try database.writer.write { db in
            let files = try MixedDeletionPlanTests.addPhotos(db, count: 2, sourceId: t7, kind: "file", prefix: "F")
            let photos = try MixedDeletionPlanTests.addPhotos(db, count: 2, sourceId: PhotoLibrarySource.id, kind: "photos", prefix: "P")
            let copied = try MixedDeletionPlanTests.addPhotos(db, count: 1, sourceId: t7, kind: "file", prefix: "C")[0]
            try db.execute(sql: """
                INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, relativePathKey, isOnline)
                VALUES ('C-0-backup', ?, ?, 'file', 'Backup/DSC04512.ARW', 'backup/dsc04512.arw', 1),
                       ('C-0-nas', ?, ?, 'server', 'DSC04512.ARW', 'dsc04512.arw', 1)
                """, arguments: [copied, t7, copied, nas])
            try db.execute(sql: "UPDATE photo_copies SET relativePath = 'RAW/2026-09-27/DSC04512.ARW', relativePathKey = 'raw/2026-09-27/dsc04512.arw' WHERE id = 'C-0-copy'")
            for id in files + photos + [copied] {
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, width, height, fileSize) VALUES (?, 1, 0, 1, 'indexed', 6000, 4000, 24200000)",
                               arguments: [id])
            }
            return (files, photos, copied)
        }
        let hashes = PerceptualHashStore(database: database)
        try hashes.upsert((files + photos).map { PerceptualHashRecord(assetId: $0, hash: PerceptualHash(bits: 7), modificationDate: 1, computedAt: 1) })
        func group(_ members: [String]) -> DuplicateGroup {
            DuplicateGroup(members: members.map { HashedPhoto(assetId: $0, hash: PerceptualHash(bits: 7), width: 6000, height: 4000,
                                                              fileSize: nil, creationDate: nil, isFavorite: false) }, kind: .similar)
        }
        try hashes.replaceGroups([group(files)], scannedAt: Date(), sourceId: t7)
        try hashes.replaceGroups([group(photos)], scannedAt: Date())
        return (database, t7, nas, files, photos, copied)
    }

    /// AC-44 + AC-72 at the data the screen reads: T7's own group and the
    /// photo's two T7 copies as an Exact group with its title, each tagged
    /// with T7; nothing from the NAS copy; Photos Library first in the popup.
    @Test func sourceSideTagsEveryGroupWithItsSource() throws {
        let (database, t7, nas, files, _, copied) = try Self.library()
        let side = try DuplicateSourceQueries(database: database).sourceSide()

        #expect(side.sources.map(\.name) == ["Photos Library", "T7 RAW Archive"])
        #expect(side.groups.count == 2)
        #expect(side.groups.allSatisfy { side.sourceId(ofGroup: $0.id) == t7 })
        let similar = try #require(side.groups.first { $0.kind == .similar })
        #expect(Set(similar.members.map { side.members[$0.assetId]?.photoId }) == Set(files))
        #expect(similar.members.allSatisfy { $0.assetId.hasPrefix(t7 + "|") })
        let exact = try #require(side.groups.first { $0.kind == .exact })
        #expect(side.titles[exact.id] == "2 identical copies of DSC04512.ARW · both on T7 RAW Archive")
        #expect(exact.members.map(\.originalFilename) == ["RAW/2026-09-27/DSC04512.ARW", "Backup/DSC04512.ARW"]
                || exact.members.map(\.originalFilename) == ["Backup/DSC04512.ARW", "RAW/2026-09-27/DSC04512.ARW"])
        #expect(exact.members.allSatisfy { side.members[$0.assetId]?.photoId == copied && side.members[$0.assetId]?.copy?.sourceId == t7 })
        #expect(exact.members.first?.fileSize == 24_200_000)
        #expect(!side.members.values.contains { $0.sourceId == nas })
        // No id is shared with a Photos group or between groups.
        let ids = side.groups.flatMap { $0.members.map(\.assetId) }
        #expect(Set(ids).count == ids.count)
    }

    /// A member whose file went to the Trash leaves its group and counts as
    /// gone; the group with one member left disappears.
    @Test func trashedFileLeavesItsGroup() async throws {
        let (database, _, _, files, _, _) = try Self.library()
        let queries = DuplicateSourceQueries(database: database)
        let before = try queries.sourceSide()
        let similar = try #require(before.groups.first { $0.kind == .similar })
        let marked = try #require(similar.members.first { before.members[$0.assetId]?.photoId == files[1] })
        try await database.writer.write { db in try FileCopyWriter.markMissing(db, ["F-1-copy"], at: 5) }

        let gone = try queries.goneMembers(before.members)
        #expect(gone == [marked.assetId])
        let after = try queries.sourceSide()
        #expect(!after.groups.contains { $0.kind == .similar })
        #expect(after.groups.count == 1)
    }

    /// A hidden copy (a server's Delete) counts as gone too; the photo's
    /// other copy in the same group stays.
    @Test func hiddenCopyIsGone() throws {
        let (database, _, _, _, _, _) = try Self.library()
        let queries = DuplicateSourceQueries(database: database)
        let side = try queries.sourceSide()
        let exact = try #require(side.groups.first { $0.kind == .exact })
        let backup = try #require(exact.members.first { $0.originalFilename == "Backup/DSC04512.ARW" })
        try HiddenCopyStore(database: database).hide(copyIds: ["C-0-backup"])
        #expect(try queries.goneMembers(side.members) == [backup.assetId])
        // One present copy left on T7: no Exact group any more.
        #expect(try !queries.sourceSide().groups.contains { $0.kind == .exact })
        #expect(try queries.goneMembers([:]).isEmpty)
    }

    /// The same photo in a group of T7 and a group of the NAS: two members
    /// with two ids, each gone only when its own source's copy goes.
    @Test func photoInTwoSourcesIsTwoMembers() throws {
        let (database, t7, nas, files, _, _) = try Self.library()
        try database.writer.write { db in
            for id in files {
                try db.execute(sql: """
                    INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, relativePathKey, isOnline)
                    VALUES (?, ?, ?, 'server', ?, ?, 1)
                    """, arguments: ["\(id)-nas", id, nas, "\(id).ARW", "\(id).arw"])
            }
        }
        let hashes = PerceptualHashStore(database: database)
        try hashes.replaceGroups([DuplicateGroup(members: files.map {
            HashedPhoto(assetId: $0, hash: PerceptualHash(bits: 7), width: 6000, height: 4000, fileSize: nil, creationDate: nil, isFavorite: false)
        }, kind: .similar)], scannedAt: Date(), sourceId: nas)
        let queries = DuplicateSourceQueries(database: database)
        let side = try queries.sourceSide()
        // Photos Library first; the rest by when they were added (same second here).
        #expect(side.sources.first?.name == "Photos Library")
        #expect(Set(side.sources.map(\.name)) == ["Photos Library", "T7 RAW Archive", "NAS Home"])
        let similar = side.groups.filter { $0.kind == .similar }
        #expect(Set(similar.map { side.sourceId(ofGroup: $0.id) }) == [t7, nas])
        #expect(Set(similar.map(\.id)).count == 2)
        let ids = similar.flatMap { $0.members.map(\.assetId) }
        #expect(Set(ids).count == 4)

        try HiddenCopyStore(database: database).hide(copyIds: ["\(files[0])-nas"])
        let gone = try queries.goneMembers(side.members)
        #expect(gone == [DuplicateSourceSide.memberId(photoId: files[0], sourceId: nas)])
    }

    /// A source never checked, with only identical copies, still shows in
    /// the popup and with its Exact group; once one copy is missing it is gone.
    @Test func copiesAloneListASource() throws {
        let database = try AppDatabase.makeEmpty()
        let drive = try SourceStore(database: database).addFolder(name: "SD_BACKUP", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true, kind: "drive")
        try database.writer.write { db in
            let photo = try MixedDeletionPlanTests.addPhotos(db, count: 1, sourceId: drive, kind: "file", prefix: "S")[0]
            try db.execute(sql: """
                INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, relativePathKey, isOnline)
                VALUES ('S-0-again', ?, ?, 'file', 'Again/0.ARW', 'again/0.arw', 1)
                """, arguments: [photo, drive])
        }
        let queries = DuplicateSourceQueries(database: database)
        let side = try queries.sourceSide()
        #expect(side.sources.map(\.name) == ["SD_BACKUP"])
        #expect(side.groups.map(\.kind) == [.exact])
        // No photo_metadata row: the group still builds, with no facts.
        #expect(side.groups.first?.members.allSatisfy { $0.fileSize == nil } == true)
        try database.writer.write { db in try FileCopyWriter.markMissing(db, ["S-0-again"], at: 3) }
        #expect(try queries.sourceSide() == .empty)
    }

    /// A source's cache emptied (a new check, Not duplicates written back):
    /// its group leaves; the identical copies, which need no check, stay.
    @Test func emptiedCacheDropsTheGroupNotTheCopies() throws {
        let (database, t7, _, _, _, _) = try Self.library()
        try PerceptualHashStore(database: database).replaceGroups([], scannedAt: Date(), sourceId: t7)
        let side = try DuplicateSourceQueries(database: database).sourceSide()
        #expect(side.groups.map(\.kind) == [.exact])
        #expect(side.sources.map(\.name) == ["Photos Library", "T7 RAW Archive"])
    }

    /// Only a source's Similar/Burst group passes stars, flag and keywords;
    /// an Exact copies group is one photo. The kept member never gives.
    @Test func mergePlansSkipCopiesAndKeepers() throws {
        let (database, _, _, files, _, _) = try Self.library()
        let side = try DuplicateSourceQueries(database: database).sourceSide()
        let similar = try #require(side.groups.first { $0.kind == .similar })
        let exact = try #require(side.groups.first { $0.kind == .exact })
        let keep = try #require(similar.members.first { side.members[$0.assetId]?.photoId == files[0] })
        let drop = try #require(similar.members.first { side.members[$0.assetId]?.photoId == files[1] })
        let deleting: Set<String> = [drop.assetId, exact.members[1].assetId]

        let plans = DuplicateFileMergePlan.plans(groups: side.groups, deleting: deleting, members: side.members) { group in
            group.members.first { !deleting.contains($0.assetId) }
        }
        #expect(plans == [DuplicateFileMergePlan(keeperPhotoId: files[0], donorMemberIds: [drop.assetId])])
        #expect(plans[0].donorPhotoIds(gone: [drop.assetId], members: side.members) == [files[1]])
        #expect(plans[0].donorPhotoIds(gone: [], members: side.members).isEmpty)
        // Every member marked: nobody to inherit.
        let all = Set(similar.members.map(\.assetId))
        #expect(DuplicateFileMergePlan.plans(groups: [similar], deleting: all, members: side.members) { _ in keep }.isEmpty)
        // A Photos group is not a file merge.
        let photosGroup = DuplicateGroup(members: [keep, drop].map { var m = $0; m.assetId = "P-\(m.assetId)"; return m }, kind: .similar)
        #expect(DuplicateFileMergePlan.plans(groups: [photosGroup], deleting: [photosGroup.members[1].assetId], members: side.members) { $0.members.first }.isEmpty)
    }

    /// AC-60 through the Delete a file group runs: B kept (no stars, no
    /// place), C marked (★4, Picked, "Kyoto", a place, taken earlier). The
    /// Trash takes C, the plan names B, and B ends ★4, Picked and "Kyoto"
    /// in the database and its sidecar; its place, date and bytes stay.
    @Test func deleteInASourceGroupMergesIntoTheKeptFile() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("DupSourceMerge-\(UUID().uuidString)", isDirectory: true)
        let root = base.appendingPathComponent("Japan", isDirectory: true)
        let trash = base.appendingPathComponent("Trash", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        for (name, width) in [("B.JPG", 320), ("C.JPG", 336)] {
            var options = MetadataFixture.Options()
            options.width = width
            options.starRating = nil
            try MetadataFixture.encode(.jpeg, options: options).write(to: root.appendingPathComponent(name))
        }
        let bytes = SHA256.hash(data: try Data(contentsOf: root.appendingPathComponent("B.JPG")))
        let database = try AppDatabase.makeEmpty()
        let folder = try SourceStore(database: database).addFolder(name: "2026 Japan", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        _ = try FolderSourceIndexer(database: database, composer: ServerSourceIndexTests.composer, readsSidecars: false)
            .index(sourceId: folder, root: root, includesSubfolders: true, pairsRawAndJpeg: true)
        let ids = try await database.reader.read { db in
            try String.fetchAll(db, sql: "SELECT photoId FROM photo_copies WHERE sourceId = ? ORDER BY relativePath", arguments: [folder])
        }
        let (b, c) = (ids[0], ids[1])
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE photo_metadata SET latitude = NULL, longitude = NULL WHERE assetId = ?", arguments: [b])
            try db.execute(sql: "UPDATE photo_metadata SET latitude = 35.0, longitude = 135.7, creationDate = 1600000000 WHERE assetId = ?", arguments: [c])
            try db.execute(sql: "INSERT INTO photo_user_marks (photoId, rating, ratingAt) VALUES (?, 4, 1)", arguments: [c])
            try db.execute(sql: "INSERT INTO photo_flag (assetId, flag, flaggedAt) VALUES (?, 'pick', 1)", arguments: [c])
            try PhotoUserMarksStore.addKeywords(db, ["Kyoto"], photoId: c, at: 1)
        }
        let hashes = PerceptualHashStore(database: database)
        try hashes.upsert([b, c].map { PerceptualHashRecord(assetId: $0, hash: PerceptualHash(bits: 9), modificationDate: nil, computedAt: 1) })
        try hashes.replaceGroups([DuplicateGroup(members: [b, c].map {
            HashedPhoto(assetId: $0, hash: PerceptualHash(bits: 9), width: 320, height: 240, fileSize: nil, creationDate: nil, isFavorite: false)
        }, kind: .similar)], scannedAt: Date(), sourceId: folder)
        @Sendable func placeAndDate(_ db: Database) throws -> [String] {
            // Plain values out of the read: a GRDB Row is not Sendable.
            try Row.fetchOne(db, sql: "SELECT creationDate, latitude, longitude FROM photo_metadata WHERE assetId = ?", arguments: [b])
                .map { row in ["creationDate", "latitude", "longitude"].map { "\(row[$0] as DatabaseValue)" } } ?? []
        }
        let keptRow = try await database.reader.read(placeAndDate)

        let queries = DuplicateSourceQueries(database: database)
        let side = try queries.sourceSide()
        let group = try #require(side.groups.first)
        let keep = try #require(group.members.first { side.members[$0.assetId]?.photoId == b })
        let drop = try #require(group.members.first { side.members[$0.assetId]?.photoId == c })
        let marked = side.members.filter { $0.key == drop.assetId }
        let plans = DuplicateFileMergePlan.plans(groups: side.groups, deleting: Set(marked.keys), members: side.members) { _ in keep }
        let targets = try DeletionTargetQueries(database: database).targets(photoIds: [c], inSource: folder)
        let summary = try await DeletionService(database: database, deletePhotosAssets: { _ in Issue.record("Photos asked") },
                                                root: { $0 == folder ? root : nil },
                                                trash: { try FileManager.default.moveItem(at: $0, to: trash.appendingPathComponent($0.lastPathComponent)) })
            .run(targets)
        #expect(summary.trashedFiles == 1)
        let gone = try queries.goneMembers(marked)
        #expect(gone == [drop.assetId])
        try await database.writer.write { db in
            for plan in plans { try FileMerge.inherit(db, keeper: plan.keeperPhotoId, from: plan.donorPhotoIds(gone: gone, members: side.members), at: 2) }
        }
        _ = try SidecarWriter(database: database, fileURL: { _, path in root.appendingPathComponent(path) }, isEnabled: { true })
            .write(photoIds: plans.map(\.keeperPhotoId))

        let (rating, flag, keywords) = try await database.reader.read { db in
            (try Int.fetchOne(db, sql: "SELECT rating FROM photo_user_marks WHERE photoId = ?", arguments: [b]),
             try String.fetchOne(db, sql: "SELECT flag FROM photo_flag WHERE assetId = ?", arguments: [b]),
             try String.fetchAll(db, sql: "SELECT keyword FROM photo_user_keyword WHERE photoId = ?", arguments: [b]))
        }
        #expect(rating == 4)
        #expect(flag == "pick")
        #expect(keywords == ["Kyoto"])
        let sidecar = try #require(SidecarReader.read(sidecarAt: SidecarWriter.sidecarURL(forImageAt: root.appendingPathComponent("B.JPG"), isPaired: false)))
        #expect(sidecar.rating == 4)
        #expect(sidecar.isPicked)
        #expect(sidecar.keywords == ["Kyoto"])
        #expect(try await database.reader.read(placeAndDate) == keptRow)
        #expect(!keptRow.isEmpty)
        #expect(SHA256.hash(data: try Data(contentsOf: root.appendingPathComponent("B.JPG"))) == bytes)
        #expect(FileManager.default.fileExists(atPath: trash.appendingPathComponent("C.JPG").path))
        // The group is gone from the next read: one member left.
        #expect(try queries.sourceSide().groups.isEmpty)
    }
}
