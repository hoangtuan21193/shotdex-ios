import Foundation
import Testing
@testable import ShotDex

/// FS-25.01 — frequent places, events, borrowed locations, names (AC-1…AC-11).
struct EventGroupingTests {
    static let utc = TimeZone(identifier: "UTC")!
    static let lisbon = TimeZone(identifier: "Europe/Lisbon")!

    // Dublin, Howth (~15 km), Galway, Kyoto, Sapa, Hoi An, Hanoi homes.
    static let dublin = (53.3498, -6.2603)
    static let howth = (53.3786, -6.0657)
    static let home = (21.0090, 105.8550)
    static let work = (21.0330, 105.7900)
    static let other = (21.0600, 105.8300)
    static let newHome = (10.7769, 106.7009)

    static func date(_ s: String, _ zone: TimeZone = utc) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: s)!
    }

    static func photos(
        _ count: Int, at place: (Double, Double)?, on day: String, hour: Int = 12, city: String? = nil,
        zone: TimeZone = utc, prefix: String = "p", screenshot: Bool = false, burst: Bool = false, secondsApart: TimeInterval = 60
    ) -> [EventPhoto] {
        let start = date(String(format: "%@ %02d:00", day, hour), zone)
        return (0..<count).map { i in
            EventPhoto(id: "\(prefix)-\(day)-\(hour)-\(i)", date: start.addingTimeInterval(Double(i) * secondsApart),
                       latitude: place?.0, longitude: place?.1, isScreenshot: screenshot, isBurst: burst,
                       city: city, countryCode: city == nil ? nil : "XX", timeZone: zone)
        }
    }

    static func days(in year: Int, count: Int, every step: Int = 1, from start: Int = 0) -> [String] {
        let first = EventGeo.dayDate("\(year)-01-01")!
        return (0..<count).map { i in
            let d = first.addingTimeInterval(Double(start + i * step) * 86_400)
            let c = Calendar(identifier: .gregorian).dateComponents(in: utc, from: d)
            return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        }
    }

    static func group(_ photos: [EventPhoto], places: [FrequentPlace] = [], minimum: Int = 8, joins: Bool = false) -> EventGrouping {
        EventGrouper.group(photos, places: places, settings: .init(minimumPhotos: minimum, joinsDays: joins), defaultTimeZone: utc)
    }

    // MARK: Frequent places

    @Test func homeAndWork() {
        // 2024: 200 shooting days. A on 120, B on 60 (55 weekdays), C on 15.
        let allDays = Self.days(in: 2024, count: 200)
        var photos: [EventPhoto] = []
        for day in allDays.prefix(120) { photos += Self.photos(1, at: Self.home, on: day, prefix: "a") }
        let weekdays = allDays.filter(EventGeo.weekdayIsWorkday)
        let weekend = allDays.filter { !EventGeo.weekdayIsWorkday($0) }
        for day in weekdays.prefix(55) + weekend.prefix(5) { photos += Self.photos(1, at: Self.work, on: day, hour: 10, prefix: "b") }
        // Shooting days without A/B photos keep the 200-day denominator.
        for day in allDays { photos += Self.photos(1, at: nil, on: day, hour: 21, prefix: "n") }
        for day in allDays.suffix(15) { photos += Self.photos(1, at: (21.2, 105.9), on: day, prefix: "c") }

        let places = FrequentPlaceFinder.find(in: photos, defaultTimeZone: Self.utc)
        #expect(places.count == 2)
        #expect(places.first?.kind == .home)
        #expect(abs((places.first?.latitude ?? 0) - Self.home.0) < 0.001)
        #expect(places.last?.kind == .work)
        #expect(places.first?.firstYear == 2024 && places.first?.lastYear == 2024)
    }

    @Test func movedHouse() {
        var photos: [EventPhoto] = []
        for year in 2005...2024 {
            let place = year <= 2014 ? Self.home : Self.newHome
            for day in Self.days(in: year, count: 100) { photos += Self.photos(1, at: place, on: day) }
        }
        let places = FrequentPlaceFinder.find(in: photos, defaultTimeZone: Self.utc)
        #expect(places.count == 2)
        #expect(places.allSatisfy { $0.kind == .home })
        let old = places.first { abs($0.latitude - Self.home.0) < 0.01 }
        #expect(old?.firstYear == 2005 && old?.lastYear == 2014)
        // A photo at the old home in 2020 is not skipped.
        #expect(!places.skips(latitude: Self.home.0, longitude: Self.home.1, day: "2020-05-01"))
        #expect(places.skips(latitude: Self.home.0, longitude: Self.home.1, day: "2010-05-01"))
    }

    // MARK: Events

    static let homePlace = FrequentPlace(id: "h", kind: .home, name: "Home", latitude: home.0, longitude: home.1,
                                         radiusMeters: 500, firstYear: nil, lastYear: nil)

    @Test func dayAwayIsEvent() {
        let photos = Self.photos(24, at: Self.dublin, on: "2009-03-03", city: "Dublin")
            + Self.photos(1, at: Self.home, on: "2009-03-03", hour: 20, prefix: "h")
        let result = Self.group(photos, places: [Self.homePlace])
        #expect(result.events.count == 1)
        #expect(EventAlbumNaming.title(for: result.events[0]) == "2009-03-03 Dublin 024")
        #expect(result.unprocessedIds == ["h-2009-03-03-20-0"])
    }

    @Test func belowThreshold() {
        let result = Self.group(Self.photos(7, at: (53.27, -9.05), on: "2009-05-16", city: "Galway"))
        #expect(result.events.isEmpty)
        #expect(result.unprocessedIds.count == 7)
    }

    @Test func smallTownJoinsDay() {
        let photos = Self.photos(20, at: Self.dublin, on: "2009-03-03", city: "Dublin")
            + Self.photos(3, at: Self.howth, on: "2009-03-03", hour: 16, city: "Howth", prefix: "w")
        let result = Self.group(photos)
        #expect(result.events.count == 1)
        #expect(EventAlbumNaming.title(for: result.events[0]) == "2009-03-03 Dublin 023")
    }

    @Test func dayStartsAtFour() {
        let lisbon = (38.7223, -9.1393)
        let evening = Self.photos(4, at: lisbon, on: "2009-07-24", hour: 23, city: "Lisbon", zone: Self.lisbon, prefix: "e")
        let night = Self.photos(6, at: lisbon, on: "2009-07-25", hour: 1, city: "Lisbon", zone: Self.lisbon, prefix: "n")
        let result = Self.group(evening + night)
        #expect(result.events.count == 1)
        #expect(result.events.first?.startDay == "2009-07-24")
        #expect(result.events.first?.photoCount == 10)
    }

    @Test func borrowsNearbyLocation() {
        let kyoto = (35.0116, 135.7681)
        let phone = Self.photos(1, at: kyoto, on: "2010-08-09", hour: 12, city: "Kyoto", prefix: "i")
            .map { var p = $0; p.date = p.date.addingTimeInterval(30 * 60); return p }   // 12:30
        let camera = Self.photos(12, at: nil, on: "2010-08-09", hour: 14, prefix: "c")
        let late = Self.photos(1, at: nil, on: "2010-08-09", hour: 22, prefix: "l")
        let result = Self.group(phone + camera + late)
        #expect(result.events.count == 1)
        #expect(EventAlbumNaming.title(for: result.events[0]) == "2010-08-09 Kyoto 013")
        #expect(result.unprocessedIds == ["l-2010-08-09-22-0"])
    }

    @Test func burstCountsOnce() {
        let sapa = (22.3364, 103.8438)
        let burst = Self.photos(30, at: sapa, on: "2010-02-14", hour: 10, city: "Sapa", burst: true, secondsApart: 0.1)
        let normal = Self.photos(3, at: sapa, on: "2010-02-14", hour: 15, city: "Sapa", prefix: "s")
        #expect(EventGrouper.weight(burst + normal) == 4)
        #expect(Self.group(burst + normal).events.isEmpty)
    }

    @Test func screenshotsNeverEvents() {
        let result = Self.group(Self.photos(15, at: (15.8801, 108.338), on: "2011-02-03", city: "Hoi An", screenshot: true))
        #expect(result.events.isEmpty)
        #expect(result.unprocessedIds.count == 15)
    }

    @Test func joinDays() {
        let lisbon = (38.7223, -9.1393)
        let photos = Self.photos(40, at: lisbon, on: "2009-07-24", city: "Lisbon", prefix: "a")
            + Self.photos(2, at: lisbon, on: "2009-07-25", city: "Lisbon", prefix: "b")
            + Self.photos(30, at: lisbon, on: "2009-07-27", city: "Lisbon", prefix: "c")
        let joined = Self.group(photos, joins: true)
        #expect(joined.events.count == 1)
        #expect(EventAlbumNaming.title(for: joined.events[0]) == "2009-07-24 Lisbon 072")
        #expect(joined.events[0].dayCount == 4)
        #expect(joined.unprocessedIds.isEmpty)

        let separate = Self.group(photos, joins: false)
        #expect(separate.events.map(\.startDay) == ["2009-07-24", "2009-07-27"])
        #expect(separate.unprocessedIds.count == 2)
    }

    // MARK: Names

    @Test func placeholderThenName() {
        #expect(EventAlbumNaming.title(startDay: "2009-03-03", placeName: nil, photoCount: 24) == "2009-03-03 024")
        #expect(EventAlbumNaming.title(startDay: "2009-03-03", placeName: "Dublin", photoCount: 24) == "2009-03-03 Dublin 024")
        #expect(EventAlbumNaming.title(startDay: "2009-03-03", placeName: "Dublin", photoCount: 1200) == "2009-03-03 Dublin 1200")
        // Unnamed photos still group, and get the date-only name.
        let result = Self.group(Self.photos(9, at: Self.dublin, on: "2009-03-03"))
        #expect(result.events.count == 1)
        #expect(EventAlbumNaming.title(for: result.events[0]) == "2009-03-03 009")
    }
}

