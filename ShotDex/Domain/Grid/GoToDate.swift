import Foundation

/// Go to Date… (FS-21.01b §5, plan task 40; the Mac's Go › Go to Date…):
/// which photo of the grid a chosen day lands on. Pure: the grid's dates in
/// its own order, either direction.
enum GoToDate {
    /// The first photo of `day` in the grid's order; a day with no photo
    /// lands on the photo taken nearest to it (the earlier one on a tie).
    /// Nil only when no photo has a date.
    static func index(of day: Date, in creationDates: [Date?], calendar: Calendar = .current) -> Int? {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        if let first = creationDates.firstIndex(where: { $0.map { $0 >= start && $0 < end } ?? false }) {
            return first
        }
        var best: (index: Int, distance: TimeInterval, date: Date)?
        for (index, date) in creationDates.enumerated() {
            guard let date else { continue }
            // The distance to the day, not to its midnight: a photo at 23:00
            // the day before is nearer than one at 09:00 the day after.
            let distance = date < start ? start.timeIntervalSince(date) : date.timeIntervalSince(end)
            if let current = best {
                if distance < current.distance || (distance == current.distance && date < current.date) {
                    best = (index, distance, date)
                }
            } else {
                best = (index, distance, date)
            }
        }
        return best?.index
    }

    /// The days the picker offers: the oldest photo's to the newest's.
    static func range(of creationDates: [Date?]) -> ClosedRange<Date>? {
        var lowest: Date?, highest: Date?
        for case let date? in creationDates {
            if lowest.map({ date < $0 }) ?? true { lowest = date }
            if highest.map({ date > $0 }) ?? true { highest = date }
        }
        guard let lowest, let highest else { return nil }
        return lowest...highest
    }
}
