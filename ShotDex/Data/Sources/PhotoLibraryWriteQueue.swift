import Foundation

/// One `PHPhotoLibrary.performChanges` at a time for the two background album
/// writers (FS-06.12 §4, FS-25.02 §4). Show in Photos App and Event Albums both run
/// after each index in 500-photo batches; two change streams side by side
/// make Photos send a change notice per batch of each, and every notice
/// starts both passes again. Here they take turns: one change at a time,
/// round-robin between writers, each writer's own changes in the order it
/// sent them. A change whose task is cancelled while it waits never runs.
/// Built once by the composition root and handed to each live writer.
/// Writes the person starts themselves (PhotoLibraryService, Duplicates and
/// the like) stay direct on purpose: they are one change at a time already
/// and must not wait behind a background pass. The extensions are separate
/// processes and never see this queue.
actor PhotoLibraryWriteQueue {
    /// Who is writing, so turns alternate between writers.
    enum Writer: Hashable, Sendable, CaseIterable {
        case photosAlbums
        case eventAlbums
    }

    private struct Waiter {
        let id: UInt64
        let continuation: CheckedContinuation<Void, Error>
    }

    private var isBusy = false
    private var waiting: [Writer: [Waiter]] = [:]
    private var lastServed: Writer?
    private var nextId: UInt64 = 0

    /// Runs `change` when it is this writer's turn and nothing else is
    /// writing. Throws `CancellationError` without running it when the
    /// caller is cancelled before its turn comes.
    func run<T: Sendable>(_ writer: Writer, _ change: @Sendable () async throws -> T) async throws -> T {
        try await acquire(writer)
        defer { release() }
        try Task.checkCancellation()
        return try await change()
    }

    private func acquire(_ writer: Writer) async throws {
        try Task.checkCancellation()
        guard isBusy else {
            isBusy = true
            lastServed = writer
            return
        }
        let id = nextId
        nextId &+= 1
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiting[writer, default: []].append(Waiter(id: id, continuation: continuation))
            }
        } onCancel: {
            Task { await self.drop(id, of: writer) }
        }
    }

    /// Hands the turn to the next writer after the last one served that has
    /// something waiting; the queue stays busy across the hand-over.
    private func release() {
        let all = Writer.allCases
        let start = lastServed.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        for offset in all.indices {
            let writer = all[(start + offset) % all.count]
            guard var queue = waiting[writer], !queue.isEmpty else { continue }
            let next = queue.removeFirst()
            waiting[writer] = queue
            lastServed = writer
            next.continuation.resume()
            return
        }
        isBusy = false
    }

    /// Changes waiting for a turn, for one writer or all — tests poll this
    /// instead of sleeping.
    func waitingCount(_ writer: Writer? = nil) -> Int {
        if let writer { return waiting[writer]?.count ?? 0 }
        return waiting.values.reduce(0) { $0 + $1.count }
    }

    /// A waiting change whose task was cancelled leaves the line unrun.
    private func drop(_ id: UInt64, of writer: Writer) {
        guard let index = waiting[writer]?.firstIndex(where: { $0.id == id }),
              let waiter = waiting[writer]?.remove(at: index) else { return }
        waiter.continuation.resume(throwing: CancellationError())
    }
}
