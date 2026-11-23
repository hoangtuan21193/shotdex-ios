import Foundation

/// One clock hour of the capture time — the Library's time-of-day condition
/// that a Statistics Time of Day column opens (FS-18.04 §2, AC-57), and the
/// smart-album Time of Day rule (`RuleField.hourOfDay`) it saves as. Read in
/// the device's time zone, as the chart counts it (`CaptureCalendarSQL.hour`).
enum CaptureHour {
    /// The 24 clock hours, the values of a Time of Day condition.
    static let allHours = Array(0..<24)

    /// `text` of a Time of Day rule → the hour, or nil for anything else.
    static func hour(_ text: String) -> Int? {
        Int(text).flatMap { allHours.contains($0) ? $0 : nil }
    }

    /// The condition for one hour, as `CaptureMonthOfYear.sql`.
    static func sql(_ hour: Int) -> (String, [Int]) { ("\(CaptureCalendarSQL.hour) = ?", [hour]) }

    /// "18:00–18:59": the chip and the condition summary. Always the 24-hour
    /// clock, as the chart's axis reads (0 · 6 · 12 · 18).
    static func rangeLabel(_ hour: Int) -> String {
        let clamped = min(max(hour, 0), 23)
        return String(format: "%02d:00–%02d:59", clamped, clamped)
    }
}
