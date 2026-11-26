import Foundation
import Observation

/// Keep on This Mac (board `MAC_OnThisMac`, intent 2026-10-19-keep-offline
/// Q7): copies of photos on an external drive or a server, kept on this Mac
/// so they open while the drive is unplugged or the server is away. One item
/// at a time from a queue into `Kept/.incoming/`, then `Kept/<id>/` — the
/// rows and the folder are iOS's (`KeptStore`, `KeptFileStore`), the bytes
/// come through `KeptCopyFetcher`. No albums: Photos' albums are on this Mac
/// already.
///
/// Like iOS's `KeepRunner`: one writer of state, a free-space gate with
/// headroom, a launch sweep that marks a vanished file missing and never
/// deletes a row, and the app never removes a kept copy on its own.
@MainActor
@Observable
final class MacKeepRunner {
    let store: KeptStore
    let files: KeptFileStore
    private let fetcher: KeptCopyFetcher

    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false
    /// The item downloading now.
    private(set) var current: String?
    /// 0…1 for `current`, nil while the source reports none.
    private(set) var progress: Double?
    /// Bumped whenever a row changes, so the page and the sidebar read again.
    private(set) var revision = 0
    /// Pause Downloads: the queue stays, nothing starts.
    private(set) var isPaused = false
    /// Kept files on this Mac by photo id — the viewer's fallback when the
    /// drive or server is away. Read again with every change.
    private(set) var keptFiles: [String: URL] = [:]
    /// Waiting and downloading, failed included in neither.
    private(set) var pendingCount = 0
    /// Paused because the disk filled: Resume checks for room first.
    private(set) var isPausedForSpace = false
    /// Failed or gone missing: the sidebar row says so (never a silent keep).
    private(set) var failedCount = 0

    init(store: KeptStore, files: KeptFileStore, fetcher: KeptCopyFetcher) {
        self.store = store
        self.files = files
        self.fetcher = fetcher
    }

