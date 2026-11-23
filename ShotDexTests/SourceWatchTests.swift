import Foundation
import Testing
@testable import ShotDex

/// FS-19.01 §5 / FS-19.01b §1 — live watching on the Mac (AC-8, AC-10,
/// AC-11): the pure decisions behind `MacSourceWatcher`, and the read queue
/// in `SourcesModel`.
@Suite struct SourceWatchRoutingTests {
    private let roots = [
        SourceWatchRoot(sourceId: "drive", path: "/Volumes/T7", includesSubfolders: true),
        SourceWatchRoot(sourceId: "raw", path: "/Volumes/T7/RAW", includesSubfolders: true),
        SourceWatchRoot(sourceId: "top", path: "/Users/me/Pictures/Top", includesSubfolders: false),
    ]

    @Test func deepestRootWins() {
        #expect(SourceWatchRouting.sourceId(for: "/Volumes/T7/RAW/2026/DSC1.ARW", roots: roots) == "raw")
        #expect(SourceWatchRouting.sourceId(for: "/Volumes/T7/JPG/DSC1.JPG", roots: roots) == "drive")
    }

    @Test func topFolderOnlySourceSkipsSubfolders() {
        #expect(SourceWatchRouting.sourceId(for: "/Users/me/Pictures/Top/A.JPG", roots: roots) == "top")
        #expect(SourceWatchRouting.sourceId(for: "/Users/me/Pictures/Top/Sub/A.JPG", roots: roots) == nil)
    }

    /// The root's own event (renamed, unmounted) belongs to it; a sibling
    /// that only shares the name's start does not.
    @Test func rootItselfAndLookalikeSiblings() {
        #expect(SourceWatchRouting.sourceId(for: "/Volumes/T7/RAW", roots: roots) == "raw")
        #expect(SourceWatchRouting.sourceId(for: "/Volumes/T7/RAW/", roots: roots) == "raw")
        #expect(SourceWatchRouting.sourceId(for: "/Volumes/T7 2/RAW/A.JPG", roots: roots) == nil)
        #expect(SourceWatchRouting.sourceId(for: "/Users/me/Pictures/Topper/A.JPG", roots: roots) == nil)
    }

    @Test func finderLitterIsIgnored() {
        #expect(SourceWatchRouting.isIgnored("/Volumes/T7/RAW/.DS_Store"))
        #expect(SourceWatchRouting.isIgnored("/Volumes/T7/RAW/._DSC1.ARW"))
        #expect(!SourceWatchRouting.isIgnored("/Volumes/T7/RAW/DSC1.ARW"))
        // A source may live under a hidden folder; only the name counts.
        #expect(!SourceWatchRouting.isIgnored("/Users/me/.hidden/Photos/DSC1.JPG"))
    }
}

@Suite struct FolderWatchBatchTests {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    /// AC-8: 12 JPGs copied over 3 s, each growing. The source is read once,
    /// 2 s after the last file stopped growing — not per file, and never
    /// while a file is still growing.
    @Test func twelveCopiesReadOnceAfterTheLastSettles() {
        var batch = FolderWatchBatch()
        for n in 0..<12 {
            let path = "/J/DSC\(n).JPG"
            batch.observe(.file(size: 4_096), path: path, sourceId: "japan", at: at(Double(n) * 0.25))
            batch.observe(.file(size: 12_000_000), path: path, sourceId: "japan", at: at(Double(n) * 0.25 + 0.5))
        }
        // Last file stopped growing at 3.25 s.
        #expect(batch.due(at: at(3.0)).isEmpty)
        #expect(batch.due(at: at(5.0)).isEmpty)
        #expect(batch.nextCheck(after: at(5.0)) == at(5.25))
        #expect(batch.due(at: at(5.25)) == ["japan"])
        #expect(batch.isEmpty)
        #expect(batch.due(at: at(9)).isEmpty)
        #expect(batch.nextCheck(after: at(9)) == nil)
    }

    /// A copy still growing holds its own source only: a removal in
    /// another source is read at once.
    @Test func growingCopyHoldsOnlyItsSource() {
        var batch = FolderWatchBatch()
        batch.observe(.file(size: 1), path: "/A/big.ARW", sourceId: "a", at: at(0))
        batch.observe(.gone, path: "/B/old.JPG", sourceId: "b", at: at(0.1))
        #expect(batch.nextCheck(after: at(0.1)) == at(0.1))
        #expect(batch.due(at: at(0.1)) == ["b"])
        // Grew again: the clock starts over.
        batch.observe(.file(size: 2), path: "/A/big.ARW", sourceId: "a", at: at(1.5))
        #expect(batch.due(at: at(2.5)).isEmpty)
        #expect(batch.pendingPaths == ["/A/big.ARW"])
        #expect(batch.due(at: at(3.5)) == ["a"])
    }

