import Foundation
import Observation

/// State behind the Event Albums screens (FS-25.03) — one model for iPhone,
/// iPad, the Duo and the Mac.
@MainActor @Observable
final class EventAlbumsModel {
    enum Phase: Equatable {
        case loading
        /// Settings and the preview list.
        case ready
        case writing(EventAlbumWriter.Progress)
        case done(albums: Int, eventPhotos: Int, unprocessed: Int)
        case needsFullAccess
    }

    private(set) var phase: Phase = .loading
    private(set) var places: [FrequentPlace] = []
    private(set) var settings = EventAlbumStore.Settings()
    private(set) var grouping = EventGrouping(events: [], unprocessedIds: [])
    private(set) var records: [String: EventAlbumStore.Record] = [:]
    /// Events not yet made or left out — what the preview offers.
    private(set) var newEvents: [EventCandidate] = []
    /// Keys the person unticked in the preview.
    var leftOut: Set<String> = []
    private(set) var photosWithoutPlaceName = 0
    private(set) var hasLocations = true
    private(set) var errorMessage: String?
    /// Off for the DEBUG demo library, whose counts must not reach the
    /// Utilities and sidebar "N New" badge.
    var publishesWaitingCount = true

    private let store: EventAlbumStore
    private let writer: EventAlbumWriter
    private let placeStore: PlaceStore
    private let canWrite: @MainActor () -> Bool
    private var photos: [EventPhoto] = []
    private var regroupTask: Task<Void, Never>?

    /// A knob changed beside the done pane (iPad frame): the preview and
    /// Create come back with the new grouping.
    private func leaveDone() {
        if case .done = phase { phase = .ready }
    }
    private var writeTask: Task<Void, Never>?

    init(database: AppDatabase, photos: EventAlbumPhotos, canWrite: @escaping @MainActor () -> Bool) {
        store = EventAlbumStore(database: database)
        writer = EventAlbumWriter(store: store, photos: photos)
        placeStore = PlaceStore(database: database)
        self.canWrite = canWrite
    }

    // MARK: Derived

    var isFirstRun: Bool { settings.lastCreatedAt == nil }
    var chosenEvents: [EventCandidate] { newEvents.filter { !leftOut.contains($0.key) } }
    var chosenPhotoCount: Int { chosenEvents.reduce(0) { $0 + $1.photoCount } }
    var madeAlbums: [EventCandidate] { grouping.events.filter { records[$0.key]?.state == .created } }
    var madeAlbumCount: Int { records.values.filter { $0.state == .created }.count }
    var madePhotoCount: Int { madeAlbums.reduce(0) { $0 + $1.photoCount } }
    /// Photos that would be in Unprocessed after Create (before taking out
    /// photos already in the person's own albums, which needs Photos).
    var unprocessedCount: Int {
        let inAlbums = Set(madeAlbums.flatMap(\.assetIds)).union(chosenEvents.flatMap(\.assetIds))
        return grouping.unprocessedIds.count + grouping.events.flatMap(\.assetIds).filter { !inAlbums.contains($0) }.count
    }
    /// Preview grouped by year, oldest first (FS-25.03 §3).
    var eventsByYear: [(year: String, events: [EventCandidate])] {
        Dictionary(grouping: newEvents) { String($0.startDay.prefix(4)) }
            .map { ($0.key, $0.value.sorted { $0.startDay < $1.startDay }) }
            .sorted { $0.year < $1.year }
    }

    // MARK: Load

    func load() async {
        guard canWrite() else { phase = .needsFullAccess; return }
        let store = store, placeStore = placeStore
        let loaded = await Task.detached(priority: .userInitiated) { () -> ([EventPhoto], [FrequentPlace], EventAlbumStore.Settings, Int)? in
            guard let photos = try? store.photos() else { return nil }
            let found = FrequentPlaceFinder.find(in: photos, defaultTimeZone: .current)
            try? store.replaceFoundPlaces(with: found)
            return (photos, (try? store.places()) ?? found, (try? store.settings()) ?? .init(), (try? placeStore.pendingPhotoCount()) ?? 0)
        }.value
        guard let loaded else { errorMessage = String(localized: "Couldn't read the library index."); phase = .ready; return }
        (photos, places, settings, photosWithoutPlaceName) = loaded
        hasLocations = photos.contains(where: \.hasLocation)
        await regroup()
        if case .loading = phase { phase = .ready }
    }

    /// Groups again after a knob changed; the preview follows.
    func regroup() async {
        regroupTask?.cancel()
        let photos = photos, places = places, knobs = settings.grouping
        let task = Task.detached(priority: .userInitiated) {
            EventGrouper.group(photos, places: places, settings: knobs, defaultTimeZone: .current)
        }
        regroupTask = Task { _ = await task.value }
        let current = regroupTask
        var result = await task.value
        // A later knob change started its own pass: that one wins.
        guard current == regroupTask else { return }
        try? await writer.adopt(result.events)
        result.events = (try? writer.matchKnown(result.events)) ?? result.events
        grouping = result
        records = (try? store.records()) ?? [:]
        newEvents = result.events.filter { records[$0.key] == nil }
        leftOut.formIntersection(newEvents.map(\.key))
        if publishesWaitingCount {
            UserDefaults.standard.set(isFirstRun ? 0 : newEvents.count, forKey: SettingsKeys.eventAlbumsWaitingCount)
        }
    }

    // MARK: Knobs

    func setPlace(_ id: String, enabled: Bool) {
        leaveDone()
        guard let index = places.firstIndex(where: { $0.id == id }) else { return }
        places[index].isEnabled = enabled
        try? store.save(places[index])
        Task { await regroup() }
    }

