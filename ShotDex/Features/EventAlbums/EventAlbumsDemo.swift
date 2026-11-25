#if DEBUG && os(iOS)
import Foundation

/// `-ShotDexDemoEvents [first|return]`: Event Albums over an in-memory library
/// of GPS'd days (Hanoi home and work, trips to Dublin, Lisbon, Kyoto…) and
/// an in-memory stand-in for Photos — what the board comparison
/// (`IP_EventAlbums`, `…Writing`, `…Done`, `…Return`) runs on. The simulator
/// library has no new events, and a run must never write albums to Photos:
/// with this flag nothing reaches PhotoKit, Create included, and the
/// Utilities "N New" badge is left alone.
///
/// `return` (board `IP_EventAlbumsReturn`): the albums up to 2012 are made
/// already, three events from November 2026 wait.
enum EventAlbumsDemo {
    static let argument = "-ShotDexDemoEvents"

    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains(argument) }

    static var isReturn: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument), index + 1 < arguments.count else { return false }
        return arguments[index + 1] == "return"
    }

    /// The model on the demo library, or nil when the flag is off.
    @MainActor
    static func model() async -> EventAlbumsModel? {
        guard isOn, let database = try? AppDatabase.makeEmpty() else { return nil }
        let returning = isReturn
        try? MetadataStore(database: database).saveBatch(rows(includesNewTrips: returning), cursorAssetId: nil)
        try? await database.writer.write { db in
            for (prefix, place) in placeNames {
                try db.execute(sql: """
                    UPDATE photo_metadata SET placeLocality = ?, placeCountry = ?, placeCountryCode = ?, placeResolvedAt = 1
                    WHERE assetId LIKE ?
                    """, arguments: [place.city, place.country, place.code, prefix + "-%"])
            }
        }
        let photos = DemoEventAlbumPhotos()
        if returning {
            // Made once, the way a first Create would have: everything up to 2012.
            let store = EventAlbumStore(database: database)
            let writer = EventAlbumWriter(store: store, photos: photos)
            if let all = try? store.photos() {
                let places = FrequentPlaceFinder.find(in: all, defaultTimeZone: .current)
                try? store.replaceFoundPlaces(with: places)
                let grouping = EventGrouper.group(all, places: places, settings: .init(), defaultTimeZone: .current)
                let old = grouping.events.filter { $0.startDay < "2026" }
                try? await writer.create(chosen: old, leftOut: [], grouping: grouping)
            }
        }
        await photos.setWriteDelay(.milliseconds(900))
        let model = EventAlbumsModel(database: database, photos: photos, canWrite: { true })
        model.publishesWaitingCount = false
        return model
    }

    private struct Place {
        var city: String
        var country: String
        var code: String
        var latitude: Double
        var longitude: Double
    }

    private static let placeNames: [String: Place] = [
        "home": Place(city: "Hai Ba Trung", country: "Vietnam", code: "VN", latitude: 21.0122, longitude: 105.8500),
        "work": Place(city: "Cau Giay", country: "Vietnam", code: "VN", latitude: 21.0362, longitude: 105.7906),
        "dublin": Place(city: "Dublin", country: "Ireland", code: "IE", latitude: 53.3498, longitude: -6.2603),
        "galway": Place(city: "Galway", country: "Ireland", code: "IE", latitude: 53.2707, longitude: -9.0568),
        "lisbon": Place(city: "Lisbon", country: "Portugal", code: "PT", latitude: 38.7223, longitude: -9.1393),
        "hanoi": Place(city: "Hanoi", country: "Vietnam", code: "VN", latitude: 21.0285, longitude: 105.8542),
        "sapa": Place(city: "Sapa", country: "Vietnam", code: "VN", latitude: 22.3364, longitude: 103.8438),
        "danang": Place(city: "Da Nang", country: "Vietnam", code: "VN", latitude: 16.0544, longitude: 108.2022),
        "kyoto": Place(city: "Kyoto", country: "Japan", code: "JP", latitude: 35.0116, longitude: 135.7681),
        "hue": Place(city: "Hue", country: "Vietnam", code: "VN", latitude: 16.4637, longitude: 107.5909),
        "hoian": Place(city: "Hoi An", country: "Vietnam", code: "VN", latitude: 15.8801, longitude: 108.3380),
        "bangkok": Place(city: "Bangkok", country: "Thailand", code: "TH", latitude: 13.7563, longitude: 100.5018),
        "halong": Place(city: "Ha Long", country: "Vietnam", code: "VN", latitude: 20.9101, longitude: 107.1839),
        "ninhbinh": Place(city: "Ninh Binh", country: "Vietnam", code: "VN", latitude: 20.2506, longitude: 105.9745),
    ]

    /// Trips as on board `IP_EventAlbums`: place, day, photo count.
    private static let trips: [(place: String, year: Int, month: Int, day: Int, count: Int)] = [
        ("dublin", 2009, 3, 3, 24), ("galway", 2009, 5, 16, 41), ("lisbon", 2009, 7, 24, 187),
        ("hanoi", 2010, 1, 1, 9), ("sapa", 2010, 2, 14, 63), ("danang", 2010, 4, 30, 112), ("kyoto", 2010, 8, 9, 230),
        ("hue", 2011, 3, 12, 18), ("hoian", 2011, 6, 4, 76), ("bangkok", 2011, 9, 23, 54),
        ("hue", 2012, 1, 21, 27), ("kyoto", 2012, 4, 5, 64), ("lisbon", 2012, 10, 2, 38),
    ]

    /// Board `IP_EventAlbumsReturn`: what arrived since the last Create.
    private static let newTrips: [(place: String, year: Int, month: Int, day: Int, count: Int)] = [
        ("halong", 2026, 11, 14, 31), ("ninhbinh", 2026, 11, 16, 12), ("hoian", 2026, 11, 19, 9),
    ]

    private static func rows(includesNewTrips: Bool) -> [PhotoMetadata] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var rows: [PhotoMetadata] = []
        func add(_ prefix: String, _ date: Date, count: Int, index: Int) {
            guard let place = placeNames[prefix] else { return }
            for n in 0..<count {
                rows.append(row(id: "\(prefix)-\(index)-\(n)", date: date.addingTimeInterval(TimeInterval(n * 60)),
                                latitude: place.latitude + Double(n % 5) * 0.0004, longitude: place.longitude))
            }
        }
        // Home on about three days in five, work on weekdays between: two
        // photos a day, never an event.
        for year in 2009...2012 {
            for dayOfYear in stride(from: 1, to: 360, by: 3) {
                guard let date = calendar.date(from: DateComponents(year: year, month: 1, day: dayOfYear, hour: 19)) else { continue }
                let weekday = calendar.component(.weekday, from: date)
                if (2...6).contains(weekday) && dayOfYear % 2 == 0 {
                    add("work", date.addingTimeInterval(-6 * 3600), count: 2, index: year * 1000 + dayOfYear)
                } else {
                    add("home", date, count: 2, index: year * 1000 + dayOfYear)
                }
            }
        }
        for (index, trip) in (trips + (includesNewTrips ? newTrips : [])).enumerated() {
            guard let date = calendar.date(from: DateComponents(year: trip.year, month: trip.month, day: trip.day, hour: 9)) else { continue }
            add(trip.place, date, count: trip.count, index: index)
        }
        return rows
    }

    private static func row(id: String, date: Date, latitude: Double, longitude: Double) -> PhotoMetadata {
        PhotoMetadata(
            assetId: id, creationDate: Int(date.timeIntervalSince1970), modificationDate: nil, mediaType: 1,
            cameraManufacturer: nil, cameraModel: "X-T5", normalizedCameraModel: "X-T5",
            normalizedCameraManufacturer: nil, lensManufacturer: nil, lensModel: "XF23mmF1.4 R LM WR",
            normalizedLensModel: "XF23mmF1.4 R LM WR", originalFilename: "\(id).JPG", iso: 200, aperture: 2,
            shutterSpeedSeconds: 1 / 250, shutterSpeedDisplay: "1/250", focalLength: 23, focalLengthIn35mm: nil,
            calculatedEquivalentFocalLength: nil, equivalentFocalLength: 35, sensorFormat: nil, cropFactor: nil,
            width: 6000, height: 4000, fileSize: 12_000_000, latitude: latitude, longitude: longitude, isFavorite: false,
            indexedAt: 1, exifStatus: ExifStatus.indexed.rawValue
        )
    }
}

