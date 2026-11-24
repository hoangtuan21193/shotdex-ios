import Foundation
import Testing
@testable import ShotDex

/// Go to Date… (FS-21.01b §5, plan task 40, AC-55): which photo a day lands on.
struct GoToDateTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    /// The Library runs oldest → newest: the day's first photo in that order.
    @Test func landsOnTheDaysFirstPhoto() {
        let dates: [Date?] = [date(9, 1), date(9, 28, hour: 8), date(9, 28, hour: 18), date(10, 2)]
        #expect(GoToDate.index(of: date(9, 28, hour: 0), in: dates, calendar: calendar) == 1)
    }

    @Test func worksNewestFirstToo() {
        let dates: [Date?] = [date(10, 2), date(9, 28, hour: 18), date(9, 28, hour: 8), date(9, 1)]
        #expect(GoToDate.index(of: date(9, 28), in: dates, calendar: calendar) == 1)
    }

    /// A day with no photo: the nearest one in time, measured to the day's edges.
    @Test func aDayWithoutPhotosLandsOnTheNearest() {
        let dates: [Date?] = [date(9, 1), date(9, 9, hour: 23), date(9, 12, hour: 9)]
        #expect(GoToDate.index(of: date(9, 10), in: dates, calendar: calendar) == 1)
        #expect(GoToDate.index(of: date(9, 11), in: dates, calendar: calendar) == 2)
        #expect(GoToDate.index(of: date(12, 25), in: dates, calendar: calendar) == 2)
        #expect(GoToDate.index(of: date(1, 2), in: dates, calendar: calendar) == 0)
    }

    @Test func undatedPhotosAreSkipped() {
        #expect(GoToDate.index(of: date(9, 1), in: [nil, nil], calendar: calendar) == nil)
        #expect(GoToDate.index(of: date(9, 1), in: [nil, date(8, 1)], calendar: calendar) == 1)
    }

    @Test func pickerRangeIsOldestToNewest() {
        let dates: [Date?] = [date(9, 28), nil, date(1, 3), date(11, 2)]
        #expect(GoToDate.range(of: dates) == date(1, 3)...date(11, 2))
        #expect(GoToDate.range(of: [nil]) == nil)
    }
}
