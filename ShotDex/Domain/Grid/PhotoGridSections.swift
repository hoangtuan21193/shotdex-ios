import CoreGraphics
import Foundation

/// One date section of the photo grid: a contiguous run of flat indices into
/// the (already date-sorted) photos array — same contract as
/// `OnThisDayYearSection`, so tap/paging/swipe-select keep flat-index math.
struct PhotoGridSection: Equatable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable {
        /// Normalized to the start of the day, month or year the granularity
        /// asks for.
        case date(Date)
        case undated
    }

    let kind: Kind
    let range: Range<Int>

    var id: String {
        switch kind {
        case .date(let date): String(Int(date.timeIntervalSince1970))
        case .undated: "undated"
        }
    }
}

/// One screen-supplied section: a contiguous run of flat indices plus its
/// header text. Same range contract as `PhotoGridSection`.
struct PhotoGridCustomSection: Equatable, Sendable {
    let range: Range<Int>
    let title: String
    /// The iPad frame's day header (`PhotoGridSectionMode.dayHeaders`): the
    /// place after the date, and the count at the row's end. Nil elsewhere.
    var detail: String? = nil
    var count: String? = nil
}

/// A list owner's note that its latest `photos` is the previous list minus
/// exactly these ids, order untouched. The grid then animates those tiles out
/// (`deleteItems`, plus `deleteSections` for groups that emptied) instead of
/// a `reloadData`, which re-requested every visible thumbnail and, on short
/// lists, snapped the scroll position. `token` distinguishes consecutive
/// deletions; the grid ignores a removal it has already applied. Any mismatch
/// between the note and the arrays falls back to the reload path.
struct PhotoGridRemoval: Equatable, Sendable {
    let assetIds: Set<String>
    let token: Int

    /// The removal that follows `previous` in a list owner's sequence.
    static func next(after previous: PhotoGridRemoval?, removing assetIds: Set<String>) -> PhotoGridRemoval {
        PhotoGridRemoval(assetIds: assetIds, token: (previous?.token ?? 0) &+ 1)
    }
}

/// How the grid divides `photos` into sections. Exclusive by construction: the
/// grid either groups by creation date (re-grouped on every pinch step), takes
/// one flat headerless section, or the screen owns the grouping — which is
/// semantic (On This Day years), never a function of density.
enum PhotoGridSectionMode: Equatable, Sendable {
    case dates
    case flat
    case custom([PhotoGridCustomSection])
    /// The iPad frame's day headers (FS-21.02 §1, AC-50): screen-supplied
    /// sections drawn as a plain row — "Monday, September 28 · Kyoto · 48
    /// photos" — that scrolls with its photos instead of a pinned capsule.
    case dayHeaders([PhotoGridCustomSection])

    var hasHeaders: Bool { self != .flat }

    /// Headers stay at the top while their section scrolls under them: the
    /// glass capsules do; the frame's plain rows have no background to stay
    /// readable over photos, so they scroll away like the Mac's.
    var pinsHeaders: Bool {
        switch self {
        case .dates, .custom: true
        case .flat, .dayHeaders: false
        }
    }

    /// The header's height: the capsule's 32, the frame's day row 48
    /// (board `Main`: a 20pt title over a 2pt gap above the photos).
    var headerHeight: CGFloat {
        if case .dayHeaders = self { 48 } else { 32 }
    }

    /// Screen-supplied sections, empty for the grid-owned modes — lets a
    /// consumer diff them without unwrapping the enum.
    var customSections: [PhotoGridCustomSection] {
        switch self {
        case .custom(let sections), .dayHeaders(let sections): sections
        case .dates, .flat: []
        }
    }
}

/// Groups a date-sorted photo list into day/month sections in one pass.
enum PhotoGridSectionBuilder {
    /// - Parameter creationDates: `photos.map(\.creationDateValue)`, already
    ///   sorted newest-first or oldest-first. nil dates are grouped into one
    ///   `.undated` run (they arrive consecutively — SQL sorts NULLS LAST).
    /// - Note: order-agnostic — only *consecutive runs* of the same
    ///   day/month are merged, so both sort directions work.
    static func sections(
        creationDates: [Date?],
        granularity: PhotoGridDateGranularity,
        calendar: Calendar = .current
    ) -> [PhotoGridSection] {
        var sections: [PhotoGridSection] = []
        var runStart = 0
        var runKind: PhotoGridSection.Kind?

        for (index, date) in creationDates.enumerated() {
            let kind = kind(for: date, granularity: granularity, calendar: calendar)
            if kind != runKind {
                if let runKind {
                    sections.append(PhotoGridSection(kind: runKind, range: runStart..<index))
                }
                runStart = index
                runKind = kind
            }
        }
        if let runKind {
            sections.append(PhotoGridSection(kind: runKind, range: runStart..<creationDates.count))
        }
        return sections
    }

    private static func kind(
        for date: Date?,
        granularity: PhotoGridDateGranularity,
        calendar: Calendar
    ) -> PhotoGridSection.Kind {
        guard let date else { return .undated }
        switch granularity {
        case .day:
            return .date(calendar.startOfDay(for: date))
        case .month:
            let components = calendar.dateComponents([.year, .month], from: date)
            return .date(calendar.date(from: components) ?? calendar.startOfDay(for: date))
        case .year:
            let components = calendar.dateComponents([.year], from: date)
            return .date(calendar.date(from: components) ?? calendar.startOfDay(for: date))
        }
    }
}
