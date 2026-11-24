import Foundation
import Testing
@testable import ShotDex

struct PhotoGridSectionBuilderTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func emptyInput() {
        #expect(PhotoGridSectionBuilder.sections(creationDates: [], granularity: .day, calendar: calendar).isEmpty)
    }

    @Test func singlePhoto() {
        let sections = PhotoGridSectionBuilder.sections(
            creationDates: [date(2026, 7, 19)],
            granularity: .day,
            calendar: calendar
        )
        #expect(sections.count == 1)
        #expect(sections[0].range == 0..<1)
        #expect(sections[0].kind == .date(calendar.startOfDay(for: date(2026, 7, 19))))
    }

    @Test func groupsConsecutiveDaysNewestFirst() {
        let dates = [
            date(2026, 7, 19, hour: 20), date(2026, 7, 19, hour: 8),
            date(2026, 7, 18),
            date(2026, 7, 15), date(2026, 7, 15), date(2026, 7, 15),
        ]
        let sections = PhotoGridSectionBuilder.sections(creationDates: dates, granularity: .day, calendar: calendar)
        #expect(sections.map(\.range) == [0..<2, 2..<3, 3..<6])
    }

    @Test func groupsOldestFirstToo() {
        let dates = [date(2026, 7, 15), date(2026, 7, 18), date(2026, 7, 18), date(2026, 7, 19)]
        let sections = PhotoGridSectionBuilder.sections(creationDates: dates, granularity: .day, calendar: calendar)
        #expect(sections.map(\.range) == [0..<1, 1..<3, 3..<4])
    }

    @Test func monthGranularityMergesDays() {
        let dates = [
            date(2026, 7, 19), date(2026, 7, 3),
            date(2026, 6, 30), date(2026, 6, 1),
        ]
        let sections = PhotoGridSectionBuilder.sections(creationDates: dates, granularity: .month, calendar: calendar)
        #expect(sections.count == 2)
        #expect(sections.map(\.range) == [0..<2, 2..<4])
        #expect(sections[0].kind == .date(date(2026, 7, 1, hour: 0)))
    }

    @Test func yearBoundary() {
        let dates = [date(2027, 1, 1), date(2026, 12, 31)]
        let sections = PhotoGridSectionBuilder.sections(creationDates: dates, granularity: .month, calendar: calendar)
        #expect(sections.count == 2)
    }

    @Test func nilDatesFormOneTrailingUndatedSection() {
        let dates: [Date?] = [date(2026, 7, 19), date(2026, 7, 18), nil, nil]
        let sections = PhotoGridSectionBuilder.sections(creationDates: dates, granularity: .day, calendar: calendar)
        #expect(sections.count == 3)
        #expect(sections.last?.kind == .undated)
        #expect(sections.last?.range == 2..<4)
        #expect(sections.last?.id == "undated")
    }

    @Test func sectionIdsAreStableAndUnique() {
        let dates = [date(2026, 7, 19), date(2026, 7, 18), nil]
        let sections = PhotoGridSectionBuilder.sections(creationDates: dates, granularity: .day, calendar: calendar)
        #expect(Set(sections.map(\.id)).count == sections.count)
    }

    // MARK: The iPad frame's day rows (FS-21.02 §1, AC-50)

    private let enUS = Locale(identifier: "en_US")

    @Test func frameDayRowsCarryDatePlaceAndCount() {
        let dates = [date(2026, 9, 27, hour: 9), date(2026, 9, 28, hour: 8), date(2026, 9, 28, hour: 10), date(2026, 9, 28, hour: 18)]
        let places = [calendar.startOfDay(for: date(2026, 9, 28)): "Kyoto", calendar.startOfDay(for: date(2026, 9, 27)): "Nara"]
        let sections = FrameDayHeaders.sections(
            creationDates: dates, isVideo: [false, false, true, false], granularity: .day, places: places,
            calendar: calendar, now: date(2026, 11, 24), locale: enUS
        )
        #expect(sections.map(\.range) == [0..<1, 1..<4])
        #expect(sections[1].title == "Monday, September 28")
        #expect(sections[1].detail == "Kyoto")
        #expect(sections[1].count == "2 photos · 1 video")
        #expect(sections[0].title == "Sunday, September 27")
        #expect(sections[0].count == "1 photo")
    }

    @Test func frameDayRowsNameTheYearOfAnEarlierYear() {
        #expect(FrameDayHeaders.title(date(2025, 9, 28), granularity: .day, calendar: calendar, now: date(2026, 11, 24), locale: enUS)
                == "Sunday, September 28, 2025")
    }

    /// The stored density's granularity: months and years carry no place.
    @Test func frameRowsAtMonthsHaveNoPlace() {
        let dates = [date(2026, 9, 1), date(2026, 9, 28), date(2026, 10, 2)]
        let sections = FrameDayHeaders.sections(
            creationDates: dates, isVideo: [], granularity: .month,
            places: [calendar.startOfDay(for: date(2026, 9, 1)): "Kyoto"], calendar: calendar, locale: enUS
        )
        #expect(sections.map(\.title) == ["September 2026", "October 2026"])
        #expect(sections.allSatisfy { $0.detail == nil })
        #expect(sections[0].count == "2 photos")
    }

    @Test func undatedPhotosGetANoDateRow() {
        let sections = FrameDayHeaders.sections(creationDates: [date(2026, 9, 28), nil, nil], isVideo: [], granularity: .day,
                                                places: [:], calendar: calendar, locale: enUS)
        #expect(sections.last?.range == 1..<3)
        #expect(sections.last?.count == "2 photos")
    }

    @Test func topPlaceIsTheDaysMostCommonTown() {
        let rows = [(date(2026, 9, 28, hour: 8), "Uji"), (date(2026, 9, 28, hour: 9), "Kyoto"), (date(2026, 9, 28, hour: 20), "Kyoto"),
                    (date(2026, 9, 27), "Nara"), (date(2026, 9, 26), "Osaka"), (date(2026, 9, 26), "Kobe")]
        let places = FrameDayHeaders.topPlaces(rows.map { (date: $0.0, place: $0.1) }, calendar: calendar)
        #expect(places[calendar.startOfDay(for: date(2026, 9, 28))] == "Kyoto")
        #expect(places[calendar.startOfDay(for: date(2026, 9, 27))] == "Nara")
        // A tie goes to the name first in order.
        #expect(places[calendar.startOfDay(for: date(2026, 9, 26))] == "Kobe")
    }

    /// The frame's rows scroll with their photos and stand 48pt; the capsules pin at 32.
    @Test func dayHeaderModeShape() {
        let mode = PhotoGridSectionMode.dayHeaders([PhotoGridCustomSection(range: 0..<1, title: "x", count: "1 photo")])
        #expect(mode.hasHeaders)
        #expect(!mode.pinsHeaders)
        #expect(mode.headerHeight == 48)
        #expect(mode.customSections.count == 1)
        #expect(PhotoGridSectionMode.dates.pinsHeaders)
        #expect(PhotoGridSectionMode.custom([]).headerHeight == 32)
    }
}

