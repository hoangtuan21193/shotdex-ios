import Foundation
import Testing
@testable import ShotDex

/// The event list a widget draws (EX-02 §5b): grouped by day, finished events
/// gone, hidden calendars left out, cut to the rows the widget has.
struct CalendarAgendaTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return calendar
    }

    private let locale = Locale(identifier: "en_US")

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func event(
        _ id: String,
        from start: Date,
        to end: Date,
        allDay: Bool = false,
        calendarId: String? = "work"
    ) -> CalendarSnapshot.Event {
        CalendarSnapshot.Event(
            id: id, title: id, startDate: start, endDate: end,
            isAllDay: allDay, colorHex: nil, calendarId: calendarId
        )
    }

    private func sections(
        _ events: [CalendarSnapshot.Event],
        at now: Date,
        days: Int,
        hidden: Set<String> = []
    ) -> [CalendarAgenda.Section] {
        CalendarAgenda.sections(
            events: events, at: now, days: days, hiddenCalendarIds: hidden,
            calendar: calendar, locale: locale
        )
    }

    /// AC-32: at 11:00, the 09:30 meeting is over and gone; tomorrow's
    /// all-day entry leads its day.
    @Test func finishedEventsLeaveAndTomorrowFollows() {
        let events = [
            event("standup", from: date(10, 9, 30), to: date(10, 10)),
            event("review", from: date(10, 14), to: date(10, 15)),
            event("drive", from: date(11, 8), to: date(11, 9)),
            event("birthday", from: date(11, 0), to: date(12, 0), allDay: true),
        ]
        let result = sections(events, at: date(10, 11), days: 2)
        #expect(result.map(\.title) == ["TODAY", "TOMORROW"])
        #expect(result[0].events.map(\.id) == ["review"])
        #expect(result[1].events.map(\.id) == ["birthday", "drive"])
    }

    /// AC-33: an empty day has no heading; the next day follows straight on.
    @Test func anEmptyDayIsLeftOut() {
        let events = [
            event("a", from: date(10, 14), to: date(10, 15)),
            event("b", from: date(11, 14), to: date(11, 15)),
            event("d", from: date(13, 14), to: date(13, 15)),
        ]
        let result = sections(events, at: date(10, 11), days: 7)
        #expect(result.count == 3)
        #expect(result[2].id == WidgetSharedContainer.dayKey(for: date(13, 0), calendar: calendar))
        #expect(result[2].title == "SUN, DEC 13")
    }

    /// AC-34: nine events and room for four rows — a heading, two events and
    /// the count, which counts every event left out.
    @Test func whatDoesNotFitIsCountedInTheLastRow() {
        let events = (0..<9).map { index in
            event("e\(index)", from: date(10, 12 + index / 2, (index % 2) * 30), to: date(10, 13 + index / 2))
        }
        let fitted = CalendarAgenda.fit(sections(events, at: date(10, 11), days: 1), lines: 3)
        #expect(fitted.sections.count == 1)
        #expect(fitted.sections[0].events.count == 2)
        #expect(fitted.sections[0].showsTitle == false)
        #expect(fitted.remaining == 7)
    }

    /// AC-34: the TODAY heading is what gives way when the list is cut — the
    /// widget already shows the date. A later day keeps its heading, and so
    /// does a list that fits.
    @Test func onlyTodaysHeadingGivesWayWhenTheListIsCut() {
        let today = [event("a", from: date(10, 14), to: date(10, 15)), event("b", from: date(10, 16), to: date(10, 17))]
        let fits = CalendarAgenda.fit(sections(today, at: date(10, 11), days: 1), lines: 3)
        #expect(fits.sections[0].showsTitle)
        #expect(fits.remaining == 0)

        let tomorrow = (0..<5).map { event("t\($0)", from: date(11, 10 + $0), to: date(11, 11 + $0)) }
        let later = CalendarAgenda.fit(sections(tomorrow, at: date(10, 11), days: 2), lines: 3)
        #expect(later.sections[0].showsTitle)
        #expect(later.sections[0].events.count == 1)
        #expect(later.remaining == 4)
    }

    /// The count spans the days, and a heading never ends the list alone.
    @Test func theCountSpansDaysAndNoHeadingIsLeftEmpty() {
        let events = [
            event("a", from: date(10, 14), to: date(10, 15)),
            event("b", from: date(10, 16), to: date(10, 17)),
            event("c", from: date(11, 14), to: date(11, 15)),
        ]
        let all = sections(events, at: date(10, 11), days: 2)
        #expect(CalendarAgenda.fit(all, lines: 5).remaining == 0)
        let fitted = CalendarAgenda.fit(all, lines: 4)
        #expect(fitted.sections.count == 1)
        #expect(fitted.sections[0].events.map(\.id) == ["a", "b"])
        #expect(fitted.remaining == 1)
    }

    /// AC-35: a hidden calendar's events are gone; a calendar added later is
    /// not in the hidden set, so it shows.
    @Test func hiddenCalendarsAreLeftOutAndNewOnesShow() {
        let events = [
            event("holiday", from: date(10, 0), to: date(11, 0), allDay: true, calendarId: "holidays"),
            event("trip", from: date(10, 14), to: date(10, 15), calendarId: "trips"),
            event("shoot", from: date(10, 16), to: date(10, 17), calendarId: "work"),
        ]
        let result = sections(events, at: date(10, 11), days: 1, hidden: ["holidays"])
        #expect(result[0].events.map(\.id) == ["trip", "shoot"])
    }

    /// A multi-day event is listed under each day it spans.
    @Test func aMultiDayEventIsListedUnderEachDay() {
        let trip = event("trip", from: date(10, 0), to: date(13, 0), allDay: true)
        let result = sections([trip], at: date(10, 11), days: 7)
        #expect(result.count == 3)
    }

    /// AC-37: a timeline built at 23:59 has an entry at midnight, and the list
    /// at that entry starts with the new day's TODAY.
    @Test func midnightIsAnEntryAndStartsANewToday() {
        let late = event("late", from: date(10, 22), to: date(10, 23, 30))
        let morning = event("morning", from: date(11, 9), to: date(11, 10))
        let now = date(10, 23, 59)
        let changes = CalendarAgenda.changeDates(
            events: [late, morning], after: now, until: date(11, 0, 59), calendar: calendar
        )
        #expect(changes == [date(11, 0)])
        let result = sections([late, morning], at: date(11, 0), days: 1)
        #expect(result.map(\.title) == ["TODAY"])
        #expect(result[0].events.map(\.id) == ["morning"])
    }

    /// Each timed event's end is an entry, so it leaves at the minute it ends.
    @Test func everyEventEndIsAnEntry() {
        let a = event("a", from: date(10, 9), to: date(10, 9, 45))
        let b = event("b", from: date(10, 9, 30), to: date(10, 10, 15))
        let changes = CalendarAgenda.changeDates(
            events: [a, b], after: date(10, 9, 10), until: date(10, 10, 0), calendar: calendar
        )
        #expect(changes == [date(10, 9, 45)])
    }

    /// A stored day count outside the menu rounds up to the next choice.
    @Test func dayCountsRoundUpToAChoice() {
        #expect(PhotoWidgetSettings.nearestCalendarDays(2) == 2)
        #expect(PhotoWidgetSettings.nearestCalendarDays(5) == 7)
        #expect(PhotoWidgetSettings.nearestCalendarDays(30) == 7)
        #expect(PhotoWidgetSettings.nearestCalendarDays(0) == 1)
    }
}
