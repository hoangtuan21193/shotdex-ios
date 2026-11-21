import Foundation
import Testing
@testable import ShotDex

/// A photo library in memory: albums, folders, and what ShotDex asked of it.
actor FakeEventAlbumPhotos: EventAlbumPhotos {
    struct Album { var title: String; var assets: Set<String>; var folder: String? }
    var albums: [String: Album] = [:]
    var folderTitles: [String: String] = [:]
    var userAlbums: [String: Set<String>] = [:]
    var addBatches: [Int] = []
    var deleteCalls = 0
    /// Fail every `add` after this many succeed (simulates the app being killed).
    var addsBeforeFailure: Int?
    private var next = 0

    func setAddsBeforeFailure(_ n: Int?) { addsBeforeFailure = n }
    func setTitle(_ id: String, _ title: String) { albums[id]?.title = title }
    func removeAssets(_ ids: [String], from album: String) { albums[album]?.assets.subtract(ids) }
    func deleteAlbum(_ id: String) { albums[id] = nil }
    func addUserAlbum(_ id: String, _ assets: Set<String>) { userAlbums[id] = assets }
    func album(titled title: String) -> (String, Album)? { albums.first { $0.value.title == title }.map { ($0.key, $0.value) } }
    func titles(inFolder folder: String) -> [String] { albums.values.filter { $0.folder == folder }.map(\.title).sorted() }
    func addFolder(_ title: String) -> String { next += 1; let id = "folder-\(next)"; folderTitles[id] = title; return id }
    func addAlbum(_ title: String, folder: String, assets: Set<String>) -> String {
        next += 1; let id = "album-\(next)"; albums[id] = Album(title: title, assets: assets, folder: folder); return id
    }

    func collectionExists(_ id: String) async -> Bool { albums[id] != nil || folderTitles[id] != nil }
    func title(of id: String) async -> String? { albums[id]?.title }
    func assetIds(in albumId: String) async -> Set<String> { albums[albumId]?.assets ?? [] }
    func albums(inFolder folderId: String) async -> [(id: String, title: String)] {
        albums.filter { $0.value.folder == folderId }.map { ($0.key, $0.value.title) }
    }
    func folders(named title: String) async -> [String] { folderTitles.filter { $0.value == title }.map(\.key) }
    func assetIdsInUserAlbums(excluding albumIds: Set<String>) async -> Set<String> {
        userAlbums.filter { !albumIds.contains($0.key) }.values.reduce(into: Set<String>()) { $0.formUnion($1) }
    }
    func createFolder(named title: String) async throws -> String { addFolder(title) }
    func createAlbum(named title: String, inFolder folderId: String) async throws -> String {
        addAlbum(title, folder: folderId, assets: [])
    }
    func rename(_ id: String, to title: String) async throws { albums[id]?.title = title }
    func add(_ assetIds: [String], to albumId: String) async throws {
        if let n = addsBeforeFailure {
            if n <= 0 { throw CancellationError() }
            addsBeforeFailure = n - 1
        }
        addBatches.append(assetIds.count)
        albums[albumId]?.assets.formUnion(assetIds)
    }
    func remove(_ assetIds: [String], from albumId: String) async throws { albums[albumId]?.assets.subtract(assetIds) }
    func delete(albums ids: [String], folder: String?) async throws {
        deleteCalls += 1
        for id in ids { albums[id] = nil }
        if let folder { folderTitles[folder] = nil }
    }
}

/// FS-25.02 — writing events to Photos (AC-12…AC-20, AC-25).
struct EventAlbumWriterTests {
    static func event(_ day: String, _ place: String?, _ count: Int, prefix: String? = nil) -> EventCandidate {
        let p = prefix ?? "\(day)-\(place ?? "x")"
        return EventCandidate(key: "\(day)|\(place ?? "~")", startDay: day, dayCount: 1, placeName: place,
                              assetIds: (0..<count).map { "\(p)-\($0)" }, startDate: .now)
    }

    static func setup() throws -> (EventAlbumStore, FakeEventAlbumPhotos, EventAlbumWriter) {
        let store = EventAlbumStore(database: try AppDatabase.makeEmpty())
        let photos = FakeEventAlbumPhotos()
        return (store, photos, EventAlbumWriter(store: store, photos: photos))
    }

    static let dublin = event("2009-03-03", "Dublin", 24)
    static let galway = event("2009-05-16", "Galway", 41)
    static let hanoi = event("2010-01-01", "Hanoi", 9)

