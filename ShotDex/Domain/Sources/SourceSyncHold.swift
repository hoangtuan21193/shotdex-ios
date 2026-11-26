import Foundation

/// Source syncing held for ShotDex Unlock (FS-27 §3.2, §5 "Nguồn khi hết
/// hạn"): a folder or drive read, a server rescan, the launch / foreground
/// read of every source — kept here instead of run, in the order asked, and
/// handed back once ShotDex is unlocked: "index bắt đầu, không phải thêm
/// lại". Adding a source stays free; only reading it waits. The Photos
/// Library index never comes here.
struct SourceSyncHold: Equatable, Sendable {
    /// Folder and drive reads, each source once; an Add stays an Add.
    private(set) var reads: [SourceReadQueue.Entry] = []
    /// Server sources whose listing waits.
    private(set) var serverRescans: [String] = []
    /// The read of what changed while ShotDex was away (launch, foreground).
    private(set) var readsAll = false

    var isEmpty: Bool { reads.isEmpty && serverRescans.isEmpty && !readsAll }

    mutating func holdRead(_ entry: SourceReadQueue.Entry) {
        if let index = reads.firstIndex(where: { $0.sourceId == entry.sourceId }) {
            reads[index].isAdding = reads[index].isAdding || entry.isAdding
        } else {
            reads.append(entry)
        }
    }

    mutating func holdServerRescan(_ sourceId: String) {
        if !serverRescans.contains(sourceId) { serverRescans.append(sourceId) }
    }

    mutating func holdReadAll() {
        readsAll = true
    }

    /// A source removed: nothing of it waits.
    mutating func remove(_ sourceId: String) {
        reads.removeAll { $0.sourceId == sourceId }
        serverRescans.removeAll { $0 == sourceId }
    }

    /// Everything held, in the order it was asked, and the hold emptied.
    mutating func release() -> SourceSyncHold {
        defer { self = SourceSyncHold() }
        return self
    }
}
