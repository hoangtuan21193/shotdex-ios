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
