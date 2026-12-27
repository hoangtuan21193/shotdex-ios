import Foundation
import GRDB
import ShotDexKit
import Testing
@testable import ShotDex

/// Loop row 24c — the FS-19 sidecar and Lightroom code reached from the app:
/// a source coming back writes what waited (AC-30), the source row says
/// what could not be written (AC-32), Lightroom's develop settings left alone
/// (AC-53), and the Settings switch (AC-31).
@MainActor
@Suite struct SidecarWiringTests {
    // MARK: Came online (AC-30)

    @Test func firstLookCountsEveryOnlineSource() {
        let now: [String: SourceRowText.Status] = ["a": .online, "b": .offline, "c": .online, "d": .needsAccess]
        #expect(SourceOnlineTransition.cameOnline(previous: nil, current: now) == ["a", "c"])
    }

    @Test func onlyTheSourcesThatWereAwayCount() {
        let before: [String: SourceRowText.Status] = ["a": .online, "b": .offline, "c": .needsAccess, "d": .passwordRejected]
        let after: [String: SourceRowText.Status] = ["a": .online, "b": .online, "c": .online, "d": .passwordRejected, "e": .online]
        #expect(SourceOnlineTransition.cameOnline(previous: before, current: after) == ["b", "c", "e"])
        #expect(SourceOnlineTransition.cameOnline(previous: after, current: after).isEmpty)
        #expect(SourceOnlineTransition.cameOnline(previous: after, current: ["b": .offline]).isEmpty)
    }

    /// The model tells its listener once per return, not on every reload,
    /// and never about the Photos library.
    @Test func modelTellsOncePerReturn() throws {
        let library = try PendingSidecarTests.twoCopies()
        defer { try? FileManager.default.removeItem(at: library.base) }
        let model = Self.model(library.database)
        var told: [[String]] = []
        model.onSourcesCameOnline = { told.append($0) }
        let store = SourceStore(database: library.database)

        try store.setOnline(false, sourceId: library.t7Id)
        model.load()
        #expect(told.count == 1)
        #expect(!(told.first ?? []).contains(library.t7Id))
        model.load()
        #expect(told.count == 1)

        try store.setOnline(true, sourceId: library.t7Id)
        model.load()
        model.load()
        #expect(told.count == 2)
        #expect(told.last == [library.t7Id])
    }

    /// AC-30 end to end through the model: ★5 then ★3 while T7 is away;
    /// T7 back, the model's reload writes ★3 to its sidecar once and the
    /// pending mark goes.
    @Test func reloadAfterReturnWritesWaitingSidecars() async throws {
        let library = try PendingSidecarTests.twoCopies()
        defer { try? FileManager.default.removeItem(at: library.base) }
        let model = Self.model(library.database)
        model.writesPendingSidecars(with: library.queue)
        let store = SourceStore(database: library.database)
        try store.setOnline(false, sourceId: library.t7Id)
        model.load()

        await library.marks.setRating(5, ids: [library.photoId])
        await library.queue.flush()
        await library.marks.setRating(3, ids: [library.photoId])
        await library.queue.flush()
        #expect(try library.pendingCount() == 1)

        try store.setOnline(true, sourceId: library.t7Id)
        model.load()
        let sidecar = library.t7.appendingPathComponent("A.xmp")
        for _ in 0..<100 where try library.pendingCount() != 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try library.pendingCount() == 0)
        #expect(SidecarReader.read(sidecarAt: sidecar)?.rating == 3)
    }

    // MARK: Source row line (AC-32)

    @Test func readOnlyLineOnTheSourceRow() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SourceStore(database: database)
        let t7 = try store.addFolder(name: "T7 RAW Archive", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true, kind: "drive")
        let other = try store.addFolder(name: "Pictures", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        try database.writer.write { db in
            for n in 0..<3 {
                try db.execute(sql: "INSERT INTO photos (id, createdAt) VALUES (?, 0)", arguments: ["P\(n)"])
                try db.execute(sql: """
                    INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, isOnline) VALUES (?, ?, ?, 'file', ?, 1)
                    """, arguments: ["C\(n)", "P\(n)", t7, "DSC\(n).ARW"])
                try db.execute(sql: "INSERT INTO pending_sidecar (copyId, photoId, reason, markedAt) VALUES (?, ?, ?, 0)",
                               arguments: ["C\(n)", "P\(n)", n == 2 ? "offline" : "readOnly"])
            }
        }
        // A second waiting copy of P0 on the same drive: photos are counted, not copies.
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, isOnline) VALUES ('C0b', 'P0', ?, 'file', 'DSC0b.ARW', 1)
                """, arguments: [t7])
            try db.execute(sql: "INSERT INTO pending_sidecar (copyId, photoId, reason, markedAt) VALUES ('C0b', 'P0', 'readOnly', 0)")
        }
        #expect(try database.reader.read { db in try SidecarWriter.readOnlyPhotoCounts(db) } == [t7: 2])

        let model = Self.model(database)
        model.load()
        #expect(model.rows.first { $0.id == t7 }?.sidecarProblem
                == SidecarWriter.problemLine(reason: .readOnly, photos: 2, sourceName: "T7 RAW Archive"))
        #expect(model.rows.first { $0.id == other }?.sidecarProblem == nil)
    }

    // MARK: Lightroom settings (AC-53)

    /// A RAW whose Lightroom sidecar says Exposure +1.00: reading the source
    /// takes its rating and leaves the photo with no recipe.
    @Test func lightroomSettingsAreNotRead() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("LrEdits-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var options = MetadataFixture.Options()
        options.starRating = nil
        try MetadataFixture.encode(.tiff, options: options).write(to: root.appendingPathComponent("DSC04512.ARW"))
        try SidecarReaderTests.lightroomSidecar(rating: 3).write(to: root.appendingPathComponent("DSC04512.xmp"))

        let database = try AppDatabase.makeEmpty()
        let sourceId = try SourceStore(database: database).addFolder(name: "2026 Japan", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        _ = try FolderSourceIndexer(database: database, composer: FolderSourceIndexTests.composer)
            .index(sourceId: sourceId, root: root, includesSubfolders: true, pairsRawAndJpeg: true)
        #expect(try database.reader.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photos") } == 1)
        #expect(try database.reader.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_recipes") } == 0)
    }

    // MARK: Settings switch (AC-31)

    @Test func sidecarSwitchIsASourcesRow() {
        #expect(SettingsRowLabel.readAndWriteSidecars.group == .sources)
        #expect(SettingsRowLabel.readAndWriteSidecars.title == "Read and Write .xmp Sidecars")
        #expect(SettingsSearchIndex.entries.contains { $0.label == .readAndWriteSidecars })
        let defaults = UserDefaults(suiteName: "SidecarWiring-\(UUID().uuidString)")!
        #expect(SidecarSetting.isOn(defaults))
        defaults.set(false, forKey: SettingsKeys.readsAndWritesSidecars)
        #expect(!SidecarSetting.isOn(defaults))
    }

    static func model(_ database: AppDatabase) -> SourcesModel {
        let servers = FileServerStore(database: database, passwords: InMemoryPasswordStore())
        return SourcesModel(database: database,
                            runner: FolderSourceRunner(database: database, metadataStore: MetadataStore(database: database), thumbnails: nil),
                            servers: ServerSourceRefresh(database: database, servers: servers, composer: ServerSourceIndexTests.composer) { _, _ in
                                InMemoryRemoteFileClient()
                            },
                            photoLibrary: PhotoLibraryService())
    }
}