/// FS-25.01 §6 — town names as the geocoder gives them.
struct EventCityNameTests {
    @Test func stripsContextAndDistrict() {
        #expect(EventAlbumStore.cityName("Dublin 1") == "Dublin")
        #expect(EventAlbumStore.cityName("Lisboa, Portugal") == "Lisboa")
        #expect(EventAlbumStore.cityName("Paris 8, France") == "Paris")
        #expect(EventAlbumStore.cityName("Kyoto") == "Kyoto")
        #expect(EventAlbumStore.cityName("") == nil)
    }
}

/// FS-25 AC-22 — a 77,000-photo library regroups fast enough for the count
/// line to follow the stepper. Pure grouping; the SQL read is done once on load.
struct EventAlbumsPerformanceTests {
    static func library(_ count: Int) -> [EventPhoto] {
        // 15 years, ~14 photos a day, most at home, a trip every ~3 weeks.
        let start = Date(timeIntervalSince1970: 1_230_768_000)   // 2009-01-01
        let home = (21.0090, 105.8550)
        var photos: [EventPhoto] = []
        photos.reserveCapacity(count)
        for i in 0..<count {
            let day = i / 14
            let away = day % 21 < 3
            let place = away ? (home.0 + Double(day % 50) * 0.7, home.1 + Double(day % 37) * 0.9) : home
            photos.append(EventPhoto(
                id: "p\(i)", date: start.addingTimeInterval(Double(day) * 86_400 + Double(i % 14) * 1_800 + 36_000),
                latitude: place.0, longitude: place.1, city: away ? "Town \(day % 50)" : "Hanoi", countryCode: "VN"
            ))
        }
        return photos
    }