    /// Once per launch: folders ready, the sweep, unfinished work queued again.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        try? files.prepare()
        let items = (try? store.items()) ?? []
        for id in files.sweep(items: items) {
            try? store.setState(id: id, .missing, error: nil)
        }
        for item in items where item.state == .queued || item.state == .downloading {
            try? store.setState(id: item.id, .queued)
            queue.append(item.id)
        }
        changed()
        runIfIdle()
    }

    #if DEBUG
    /// The demo's pause, set before `start` so its screenshot holds still.
    func startPaused() {
        isPaused = true
        start()
    }
    #endif

    // MARK: Keep

    /// Keeps these photos. Ones already kept stay as they are.
    func keep(ids: [String], videoIds: Set<String>, quality: KeepQuality) {
        let rows = ids.map { KeptItem(id: $0, isVideo: videoIds.contains($0), quality: quality, albumId: nil) }
        let added = (try? store.add(rows)) ?? []
        queue.append(contentsOf: added.map(\.id))
        changed()
        runIfIdle()
    }

    // MARK: Remove

    /// Deletes the kept copies — never the photos.
    func remove(ids: [String]) {
        let gone = Set(ids)
        for id in ids {
            if current == id { worker?.cancel() }
            files.remove(id: id)
        }
        queue.removeAll { gone.contains($0) }
        try? store.remove(ids: ids)
        changed()
    }

    func removeAll() {
        remove(ids: ((try? store.items()) ?? []).map(\.id))
    }

    // MARK: Control

    func retry(ids: [String]) {
        for id in ids where !queue.contains(id) && current != id {
            try? store.setState(id: id, .queued)
            queue.append(id)
        }
        changed()
        runIfIdle()
    }

    /// Resume after a full disk asks for the room first: false while it is
    /// still short, and nothing starts.
    @discardableResult
    func setPaused(_ paused: Bool) -> Bool {
        if !paused, isPausedForSpace, DeviceSpaceCheck.shortfall(for: 0, free: KeptFileStore.freeSpace()) != nil { return false }
        isPausedForSpace = false
        isPaused = paused
        if paused { worker?.cancel() } else { runIfIdle() }
        changed()
        return true
    }

    // MARK: Worker

    private func runIfIdle() {
        guard worker == nil, !isPaused, !queue.isEmpty else { return }
        worker = Task { [weak self] in
            while let self, !Task.isCancelled, !self.isPaused, !self.queue.isEmpty {
                let id = self.queue.removeFirst()
                await self.run(id)
            }
            self?.finishWorker()
        }
    }

    private func finishWorker() {
        worker = nil
        current = nil
        progress = nil
        changed()
        // A pause or a removal cancelled the worker; anything left waits for the next call.
        if !isPaused { runIfIdle() }
    }

    /// Keeping a server or drive copy needs ShotDex Unlock after the free
    /// week (FS-27 §3.2): asked per item at its start — a keep queued in the
    /// week, a retry, a kept album's new photo — so nothing downloads
    /// unbought. Photos Library copies stay free. Nil keeps everything.
    @ObservationIgnored var paidWork: (any PaidWorkGating)?
    /// Items that waited for ShotDex Unlock; `accessChanged` queues them again.
    @ObservationIgnored private(set) var heldForUnlock: [String] = []
    @ObservationIgnored private var heldSet: Set<String> = []
    /// Bumped by every `accessChanged(allowed: true)`: an answer that was
    /// out while the purchase landed is asked again, not held.
    @ObservationIgnored private var accessGeneration = 0

    /// ShotDex Unlock was bought: the held keeps start.
    func accessChanged(allowed: Bool) {
        guard allowed else { return }
        accessGeneration &+= 1
        guard !heldForUnlock.isEmpty else { return }
        let queued = Set(queue)
        queue.append(contentsOf: heldForUnlock.filter { !queued.contains($0) })
        heldForUnlock.removeAll()
        heldSet.removeAll()
        runIfIdle()
    }

    /// True when `id` must wait for ShotDex Unlock — it stays queued.
    private func isHeldForUnlock(_ id: String, openCopies: OpenCopyQueries) async -> Bool {
        guard let paidWork else { return false }
        let kinds = await Task.detached(priority: .utility) {
            (try? openCopies.openSourceKinds(photoIds: [id])) ?? []
        }.value
        guard let action = KeepEligibility.paidAction(openSourceKinds: kinds) else { return false }
        for _ in 0..<2 {
            let asked = accessGeneration
            if await paidWork.allowsWork(action) { return false }
            if asked == accessGeneration { break }
        }
        if heldSet.insert(id).inserted { heldForUnlock.append(id) }
        return true
    }

    private func run(_ id: String) async {
        guard let item = try? store.item(id: id), item.state != .onDevice else { return }
        if await isHeldForUnlock(id, openCopies: fetcher.openCopies) {
            try? store.setState(id: id, .queued)
            return
        }
        current = id
        progress = nil
        try? store.setState(id: id, .downloading)
        changed()
        let files = files, fetcher = fetcher
        let report: @Sendable (Double?) -> Void = { [weak self] value in
            Task { @MainActor in self?.progress = value }
        }
        do {
            let placed = try await Task.detached(priority: .utility) {
                let work = try files.makeWorkFolder()
                defer { try? FileManager.default.removeItem(at: work) }
                let fetched = try await fetcher.fetch(item, into: work, progress: report)
                try Task.checkCancellation()
                return try files.finish(fetched.url, id: id, as: fetched.name)
            }.valueCancellingWithParent()
            // Removed while it downloaded: nothing to finish.
            if (try? store.item(id: id)) != nil {
                try? store.finish(id: id, fileName: placed.name, byteCount: placed.bytes)
            } else {
                files.remove(id: id)
            }
        } catch is CancellationError {
            // Paused or removed. A paused item waits at the front.
            if (try? store.item(id: id)) != nil {
                try? store.setState(id: id, .queued)
                queue.insert(id, at: 0)
            }
        } catch KeptCopyFailure.notEnoughSpace {
            // A full disk would fail every item after it the same way: the
            // item waits at the front, the queue pauses, Resume picks it up.
            if (try? store.item(id: id)) != nil {
                try? store.setState(id: id, .queued)
                queue.insert(id, at: 0)
            }
            isPaused = true
            isPausedForSpace = true
        } catch {
            if (try? store.item(id: id)) != nil {
                try? store.setState(id: id, .failed, error: Self.message(for: error))
            }
        }
        current = nil
        progress = nil
        changed()
    }

    /// Rows read again: the counts, the viewer's map.
    private func changed() {
        let items = (try? store.items()) ?? []
        var map: [String: URL] = [:]
        for item in items {
            if let url = files.file(for: item) { map[item.id] = url }
        }
        keptFiles = map
        pendingCount = items.filter { $0.state == .queued || $0.state == .downloading }.count
        failedCount = items.filter { $0.state == .failed || $0.state == .missing }.count
        revision += 1
    }

    static func message(for error: Error) -> String {
        switch error {
        case KeptCopyFailure.notEnoughSpace:
            String(localized: "There isn’t enough space on this Mac. Free up space, then choose Retry.", comment: "Mac Keep on This Mac: a download stopped for lack of space")
        case KeptCopyFailure.sourceOffline:
            String(localized: "The drive isn’t connected. Connect it, then choose Retry.", comment: "Mac Keep on This Mac: the photo's drive is unplugged")
        case KeptCopyFailure.unavailable:
            String(localized: "The photo is no longer on its drive or server. Choose Remove Failed to clear it from this list.", comment: "Mac Keep on This Mac: the photo's source no longer has it")
        default:
            String(localized: "Couldn’t download. Check the connection and try again.", comment: "Mac Keep on This Mac: a download failed")
        }
    }
}

private extension Task where Failure == Error {
    /// The detached download stops when the worker is cancelled (Pause,
    /// Remove): a detached task does not inherit its caller's cancellation.
    func valueCancellingWithParent() async throws -> Success {
        try await withTaskCancellationHandler { try await value } onCancel: { cancel() }
    }
}

extension MacPhotoFiles {
    /// The photo's file on its drive, or its copy kept on this Mac while the
    /// drive is unplugged or the photo is only on a server — for looking at
    /// (the viewer, its strip), never for editing: a kept viewing copy is
    /// not the original.
    @MainActor
    static func resolveOrKept(_ id: String, dependencies: MacDependencies) async -> MacPhotoFile? {
        if let file = await resolve(id, dependencies: dependencies) { return file }
        guard !Task.isCancelled, let url = dependencies.keepRunner.keptFiles[id] else { return nil }
        return MacPhotoFile(url: url, isPlaceholder: false, size: nil, sourceName: nil,
                            displayPath: url.lastPathComponent, provider: "")
    }
}
