import Foundation

/// Turns the library into events: days with enough photos at a town that is
/// not one of the person's usual places (FS-25.01 §3, §5, §6).
enum EventGrouper {
    struct Settings: Equatable, Sendable {
        /// Photos a town needs on one day to be an event. 2…50, default 8.
        var minimumPhotos: Int = 8
        /// Join events at the same town on consecutive days into one trip.
        var joinsDays: Bool = false
        static let range = 2...50
    }

    /// A photo with no location borrows one from a photo this close in time.
    static let borrowWindow: TimeInterval = 3 * 3600
    /// Small towns this close to the day's biggest event join it.
    static let joinDistance = 50_000.0
    /// Without a town name, photos this close together are one place.
    static let unnamedClusterRadius = 5_000.0
    /// Burst frames closer than this to the previous frame count once.
    static let burstGap: TimeInterval = 2

    private struct Placed {
        var photo: EventPhoto
        var latitude: Double
        var longitude: Double
        var day: String
        var placeKey: String
        var placeName: String?
    }

    static func group(
        _ photos: [EventPhoto],
        places: [FrequentPlace],
        settings: Settings,
        defaultTimeZone: TimeZone
    ) -> EventGrouping {
        var unprocessed: [String] = []
        var placed: [Placed] = []

        // 1. Location: own, or borrowed from the nearest photo in time, same day.
        let located = photos.filter(\.hasLocation).sorted { $0.date < $1.date }
        for photo in photos {
            if photo.isScreenshot { unprocessed.append(photo.id); continue }
            var source = photo
            if !photo.hasLocation {
                guard let neighbour = nearest(to: photo, in: located, defaultTimeZone: defaultTimeZone) else {
                    unprocessed.append(photo.id); continue
                }
                source = neighbour
            }
            guard let lat = source.latitude, let lon = source.longitude else { unprocessed.append(photo.id); continue }
            let zone = source.timeZone ?? photo.timeZone ?? defaultTimeZone
            let day = EventGeo.localDay(of: photo.date, in: zone)
            if places.skips(latitude: lat, longitude: lon, day: day) { unprocessed.append(photo.id); continue }
            let key = source.city.map { "\($0.lowercased())|\(source.countryCode ?? "")" }
            placed.append(Placed(photo: photo, latitude: lat, longitude: lon, day: day,
                                 placeKey: key ?? "", placeName: source.placeName))
        }

        // 2. Per day: split by town (or by 5 km clusters when unnamed).
        struct Group { var key: String; var name: String?; var day: String; var items: [Placed] }
        var groupsByDay: [String: [Group]] = [:]
        for (day, items) in Dictionary(grouping: placed, by: \.day) {
            var groups: [Group] = []
            for item in items.sorted(by: { $0.photo.date < $1.photo.date }) {
                if !item.placeKey.isEmpty, let i = groups.firstIndex(where: { $0.key == item.placeKey }) {
                    groups[i].items.append(item); continue
                }
                if item.placeKey.isEmpty, let i = groups.firstIndex(where: { g in
                    g.key.hasPrefix("~") && g.items.contains { EventGeo.distance($0.latitude, $0.longitude, item.latitude, item.longitude) <= unnamedClusterRadius }
                }) {
                    groups[i].items.append(item); continue
                }
                let key = item.placeKey.isEmpty
                    ? "~" + (PlaceCellKey.key(latitude: item.latitude, longitude: item.longitude) ?? "")
                    : item.placeKey
                groups.append(Group(key: key, name: item.placeName, day: day, items: [item]))
            }
            groupsByDay[day] = groups
        }

        // 3. Towns with enough photos are events; small towns join the day's biggest
        //    event when it is close, otherwise their photos stay unprocessed.
        var events: [Group] = []
        var leftovers: [String: [Group]] = [:]   // by place key, for joining days
        for day in groupsByDay.keys.sorted() {
            let groups = groupsByDay[day] ?? []
            var big = groups.filter { weight($0.items.map(\.photo)) >= settings.minimumPhotos }
                .sorted { $0.items.count > $1.items.count }
            for small in groups where weight(small.items.map(\.photo)) < settings.minimumPhotos {
                if let i = big.indices.first, close(small.items, big[i].items) {
                    big[i].items.append(contentsOf: small.items)
                } else {
                    leftovers[small.key, default: []].append(small)
                }
            }
            events.append(contentsOf: big)
        }

        // 4. Join Days in a Row: same town, consecutive days, at most one empty
        //    day between; days in between only need a photo there.
        if settings.joinsDays {
            var joined: [Group] = []
            for (_, sameTown) in Dictionary(grouping: events, by: \.key) {
                var runs: [Group] = []
                for event in sameTown.sorted(by: { $0.day < $1.day }) {
                    guard var last = runs.popLast() else { runs.append(event); continue }
                    let lastDay = last.items.map(\.day).max() ?? last.day
                    let between = (leftovers[event.key] ?? []).filter { $0.day > lastDay && $0.day < event.day }
                    let gap = EventGeo.daysBetween(lastDay, event.day) - 1
                    let emptyDays = gap - Set(between.map(\.day)).count
                    if gap >= 0, emptyDays <= 1 {
                        last.items.append(contentsOf: between.flatMap(\.items))
                        last.items.append(contentsOf: event.items)
                        leftovers[event.key]?.removeAll { $0.day > lastDay && $0.day < event.day }
                        runs.append(last)
                    } else {
                        runs.append(last); runs.append(event)
                    }
                }
                joined.append(contentsOf: runs)
            }
            events = joined
        }

        unprocessed.append(contentsOf: leftovers.values.flatMap { $0.flatMap { $0.items.map(\.photo.id) } })

        let candidates = events.map { group -> EventCandidate in
            let items = group.items.sorted { $0.photo.date < $1.photo.date }
            let days = Set(items.map(\.day))
            let lastDay = days.max() ?? group.day
            return EventCandidate(
                key: "\(group.day)|\(group.key)",
                startDay: group.day,
                dayCount: EventGeo.daysBetween(group.day, lastDay) + 1,
                placeName: group.name,
                assetIds: items.map(\.photo.id),
                startDate: items.first?.photo.date ?? .distantPast
            )
        }.sorted { ($0.startDay, $0.key) < ($1.startDay, $1.key) }

        return EventGrouping(events: candidates, unprocessedIds: unprocessed.sorted())
    }

