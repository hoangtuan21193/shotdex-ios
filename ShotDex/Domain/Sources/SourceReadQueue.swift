import Foundation

/// Folder and drive reads waiting their turn (FS-19.01 §4, AC-10): one read
/// at a time, the rest in the order they were asked for. A drive unplugged
/// mid-read ends its read, and the next source starts at once — the queue
/// never waits on a drive that is not there. A read the user paused holds
/// the queue until Resume or the banner's close: its banner is the one on
/// screen, and Pause means "stop reading", not "read something else".
struct SourceReadQueue: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let sourceId: String
        /// The first read after Add ("Adding “…”" on the banner).
        var isAdding: Bool
    }

    enum Outcome: Equatable, Sendable {
        /// Read to the end, or nothing to read (the source cannot be opened).
        case finished
        case paused
        /// The drive went away mid-read.
        case disconnected
    }

    private(set) var pending: [Entry] = []
    /// A paused read is holding the queue.
    private(set) var isHeld = false

    /// Asked while a read runs, or while one is paused. The source being
    /// read now may be asked again: a file can land after the read listed
    /// its folder, so it is read once more after. A source already waiting
    /// keeps its place; an Add upgrades it.
    mutating func enqueue(_ sourceId: String, isAdding: Bool = false) {
        if let index = pending.firstIndex(where: { $0.sourceId == sourceId }) {
            pending[index].isAdding = pending[index].isAdding || isAdding
        } else {
            pending.append(Entry(sourceId: sourceId, isAdding: isAdding))
        }
    }

    /// A read ended: the next one to start, or nil (nothing waits, or Pause
    /// holds the queue). A disconnected drive's own waiting reads go too —
    /// plugging it back in reads it again.
    mutating func next(after outcome: Outcome, of sourceId: String) -> Entry? {
        switch outcome {
        case .paused:
            isHeld = true
            return nil
        case .disconnected:
            pending.removeAll { $0.sourceId == sourceId }
        case .finished:
            break
        }
        isHeld = false
        return pending.isEmpty ? nil : pending.removeFirst()
    }

    /// Resume or the close on a paused banner: the hold is let go. Resume
    /// starts its own read, then the queue; the close starts the queue.
    mutating func release() -> Entry? {
        isHeld = false
        return pending.isEmpty ? nil : pending.removeFirst()
    }

    /// A paused read restored at launch holds the line as it did before
    /// the quit.
    mutating func hold() {
        isHeld = true
    }

    /// A source removed: nothing of it is read.
    mutating func remove(_ sourceId: String) {
        pending.removeAll { $0.sourceId == sourceId }
    }

    /// Every read waiting, in order, and none left — ShotDex Unlock is
    /// needed, so they move to `SourceSyncHold` (FS-27 §5).
    mutating func takeAll() -> [Entry] {
        defer { pending.removeAll() }
        return pending
    }
}
