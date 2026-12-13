import Foundation

/// The coming days' events, read out of the user's calendars.
///
/// The widget reads them itself when it builds its timeline (EX-02 §5, v3);
/// the app writes the same shape to the App Group as a fallback, for a widget
/// built while EventKit said no. Either way what is carried is a title, a
/// time, a colour and the calendar it came from — never a note, never an
/// attendee.
struct CalendarSnapshot: Codable, Equatable {
    struct Event: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var startDate: Date
        var endDate: Date
        var isAllDay: Bool
        /// The calendar's own colour, `#RRGGBB`, so the dot beside an event
        /// matches the app the user set it in.
        var colorHex: String?
        /// The calendar it belongs to, so a design can leave out the ones its
        /// user unticked. Nil in a file from before the list could be filtered.
        var calendarId: String?
    }

    /// `WidgetSharedContainer.dayKey` of the first day these events cover.
    var dayKey: String
    var events: [Event]
    /// False when the user has not granted calendar access, so the widget can
    /// say so rather than showing an empty day.
    var hasAccess: Bool
    var generatedAt: Date
    /// How many days from `dayKey` the read covered. Nil in a file from the
    /// version that read today only.
    var dayCount: Int?

    static let fileName = "calendar.json"
    /// The longest span the Days menu offers; every read covers it, so
    /// changing the menu never waits on a fresh read.
    static let daysRead = 7
    /// A cap on what one read carries. Seven busy days is well under it, and
    /// nothing draws more rows than a Tall widget has room for.
    static let maxEvents = 120

    static func read() -> CalendarSnapshot? {
        guard let url = WidgetSharedContainer.url?.appendingPathComponent(fileName)
        else { return nil }
        return WidgetSharedContainer.decode(CalendarSnapshot.self, at: url)
    }

    /// Whether the read covers the day `date` falls on — a widget that was
    /// not refreshed for a week must not offer last week's meetings.
    func covers(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard let first = WidgetSharedContainer.date(fromDayKey: dayKey, calendar: calendar),
              let end = calendar.date(byAdding: .day, value: dayCount ?? 1, to: first)
        else { return false }
        return date >= first && date < end
    }

    /// The events on the day `date` falls on, or nil when the read does not
    /// cover that day.
    func events(on date: Date, calendar: Calendar = .current) -> [Event]? {
        guard covers(date, calendar: calendar) else { return nil }
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return CalendarAgenda.ordered(events.filter { $0.overlaps(start, end) })
    }
}

extension CalendarSnapshot.Event {
    /// Whether the event touches `[start, end)`. A multi-day event touches
    /// every day it spans, which is how it comes to be listed under each.
    func overlaps(_ start: Date, _ end: Date) -> Bool {
        startDate < end && endDate > start
    }
}

/// The event list a widget draws: the coming days grouped under a heading
/// each, today's finished events gone, and cut to the rows the widget has
/// room for. Pure, so "what does the widget say at 11:00" is a test
/// (EX-02 §5b, AC-32…AC-35).
enum CalendarAgenda {
    struct Section: Equatable, Identifiable {
        /// `WidgetSharedContainer.dayKey` of the day.
        var id: String
        var title: String
        var events: [CalendarSnapshot.Event]
        /// The day `sections` was asked about, not a later one.
        var isToday = false
        /// False when `fit` dropped the heading to make room.
        var showsTitle = true
    }

    /// What fits, and how many events were left out of it.
    struct Fitted: Equatable {
        var sections: [Section]
        var remaining: Int
    }

    /// The days from `now`'s through `days` of them, each with its events.
    ///
    /// - A day with nothing on is left out: a heading over nothing is a row
    ///   spent saying nothing.
    /// - Today's timed events that have ended are left out, judged at `now` —
    ///   which the timeline passes per entry, so a meeting drops off the list
    ///   when it ends rather than at the next reload.
    /// - Calendars in `hiddenCalendarIds` are left out; a calendar added
    ///   later is not in that set, so it shows.
    static func sections(
        events: [CalendarSnapshot.Event],
        at now: Date,
        days: Int,
        hiddenCalendarIds: Set<String> = [],
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [Section] {
        let visible = events.filter { event in
            guard let id = event.calendarId else { return true }
            return !hiddenCalendarIds.contains(id)
        }
        let today = calendar.startOfDay(for: now)
        return (0..<max(1, days)).compactMap { offset -> Section? in
            guard let start = calendar.date(byAdding: .day, value: offset, to: today),
                  let end = calendar.date(byAdding: .day, value: 1, to: start)
            else { return nil }
            let onDay = visible.filter { event in
                guard event.overlaps(start, end) else { return false }
                // Finished is a timed idea: an all-day entry is on all day.
                return event.isAllDay || event.endDate > now
            }
            guard !onDay.isEmpty else { return nil }
            return Section(
                id: WidgetSharedContainer.dayKey(for: start, calendar: calendar),
                title: title(forDayAt: offset, start: start, calendar: calendar, locale: locale),
                events: ordered(onDay),
                isToday: offset == 0
            )
        }
    }

    /// All-day entries first, then by start — the order Calendar lists a day in.
    static func ordered(_ events: [CalendarSnapshot.Event]) -> [CalendarSnapshot.Event] {
        events.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            return lhs.title < rhs.title
        }
    }

