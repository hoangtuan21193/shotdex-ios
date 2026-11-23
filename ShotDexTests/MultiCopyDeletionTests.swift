import Foundation
import GRDB
import Testing
@testable import ShotDex

/// FS-19.04 §1 — deleting a photo that lives in several places.
@Suite struct MultiCopyDeletionTests {
    /// AC-57: photo A is in Photos (original on device), on T7 and on NAS
    /// Home. Deleted inside T7, only the T7 copy goes to the Trash and A
    /// keeps "2 copies". Deleted from All Photos, the dialog lists Photos
    /// Library (on) and NAS Home (hide) (off); Move removes only the Photos
    /// copy and A stays, on the NAS.
    @Test func onlyViewedSourceThenChecklist() async throws {
        let library = try MixedDeletionTests.library()
        defer { try? FileManager.default.removeItem(at: library.root.deletingLastPathComponent()) }
        let database = library.database
        let a = library.ids[0]
        let t7 = library.folder
        let nas = try #require(try SourceStore(database: database).sources().first { $0.kind == "server" }?.id)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE sources SET kind = 'drive', name = 'T7' WHERE id = ?", arguments: [t7])
            try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId) VALUES ('A-photos', ?, ?, 'photos', 'A-asset')",
                           arguments: [a, PhotoLibrarySource.id])
            try db.execute(sql: """
                INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, relativePathKey) VALUES ('A-nas', ?, ?, 'server', 'DSC0.ARW', 'dsc0.arw')
                """, arguments: [a, nas])
        }
        let queries = DeletionTargetQueries(database: database)
        func copies() throws -> Int {
            try database.reader.read { db in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_copies WHERE photoId = ? AND missingSince IS NULL", arguments: [a])
            } ?? 0
        }
        #expect(try copies() == 3)

        let inT7 = try queries.targets(photoIds: [a], inSource: t7)
        #expect(inT7.flatMap { $0.map(\.sourceId) } == [t7])
        let first = try await MixedDeletionTests.service(library, photos: { _ in Issue.record("Photos asked") }).run(inT7)
        #expect(first.trashedFiles == 1)
        #expect(try copies() == 2)

        let all = try queries.allCopies(photoIds: [a])
        var checklist = try #require(CopyChecklist(copies: all))
        #expect(checklist.rows.map(\.title) == ["Photos Library", "NAS Home (hide)"])
        #expect(checklist.rows.map { checklist.state($0) } == [.on, .off])
        #expect(checklist.rows.map(\.openingCount) == [1, 0])
        #expect(checklist.rows.map(\.sourceKind) == ["photos", "server"])
        let asked = MixedDeletionTests.Recorder()
        let second = try await MixedDeletionTests.service(library, photos: { asked.record($0) }).run(checklist.selected)
        #expect(asked.ids == ["A-asset"])
        #expect(second.hidden.isEmpty)
        #expect(try copies() == 1)
        #expect(try LibraryQueries(database: database).count(matching: FilterCriteria()) >= 1)
        let visible = try await database.reader.read { db in
            try Bool.fetchOne(db, sql: "SELECT \(PhotoVisibility.condition) FROM photo_metadata WHERE assetId = ?", arguments: [a])
        }
        #expect(visible == true)

        // Checking the NAS row too hides that copy, and the photo leaves.
        checklist.toggle(checklist.rows[1])
        #expect(checklist.state(checklist.rows[1]) == .on)
        #expect(checklist.selected.flatMap { $0.map(\.destination) }.contains(.hide(sourceName: "NAS Home")))
        #expect(checklist.leaving == 1)
        // Nothing checked: nothing to run.
        checklist.toggle(checklist.rows[0])
        checklist.toggle(checklist.rows[1])
        #expect(checklist.selected.isEmpty)
        #expect(checklist.plan(selection: .photos).count == 0)

        // Several photos: one row per source, with its count.
        let many = try #require(CopyChecklist(copies: [all[0], all[0]]))
        #expect(many.rows.map(\.count) == [1, 1])         // one photo listed twice counts once
        #expect(many.rows.map(\.copyIds.count) == [2, 2])
        #expect(CopyChecklist(copies: [[all[0][0]]]) == nil)
    }

    /// AC-57 on iOS: a Delete outside one source (All Photos, an album, the
    /// viewer, Cull) on a photo with more than one copy is a request that
    /// carries every copy, so the checklist asks first — even when the copy
    /// it opens from is the Photos one. Photos with one copy keep the plain
    /// request (or none, for Photos items only). The checklist's pick comes
    /// back confirmed, its plan counting only what is checked.
    @Test func requestCarriesCopiesOutsideASource() async throws {
        let library = try MixedDeletionTests.library()
        defer { try? FileManager.default.removeItem(at: library.root.deletingLastPathComponent()) }
        let database = library.database
        let (file, photosItem, nasItem) = (library.ids[0], library.ids[3], library.ids[5])
        let nas = try #require(try SourceStore(database: database).sources().first { $0.kind == "server" }?.id)
        try await database.writer.write { db in
            // The folder photo also lives in Photos and on the NAS.
            try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId) VALUES ('F-photos', ?, ?, 'photos', 'F-asset')",
                           arguments: [file, PhotoLibrarySource.id])
            try db.execute(sql: """
                INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, relativePathKey) VALUES ('F-nas', ?, ?, 'server', 'F.ARW', 'f.arw')
                """, arguments: [file, nas])
        }
        let queries = DeletionTargetQueries(database: database)

        // One copy each: as before — nil for Photos only, a plain request otherwise.
        #expect(try queries.request(photoIds: [photosItem], selection: .photos, offersCopies: true) == nil)
        let plain = try #require(try queries.request(photoIds: [nasItem], selection: .photos, offersCopies: true))
        #expect(plain.copies == nil)
        #expect(plain.plan.verb == .hide)

        // Inside one source there is never a checklist.
        let inSource = try #require(try queries.request(photoIds: [file], inSource: library.folder, selection: .photos, offersCopies: true))
        #expect(inSource.copies == nil)
        #expect(inSource.targets.joined().map(\.sourceId) == [library.folder])

        // Outside: every copy comes along; the default is the opening copy.
        let request = try #require(try queries.request(photoIds: [file, photosItem], selection: .rejected, offersCopies: true))
        let copies = try #require(request.copies)
        #expect(copies.map(\.count) == [3, 1])
        #expect(request.targets.map(\.count) == [1, 1])
        #expect(!request.isConfirmed)
        // Without `offersCopies` (the Mac, Duplicates) nothing changes.
        #expect(try queries.request(photoIds: [file, photosItem], selection: .rejected)?.copies == nil)

        var checklist = try #require(CopyChecklist(copies: copies))
        #expect(checklist.rows.count == 3)
        let nasRow = try #require(checklist.rows.first { $0.sourceId == nas })
        #expect(checklist.state(nasRow) == .off)
        #expect(nasRow.count == 1 && nasRow.openingCount == 0)
        checklist.toggle(nasRow)
        let confirmed = request.confirming(checklist)
        #expect(confirmed.isConfirmed)
        #expect(confirmed.copies == nil)
        #expect(confirmed.plan.selection == .rejected)
        #expect(confirmed.targets.joined().map(\.copyId).contains("F-nas"))
        #expect(confirmed.plan.title == "Move 2 rejected photos?")
    }

    /// Several photos: a source row holding the opening copy of one photo and
    /// a backup of another is mixed; a tap fills it, a second empties it.
    /// Photos items with no copy row yet sit under Photos Library, checked,
    /// and leave the run when unticked.
    @Test func mixedRowsAndNotIndexedPhotos() throws {
        func copy(_ photo: String, _ id: String, _ source: String, _ kind: String, _ destination: DeletionDestination) -> DeletionTarget {
            DeletionTarget(photoId: photo, copyId: id, sourceId: source, sourceName: source == PhotoLibrarySource.id ? "Photos Library" : "NAS Home",
                           kind: kind, sourceKind: kind == "photos" ? "photos" : "server", photoKitId: kind == "photos" ? id : nil,
                           relativePath: kind == "server" ? "Photos/\(id).JPG" : nil, pairedPath: nil, destination: destination)
        }
        let nas = DeletionDestination.hide(sourceName: "NAS Home")
        // A opens from Photos (NAS is its backup); B opens from the NAS.
        let copies = [[copy("A", "A-p", PhotoLibrarySource.id, "photos", .recentlyDeleted), copy("A", "A-n", "nas", "server", nas)],
                      [copy("B", "B-n", "nas", "server", nas)]]
        var checklist = try #require(CopyChecklist(copies: copies, photosOnly: ["C"]))
        #expect(checklist.rows.map(\.name) == ["Photos Library", "NAS Home (hide)"])
        #expect(checklist.rows.map(\.count) == [2, 2])            // A + not-indexed C; A + B
        #expect(checklist.rows.map(\.openingCount) == [2, 1])
        #expect(checklist.rows.allSatisfy { $0.folder == nil })
        let nasRow = checklist.rows[1]
        #expect(checklist.state(nasRow) == .mixed)
        #expect(checklist.chosenPhotosOnly == ["C"])
        #expect(checklist.plan(selection: .photos).count == 3)     // A (Photos), B (hide), C (Photos)
        #expect(checklist.leaving == 2)                            // B and C have every copy checked
        checklist.toggle(nasRow)
        #expect(checklist.state(nasRow) == .on)
        #expect(checklist.leaving == 3)
        checklist.toggle(nasRow)
        #expect(checklist.state(nasRow) == .off)
        // Untick Photos Library: C leaves the run with A's Photos copy.
        checklist.toggle(checklist.rows[0])
        #expect(checklist.chosenPhotosOnly.isEmpty)
        #expect(checklist.selected.isEmpty)
        #expect(checklist.plan(selection: .photos, trashName: "the Trash").trashName == "the Trash")
        checklist.toggle(checklist.rows[0])
        let request = DeletionTargetQueries.Request(photoIds: ["A", "B", "C"], targets: [[copies[0][0]], copies[1]], photosOnly: ["C"],
                                                    plan: MixedDeletionPlan(photos: [], selection: .photos), copies: copies)
        let confirmed = request.confirming(checklist)
        #expect(confirmed.photosOnly == ["C"])
        #expect(confirmed.targets.joined().map(\.copyId) == ["A-p"])
        #expect(confirmed.plan.count == 2)
        #expect(!confirmed.targets.joined().contains { $0.copyId.hasPrefix(CopyChecklist.photosOnlyPrefix) })
    }
}
