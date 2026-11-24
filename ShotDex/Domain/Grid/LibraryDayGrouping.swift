import Foundation

/// View › Group by Day (FS-18.02 §1, AC-31): whether the Library grid is cut
/// into day sections under "Monday, September 28 · Kyoto · 48 photos" headers,
/// or runs as one flat grid. On by default; the choice is remembered.
enum LibraryDayGrouping {
    /// The remembered choice (`UserDefaults`, read by `@AppStorage`).
    static let defaultsKey = "libraryGroupsByDay"
    static let defaultValue = true

    /// Day headers show when the user wants them **and** a day means
    /// something here: an album or smart album is one run of photos, and a
    /// size or name order puts neighbours days apart (FS-01.05 §5.1). On This
    /// Day keeps its sections whatever the toggle says — they are its years.
    static func showsDayHeaders(groupsByDay: Bool, isCollection: Bool, isDateOrdered: Bool, isOnThisDay: Bool) -> Bool {
        if isOnThisDay { return true }
        return groupsByDay && !isCollection && isDateOrdered
    }
}

/// The iPad frame's day headers (FS-21.02 §1, AC-50; board `Main`): the grid
/// cut into days under "Monday, September 28 · Kyoto · 48 photos", at the
/// day, month or year the stored density asks for — the Mac's header words
/// (`MacDayHeader`) with the place most of the day's photos were taken.
/// iPhone, the Duo and the phone layout under 700pt keep the flat grid.
enum FrameDayHeaders {
    /// - Parameters:
    ///   - creationDates: the grid's photos' dates, date-sorted either way.
    ///   - isVideo: which of them are videos (the count line says "· 2 videos").
    ///   - places: the day's place, keyed by the start of the day.
    static func sections(
        creationDates: [Date?],
        isVideo: [Bool],
        granularity: PhotoGridDateGranularity,
        places: [Date: String],
        calendar: Calendar = .current,
        now: Date = Date(),
        locale: Locale = .current
    ) -> [PhotoGridCustomSection] {
        PhotoGridSectionBuilder.sections(creationDates: creationDates, granularity: granularity, calendar: calendar).map { section in
            let videos = section.range.reduce(0) { $0 + (isVideo.indices.contains($1) && isVideo[$1] ? 1 : 0) }
            let count = LibraryCountLine.text(shown: section.range.count, videos: videos, total: nil, isFiltered: false)
            switch section.kind {
            case .undated:
                return PhotoGridCustomSection(range: section.range, title: String(localized: "No Date"), count: count)
            case .date(let date):
                return PhotoGridCustomSection(
                    range: section.range,
                    title: title(date, granularity: granularity, calendar: calendar, now: now, locale: locale),
                    detail: granularity == .day ? places[date] : nil,
                    count: count
                )
            }
        }
    }

    /// "Monday, September 28" this year, "Sunday, September 28, 2025"
    /// before it — a long library is years deep and a day without its year
    /// would not say which; "September 2026"; "2026".
    static func title(_ date: Date, granularity: PhotoGridDateGranularity, calendar: Calendar = .current,
                      now: Date = Date(), locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        switch granularity {
        case .day:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return sameYear
                ? date.formatted(style.weekday(.wide).month(.wide).day())
                : date.formatted(style.weekday(.wide).month(.wide).day().year())
        case .month:
            return date.formatted(style.month(.wide).year())
        case .year:
            return date.formatted(style.year())
        }
    }

    /// The place most of each day's photos were taken ("Kyoto"), keyed by
    /// the start of the day; a tie goes to the name first in order. Days
    /// with no resolved place are left out.
    static func topPlaces(_ rows: [(date: Date, place: String)], calendar: Calendar = .current) -> [Date: String] {
        var tally: [Date: [String: Int]] = [:]
        for row in rows {
            tally[calendar.startOfDay(for: row.date), default: [:]][row.place, default: 0] += 1
        }
        return tally.compactMapValues { names in
            names.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
        }
    }
}
