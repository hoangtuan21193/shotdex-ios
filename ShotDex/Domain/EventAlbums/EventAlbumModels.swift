import Foundation

/// One photo as Event Albums sees it: when, where, and the few facts that
/// change how it counts (FS-25.01). Built from `photo_metadata` plus the
/// place-name cache; nothing here is written back.
struct EventPhoto: Equatable, Sendable {
    var id: String
    var date: Date
    var latitude: Double?
    var longitude: Double?
    /// Screenshots and screen recordings never make an event (FS-25.01 §1).
    var isScreenshot: Bool = false
    /// Burst frames taken a moment apart count once toward the threshold.
    var isBurst: Bool = false
    /// The looked-up town, or nil while the place has no name yet.
    var city: String?
    /// Region and country, the fallbacks for a name when there is no town.
    var region: String?
    var country: String?
    var countryCode: String?
    /// Time zone of the place, when the lookup gave one.
    var timeZone: TimeZone?

    var hasLocation: Bool { latitude != nil && longitude != nil }

    /// Best name for the place: town, then region, then country.
    var placeName: String? {
        [city, region, country].lazy.compactMap { $0 }.first { !$0.isEmpty }
    }
}

/// A place whose photos never go into an event — found from the library or
/// added by hand (FS-25.01 §4).
struct FrequentPlace: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable { case home, work, frequent, custom }

    var id: String
    var kind: Kind
    /// What the row shows. Custom places carry the name the person typed.
    var name: String
    var latitude: Double
    var longitude: Double
    var radiusMeters: Double
    /// Years the place counts in, inclusive. Nil = every year (custom places).
    var firstYear: Int?
    var lastYear: Int?
    var isEnabled: Bool = true
    /// Share of the shooting days, over its years, with a photo here (0…1).
    var shareOfDays: Double = 0
    /// Days with a photo here, over its years.
    var dayCount: Int = 0
    /// District or town of the centre, for the row's detail line.
    var areaName: String?

    func covers(year: Int) -> Bool {
        if let firstYear, year < firstYear { return false }
        if let lastYear, year > lastYear { return false }
        return true
    }
}

/// A day — or a run of days with Join Days in a Row — at one town with
/// enough photos to be worth an album (FS-25.01 §5).
struct EventCandidate: Equatable, Sendable, Identifiable {
    /// Start day plus town. Independent of the threshold, so changing the
    /// threshold never moves an album already made.
    var key: String
    /// Local start day, `yyyy-MM-dd`.
    var startDay: String
    var dayCount: Int
    var placeName: String?
    var assetIds: [String]
    var startDate: Date

    var id: String { key }
    var photoCount: Int { assetIds.count }
}

/// What a grouping pass produced: the events, and every photo that is not in one.
struct EventGrouping: Equatable, Sendable {
    var events: [EventCandidate]
    var unprocessedIds: [String]
}
