import EventKit
import Foundation
import WidgetKit

/// Writes the coming week's events into the App Group, as the fallback for a
/// widget whose own EventKit read was refused (EX-02 §5, v3).
///
/// Access is never asked for on its own: the user grants it from the calendar
/// widget's settings section, and the month grid is arithmetic and needs
/// nothing at all. What crosses into the App Group is a title, a time and a
/// colour — never a calendar identifier, never a note, never an attendee.
@MainActor
final class CalendarSnapshotWriter {
    private let store = EKEventStore()

    /// Authorization as the app talks about it, so views never import EventKit.
    enum Access {
        case notDetermined
        case granted
        case denied
    }

    var access: Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .fullAccess, .authorized: .granted
        default: .denied
        }
    }

    /// Asks for access, and only from the settings button the user taps. iOS
    /// 17 splits calendar access in two and this is the read side.
    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    @discardableResult
    func write(now: Date = .now, calendar: Calendar = .current, force: Bool = false) async -> Bool {
        guard let container = WidgetSharedContainer.url else { return false }
        let settings = PhotoWidgetSettingsFile.read()
        let isNeeded = await InstalledWidgets.needsCalendarEvents(settings: settings)
        guard force || isNeeded else { return false }
        // Never prompts. Access is asked for in the calendar settings,
        // behind a button that says what it is for; until then the snapshot
        // says access is off and the widget says so.
        write(CalendarEventReader.snapshot(now: now, calendar: calendar, store: store), to: container)
        return true
    }

    private func write(_ snapshot: CalendarSnapshot, to container: URL) {
        try? WidgetSharedContainer.encode(
            snapshot,
            to: container.appendingPathComponent(CalendarSnapshot.fileName)
        )
        WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
    }
}

#if DEBUG
/// `-ShotDexSeedCalendar`: fills three simulator calendars — Work, Home,
/// Holidays — with fixed events relative to today, so the event widget can
/// be photographed on a simulator that has none (FS-08.05 §1b "sự kiện mẫu").
/// Needs calendar access already granted; never asks.
enum CalendarDemoSeed {
    static let launchArgument = "-ShotDexSeedCalendar"

    static func seedIfAsked(now: Date = .now) {
        guard ProcessInfo.processInfo.arguments.contains(launchArgument),
              CalendarEventReader.isAuthorized
        else { return }
        let store = EKEventStore()
        guard let source = store.sources.first(where: { $0.sourceType == .local })
            ?? store.defaultCalendarForNewEvents?.source
        else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)

        func ensure(_ title: String, _ color: CGColor) -> EKCalendar? {
            if let existing = store.calendars(for: .event).first(where: { $0.title == title }) {
                return existing
            }
            let created = EKCalendar(for: .event, eventStore: store)
            created.title = title
            created.cgColor = color
            created.source = source
            return (try? store.saveCalendar(created, commit: true)) == nil ? nil : created
        }
        guard let work = ensure("Work", CGColor(red: 0.25, green: 0.55, blue: 0.95, alpha: 1)),
              let home = ensure("Home", CGColor(red: 0.35, green: 0.8, blue: 0.4, alpha: 1)),
              let holidays = ensure("Holidays", CGColor(red: 0.9, green: 0.3, blue: 0.3, alpha: 1)),
              let end = calendar.date(byAdding: .day, value: 8, to: today)
        else { return }

        // Same events every run: the old ones go first.
        let old = store.events(matching: store.predicateForEvents(
            withStart: calendar.date(byAdding: .day, value: -1, to: today) ?? today,
            end: end, calendars: [work, home, holidays]
        ))
        for event in old { try? store.remove(event, span: .thisEvent, commit: false) }

        func add(_ title: String, _ target: EKCalendar, day: Int, hour: Int = 0, minute: Int = 0,
                 minutes: Int = 60, allDay: Bool = false) {
            guard let start = calendar.date(
                byAdding: DateComponents(day: day, hour: hour, minute: minute), to: today
            ) else { return }
            let event = EKEvent(eventStore: store)
            event.title = title
            event.calendar = target
            event.isAllDay = allDay
            event.startDate = start
            event.endDate = allDay
                ? (calendar.date(byAdding: .day, value: 1, to: start) ?? start)
                : start.addingTimeInterval(TimeInterval(minutes * 60))
            try? store.save(event, span: .thisEvent, commit: false)
        }
        add("Standup", work, day: 0, hour: 9, minute: 30, minutes: 30)
        add("Product shoot", work, day: 0, hour: 14)
        add("Send client selects", work, day: 0, hour: 17, minutes: 30)
        add("Edit wedding set", work, day: 0, hour: 20, minutes: 120)
        add("Lan's birthday", home, day: 1, allDay: true)
        add("Drive to Da Lat", home, day: 1, hour: 8, minutes: 240)
        add("Sunrise at the lake", home, day: 2, hour: 5, minute: 30, minutes: 90)
        add("Founding Day", holidays, day: 3, allDay: true)
        add("Gear check", work, day: 4, hour: 10)
        try? store.commit()
    }
}
#endif
