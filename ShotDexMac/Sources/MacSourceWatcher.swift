import AppKit
import CoreServices
import Foundation
import os

/// Live watching of folder and drive sources on the Mac (FS-19.01 §5,
/// FS-19.01b §1): the thin adapter between the system and the pure
/// decisions in Domain.
///
/// - FSEvents (file-level) on every reachable source folder feeds
///   `FolderWatchBatch`; a source whose new files have kept their size for
///   `FolderWatchSettle.quiet` seconds is read again (AC-8) — the read
///   itself only takes what is new, changed or gone.
/// - NSWorkspace mount and unmount notices go through `DriveMountRouting`:
///   a drive plugged in is opened (its row says Connected) and read — a
///   read its unplugging cut off carries on (AC-11); one pulled out is
///   marked offline at once.
///
/// The app only: the login-item helper reads no folders.
@MainActor
final class MacSourceWatcher {
    private let database: AppDatabase
    private let roots: FolderSourceRoots
    private weak var sources: SourcesModel?
    private let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "sources")

    private var watched: [SourceWatchRoot] = []
    /// What the last rebuild was made from: rows by id and status.
    private var rowsSignature: [String] = []
    private var stream: FSEventStreamRef?
    private var batch = FolderWatchBatch()
    private var checkTask: Task<Void, Never>?
    private var rebuildTask: Task<Void, Never>?
    private var rebuildsAgain = false
    private var mountObservers: [NSObjectProtocol] = []
    /// Mount and unmount notices, handled one after the other in the order
    /// they came: a quick plug-out-and-in must not end up offline.
    private var volumeTask: Task<Void, Never>?
    /// FSEvents batches, consumed in order by one task on the main actor
    /// (separate Tasks per batch could run out of order).
    private let events: AsyncStream<[Event]>
    private let eventInput: AsyncStream<[Event]>.Continuation
    private var eventsTask: Task<Void, Never>?
    private var hasCaughtUp = false
    private var isStarted = false
    /// FSEvents calls back here; each path is looked at (a stat) on this
    /// queue, never on the main thread.
    private let eventQueue = DispatchQueue(label: "com.hoangtuan.shotdex.source-watch", qos: .utility)

    init(database: AppDatabase, roots: FolderSourceRoots, sources: SourcesModel) {
        self.database = database
        self.roots = roots
        self.sources = sources
        (events, eventInput) = AsyncStream.makeStream(of: [Event].self)
    }

    /// Once, at launch.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            mountObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                let isMounted = note.name == NSWorkspace.didMountNotification
                Task { @MainActor in self?.volumeChanged(volume.path, isMounted: isMounted) }
            })
        }
        // One consumer for the watcher's life: cancelling it would end the
        // stream for good, so `stop()` leaves it.
        if eventsTask == nil { eventsTask = Task { [weak self, events] in
            for await batch in events {
                self?.handle(batch)
            }
        } }
        observeRows()
        rebuild()
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        mountObservers.forEach(center.removeObserver)
        mountObservers = []
        checkTask?.cancel()
        rebuildTask?.cancel()
        rebuildTask = nil
        volumeTask?.cancel()
        volumeTask = nil
        stopStream()
        isStarted = false
    }

    // MARK: - Which folders

    /// A source added, removed, granted access or gone offline changes the
    /// rows; the folders watched follow.
    private func observeRows() {
        withObservationTracking {
            _ = sources?.rows
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isStarted else { return }
                self.observeRows()
                let signature = (self.sources?.rows ?? []).map { "\($0.id)|\($0.text.status)" }
                guard signature != self.rowsSignature else { return }
                self.rebuild()
            }
        }
    }

    /// Opens every folder and drive source that can be opened (their scopes
    /// stay open for the app's life, `FolderSourceRoots`) and watches them.
    private func rebuild() {
        rowsSignature = (sources?.rows ?? []).map { "\($0.id)|\($0.text.status)" }
        guard rebuildTask == nil else {
            rebuildsAgain = true
            return
        }
        rebuildTask = Task { [weak self, database, roots] in
            defer { self?.rebuildTask = nil }
            repeat {
                self?.rebuildsAgain = false
                let found = await Task.detached(priority: .utility) { Self.watchRoots(database: database, roots: roots) }.value
                guard let self, !Task.isCancelled else { return }
                if found != self.watched {
                    for gone in Set(self.watched.map(\.sourceId)).subtracting(found.map(\.sourceId)) {
                        self.batch.forget(sourceId: gone)
                    }
                    self.watched = found
                    self.restartStream()
                    self.log.info("watching \(found.count) source folders")
                }
                // Once, at launch: what changed while ShotDex was closed
                // (FS-19.01 §5) — FSEvents starts from now.
                if !self.hasCaughtUp {
                    self.hasCaughtUp = true
                    let ids = found.map(\.sourceId)
                    Task { [weak self] in await self?.sources?.readChangedSinceLastLaunch(sourceIds: ids) }
                }
            } while self?.rebuildsAgain == true
        }
    }

    nonisolated private static func watchRoots(database: AppDatabase, roots: FolderSourceRoots) -> [SourceWatchRoot] {
        let sources = ((try? SourceStore(database: database).sources()) ?? []).filter { $0.kind == "folder" || $0.kind == "drive" }
        return sources.compactMap { source in
            guard let url = roots.root(source.id) else { return nil }
            return SourceWatchRoot(sourceId: source.id, path: canonicalPath(url.path),
                                   includesSubfolders: source.includesSubfolders)
        }
    }

    // MARK: - FSEvents

    /// What one event says, looked at on the event queue.
    fileprivate struct Event: Sendable {
        let path: String
        let flags: FSEventStreamEventFlags
        let change: SourceWatchChange
    }

    private func restartStream() {
        stopStream()
        let paths = watched.map(\.path)
        guard !paths.isEmpty else { return }
        let input = eventInput
        let sink = EventSink { events in input.yield(events) }
        // The stream holds the sink (retain/release below) for as long as it
        // can call back; the watcher holds neither strongly from the sink.
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(sink).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                _ = Unmanaged<EventSink>.fromOpaque(info).retain()
                return info
            },
            release: { info in
                guard let info else { return }
                Unmanaged<EventSink>.fromOpaque(info).release()
            },
            copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            let sink = Unmanaged<EventSink>.fromOpaque(info).takeUnretainedValue()
            let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            let events = (0..<min(count, paths.count)).map { index in
                Event(path: paths[index], flags: eventFlags[index], change: MacSourceWatcher.look(at: paths[index]))
            }
            sink.deliver(events)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                                             | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        guard let created = FSEventStreamCreate(nil, callback, &context, paths as CFArray,
                                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags)
        else {
            log.error("FSEvents stream not created for \(paths.count) folders")
            return
        }
        FSEventStreamSetDispatchQueue(created, eventQueue)
        FSEventStreamStart(created)
        stream = created
    }

    private func stopStream() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// A stat, no read of the file.
    nonisolated fileprivate static func look(at path: String) -> SourceWatchChange {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return .gone }
        if attributes[.type] as? FileAttributeType == .typeDirectory { return .folder }
        return .file(size: (attributes[.size] as? NSNumber)?.int64Value ?? 0)
    }

    private func handle(_ events: [Event]) {
        let now = Date()
        var rootMoved = false
        for event in events {
            if event.flags & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0 {
                // The folder itself renamed, moved or its volume gone: the
                // rows and the watched set follow on the next look.
                rootMoved = true
                continue
            }
            guard !SourceWatchRouting.isIgnored(event.path),
                  let id = SourceWatchRouting.sourceId(for: event.path, roots: watched) else { continue }
            batch.observe(event.change, path: event.path, sourceId: id, at: now)
        }
        if rootMoved { rebuildForMove() }
        scheduleCheck()
    }

    private func rebuildForMove() {
        rowsSignature = []
        Task { [weak self] in
            await self?.sources?.reload()
            self?.rebuild()
        }
    }

    private func scheduleCheck() {
        checkTask?.cancel()
        guard let at = batch.nextCheck(after: Date()) else { return }
        checkTask = Task { [weak self] in
            let wait = max(0, at.timeIntervalSinceNow)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            await self?.check()
        }
    }

    /// The quiet period of the earliest file ended: every pending file is
    /// looked at again (a copy may grow with no new event), then the sources
    /// with nothing left settling are read.
    private func check() async {
        let pending = batch.pendingPaths
        let looked = await Task.detached(priority: .utility) { pending.map { ($0, Self.look(at: $0)) } }.value
        guard !Task.isCancelled else { return }
        let now = Date()
        for (path, change) in looked {
            guard let id = SourceWatchRouting.sourceId(for: path, roots: watched) else { continue }
            batch.observe(change, path: path, sourceId: id, at: now)
        }
        let firstSeen = batch.touchedAt
        let due = batch.due(at: now)
        for id in due {
            let waited = firstSeen[id].map { now.timeIntervalSince($0) } ?? 0
            log.info("watch: \(id, privacy: .public) settled \(waited, format: .fixed(precision: 2)) s after its first event; reading")
        }
        scheduleCheck()
        guard !due.isEmpty else { return }
        Task { [weak self] in
            for id in due { await self?.sources?.readWhenFree(sourceId: id) }
        }
    }

    // MARK: - Drives

    private func volumeChanged(_ volumePath: String, isMounted: Bool) {
        let started = ContinuousClock.now
        let previous = volumeTask
        // Where each source is watched now: the path a drive mounted at
        // this time, which its bookmark's recorded one may not be.
        let watchedNow = watched.map { DriveMountRouting.Drive(sourceId: $0.sourceId, path: $0.path) }
        volumeTask = Task { [weak self, database, roots] in
            await previous?.value
            let ids = await Task.detached(priority: .userInitiated) {
                Self.reopenDrives(onVolume: volumePath, isMounted: isMounted, watched: watchedNow, database: database, roots: roots)
            }.value
            guard let self else { return }
            let elapsed = started.duration(to: .now).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            self.log.info("\(isMounted ? "mounted" : "unmounted", privacy: .public) \(volumePath, privacy: .public): \(ids.count) drive sources \(isMounted ? "connected" : "offline", privacy: .public) in \(seconds, format: .fixed(precision: 2)) s")
            guard !ids.isEmpty else { return }
            // Watched before its read starts: files landing during a long
            // first read raise their events.
            self.rebuild()
            if isMounted {
                // Not awaited: the read can take minutes, and the next
                // mount notice must not wait for it.
                Task { [weak self] in await self?.sources?.driveConnected(sourceIds: ids) }
            } else {
                for id in ids { self.batch.forget(sourceId: id) }
                await self.sources?.driveDisconnected(sourceIds: ids)
            }
        }
    }

    /// The drive sources on `volumePath`, opened again: plugged in, the
    /// bookmark resolves and the source is online; pulled out, offline.
    nonisolated private static func reopenDrives(onVolume volumePath: String, isMounted: Bool, watched: [DriveMountRouting.Drive], database: AppDatabase,
                                                 roots: FolderSourceRoots) -> [String] {
        // A drive by where its folder was, and by where its bookmark finds
        // it now: plugged back in, a volume can mount at another path
        // (`/Volumes/T7 1`, or the same disk remounted under /Volumes) and
        // the bookmark follows the volume, not the path.
        let driveSources = ((try? SourceStore(database: database).sources()) ?? []).filter { $0.kind == "drive" }
        let driveIds = Set(driveSources.map(\.id))
        let drives = watched.filter { driveIds.contains($0.sourceId) } + driveSources.flatMap { source in
            guard let bookmark = source.bookmark else { return [DriveMountRouting.Drive]() }
            var stale = false
            let recorded = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path
            let current = isMounted ? (try? SourceBookmark.resolve(bookmark, isStale: &stale))?.path : nil
            return [recorded, current].compactMap { $0 }.map { DriveMountRouting.Drive(sourceId: source.id, path: canonicalPath($0)) }
        }
        var seen = Set<String>()
        let ids = DriveMountRouting.sources(onVolume: canonicalPath(volumePath), drives: drives).filter { seen.insert($0).inserted }
        for id in ids {
            roots.forget(id)
            _ = try? FolderSourceAccess(database: database).open(sourceId: id)
        }
        return ids
    }
}

/// The path as FSEvents names it: links resolved, `/private` kept.
/// `URL.resolvingSymlinksInPath` drops `/private` from `/private/tmp/…`,
/// and FSEvents never does. A path that is not there (an unplugged drive)
/// stays as given.
private func canonicalPath(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return (path as NSString).standardizingPath }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// What the FSEvents callback holds: only a closure, so the C side never
/// keeps the watcher alive.
private final class EventSink: Sendable {
    let deliver: @Sendable ([MacSourceWatcher.Event]) -> Void

    init(deliver: @escaping @Sendable ([MacSourceWatcher.Event]) -> Void) {
        self.deliver = deliver
    }
}