/// Photos for the demo: albums and the folder live in memory only. Adding
/// photos waits a little, so the writing state stays on screen long enough
/// to be photographed.
actor DemoEventAlbumPhotos: EventAlbumPhotos {
    private var titles: [String: String] = [:]
    private var folders: Set<String> = []
    private var albumsInFolder: [String: [String]] = [:]
    private var members: [String: Set<String>] = [:]
    private var writeDelay: Duration = .zero

    func setWriteDelay(_ delay: Duration) { writeDelay = delay }

    func collectionExists(_ id: String) async -> Bool { titles[id] != nil }
    func title(of id: String) async -> String? { folders.contains(id) ? nil : titles[id] }
    func assetIds(in albumId: String) async -> Set<String> { members[albumId] ?? [] }
    func albums(inFolder folderId: String) async -> [(id: String, title: String)] {
        (albumsInFolder[folderId] ?? []).map { ($0, titles[$0] ?? "") }
    }
    func folders(named title: String) async -> [String] { folders.filter { titles[$0] == title }.sorted() }
    func assetIdsInUserAlbums(excluding albumIds: Set<String>) async -> Set<String> { [] }

    func createFolder(named title: String) async throws -> String {
        let id = "demo-folder-\(UUID().uuidString)"
        titles[id] = title
        folders.insert(id)
        return id
    }

    func createAlbum(named title: String, inFolder folderId: String) async throws -> String {
        let id = "demo-album-\(UUID().uuidString)"
        titles[id] = title
        albumsInFolder[folderId, default: []].append(id)
        return id
    }

    func rename(_ id: String, to title: String) async throws { titles[id] = title }

    func add(_ assetIds: [String], to albumId: String) async throws {
        if writeDelay > .zero { try await Task.sleep(for: writeDelay) }
        members[albumId, default: []].formUnion(assetIds)
    }

    func remove(_ assetIds: [String], from albumId: String) async throws {
        members[albumId]?.subtract(assetIds)
    }

    func delete(albums: [String], folder: String?) async throws {
        for id in albums + [folder].compactMap({ $0 }) {
            titles[id] = nil
            members[id] = nil
            folders.remove(id)
        }
        for key in albumsInFolder.keys { albumsInFolder[key]?.removeAll { albums.contains($0) } }
    }
}
#endif
