import Foundation

/// Pick, Reject, or neither: the flag control's three states for a
/// selection. A selection with mixed flags shows none of them chosen.
enum SelectionFlagChoice: Hashable, Sendable {
    case pick, reject, none, mixed

    var photoFlag: PhotoFlag? {
        switch self {
        case .pick: .pick
        case .reject: .reject
        case .none, .mixed: nil
        }
    }
}

/// The words and numbers of a selection's inspector — the Mac's
/// (`MAC_LibrarySelected`, FS-18.02 §8) and the iPad frame's
/// (`IP_LibrarySelect`, FS-21.01 §5): one set for both, kept out of the views.
enum SelectionSummaryText {
    /// "5 Photos", "2 Videos", "7 Items"; "1 Photo".
    static func title(_ summary: SelectionSummaryQueries.Summary) -> String {
        title(count: summary.count, videoCount: summary.videoCount)
    }

    /// The title before the summary is read: the count is known at once,
    /// its kinds are not.
    static func title(count: Int, videoCount: Int?) -> String {
        guard let videoCount else {
            return inflected(AttributedString(localized: "^[\(count) Item](inflect: true)", comment: "Selection inspector title: photos and videos, or kinds not read yet"))
        }
        let photos = count - videoCount
        if videoCount == 0 {
            return inflected(AttributedString(localized: "^[\(photos) Photo](inflect: true)", comment: "Selection inspector title"))
        }
        if photos == 0 {
            return inflected(AttributedString(localized: "^[\(videoCount) Video](inflect: true)", comment: "Selection inspector title, videos only"))
        }
        return inflected(AttributedString(localized: "^[\(count) Item](inflect: true)", comment: "Selection inspector title: photos and videos, or kinds not read yet"))
    }

    /// Foundation's grammar agreement, done as the localized markdown is read.
    private static func inflected(_ attributed: AttributedString) -> String {
        String(attributed.characters)
    }

    /// "Sep 27 – 28, 2026 · 214.8 MB".
    static func subtitle(_ summary: SelectionSummaryQueries.Summary) -> String {
        let size = size(summary)
        guard let first = summary.firstDate, let last = summary.lastDate else { return size }
        let dates = first == last ? first.formatted(date: .abbreviated, time: .omitted)
                                  : (first..<max(last, first.addingTimeInterval(1))).formatted(.interval.month(.abbreviated).day().year())
        return dates + " · " + size
    }

