/// Compare's one rule that is not drawing (FS-01.08 §2).
enum CompareSession {
    /// Compare needs two photos to mean anything. There is no upper bound.
    static let minimumCount = 2
}

/// Tapping a visible photo targets its pane. Two new picks fill opposite panes.
struct DuplicatePaneSelection: Equatable {
    var target = 0

    mutating func pick(_ id: String, in pair: [String]) -> [String] {
        if let pane = pair.firstIndex(of: id) {
            target = pane
            return pair
        }
        var next = pair
        next[target] = id
        target = 1 - target
        return next
    }

    static func neighbor(in all: [String], pair: [String], slot: Int, delta: Int) -> String? {
        guard all.count > 2, let index = all.firstIndex(of: pair[slot]) else { return nil }
        let next = (index + delta + all.count) % all.count
        if all[next] != pair[1 - slot] { return all[next] }
        return all[(next + delta + all.count) % all.count]
    }
}