    /// Photos that count toward the threshold: a burst counts once.
    static func weight(_ photos: [EventPhoto]) -> Int {
        var count = 0
        var lastBurst: Date?
        for photo in photos.sorted(by: { $0.date < $1.date }) {
            if photo.isBurst {
                if let last = lastBurst, photo.date.timeIntervalSince(last) <= burstGap {
                    lastBurst = photo.date; continue
                }
                lastBurst = photo.date
            } else {
                lastBurst = nil
            }
            count += 1
        }
        return count
    }

    private static func close(_ a: [Placed], _ b: [Placed]) -> Bool {
        guard let ca = centre(a), let cb = centre(b) else { return false }
        return EventGeo.distance(ca.0, ca.1, cb.0, cb.1) <= joinDistance
    }

    private static func centre(_ items: [Placed]) -> (Double, Double)? {
        guard !items.isEmpty else { return nil }
        let n = Double(items.count)
        return (items.map(\.latitude).reduce(0, +) / n, items.map(\.longitude).reduce(0, +) / n)
    }

    private static func nearest(to photo: EventPhoto, in located: [EventPhoto], defaultTimeZone: TimeZone) -> EventPhoto? {
        let candidates = located.filter { abs($0.date.timeIntervalSince(photo.date)) <= borrowWindow }
        guard let best = candidates.min(by: { abs($0.date.timeIntervalSince(photo.date)) < abs($1.date.timeIntervalSince(photo.date)) }) else { return nil }
        let zone = best.timeZone ?? defaultTimeZone
        guard EventGeo.localDay(of: best.date, in: zone) == EventGeo.localDay(of: photo.date, in: zone) else { return nil }
        return best
    }
}

/// Album titles (FS-25.01 §6): `2009-03-03 Dublin 024`.
enum EventAlbumNaming {
    static func title(startDay: String, placeName: String?, photoCount: Int) -> String {
        let count = String(format: photoCount >= 1000 ? "%d" : "%03d", photoCount)
        if let placeName, !placeName.isEmpty {
            return "\(startDay) \(placeName) \(count)"
        }
        return "\(startDay) \(count)"
    }

    static func title(for event: EventCandidate) -> String {
        title(startDay: event.startDay, placeName: event.placeName, photoCount: event.photoCount)
    }
}
