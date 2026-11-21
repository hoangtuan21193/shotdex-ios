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
    static func localDay(of date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let shifted = date.addingTimeInterval(-Double(dayStartHour) * 3600)
        let c = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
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
