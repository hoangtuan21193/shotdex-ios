import Foundation

/// What the Mac sidebar's foot shows when several jobs run at once
/// (FS-18.04 §3, AC-71, user 2026-11-22): one compact frame per job,
/// stacked, instead of one job hiding the others.
enum SidebarFootStack {
    /// A job with a frame of its own. The order is the order on screen, top
    /// to bottom: what runs by itself on top, what the user started — and
    /// may have to answer (an upload's question, a paused run's Resume) —
    /// at the bottom, nearest the window edge, where it never moves.
    enum Job: Int, CaseIterable, Comparable, Sendable {
        /// The Photos index (`Indexing 12,400 of 55,231`).
        case index
        /// A folder, drive or server source being read (FS-19.01 §4).
        case sourceRead
        /// The On Server check matching photos with server files (FS-19.07 §7).
        case onServer
        /// Uploads to a server (FS-15.02, board `MAC_ServerUpload`).
        case upload
        /// A memory card import (FS-20, board `MAC_IngestProgress`).
        case cardImport
        /// Loose files dropped on the window, copied into Photos (FS-18.01b §5, board `MAC_DropFiles`).
        case photosCopy
        /// A common-photos run, going or left half done (FS-19.08).
        case commonPhotos

        static func < (lhs: Job, rhs: Job) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Frames shown at most; the rest fold into one `+N more` line. Three
    /// 44pt frames plus their gaps take about 170pt of a sidebar that on a
    /// 13" screen has some 600pt for its rows.
    static let maximumFrames = 3

    // Geometry, in points (boards `MAC_SourceIndexing`, `Main`).
    static let frameHeight: Double = 44
    static let spacing: Double = 8
    static let idleLineHeight: Double = 28
    static let moreLineHeight: Double = 20
    /// A sidebar row, and how many must stay visible above the foot.
    static let rowHeight: Double = 28
    static let minimumVisibleRows = 5

    /// The foot's height for a layout: 8pt round the stack, 8pt between
    /// lines, and 8pt more under an idle line that stands alone.
    static func height(_ layout: Layout) -> Double {
        var parts: [Double] = layout.frames.map { _ in frameHeight }
        if layout.showsIdleLine { parts.insert(idleLineHeight, at: 0) }
        if layout.hiddenCount > 0 { parts.insert(moreLineHeight, at: 0) }
        guard !parts.isEmpty else { return 2 * spacing }
        let alone = layout.showsIdleLine && layout.frames.isEmpty ? spacing : 0
        return parts.reduce(0, +) + Double(parts.count - 1) * spacing + 2 * spacing + alone
    }

    /// Three frames while the sidebar keeps `minimumVisibleRows` rows above
    /// the tallest foot ("+N more" and three frames, 192pt); two below that.
    /// At the window's minimum height (700, sidebar ~648) some 15 rows stay,
    /// so this only bites in a sidebar shorter than about 330pt.
    static func maximumFrames(sidebarHeight: Double) -> Int {
        let tallest = height(Layout(frames: Array(Job.allCases.suffix(maximumFrames)), hiddenCount: 1, showsIdleLine: false))
        return sidebarHeight - tallest >= Double(minimumVisibleRows) * rowHeight ? maximumFrames : 2
    }

    struct Layout: Equatable, Sendable {
        /// Top to bottom.
        var frames: [Job]
        /// Jobs folded into `+N more` (0: no such line).
        var hiddenCount: Int
        /// The `Up to date · indexed 2 min ago` line over the frames: while
        /// the index is not running and nothing is folded away.
        var showsIdleLine: Bool
    }

    /// The foot for the jobs running now. `hasLibrary` is false before the
    /// library model exists (nothing to say about the index then).
    static func layout(running: Set<Job>, hasLibrary: Bool, maximumFrames: Int = maximumFrames) -> Layout {
        let ordered = running.sorted()
        let shown = Array(ordered.suffix(max(0, maximumFrames)))
        let hidden = ordered.count - shown.count
        return Layout(frames: shown,
                      hiddenCount: hidden,
                      showsIdleLine: hasLibrary && !running.contains(.index) && hidden == 0)
    }
}
