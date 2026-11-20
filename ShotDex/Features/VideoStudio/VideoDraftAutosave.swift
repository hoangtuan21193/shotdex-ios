import Foundation
import os

/// Writes the Video Studio project as a draft while it is being edited
/// (FS-12.18 §2): about a second after the last change, and at once when
/// asked — Back, the app going to the background, the scene changing.
///
/// Changes in a burst make one write, not one each: every new change cancels
/// the write it would have followed. Writes leave the main actor and go
/// through one serial writer that numbers them, so a slow earlier write can
/// never land on top of a later one — the newest project always wins.
@MainActor @Observable
final class VideoDraftAutosave {
    typealias Write = @Sendable (Creation) throws -> Void
    typealias Sleep = @Sendable (Duration) async throws -> Void

    /// How long the project has to sit still before it is written.
    static let delay: Duration = .seconds(1)

    /// True from a failed write until the next one succeeds — what the
    /// "Couldn't save your video draft" banner shows (FS-12.18 §6).
    private(set) var hasFailedSave = false

    /// A write is waiting for the project to sit still.
    var isSavePending: Bool { pending != nil }

    private let writer: VideoDraftWriter
    private let sleep: Sleep
    private var pending: Task<Void, Never>?
    private var generation = 0

    init(
        write: @escaping Write,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.writer = VideoDraftWriter(write: write)
        self.sleep = sleep
    }

    /// Writes `snapshot()` once the project has been still for `delay`.
    /// The snapshot is taken when the write happens, not now, so it is the
    /// project as it stands after the burst.
    /// A snapshot that throws — the recipe would not encode — is a failed
    /// save, not "nothing to write": the banner has to come up.
    func schedule(_ snapshot: @escaping @MainActor () throws -> Creation?) {
        pending?.cancel()
        let sleep = self.sleep
        pending = Task { [weak self] in
            do { try await sleep(Self.delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.pending = nil
            _ = await self.write(snapshot)
        }
    }

    /// Writes now, dropping any write that was waiting. Returns whether the
    /// project is on disk.
    @discardableResult
    func saveNow(_ snapshot: @MainActor () throws -> Creation?) async -> Bool {
        pending?.cancel()
        pending = nil
        return await write(snapshot)
    }

    /// Writes now on the main thread, before returning — for the one moment
    /// nothing async can finish: the Mac app quitting (FS-18.04 §5), where
    /// `willTerminate` is followed by `exit` and no task gets another turn.
    /// Numbered like every other write, so an older write still on the
    /// writer is not taken for the newest.
    @discardableResult
    func saveSynchronously(_ snapshot: @MainActor () throws -> Creation?) -> Bool {
        pending?.cancel()
        pending = nil
        generation += 1
        let mine = generation
        do {
            guard let creation = try snapshot() else { return true }
            try writer.writeSynchronously(creation, generation: mine)
            settle(failed: false, generation: mine)
            return true
        } catch {
            settle(failed: true, generation: mine)
            return false
        }
    }

    /// The project was deleted: no write from here on lands, not even one
    /// already queued on the writer — it would bring the row back.
    func retire() {
        cancel()
        writer.retire()
    }

    /// Drops a waiting write without making it.
    func cancel() {
        pending?.cancel()
        pending = nil
    }

    private func write(_ snapshot: @MainActor () throws -> Creation?) async -> Bool {
        generation += 1
        let mine = generation
        let creation: Creation
        do {
            guard let made = try snapshot() else { return true }
            creation = made
        } catch {
            settle(failed: true, generation: mine)
            return false
        }
        do {
            try await writer.write(creation, generation: mine)
            settle(failed: false, generation: mine)
            return true
        } catch {
            settle(failed: true, generation: mine)
            return false
        }
    }

    /// The newest write to finish decides the banner: an older write that
    /// lands late cannot clear a failure the newer one reported.
    private var settledGeneration = 0

    private func settle(failed: Bool, generation: Int) {
        guard generation >= settledGeneration else { return }
        settledGeneration = generation
        hasFailedSave = failed
    }
}

/// The one place drafts are written from, off the main actor. A write that
/// arrives after a newer one has landed is dropped rather than made. The
/// order is kept in a lock, not the actor, so the synchronous write of a
/// quitting Mac app is numbered with the rest; a retired writer writes
/// nothing more.
actor VideoDraftWriter {
    private let write: VideoDraftAutosave.Write
    private nonisolated let state = OSAllocatedUnfairLock(initialState: (lastWritten: 0, isRetired: false))

    init(write: @escaping VideoDraftAutosave.Write) {
        self.write = write
    }

    func write(_ creation: Creation, generation: Int) throws {
        try writeSynchronously(creation, generation: generation)
    }

    nonisolated func writeSynchronously(_ creation: Creation, generation: Int) throws {
        guard state.withLock({ !$0.isRetired && generation > $0.lastWritten }) else { return }
        try write(creation)
        state.withLock { $0.lastWritten = max($0.lastWritten, generation) }
    }

    nonisolated func retire() {
        state.withLock { $0.isRetired = true }
    }
}
