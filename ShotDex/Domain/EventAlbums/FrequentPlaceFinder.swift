import Foundation

/// Finds the places someone photographs most — home, work — so Event Albums
/// can leave them out (FS-25.01 §4).
///
/// Counted in *days*, not photos: a 500-photo shoot in the living room is one
/// day at home, and a place you only pass through on holiday is not a home
/// however many frames you took there. Counted per calendar year, so someone
/// who moved house gets two homes, each for its own years.
enum FrequentPlaceFinder {
    /// Cells closer than this to a cluster's centre join the cluster.
    static let clusterRadius = 300.0
    /// A cluster is frequent in a year with photos on at least this share of
    /// the year's shooting days…
    static let minimumShare = 0.10
    /// …and on at least this many days.
    static let minimumDays = 20
    /// Work is the runner-up when most of its days are Monday–Friday.
    static let workdayShare = 0.70
    /// Margin added to the cluster's own spread.
    static let radiusMargin = 200.0
    static let maximumPlaces = 5

    private struct Cell {
        var latitude: Double
        var longitude: Double
        var days: Set<String>
        var area: String?
    }

    private struct Cluster {
        var latitude: Double
        var longitude: Double
        var spread: Double = 0
        var days: Set<String> = []
        var area: String?
    }

    static func find(in photos: [EventPhoto], defaultTimeZone: TimeZone) -> [FrequentPlace] {
        // Days with any photo, per year — the denominator.
        var shootingDays: [Int: Set<String>] = [:]
        var cells: [String: Cell] = [:]
        for photo in photos where !photo.isScreenshot {
            let day = EventGeo.localDay(of: photo.date, in: photo.timeZone ?? defaultTimeZone)
            shootingDays[EventGeo.year(ofDay: day), default: []].insert(day)
            guard let lat = photo.latitude, let lon = photo.longitude,
                  let key = PlaceCellKey.key(latitude: lat, longitude: lon),
                  let centre = PlaceCellKey.center(latitude: lat, longitude: lon) else { continue }
            cells[key, default: Cell(latitude: centre.latitude, longitude: centre.longitude, days: [], area: nil)].days.insert(day)
            if cells[key]?.area == nil { cells[key]?.area = photo.city ?? photo.region }
        }

        // Greedy clustering: busiest cell first, then every cell near it.
        var clusters: [Cluster] = []
        for cell in cells.values.sorted(by: { ($0.days.count, $0.latitude) > ($1.days.count, $1.latitude) }) {
            if let index = clusters.firstIndex(where: {
                EventGeo.distance($0.latitude, $0.longitude, cell.latitude, cell.longitude) <= clusterRadius
            }) {
                let d = EventGeo.distance(clusters[index].latitude, clusters[index].longitude, cell.latitude, cell.longitude)
                clusters[index].spread = max(clusters[index].spread, d)
                clusters[index].days.formUnion(cell.days)
            } else {
                clusters.append(Cluster(latitude: cell.latitude, longitude: cell.longitude, days: cell.days, area: cell.area))
            }
        }

        // Qualifying years per cluster, joined into runs of consecutive years.
        struct Entry { var cluster: Int; var first: Int; var last: Int; var days: [String]; var yearDays: Int }
        var entries: [Entry] = []
        for (index, cluster) in clusters.enumerated() {
            let byYear = Dictionary(grouping: cluster.days, by: EventGeo.year(ofDay:))
            let years = byYear.keys.sorted().filter { year in
                let count = byYear[year]?.count ?? 0
                let total = shootingDays[year]?.count ?? 0
                return count >= minimumDays && Double(count) >= minimumShare * Double(total)
            }
            var run: [Int] = []
            func flush() {
                guard let first = run.first, let last = run.last else { return }
                let days = run.flatMap { byYear[$0] ?? [] }
                let yearDays = run.reduce(0) { $0 + (shootingDays[$1]?.count ?? 0) }
                entries.append(Entry(cluster: index, first: first, last: last, days: days, yearDays: yearDays))
                run = []
            }
            for year in years {
                if let last = run.last, year != last + 1 { flush() }
                run.append(year)
            }
            flush()
        }

        // Rank of each cluster within each year, for the Home / Work names.
        func rank(of cluster: Int, in year: Int) -> Int {
            let counts = entries.filter { $0.first <= year && year <= $0.last }
                .map { e in (e.cluster, e.days.filter { EventGeo.year(ofDay: $0) == year }.count) }
                .sorted { $0.1 > $1.1 }
            return counts.firstIndex { $0.0 == cluster } ?? .max
        }

        let places = entries.map { entry -> FrequentPlace in
            let cluster = clusters[entry.cluster]
            let years = Array(entry.first...entry.last)
            let topYears = years.filter { rank(of: entry.cluster, in: $0) == 0 }.count
            let secondYears = years.filter { rank(of: entry.cluster, in: $0) == 1 }.count
            let workdays = entry.days.filter(EventGeo.weekdayIsWorkday).count
            let kind: FrequentPlace.Kind
            if topYears * 2 > years.count {
                kind = .home
            } else if secondYears * 2 > years.count, Double(workdays) >= workdayShare * Double(entry.days.count) {
                kind = .work
            } else {
                kind = .frequent
            }
            return FrequentPlace(
                id: "auto-\(PlaceCellKey.key(latitude: cluster.latitude, longitude: cluster.longitude) ?? "")-\(entry.first)",
                kind: kind,
                name: kind.defaultName,
                latitude: cluster.latitude,
                longitude: cluster.longitude,
                radiusMeters: cluster.spread + radiusMargin,
                firstYear: entry.first,
                lastYear: entry.last,
                shareOfDays: entry.yearDays == 0 ? 0 : Double(entry.days.count) / Double(entry.yearDays),
                dayCount: entry.days.count,
                areaName: cluster.area
            )
        }
        return Array(places.sorted { ($0.dayCount, $0.id) > ($1.dayCount, $1.id) }.prefix(maximumPlaces))
    }
}

extension FrequentPlace.Kind {
    var defaultName: String {
        switch self {
        case .home: String(localized: "Home", comment: "Event Albums: the place found as where the person lives")
        case .work: String(localized: "Work", comment: "Event Albums: the place found as where the person works")
        case .frequent: String(localized: "Frequent Place", comment: "Event Albums: another place the person photographs often")
        case .custom: String(localized: "Place", comment: "Event Albums: a place the person added")
        }
    }
}

extension Array where Element == FrequentPlace {
    /// Whether a photo taken here, on this local day, is left out of events.
    func skips(latitude: Double, longitude: Double, day: String) -> Bool {
        let year = EventGeo.year(ofDay: day)
        return contains { place in
            place.isEnabled && place.covers(year: year)
                && EventGeo.distance(place.latitude, place.longitude, latitude, longitude) <= place.radiusMeters
        }
    }
}
