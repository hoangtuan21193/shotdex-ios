import CoreLocation
import Foundation
import WeatherKit
import WidgetKit

/// Fetches the weather for the widgets, when a weather widget is placed.
///
/// **WeatherKit**, since 2026-12-09: Open-Meteo's free tier is for
/// non-commercial use only, and ShotDex is sold. WeatherKit comes with the
/// paid membership (500,000 calls a month), so the budget is the reason for
/// the schedule: one call every three hours at most, for every widget at once
/// — the widgets read one shared file, they never fetch themselves. A build
/// without the capability gets an error back, and the widgets keep the last
/// reading until it is six hours old, then say "Weather out of date".
///
/// The coordinate is rounded to two decimals (about a kilometre) before it
/// leaves the app, so the request says roughly which town, never which
/// building.
@MainActor
struct WeatherSnapshotWriter {
    let location: WidgetLocationProvider

    /// A failed fetch is not retried on every return to the app.
    private static let retryAfterFailure: TimeInterval = 30 * 60
    private static let lastAttemptKey = "WeatherSnapshotWriter.lastFailedAttempt"

    /// Fetches and writes when a weather widget is placed and the last reading
    /// is due (`WeatherSnapshot.isDue`). Returns false when nothing was
    /// written, which is the normal case on most launches.
    @discardableResult
    func write(now: Date = .now, force: Bool = false, inBackground: Bool = false) async -> Bool {
        guard let container = WidgetSharedContainer.url else { return false }
        let isNeeded = await InstalledWidgets.needsWeather(
            settings: PhotoWidgetSettingsFile.read()
        )
        guard force || isNeeded else { return false }
        if !force {
            guard WeatherSnapshot.isDue(lastReading: WeatherSnapshot.read()?.updatedAt, now: now)
            else { return false }
            let failed = UserDefaults.standard.object(forKey: Self.lastAttemptKey) as? Date
            if let failed, now.timeIntervalSince(failed) < Self.retryAfterFailure { return false }
        }
        let fix = inBackground
            ? location.lastKnownLocation ?? Self.lastPlace
            : await location.currentLocation()
        guard let fix else { return false }
        let rounded = CLLocation(
            latitude: (fix.coordinate.latitude * 100).rounded() / 100,
            longitude: (fix.coordinate.longitude * 100).rounded() / 100
        )
        Self.lastPlace = rounded
        guard let reading = await Self.fetch(at: rounded) else {
            UserDefaults.standard.set(now, forKey: Self.lastAttemptKey)
            return false
        }
        UserDefaults.standard.removeObject(forKey: Self.lastAttemptKey)

        let place = await Self.placeName(for: rounded)
        let snapshot = WeatherSnapshot(
            temperatureCelsius: reading.temperature,
            highCelsius: reading.high,
            lowCelsius: reading.low,
            conditionCode: reading.code,
            placeName: place,
            isNight: reading.isNight,
            updatedAt: now
        )
        try? WidgetSharedContainer.encode(
            snapshot,
            to: container.appendingPathComponent(WeatherSnapshot.fileName)
        )
        WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
        return true
    }

    /// The rounded place of the last fetch, for a background refresh after a
    /// reboot, when the system holds no fix yet. Already rounded to about a
    /// kilometre, like everything that leaves the app.
    private static let lastPlaceKey = "WeatherSnapshotWriter.lastPlace"
    private static var lastPlace: CLLocation? {
        get {
            guard let pair = UserDefaults.standard.array(forKey: lastPlaceKey) as? [Double],
                  pair.count == 2 else { return nil }
            return CLLocation(latitude: pair[0], longitude: pair[1])
        }
        set {
            guard let newValue else { return }
            UserDefaults.standard.set(
                [newValue.coordinate.latitude, newValue.coordinate.longitude],
                forKey: lastPlaceKey
            )
        }
    }

    // MARK: Fetch

    struct Reading: Sendable {
        var temperature: Double
        var high: Double?
        var low: Double?
        var code: Int
        var isNight: Bool
    }

    private nonisolated static func fetch(at location: CLLocation) async -> Reading? {
        guard let (current, daily) = try? await WeatherService.shared.weather(
            for: location, including: .current, .daily
        ) else { return nil }
        let today = daily.forecast.first
        return Reading(
            temperature: current.temperature.converted(to: .celsius).value,
            high: today?.highTemperature.converted(to: .celsius).value,
            low: today?.lowTemperature.converted(to: .celsius).value,
            code: wmoCode(for: current.condition),
            isNight: !current.isDaylight
        )
    }

    /// WeatherKit's condition in the WMO vocabulary the snapshot already
    /// speaks, so the widget, its words and its symbols stay as they are.
    nonisolated static func wmoCode(for condition: WeatherCondition) -> Int {
        switch condition {
        case .clear, .hot, .frigid: 0
        case .mostlyClear, .breezy, .windy: 1
        case .partlyCloudy: 2
        case .cloudy, .mostlyCloudy: 3
        case .foggy, .haze, .smoky, .blowingDust: 45
        case .drizzle: 53
        case .freezingDrizzle: 56
        case .rain: 63
        case .heavyRain: 65
        case .freezingRain, .sleet, .wintryMix: 66
        case .flurries, .snow, .blowingSnow: 73
        case .heavySnow, .blizzard: 75
        case .sunShowers: 80
        case .sunFlurries: 85
        case .isolatedThunderstorms, .scatteredThunderstorms, .thunderstorms,
             .strongStorms, .tropicalStorm, .hurricane: 95
        case .hail: 96
        @unknown default: 3
        }
    }

    /// The town the reading is for. Best-effort: a failed lookup just means
    /// the widget shows the temperature without a place under it.
    private nonisolated static func placeName(for location: CLLocation) async -> String? {
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location)
        guard let placemark = placemarks?.first else { return nil }
        return placemark.locality ?? placemark.subAdministrativeArea ?? placemark.administrativeArea
    }
}