    /// A removal waits for a copy going into the same source: the read
    /// lists the whole folder and must not meet a half-copied file.
    @Test func removalWaitsForACopyInTheSameSource() {
        var batch = FolderWatchBatch()
        batch.observe(.file(size: 10), path: "/A/new.JPG", sourceId: "a", at: at(0))
        batch.observe(.gone, path: "/A/old.JPG", sourceId: "a", at: at(0.5))
        #expect(batch.due(at: at(1)).isEmpty)
        #expect(batch.due(at: at(2)) == ["a"])
    }

    /// A copy cancelled halfway leaves nothing settling; the folder is read
    /// once (harmless: nothing new) and the partial file never is.
    @Test func cancelledCopyIsForgotten() {
        var batch = FolderWatchBatch()
        batch.observe(.file(size: 1_000), path: "/A/partial.JPG", sourceId: "a", at: at(0))
        batch.observe(.gone, path: "/A/partial.JPG", sourceId: "a", at: at(0.4))
        #expect(batch.pendingPaths.isEmpty)
        #expect(batch.due(at: at(0.4)) == ["a"])
    }

    @Test func folderEventsNeedNoSettling() {
        var batch = FolderWatchBatch()
        batch.observe(.folder, path: "/A/2026", sourceId: "a", at: at(0))
        #expect(batch.due(at: at(0)) == ["a"])
    }

    /// A source removed (or its drive pulled) mid-copy: its files stop
    /// waiting, other sources keep theirs.
    @Test func forgetDropsOnlyThatSource() {
        var batch = FolderWatchBatch()
        batch.observe(.file(size: 1), path: "/A/x.JPG", sourceId: "a", at: at(0))
        batch.observe(.file(size: 1), path: "/B/y.JPG", sourceId: "b", at: at(0))
        batch.forget(sourceId: "a")
        #expect(batch.pendingPaths == ["/B/y.JPG"])
        #expect(batch.touchedAt["a"] == nil)
        #expect(batch.due(at: at(2)) == ["b"])
    }

    /// A file that never stops changing holds its source 60 s at most.
    @Test func neverSettlingFileHoldsItsSourceAMinuteAtMost() {
        var batch = FolderWatchBatch()
        for second in stride(from: 0.0, through: 59.5, by: 0.5) {
            batch.observe(.file(size: Int64(second * 10) + 1), path: "/A/capture.log", sourceId: "a", at: at(second))
            #expect(batch.due(at: at(second)).isEmpty)
        }
        #expect(batch.nextCheck(after: at(59.5)) == at(60))
        #expect(batch.due(at: at(60)) == ["a"])
        #expect(batch.pendingPaths.isEmpty)
    }

    @Test func firstEventTimeIsKeptForTheLog() {
        var batch = FolderWatchBatch()
        batch.observe(.file(size: 1), path: "/A/x.JPG", sourceId: "a", at: at(1))
        batch.observe(.file(size: 2), path: "/A/x.JPG", sourceId: "a", at: at(1.5))
        #expect(batch.touchedAt["a"] == at(1))
        _ = batch.due(at: at(4))
        #expect(batch.touchedAt["a"] == nil)
    }
}

@Suite struct DriveMountRoutingTests {
    private let drives = [
        DriveMountRouting.Drive(sourceId: "t7", path: "/Volumes/T7/RAW"),
        DriveMountRouting.Drive(sourceId: "t7root", path: "/Volumes/T7"),
        DriveMountRouting.Drive(sourceId: "t7two", path: "/Volumes/T7 2/RAW"),
    ]

    /// AC-11: the drive's sources are the ones whose folder lives on the
    /// mounted volume — not a second volume whose name starts the same.
    @Test func sourcesOnTheVolume() {
        #expect(DriveMountRouting.sources(onVolume: "/Volumes/T7", drives: drives) == ["t7", "t7root"])
        #expect(DriveMountRouting.sources(onVolume: "/Volumes/T7/", drives: drives) == ["t7", "t7root"])
        #expect(DriveMountRouting.sources(onVolume: "/Volumes/T7 2", drives: drives) == ["t7two"])
        #expect(DriveMountRouting.sources(onVolume: "/Volumes/Card", drives: drives).isEmpty)
    }

    @Test func startupDiskIsNeverADrive() {
        #expect(DriveMountRouting.sources(onVolume: "/", drives: [.init(sourceId: "x", path: "/Users/me/Pictures")]).isEmpty)
    }
}

