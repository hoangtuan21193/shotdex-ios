import EventKit
import Foundation

/// Reads the coming week's events out of EventKit, for the widget and for the
/// app's fallback file alike.
///
/// The widget calls this itself when it builds a timeline (EX-02 §5, v3): the
/// extension runs under the app's calendar permission, so an event added in
/// Calendar reaches the Home Screen at the next timeline without ShotDex
/// being opened. It **never asks** for access — the app's Settings button is
/// the only place that does — and it holds no store between reads.
enum CalendarEventReader {
    static var isAuthorized: Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized: true
        default: false
        }
    }

    /// Every calendar the user has events in, for the Calendars list in
    /// Settings: id, title, colour.
    static func calendars(store: EKEventStore = EKEventStore()) -> [(id: String, title: String, colorHex: String)] {
        guard isAuthorized else { return [] }
        return store.calendars(for: .event)
            .map { ($0.calendarIdentifier, $0.title, hex(from: $0.cgColor)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The read, or a snapshot that says access is off. Nil never: the caller
    /// always has an answer to draw.
    static func snapshot(
        now: Date = .now,
        calendar: Calendar = .current,
        store: EKEventStore? = nil
    ) -> CalendarSnapshot {
        let dayKey = WidgetSharedContainer.dayKey(for: now, calendar: calendar)
        guard isAuthorized else {
            return CalendarSnapshot(
                dayKey: dayKey, events: [], hasAccess: false,
                generatedAt: now, dayCount: CalendarSnapshot.daysRead
            )
        }
        let store = store ?? EKEventStore()
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: CalendarSnapshot.daysRead, to: start) else {
            return CalendarSnapshot(dayKey: dayKey, events: [], hasAccess: true, generatedAt: now, dayCount: 0)
        }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(CalendarSnapshot.maxEvents)
            .map { event in
                CalendarSnapshot.Event(
                    // A recurring event shares one identifier across its
                    // occurrences; the start keeps each one its own row.
                    id: "\(event.eventIdentifier ?? UUID().uuidString)@\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? String(localized: "Event"),
                    startDate: event.startDate,
                    endDate: event.endDate,
                    isAllDay: event.isAllDay,
                    colorHex: hex(from: event.calendar.cgColor),
                    calendarId: event.calendar.calendarIdentifier
                )
            }
        return CalendarSnapshot(
            dayKey: dayKey,
            events: Array(events),
            hasAccess: true,
            generatedAt: now,
            dayCount: CalendarSnapshot.daysRead
        )
    }

    /// A calendar's colour as the hex the snapshot carries. sRGB components,
    /// because that is what both processes draw in.
    static func hex(from color: CGColor?) -> String {
        guard let color,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: space, intent: .defaultIntent, options: nil),
              let components = converted.components, components.count >= 3
        else { return WidgetTextColor.fallbackHex }
        let values = components.prefix(3).map { Int((max(0, min(1, $0)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", values[0], values[1], values[2])
    }
}
