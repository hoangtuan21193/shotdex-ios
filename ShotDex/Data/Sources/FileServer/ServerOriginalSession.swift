import Foundation
import Observation

/// The originals of server photos the viewer has open (FS-19.03 §5,
/// FS-19 AC-34). The page shows the cached preview at once; the page on
/// screen asks for its original here, which comes down into a scratch folder
/// — never into Photos, never into the preview cache — and is swapped in
/// when it lands. When the page goes off screen or away (paging on, leaving
/// the viewer) it closes, and the folder is deleted; the launch sweep takes
/// whatever a crash left behind.
@MainActor
@Observable
final class ServerOriginalSession {
    /// Downloads in flight that show their progress (files over
    /// `ServerOriginalLoader.progressThreshold`): photo id → 0…1.
    private(set) var progress: [String: Double] = [:]
    /// Stopped with Cancel, or failed: the viewer offers to download it again.
    private(set) var cancelled: Set<String> = []

    /// Set once by the composition root; nil where there are no servers (the
    /// Mac viewer, previews), and then nothing is ever loaded.
    @ObservationIgnored var load: (@Sendable (_ photoId: String, _ fraction: @escaping @Sendable (Double) -> Void) async throws -> ServerOriginal?)?
    /// Told when a download fails for a reason other than Cancel (the app
    /// shows a banner; the preview stays).
    @ObservationIgnored var onFailure: ((Error) -> Void)?

    /// One download per photo; the token tells a finished download whether
    /// it is still the one asked for (a close and a new open can overlap it).
    @ObservationIgnored private var tasks: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var originals: [String: ServerOriginal] = [:]
    /// Pages holding each photo open: the pager can build a new page for a
    /// photo before the old one is gone, and only the last close deletes.
    @ObservationIgnored private var holders: [String: Int] = [:]
    /// The latest page's handler: an earlier page may be on its way out.
    @ObservationIgnored private var handlers: [String: @MainActor (URL) -> Void] = [:]
    /// Photos that open from no server copy: not asked again while held.
    @ObservationIgnored private var notOnServer: Set<String> = []

    /// Holds `photoId` open for one page; `onReady` gets the original's file
    /// once it is here (at once when it already is). A photo that does not
    /// open from a server copy loads nothing. Every `open` needs a `close`.
    func open(_ photoId: String, onReady: @escaping @MainActor (URL) -> Void) {
        holders[photoId, default: 0] += 1
        handlers[photoId] = onReady
        start(photoId)
    }

    /// Cancel on the ring: the download stops and the preview stays.
    func cancel(_ photoId: String) {
        guard tasks[photoId] != nil else { return }
        cancelled.insert(photoId)
        stop(photoId)
    }

    /// Download Original after a Cancel.
    func resume(_ photoId: String) {
        cancelled.remove(photoId)
        start(photoId)
    }

    /// One page lets go; the last one stops the download and deletes what came down.
    func close(_ photoId: String) {
        let left = (holders[photoId] ?? 1) - 1
        guard left <= 0 else {
            holders[photoId] = left
            return
        }
        holders[photoId] = nil
        handlers[photoId] = nil
        cancelled.remove(photoId)
        notOnServer.remove(photoId)
        stop(photoId)
        originals.removeValue(forKey: photoId)?.discard()
    }

    /// Whether the original is here (a test reads it; the page gets `onReady`).
    func hasOriginal(_ photoId: String) -> Bool { originals[photoId] != nil }

    private func start(_ photoId: String) {
        if let original = originals[photoId] {
            handlers[photoId]?(original.url)
            return
        }
        guard holders[photoId] != nil, tasks[photoId] == nil, !cancelled.contains(photoId),
              !notOnServer.contains(photoId), let load else { return }
        let token = UUID()
        let sink = ProgressSink(session: self)
        let task = Task { [weak self] in
            do {
                let original = try await load(photoId) { value in
                    Task { @MainActor in sink.session?.report(photoId, value, token: token) }
                }
                guard let self, self.tasks[photoId]?.token == token, !Task.isCancelled else {
                    // Closed or cancelled while the last bytes came in.
                    original?.discard()
                    return
                }
                self.tasks[photoId] = nil
                self.progress[photoId] = nil
                guard let original else {
                    self.notOnServer.insert(photoId)
                    return
                }
                self.originals[photoId] = original
                self.handlers[photoId]?(original.url)
            } catch {
                guard let self, self.tasks[photoId]?.token == token else { return }
                self.tasks[photoId] = nil
                self.progress[photoId] = nil
                // Unreachable server, no room: say so; the preview stays, and
                // Download Original offers it again as after a Cancel.
                if !(error is CancellationError) {
                    self.cancelled.insert(photoId)
                    self.onFailure?(error)
                }
            }
        }
        tasks[photoId] = (token, task)
    }

    private func stop(_ photoId: String) {
        tasks.removeValue(forKey: photoId)?.task.cancel()
        progress[photoId] = nil
    }

    /// Carries the session into the loader's `@Sendable` progress callback.
    private struct ProgressSink: Sendable {
        weak var session: ServerOriginalSession?
    }

    private func report(_ photoId: String, _ value: Double, token: UUID) {
        guard tasks[photoId]?.token == token else { return }
        // Callbacks hop to the main actor one by one and may arrive out of order.
        progress[photoId] = max(progress[photoId] ?? 0, value)
    }
}