@Suite struct SourceReadQueueTests {
    /// AC-10: T7 unplugged mid-read, "2026 Japan" waiting: Japan is next,
    /// and T7's own waiting reads go (plugging it in reads it again).
    @Test func unplugStartsTheNextSource() {
        var queue = SourceReadQueue()
        queue.enqueue("japan")
        queue.enqueue("t7")
        #expect(queue.next(after: .disconnected, of: "t7") == .init(sourceId: "japan", isAdding: false))
        #expect(queue.pending.isEmpty)
        #expect(!queue.isHeld)
    }

    @Test func finishedReadsGoInOrder() {
        var queue = SourceReadQueue()
        queue.enqueue("a")
        queue.enqueue("b", isAdding: true)
        queue.enqueue("a", isAdding: true)
        #expect(queue.pending == [.init(sourceId: "a", isAdding: true), .init(sourceId: "b", isAdding: true)])
        #expect(queue.next(after: .finished, of: "x")?.sourceId == "a")
        #expect(queue.next(after: .finished, of: "a")?.sourceId == "b")
        #expect(queue.next(after: .finished, of: "b") == nil)
    }

    /// The source being read may be asked again (a file landed after its
    /// folder was listed): it is read once more after.
    @Test func theSourceBeingReadCanBeAskedAgain() {
        var queue = SourceReadQueue()
        queue.enqueue("a")
        #expect(queue.next(after: .finished, of: "a")?.sourceId == "a")
    }

    /// Pause holds the line; Resume or the banner's close lets it go.
    @Test func pauseHoldsUntilReleased() {
        var queue = SourceReadQueue()
        queue.enqueue("b")
        #expect(queue.next(after: .paused, of: "a") == nil)
        #expect(queue.isHeld)
        #expect(queue.pending.map(\.sourceId) == ["b"])
        #expect(queue.release()?.sourceId == "b")
        #expect(!queue.isHeld)
        #expect(queue.release() == nil)
    }

    @Test func finishedAfterPausedLetsGo() {
        var queue = SourceReadQueue()
        queue.enqueue("b")
        _ = queue.next(after: .paused, of: "a")
        #expect(queue.isHeld)
        #expect(queue.next(after: .finished, of: "a")?.sourceId == "b")
        #expect(!queue.isHeld)
    }

    @Test func disconnectedKeepsOtherSourcesAndTheirAddFlag() {
        var queue = SourceReadQueue()
        queue.enqueue("t7")
        queue.enqueue("b", isAdding: true)
        #expect(queue.next(after: .disconnected, of: "t7") == .init(sourceId: "b", isAdding: true))
    }

    @Test func restoredPauseHolds() {
        var queue = SourceReadQueue()
        queue.hold()
        #expect(queue.isHeld)
        #expect(queue.next(after: .finished, of: "a") == nil)
        #expect(!queue.isHeld)
    }

    @Test func removedSourceIsNotRead() {
        var queue = SourceReadQueue()
        queue.enqueue("a")
        queue.enqueue("b")
        queue.remove("a")
        #expect(queue.next(after: .finished, of: "x")?.sourceId == "b")
    }
}

/// The queue inside `SourcesModel`, on real folders: a read asked for while
/// another runs is not dropped (it was, before AC-10).
@Suite struct SourceReadQueueModelTests {
    @MainActor
    @Test func readAskedDuringAnotherRunsAfterIt() async throws {
        let big = try Self.folder(photos: 40)
        let small = try Self.folder(photos: 2)
        defer {
            try? FileManager.default.removeItem(at: big)
            try? FileManager.default.removeItem(at: small)
        }
        let database = try AppDatabase.makeEmpty()
        let store = SourceStore(database: database)
        let bigId = try store.addFolder(name: "Big", bookmark: SourceBookmark.make(for: big), includesSubfolders: true, pairsRawAndJpeg: true)
        let smallId = try store.addFolder(name: "Small", bookmark: SourceBookmark.make(for: small), includesSubfolders: true, pairsRawAndJpeg: true)
        let model = Self.model(database)

        let first = Task { await model.read(sourceId: bigId) }
        for _ in 0..<10_000 where model.readingSourceId != bigId { await Task.yield() }
        try #require(model.readingSourceId == bigId)
        // Returns at once: queued behind Big, not refused.
        await model.read(sourceId: smallId)
        #expect(try store.photoCounts()[smallId] ?? 0 == 0)
        #expect(model.readQueue.pending.map(\.sourceId) == [smallId])
        await first.value

        #expect(model.readingSourceId == nil)
        #expect(try store.photoCounts()[bigId] == 40)
        #expect(try store.photoCounts()[smallId] == 2)
    }

