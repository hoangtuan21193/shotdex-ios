import Foundation

/// One clock hour of the capture time — the Library's time-of-day condition
/// that a Statistics Time of Day column opens (FS-18.04 §2, AC-57). Read in
/// the device's time zone, as the chart counts it (`CaptureCalendarSQL.hour`).
enum CaptureHour {
    /// "18:00–18:59": the chip and the condition summary. Always the 24-hour
    /// clock, as the chart's axis reads (0 · 6 · 12 · 18).
    static func rangeLabel(_ hour: Int) -> String {
        let clamped = min(max(hour, 0), 23)
        return String(format: "%02d:00–%02d:59", clamped, clamped)
    }
}
