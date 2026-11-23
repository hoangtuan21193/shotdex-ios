import Foundation

/// The line under the toolbar title in the iPad frame (FS-21.01b §2,
/// AC-47/48): the place's count — "54,027 photos · 1,204 videos" — or, while
/// the index runs and the sidebar is hidden, its progress. The sidebar's foot
/// carries the progress whenever the sidebar shows, so the toolbar never says
/// it twice and never hides the count when there is somewhere else to look.
enum ToolbarSubtitle {
    /// - Parameters:
    ///   - countLine: the place's count, `LibraryCountLine.text`.
    ///   - isIndexing: an index run is going.
    ///   - progress: the run's progress, when it has said how far it is.
    ///   - isSidebarVisible: the sidebar is on screen (pinned or laid over).
    static func line(countLine: String, isIndexing: Bool, progress: IndexProgress?, isSidebarVisible: Bool) -> String {
        guard isIndexing, !isSidebarVisible else { return countLine }
        return progressLine(progress)
    }

    /// "Indexing 42%", or "Indexing" before the run knows its total — the
    /// words the Library's index token already uses.
    static func progressLine(_ progress: IndexProgress?) -> String {
        guard let progress, progress.total > 0 else {
            return String(localized: "Indexing")
        }
        return String(localized: "Indexing \(progress.percent)%")
    }

    /// The sidebar foot at rest (FS-21.01 §2): "Up to date · indexed 2 min
    /// ago"; "Up to date" before any pass or with the clock set back. The
    /// same words as the Mac's foot.
    static func upToDate(lastIndexedAt: Date?, now: Date) -> String {
        guard let lastIndexedAt, now.timeIntervalSince(lastIndexedAt) >= 0 else {
            return String(localized: "Up to date", comment: "Mac sidebar foot: the index is finished")
        }
        guard now.timeIntervalSince(lastIndexedAt) >= 60 else {
            return String(localized: "Up to date · indexed just now", comment: "Mac sidebar foot: indexed less than a minute ago")
        }
        let phrase = lastIndexedAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        return String(localized: "Up to date · indexed \(phrase)",
                      comment: "Mac sidebar foot: the index finished; the argument is a whole relative phrase such as '2 min. ago'")
    }
}