    /// Pause held the line; closing the paused banner's read lets what
    /// waited behind it read.
    @MainActor
    @Test func dismissPausedReadStartsWhatWaited() async throws {
        let folder = try Self.folder(photos: 2)
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = try AppDatabase.makeEmpty()
        let store = SourceStore(database: database)
        let id = try store.addFolder(name: "W", bookmark: SourceBookmark.make(for: folder), includesSubfolders: true, pairsRawAndJpeg: true)
        let model = Self.model(database)
        let paused = SourceReadProgress(sourceId: "other", sourceName: "Other", isAdding: false, done: 3, total: 9, isPaused: true)
        model.pausedDefaults.set(try JSONEncoder().encode(paused), forKey: "sources.pausedRead")
        model.restorePausedRead()
        #expect(model.readQueue.isHeld)

        await model.readWhenFree(sourceId: id)
        #expect(try store.photoCounts()[id] ?? 0 == 0, "a held queue reads nothing")
        model.dismissPausedRead()
        let deadline = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < deadline, (try? store.photoCounts()[id]) != 2 || model.readingSourceId != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try store.photoCounts()[id] == 2)
        #expect(!model.readQueue.isHeld)
    }

    /// At launch (Mac): a read paused before the quit comes back paused and
    /// holds the line; every other source waits behind it, the paused one
    /// is not read twice.
    @MainActor
    @Test func launchRestoresPausedReadAndQueuesTheRest() async throws {
        let model = Self.model(try AppDatabase.makeEmpty())
        let paused = SourceReadProgress(sourceId: "other", sourceName: "Other", isAdding: false, done: 3, total: 9, isPaused: true)
        model.pausedDefaults.set(try JSONEncoder().encode(paused), forKey: "sources.pausedRead")
        await model.readChangedSinceLastLaunch(sourceIds: ["other", "t7"])
        #expect(model.readProgress?.sourceId == "other")
        #expect(model.readProgress?.isPaused == true)
        #expect(model.readQueue.isHeld)
        #expect(model.readQueue.pending.map(\.sourceId) == ["t7"])
        // A file event for the paused source does not queue it again.
        await model.readWhenFree(sourceId: "other")
        #expect(model.readQueue.pending.map(\.sourceId) == ["t7"])
    }

    /// Unplugged while it waited: its queued read goes.
    @MainActor
    @Test func driveDisconnectedDropsItsQueuedRead() async throws {
        let model = Self.model(try AppDatabase.makeEmpty())
        let paused = SourceReadProgress(sourceId: "x", sourceName: "X", isAdding: false, isPaused: true)
        model.pausedDefaults.set(try JSONEncoder().encode(paused), forKey: "sources.pausedRead")
        model.restorePausedRead()
        await model.readWhenFree(sourceId: "t7")
        #expect(model.readQueue.pending.map(\.sourceId) == ["t7"])
        await model.driveDisconnected(sourceIds: ["t7"])
        #expect(model.readQueue.pending.isEmpty)
    }

    /// A drive whose folder is gone and whose bookmark no longer resolves is
    /// unplugged — offline, photos kept — not "needs access"; a plain folder
    /// that went away does need access.
    @Test func goneDriveIsOfflineGoneFolderNeedsAccess() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SourceStore(database: database)
        var ids: [String] = []
        for kind in ["drive", "folder"] {
            let folder = try Self.folder(photos: 0)
            ids.append(try store.addFolder(name: kind, bookmark: SourceBookmark.make(for: folder), includesSubfolders: true,
                                           pairsRawAndJpeg: true, kind: kind))
            try FileManager.default.removeItem(at: folder)
        }
        let access = FolderSourceAccess(database: database)
        #expect(try access.open(sourceId: ids[0]) == .offline)
        #expect(try access.open(sourceId: ids[1]) == .needsAccess)
    }

    @MainActor
    private static func model(_ database: AppDatabase) -> SourcesModel {
        let servers = FileServerStore(database: database, passwords: InMemoryPasswordStore())
        let model = SourcesModel(database: database,
                                 runner: FolderSourceRunner(database: database, metadataStore: MetadataStore(database: database), thumbnails: nil),
                                 servers: ServerSourceRefresh(database: database, servers: servers, composer: ServerSourceIndexTests.composer) { _, _ in
                                     InMemoryRemoteFileClient()
                                 },
                                 photoLibrary: PhotoLibraryService())
        // A test's paused read never lands in the app's defaults.
        model.pausedDefaults = UserDefaults(suiteName: "SourceReadQueueModelTests-\(UUID().uuidString)") ?? .standard
        return model
    }

    private static func folder(photos: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Watch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in 0..<photos {
            var options = MetadataFixture.Options()
            options.width += n * 8
            try MetadataFixture.encode(.jpeg, options: options).write(to: folder.appendingPathComponent("W\(n).JPG"))
        }
        return folder
    }
}