    @Test func createsInFolder() async throws {
        let (store, photos, writer) = try Self.setup()
        let grouping = EventGrouping(events: [Self.dublin, Self.galway, Self.hanoi], unprocessedIds: ["u1", "u2"])
        try await writer.create(chosen: [Self.dublin, Self.galway], leftOut: [Self.hanoi], grouping: grouping)

        let folder = try #require(await photos.folders(named: "ShotDex Events").first)
        #expect(await photos.titles(inFolder: folder) == ["2009-03-03 Dublin 024", "2009-05-16 Galway 041", "Unprocessed"])
        #expect(try store.records()[Self.hanoi.key]?.state == .dismissed)
        // The left-out event's photos are unprocessed.
        let unprocessed = try #require(await photos.album(titled: "Unprocessed"))
        #expect(unprocessed.1.assets == Set(["u1", "u2"] + Self.hanoi.assetIds))
    }

    @Test func batches500() async throws {
        let (_, photos, writer) = try Self.setup()
        let big = Self.event("2011-04-16", "Paris", 1200)
        try await writer.create(chosen: [big], leftOut: [], grouping: .init(events: [big], unprocessedIds: []))
        #expect(await photos.addBatches.allSatisfy { $0 <= 500 })
        #expect(await photos.album(titled: "2011-04-16 Paris 1200") != nil)
    }