    /// "68.4 MB".
    static func size(_ summary: SelectionSummaryQueries.Summary) -> String {
        ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file)
    }

    /// The toolbar's line while selecting (FS-21.01 §3): "5 selected ·
    /// 68.4 MB" once the size of this selection is read, "5 selected" before.
    static func toolbarLine(count: Int, summary: SelectionSummaryQueries.Summary?) -> String {
        let selected = String(localized: "\(count) selected", comment: "iPad and Mac toolbar subtitle: photos selected (plural)")
        guard count > 0, let summary, summary.count == count else { return selected }
        return selected + " · " + size(summary)
    }

    /// "Sep 27 10:14 AM – Sep 28 5:42 PM".
    static func taken(_ summary: SelectionSummaryQueries.Summary) -> String? {
        guard let first = summary.firstDate, let last = summary.lastDate else { return nil }
        // "Sep 27 10:14 AM – Sep 28 5:42 PM" (board): date and time, no comma.
        func text(_ date: Date) -> String {
            date.formatted(.dateTime.month(.abbreviated).day()) + " " + date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated)).minute())
        }
        return first == last ? text(first) : text(first) + " – " + text(last)
    }

    /// "RAW 3 · HEIC 1 · JPG 1".
    static func formats(_ summary: SelectionSummaryQueries.Summary) -> String? {
        summary.formats.isEmpty ? nil : summary.formats.map { "\($0.name) \($0.count.formatted())" }.joined(separator: " · ")
    }

    struct Cell { let title: String; let value: String }

    static func exposure(_ summary: SelectionSummaryQueries.Summary) -> [Cell] {
        var cells: [Cell] = []
        func range<T: Equatable>(_ range: ClosedRange<T>?, _ text: (T) -> String) -> String? {
            range.map { $0.lowerBound == $0.upperBound ? text($0.lowerBound) : text($0.lowerBound) + " – " + text($0.upperBound) }
        }
        if let iso = range(summary.iso, { "\($0)" }) {
            cells.append(Cell(title: String(localized: "ISO", comment: "Mac inspector: exposure cell"), value: iso))
        }
        if let focal = summary.focalLength, focal.lowerBound.isFinite, focal.upperBound.isFinite {
            let value = focal.lowerBound == focal.upperBound ? "\(Int(focal.lowerBound)) mm" : "\(Int(focal.lowerBound)) – \(Int(focal.upperBound)) mm"
            cells.append(Cell(title: String(localized: "Focal Length", comment: "Mac inspector: exposure cell"), value: value))
        }
        if let aperture = range(summary.aperture, { "f/" + $0.formatted(.number.precision(.fractionLength(0...1))) }) {
            cells.append(Cell(title: String(localized: "Aperture", comment: "Mac inspector: exposure cell"), value: aperture))
        }
        // Shortest first, as "1/1000 – 1/60 s".
        if let shutter = summary.shutter {
            let value = shutter.lowerBound == shutter.upperBound ? shutterText(shutter.lowerBound) + " s"
                                                                 : shutterText(shutter.lowerBound) + " – " + shutterText(shutter.upperBound) + " s"
            cells.append(Cell(title: String(localized: "Shutter", comment: "Mac inspector: exposure cell"), value: value))
        }
        return cells
    }

    static func shutterText(_ seconds: Double) -> String {
        guard seconds > 0 else { return "0" }
        // 1/n only where it is one: 0.6 s is not "1/2".
        if seconds >= 0.3 { return seconds.formatted(.number.precision(.fractionLength(0...1))) }
        return "1/\(Int((1 / seconds).rounded()))"
    }

    /// The stars every selected photo shares, or nil when they differ.
    static func commonRating(_ summary: SelectionSummaryQueries.Summary) -> Int? {
        guard let ratings = summary.ratings, ratings.lowerBound == ratings.upperBound else { return nil }
        return ratings.upperBound
    }

    static func ratingLine(_ summary: SelectionSummaryQueries.Summary) -> String {
        guard let ratings = summary.ratings else { return "" }
        if ratings.lowerBound == ratings.upperBound {
            return ratings.upperBound == 0 ? MarkCopy.unrated : MarkCopy.starsAccessibility(ratings.upperBound)
        }
        return String(localized: "Mixed · \(ratings.lowerBound) to \(ratings.upperBound) stars", comment: "Mac inspector: the selection's ratings differ")
    }

    static func commonFlag(_ summary: SelectionSummaryQueries.Summary) -> SelectionFlagChoice {
        guard summary.count > 0 else { return .mixed }
        if summary.picks == summary.count { return .pick }
        if summary.rejects == summary.count { return .reject }
        // Neither, or a mix: no segment is chosen — Clear Flag is an action,
        // not a state.
        return .mixed
    }

    /// "2 of 6 · 4 picked".
    static func marksLine(_ summary: SelectionSummaryQueries.Summary) -> String {
        var parts = [String(localized: "\(summary.favorites) of \(summary.count)", comment: "Mac inspector: favorites among the selection")]
        if summary.picks > 0 { parts.append(String(localized: "\(summary.picks) picked", comment: "Mac inspector: picked photos in the selection")) }
        if summary.rejects > 0 { parts.append(String(localized: "\(summary.rejects) rejected", comment: "Mac inspector: rejected photos in the selection")) }
        return parts.joined(separator: " · ")
    }

    /// Keywords every selected photo carries — the inspector's solid chips.
    static func sharedKeywords(_ summary: SelectionSummaryQueries.Summary) -> [SelectionSummaryQueries.Count] {
        summary.keywords.filter { $0.count == summary.count }
    }
}
