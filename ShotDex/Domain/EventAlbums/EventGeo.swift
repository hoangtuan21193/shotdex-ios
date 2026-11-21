import Foundation

/// Distances and local days for Event Albums. Kept tiny and pure so the
/// grouping rules can be tested on hand-built photos.
enum EventGeo {
    /// Great-circle distance in metres.
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_000.0
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180, dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    /// A day starts at 04:00 local time, so a photo at 01:30 after a party
    /// belongs to the party (FS-25.01 §2).
    static let dayStartHour = 4

    /// Local day of a moment, as `yyyy-MM-dd`, in the given time zone.
    ///
    /// Integer arithmetic, no Calendar: it runs once per photo on every regroup,
    /// and a Calendar per call cost ~0.3 s over 77k photos (AC-22).
    static func localDay(of date: Date, in timeZone: TimeZone) -> String {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down)) + timeZone.secondsFromGMT(for: date) - dayStartHour * 3600
        let days = seconds >= 0 ? seconds / 86_400 : (seconds - 86_399) / 86_400
        let (y, m, d) = civil(fromDays: days)
        return pad(y, 4) + "-" + pad(m, 2) + "-" + pad(d, 2)
    }

    /// Days since 1970-01-01 to a proleptic Gregorian date (H. Hinnant).
    static func civil(fromDays z0: Int) -> (Int, Int, Int) {
        let z = z0 + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
    }

    static func year(ofDay day: String) -> Int { Int(day.prefix(4)) ?? 0 }

    /// Whole days from one `yyyy-MM-dd` to another.
    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let da = dayDate(a), let db = dayDate(b) else { return .max }
        return Int((db.timeIntervalSince(da) / 86_400).rounded())
    }

    static func weekdayIsWorkday(_ day: String) -> Bool {
        guard let d = dayDate(day) else { return false }
        let weekday = utcCalendar.component(.weekday, from: d)
        return weekday >= 2 && weekday <= 6
    }

    static func dayDate(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return utcCalendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static let utcCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
}