    @Test func resumesWithoutDuplicates() async throws {
        let (_, photos, writer) = try Self.setup()
        let events = [Self.dublin, Self.galway, Self.event("2009-07-24", "Lisbon", 187)]
        let grouping = EventGrouping(events: events, unprocessedIds: [])
        await photos.setAddsBeforeFailure(1)
        await #expect(throws: CancellationError.self) {
            try await writer.create(chosen: events, leftOut: [], grouping: grouping)
        }
        await photos.setAddsBeforeFailure(nil)
        try await writer.create(chosen: events, leftOut: [], grouping: grouping)
        let folder = try #require(await photos.folders(named: "ShotDex Events").first)
        let titles = await photos.titles(inFolder: folder).filter { $0 != "Unprocessed" }
        #expect(titles == ["2009-03-03 Dublin 024", "2009-05-16 Galway 041", "2009-07-24 Lisbon 187"])
        #expect(await photos.album(titled: "2009-07-24 Lisbon 187")?.1.assets.count == 187)
    }

    @Test func keepsUserTitle() async throws {
        let (_, photos, writer) = try Self.setup()
        try await writer.create(chosen: [Self.dublin], leftOut: [], grouping: .init(events: [Self.dublin], unprocessedIds: []))
        let (id, _) = try #require(await photos.album(titled: "2009-03-03 Dublin 024"))
        await photos.setTitle(id, "Granny's 90th")
        var grown = Self.dublin
        grown.assetIds += ["late-1", "late-2"]
        try await writer.refresh(grouping: .init(events: [grown], unprocessedIds: []))
        #expect(await photos.assetIds(in: id).count == 26)
        #expect(await photos.title(of: id) == "Granny's 90th")
    }

    @Test func autoAddsAndRenames() async throws {
        let (_, photos, writer) = try Self.setup()
        try await writer.create(chosen: [Self.dublin], leftOut: [], grouping: .init(events: [Self.dublin], unprocessedIds: []))
        let (id, _) = try #require(await photos.album(titled: "2009-03-03 Dublin 024"))
        var grown = Self.dublin
        grown.assetIds += ["late-1", "late-2"]
        try await writer.refresh(grouping: .init(events: [grown], unprocessedIds: []))
        #expect(await photos.assetIds(in: id).count == 26)
        #expect(await photos.title(of: id) == "2009-03-03 Dublin 026")
    }

    @Test func newEventWaits() async throws {
        let (_, photos, writer) = try Self.setup()
        try await writer.create(chosen: [Self.dublin], leftOut: [], grouping: .init(events: [Self.dublin], unprocessedIds: []))
        let hue = Self.event("2026-11-14", "Hue", 10)
        let waiting = try await writer.refresh(grouping: .init(events: [Self.dublin, hue], unprocessedIds: []))
        #expect(waiting.map(\.key) == [hue.key])
        #expect(await photos.album(titled: "2026-11-14 Hue 010") == nil)
    }

    @Test func respectsUserRemovals() async throws {
        let (store, photos, writer) = try Self.setup()
        let grouping = EventGrouping(events: [Self.dublin, Self.galway], unprocessedIds: [])
        try await writer.create(chosen: [Self.dublin, Self.galway], leftOut: [], grouping: grouping)
        let (dublinId, _) = try #require(await photos.album(titled: "2009-03-03 Dublin 024"))
        let (galwayId, _) = try #require(await photos.album(titled: "2009-05-16 Galway 041"))
        await photos.removeAssets(Array(Self.dublin.assetIds.prefix(3)), from: dublinId)
        await photos.deleteAlbum(galwayId)

        try await writer.refresh(grouping: grouping)
        #expect(await photos.assetIds(in: dublinId).count == 21)
        #expect(try store.records()[Self.galway.key]?.state == .deletedInPhotos)
        #expect(await photos.album(titled: "2009-05-16 Galway 041") == nil)
        let unprocessed = try #require(await photos.album(titled: "Unprocessed"))
        #expect(unprocessed.1.assets == Set(Self.galway.assetIds))
    }

    @Test func unprocessedExcludesAlbumed() async throws {
        let (_, photos, writer) = try Self.setup()
        let grouping = EventGrouping(events: [], unprocessedIds: ["x", "y"])
        try await writer.create(chosen: [], leftOut: [], grouping: grouping)
        #expect(await photos.album(titled: "Unprocessed")?.1.assets == ["x", "y"])
        await photos.addUserAlbum("family", ["x"])
        try await writer.refresh(grouping: grouping)
        #expect(await photos.album(titled: "Unprocessed")?.1.assets == ["y"])
    }

    @Test func removeAll() async throws {
        let (store, photos, writer) = try Self.setup()
        try store.save(FrequentPlace(id: "h", kind: .home, name: "Home", latitude: 21, longitude: 105, radiusMeters: 500))
        let grouping = EventGrouping(events: [Self.dublin, Self.galway], unprocessedIds: ["u"])
        try await writer.create(chosen: [Self.dublin, Self.galway], leftOut: [], grouping: grouping)
        try await writer.removeAll()
        #expect(await photos.deleteCalls == 1)
        #expect(await photos.albums.isEmpty)
        #expect(await photos.folders(named: "ShotDex Events").isEmpty)
        #expect(try store.records().isEmpty)
        #expect(try store.places().map(\.id) == ["h"])
    }

    @Test func adoptsByTitle() async throws {
        let (store, photos, writer) = try Self.setup()
        // Made on another device and synced through iCloud Photos.
        let folder = await photos.addFolder("ShotDex Events")
        _ = await photos.addAlbum("2009-03-03 Dublin 024", folder: folder, assets: Set(Self.dublin.assetIds))
        _ = await photos.addAlbum("Granny's 90th", folder: folder, assets: [])
        let sapa = Self.event("2010-02-14", "Sapa", 63)

        try await writer.adopt([Self.dublin, sapa])
        let records = try store.records()
        #expect(records[Self.dublin.key]?.state == .created)
        #expect(records[sapa.key] == nil)
        #expect(await photos.titles(inFolder: folder).count == 2)
    }
}

/// FS-25.01 §6 / 02 §5 — a town renamed after the album was made is the same event.
struct EventAlbumRenamedPlaceTests {
    @Test func renamedPlaceKeepsAlbum() async throws {
        let (store, photos, writer) = try EventAlbumWriterTests.setup()
        let before = EventAlbumWriterTests.event("2009-03-03", "Dublin 1", 12, prefix: "d")
        try await writer.create(chosen: [before], leftOut: [], grouping: .init(events: [before], unprocessedIds: []))
        var after = EventAlbumWriterTests.event("2009-03-03", "Dublin", 12, prefix: "d")
        after.assetIds += ["d-late"]
        let waiting = try await writer.refresh(grouping: .init(events: [after], unprocessedIds: []))
        #expect(waiting.isEmpty)
        let folder = try #require(await photos.folders(named: "ShotDex Events").first)
        #expect(await photos.titles(inFolder: folder).filter { $0 != "Unprocessed" }.count == 1)
        #expect(try store.records().count == 1)
        let (id, _) = try #require(await photos.album(titled: "2009-03-03 Dublin 013"))
        #expect(await photos.assetIds(in: id).contains("d-late"))
    }
}
