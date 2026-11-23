import Foundation

/// A watched folder or drive source (FS-19.01 §5): where it lives on disk,
/// by its real path (no `/tmp` → `/private/tmp` link left), the way the
/// system's file events name paths.
struct SourceWatchRoot: Equatable, Sendable {
    let sourceId: String
    let path: String
    let includesSubfolders: Bool
}

/// Which source a file event belongs to. Pure: the Mac's FSEvents adapter
/// hands it paths, the tests hand it strings.
enum SourceWatchRouting {
    /// The source `path` is in — the deepest root holding it, so a source
    /// inside a drive that is a source too (refused at Add, but bookmarks
    /// move) is told apart. A file in a subfolder of a source that reads
    /// only its top folder is nobody's. The root itself (renamed, unmounted)
    /// is its own source.
    static func sourceId(for path: String, roots: [SourceWatchRoot]) -> String? {
        let path = trimmed(path)
        var best: SourceWatchRoot?
        for root in roots {
            let rootPath = trimmed(root.path)
            guard path == rootPath || path.hasPrefix(rootPath + "/") else { continue }
            if path != rootPath, !root.includesSubfolders,
               (path as NSString).deletingLastPathComponent != rootPath { continue }
            if best.map({ trimmed($0.path).count < rootPath.count }) ?? true { best = root }
        }
        return best?.sourceId
    }

    /// Files no read records: Finder's `.DS_Store`, AppleDouble `._` twins,
    /// hidden partials of a copy. A change to one must not start a read.
    /// Only the name counts — a source may itself sit in a hidden folder.
    static func isIgnored(_ path: String) -> Bool {
        (path as NSString).lastPathComponent.hasPrefix(".")
    }

    private static func trimmed(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}

/// What the watcher saw at a path, after looking at it.
enum SourceWatchChange: Equatable, Sendable {
    /// A file there, this many bytes now.
    case file(size: Int64)
    /// Nothing there any more (deleted, moved out, a copy cancelled).
    case gone
    /// A folder created, renamed or moved in: its files come with their own
    /// events, the folder itself needs no settling.
    case folder
}

/// File events grouped into source reads (FS-19.01 §5, AC-8). A source is
/// read once nothing of it is still being written: every new or grown file
/// has kept its size for `FolderWatchSettle.quiet` seconds. A removal needs
/// no wait, but waits with the rest when a copy is still going into the
/// same source — the read lists the whole folder, and must not meet a
/// half-copied file.
struct FolderWatchBatch: Sendable {
    /// A file that never stops changing (a log, a capture still running)
    /// holds its source this long at most; then the source is read anyway.
    static let longestWait: TimeInterval = 60

    private var settle = FolderWatchSettle()
    /// The source of each file still settling.
    private var sourceOf: [String: String] = [:]
    /// Sources with something to read.
    private var touched: Set<String> = []
    /// When each source was first touched in this batch, for the timing log.
    private(set) var touchedAt: [String: Date] = [:]

    var isEmpty: Bool { touched.isEmpty && settle.isEmpty }

    /// The files whose sizes the watcher should look at again.
    var pendingPaths: [String] { settle.pendingPaths }

    mutating func observe(_ change: SourceWatchChange, path: String, sourceId: String, at now: Date) {
        touched.insert(sourceId)
        if touchedAt[sourceId] == nil { touchedAt[sourceId] = now }
        switch change {
        case .file(let size):
            sourceOf[path] = sourceId
            settle.observe(path: path, size: size, at: now)
        case .gone:
            sourceOf[path] = nil
            settle.remove(path: path)
        case .folder:
            break
        }
    }

    /// The sources to read now, sorted, taken out of the batch: touched,
    /// with no file of theirs still settling.
    mutating func due(at now: Date) -> [String] {
        for path in settle.settled(at: now) { sourceOf[path] = nil }
        for (id, first) in touchedAt where now.timeIntervalSince(first) >= Self.longestWait {
            forgetPending(of: id)
        }
        let busy = Set(sourceOf.values)
        let ready = touched.subtracting(busy).sorted()
        for id in ready {
            touched.remove(id)
            touchedAt[id] = nil
        }
        return ready
    }

    /// When to look again: a file's quiet period ending, or now when a
    /// source is ready without one.
    func nextCheck(after now: Date) -> Date? {
        if !touched.subtracting(Set(sourceOf.values)).isEmpty { return now }
        let cap = touchedAt.values.min().map { $0.addingTimeInterval(Self.longestWait) }
        return [settle.nextCheck, cap].compactMap { $0 }.min()
    }

    /// A source removed or no longer watched: its pending files are dropped.
    mutating func forget(sourceId: String) {
        forgetPending(of: sourceId)
        touched.remove(sourceId)
        touchedAt[sourceId] = nil
    }
}

extension FolderWatchBatch {
    fileprivate mutating func forgetPending(of sourceId: String) {
        for (path, id) in sourceOf where id == sourceId {
            sourceOf[path] = nil
            settle.remove(path: path)
        }
    }
}

/// A drive plugged in or out (FS-19.01b §1, AC-11): which drive sources
/// live on that volume, by the path their bookmark last recorded.
enum DriveMountRouting {
    struct Drive: Equatable, Sendable {
        let sourceId: String
        /// Where the source's folder was when last seen, e.g.
        /// `/Volumes/T7/RAW`.
        let path: String
    }

    static func sources(onVolume volumePath: String, drives: [Drive]) -> [String] {
        let volume = volumePath.count > 1 && volumePath.hasSuffix("/") ? String(volumePath.dropLast()) : volumePath
        // The startup disk is never a drive that comes and goes.
        guard volume != "/" else { return [] }
        return drives.filter { $0.path == volume || $0.path.hasPrefix(volume + "/") }.map(\.sourceId)
    }
}
