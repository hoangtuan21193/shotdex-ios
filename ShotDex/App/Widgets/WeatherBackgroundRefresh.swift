import BackgroundTasks
import Foundation

/// Keeps the widgets' weather fresh while the app is away (FS-08.04 EX-02):
/// an app-refresh task asked for three hours after the last reading, so a
/// user who does not open ShotDex for a day still sees today's weather
/// rather than "Weather out of date". iOS decides when the task really runs
/// — often later, sometimes not at all on a phone in Low Power Mode — so the
/// foreground refresh stays as it is.
///
/// Asked for only while a weather widget is placed: with none, the app is not
/// woken at all.
@MainActor
enum WeatherBackgroundRefresh {
    static let identifier = "com.hoangtuan.shotdex.weather.refresh"

    /// Must run before launch finishes (a BGTaskScheduler rule).
    static func register(location: WidgetLocationProvider) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                run(task, location: location)
            }
        }
    }

    /// Asks for the next refresh, three hours after the last reading (or
    /// now, when there is none or it is already due).
    static func schedule() {
        Task { @MainActor in
            let needed = await InstalledWidgets.needsWeather(settings: PhotoWidgetSettingsFile.read())
            guard needed else {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
                return
            }
            let request = BGAppRefreshTaskRequest(identifier: identifier)
            request.earliestBeginDate = nextBeginDate(lastReading: WeatherSnapshot.read()?.updatedAt, now: .now)
            try? BGTaskScheduler.shared.submit(request)
        }
    }

    /// Three hours after the last reading, never in the past.
    nonisolated static func nextBeginDate(lastReading: Date?, now: Date) -> Date {
        guard let lastReading else { return now }
        return max(now, lastReading.addingTimeInterval(WeatherSnapshot.refreshAfter))
    }

    private static func run(_ task: BGTask, location: WidgetLocationProvider) {
        let work = Task { @MainActor in
            await WeatherSnapshotWriter(location: location).write(inBackground: true)
            schedule()
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = {
            work.cancel()
        }
    }
}