    @Test func regroup77k() {
        let photos = Self.library(77_000)
        let places = FrequentPlaceFinder.find(in: photos, defaultTimeZone: EventGroupingTests.utc)
        let clock = ContinuousClock()
        var result = EventGrouping(events: [], unprocessedIds: [])
        let elapsed = clock.measure {
            result = EventGrouper.group(photos, places: places, settings: .init(minimumPhotos: 5), defaultTimeZone: EventGroupingTests.utc)
        }
        print("EventAlbums AC-22: regroup 77k took \(elapsed), \(result.events.count) events, \(places.count) places")
        #expect(!result.events.isEmpty)
        #expect(elapsed < .milliseconds(300))
    }

    @Test func findPlaces77k() {
        let photos = Self.library(77_000)
        let elapsed = ContinuousClock().measure {
            _ = FrequentPlaceFinder.find(in: photos, defaultTimeZone: EventGroupingTests.utc)
        }
        print("EventAlbums AC-22: frequent places 77k took \(elapsed)")
        #expect(elapsed < .seconds(3))
    }
}

/// The integer local-day maths agrees with Calendar (FS-25.01 §2).
struct EventLocalDayTests {
    @Test func matchesCalendar() {
        let zones = ["UTC", "Europe/Lisbon", "Asia/Tokyo", "America/Los_Angeles", "Asia/Kolkata"].compactMap(TimeZone.init(identifier:))
        var calendar = Calendar(identifier: .gregorian)
        for zone in zones {
            calendar.timeZone = zone
            for step in stride(from: -400_000_000.0, to: 2_000_000_000.0, by: 9_876_543.0) {
                let date = Date(timeIntervalSince1970: step)
                let c = calendar.dateComponents([.year, .month, .day], from: date.addingTimeInterval(-4 * 3600))
                let expected = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
                #expect(EventGeo.localDay(of: date, in: zone) == expected)
            }
        }
    }
}