    func addPlace(name: String, latitude: Double, longitude: Double) {
        leaveDone()
        let place = FrequentPlace(
            id: "custom-\(UUID().uuidString)", kind: .custom,
            name: name.isEmpty ? FrequentPlace.Kind.custom.defaultName : name,
            latitude: latitude, longitude: longitude, radiusMeters: 500, firstYear: nil, lastYear: nil
        )
        try? store.save(place)
        places.append(place)
        Task { await regroup() }
    }

    func deletePlace(_ id: String) {
        leaveDone()
        try? store.deletePlace(id: id)
        places.removeAll { $0.id == id && $0.kind == .custom }
        Task { await regroup() }
    }

    func setMinimumPhotos(_ value: Int) {
        leaveDone()
        settings.minimumPhotos = min(max(value, EventGrouper.Settings.range.lowerBound), EventGrouper.Settings.range.upperBound)
        try? store.save(settings)
        Task { await regroup() }
    }

    func setJoinsDays(_ value: Bool) {
        leaveDone()
        settings.joinsDays = value
        try? store.save(settings)
        Task { await regroup() }
    }

    func setKeepsUnprocessed(_ value: Bool) {
        leaveDone()
        settings.keepsUnprocessed = value
        try? store.save(settings)
    }

    func toggle(_ key: String) {
        if leftOut.contains(key) { leftOut.remove(key) } else { leftOut.insert(key) }
    }

    // MARK: Write

    func create() {
        guard canWrite() else { phase = .needsFullAccess; return }
        let chosen = chosenEvents
        let left = newEvents.filter { leftOut.contains($0.key) }
        let grouping = grouping
        let writer = writer
        errorMessage = nil
        phase = .writing(.init(albumsTotal: chosen.count, photosTotal: chosen.reduce(0) { $0 + $1.photoCount }))
        writeTask = Task {
            do {
                try await writer.create(chosen: chosen, leftOut: left, grouping: grouping) { progress in
                    // The write task already holds the model until Create ends.
                    Task { @MainActor in
                        if case .writing = self.phase { self.phase = .writing(progress) }
                    }
                }
                settings = (try? store.settings()) ?? settings
                records = (try? store.records()) ?? [:]
                newEvents = grouping.events.filter { records[$0.key] == nil }
                leftOut = []
                if publishesWaitingCount { UserDefaults.standard.set(0, forKey: SettingsKeys.eventAlbumsWaitingCount) }
                let unprocessed = settings.keepsUnprocessed ? await writer.unprocessedCount() : 0
                phase = .done(albums: madeAlbumCount, eventPhotos: madePhotoCount, unprocessed: unprocessed)
            } catch is CancellationError {
                records = (try? store.records()) ?? [:]
                newEvents = grouping.events.filter { records[$0.key] == nil }
                phase = .ready
            } catch {
                records = (try? store.records()) ?? [:]
                errorMessage = String(localized: "Couldn't finish writing to Photos. Tap Create to try again.", comment: "Event Albums: PhotoKit refused a change")
                newEvents = grouping.events.filter { records[$0.key] == nil }
                phase = .ready
            }
        }
    }

    /// Albums made so far stay; the next Create carries on (FS-25.03 §4).
    func stop() { writeTask?.cancel() }

    func removeAll() async {
        do {
            try await writer.removeAll()
            settings = (try? store.settings()) ?? settings
            records = [:]
            newEvents = grouping.events
            phase = .ready
        } catch {
            errorMessage = String(localized: "Photos didn't remove the albums.", comment: "Event Albums: Remove These Albums failed or was declined")
        }
    }

    func backToSettings() { phase = .ready }
}

/// Keeps made event albums current after each index (FS-25.02 §4): new photos
/// go into the album of their event, new events wait for review. Throttled
/// like Show in Photos App — at most one pass per `minimumGap`.
@MainActor
final class EventAlbumsAutoUpdate {
    private let store: EventAlbumStore
    private let writer: EventAlbumWriter
    private let canWrite: @MainActor () -> Bool
    private let minimumGap: Duration
    private var pending: Task<Void, Never>?
    private var lastRun: ContinuousClock.Instant?

    init(database: AppDatabase, photos: EventAlbumPhotos,
         canWrite: @escaping @MainActor () -> Bool, minimumGap: Duration = .seconds(10)) {
        store = EventAlbumStore(database: database)
        writer = EventAlbumWriter(store: store, photos: photos)
        self.canWrite = canWrite
        self.minimumGap = minimumGap
    }

    func setNeedsUpdate() {
        guard pending == nil else { return }
        let wait: Duration = lastRun.map { max(.zero, minimumGap - (ContinuousClock.now - $0)) } ?? .zero
        pending = Task { [weak self] in
            try? await Task.sleep(for: wait)
            await self?.run()
            self?.pending = nil
        }
    }

    private func run() async {
        lastRun = .now
        guard canWrite(), (try? store.settings())?.lastCreatedAt != nil else { return }
        let store = store, writer = writer
        let grouping = await Task.detached(priority: .utility) { () -> EventGrouping? in
            guard let photos = try? store.photos(), let settings = try? store.settings(), let places = try? store.places() else { return nil }
            return EventGrouper.group(photos, places: places, settings: settings.grouping, defaultTimeZone: .current)
        }.value
        guard let grouping else { return }
        if let waiting = try? await writer.refresh(grouping: grouping) {
            UserDefaults.standard.set(waiting.count, forKey: SettingsKeys.eventAlbumsWaitingCount)
        }
    }
}