    /// `TODAY`, `TOMORROW`, then the weekday and date in the user's locale.
    static func title(
        forDayAt offset: Int,
        start: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        switch offset {
        case 0: return String(localized: "Today").uppercased(with: locale)
        case 1: return String(localized: "Tomorrow").uppercased(with: locale)
        default:
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
            return formatter.string(from: start).uppercased(with: locale)
        }
    }

    /// Cuts the list to `lines` rows, a heading and an event costing one each.
    ///
    /// When everything does not fit, the last row says `+N more` and N counts
    /// every event left out across the whole span — not only today's. A
    /// heading is never left as the last row with nothing under it. The
    /// TODAY heading is the first thing to give way (AC-34): the widget
    /// shows the date already, so the row goes to an event instead. A later
    /// day keeps its heading — without it its events would read as today's.
    static func fit(_ sections: [Section], lines: Int) -> Fitted {
        let total = sections.reduce(0) { $0 + $1.events.count }
        let needed = sections.reduce(0) { $0 + 1 + $1.events.count }
        guard needed > lines else { return Fitted(sections: sections, remaining: 0) }

        var budget = max(0, lines - 1)
        var kept: [Section] = []
        for section in sections {
            let heading = section.isToday && kept.isEmpty ? 0 : 1
            // A heading and at least one event under it, or nothing.
            guard budget >= heading + 1 else { break }
            let take = min(section.events.count, budget - heading)
            var cut = section
            cut.events = Array(section.events.prefix(take))
            cut.showsTitle = heading == 1
            kept.append(cut)
            budget -= heading + take
        }
        let shown = kept.reduce(0) { $0 + $1.events.count }
        return Fitted(sections: kept, remaining: total - shown)
    }

    /// The moments a list built at `now` stops being right on its own: each
    /// timed event's end, and the coming midnights. A timeline with an entry
    /// at each is how a finished meeting leaves and a new day starts without
    /// a reload (EX-02 §5, AC-37).
    static func changeDates(
        events: [CalendarSnapshot.Event],
        after now: Date,
        until end: Date,
        calendar: Calendar = .current
    ) -> [Date] {
        var dates = Set(events.filter { !$0.isAllDay && $0.endDate > now && $0.endDate <= end }.map(\.endDate))
        var midnight = calendar.startOfDay(for: now)
        while let next = calendar.date(byAdding: .day, value: 1, to: midnight), next <= end {
            dates.insert(next)
            midnight = next
        }
        return dates.sorted()
    }
}

/// The month grid the calendar widget draws: which day sits in which column,
/// with the leading blanks. Pure arithmetic, so the awkward cases (a month
/// starting on a Sunday, a week that starts on Monday, February) are unit
/// tests rather than a screenshot taken in one month of the year.
enum MonthGrid {
    struct Layout: Equatable {
        /// Localised one-letter weekday headers, in display order.
        var weekdaySymbols: [String]
        /// Day numbers in display order, with nil for the leading and
        /// trailing blanks that keep the columns square.
        var days: [Int?]
        /// Index into `days` of the day the grid is built for.
        var todayIndex: Int?
        var monthName: String
    }

    /// The grid for the month `date` falls in. The week starts on the day the
    /// region starts it on — assigning the locale to the calendar is what sets
    /// that — unless the user asked for Monday, which overrides it.
    static func layout(
        for date: Date,
        calendar: Calendar = .current,
        locale: Locale = .current,
        weekStartsOnMonday: Bool = false
    ) -> Layout {
        var calendar = calendar
        calendar.locale = locale
        if weekStartsOnMonday { calendar.firstWeekday = 2 }

        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let firstOfMonth = calendar.date(
            from: DateComponents(year: components.year, month: components.month, day: 1)
        ),
            let dayRange = calendar.range(of: .day, in: .month, for: firstOfMonth)
        else {
            return Layout(weekdaySymbols: [], days: [], todayIndex: nil, monthName: "")
        }

        // How many blanks before the 1st: the distance from the week's first
        // day to the weekday the month starts on.
        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7

        var days: [Int?] = Array(repeating: nil, count: leading)
        days.append(contentsOf: dayRange.map { Optional($0) })
        // Pad to whole weeks so the last row does not collapse.
        while days.count % 7 != 0 { days.append(nil) }

        let today = components.day
        let todayIndex = today.map { leading + $0 - 1 }

        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let rotated = Array(symbols[(calendar.firstWeekday - 1)...] + symbols[..<(calendar.firstWeekday - 1)])

        let monthFormatter = DateFormatter()
        monthFormatter.locale = locale
        monthFormatter.calendar = calendar
        monthFormatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")

        return Layout(
            weekdaySymbols: rotated,
            days: days,
            todayIndex: todayIndex,
            monthName: monthFormatter.string(from: date)
        )
    }
}

/// How an event's time reads on a widget: `09:30`, or `All day`.
enum CalendarFormat {
    static func timeString(
        for event: CalendarSnapshot.Event,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        if event.isAllDay { return "All day" }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: event.startDate)
    }

    /// The one event a Lock Screen strip has room for: the next one still to
    /// start, or the one running now, and an all-day entry only when nothing
    /// timed is left. Pure, so "what does the widget say at 09:31" is a test.
    static func nextEvent(
        in events: [CalendarSnapshot.Event],
        at date: Date
    ) -> CalendarSnapshot.Event? {
        let timed = events.filter { !$0.isAllDay }
        if let upcoming = timed
            .filter({ $0.endDate > date })
            .min(by: { $0.startDate < $1.startDate }) {
            return upcoming
        }
        return events.first { $0.isAllDay }
    }
}
