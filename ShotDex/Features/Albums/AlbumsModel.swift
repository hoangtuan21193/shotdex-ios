import Foundation
import Photos
import SwiftUI
import UIKit

/// Which section of the Collections screen an album belongs to. Mirrors the
/// grouping iOS Photos uses, so a user who knows Photos finds the same album
/// in the same band.
enum AlbumGroup {
    /// Recents and Favorites — the two system albums people reach for most.
    case suggested
    /// Capture-format collections: Videos, Selfies, Live Photos, Portrait,
    /// Panoramas, Bursts, RAW and the rest.
    case mediaType
    /// Library housekeeping rather than browsing: Hidden, Unable to Upload.
    case utility
    /// An album the user made.
    case user
    /// An iCloud Shared Album.
    case shared
}

/// One row in the Albums grid.
struct AlbumItem: Identifiable {
    enum Kind {
        case allPhotos
        case collection(PHAssetCollection)
        /// A capture kind served by ShotDex's own index rather than by a
        /// PhotoKit smart album. Panoramas is the only one today, because it
        /// is the only kind the app itself can create — Photos' Panoramas
        /// album can never hold a photo this app stitched (FS-14 §7).
        case capturedKind(PhotoMediaSubtype)
    }

    var id: String
    var title: String
    var count: Int
    var kind: Kind
    var coverAsset: PHAsset?
    var group: AlbumGroup = .user
    /// SF Symbol shown instead of a cover when the album has no thumbnail
    /// worth showing — media-type and utility albums carry one.
    var symbolName: String?
    /// System-provided collection (Recents, Favorites, …) vs user album.
    var isSmart = false
    /// iCloud Shared Album (`PHAssetCollectionSubtype.albumCloudShared`).
    var isShared = false

    /// The PhotoKit collection behind this row, or nil for All Photos, which
    /// is a fetch rather than an album and cannot be added to.
    var assetCollection: PHAssetCollection? {
        guard case .collection(let collection) = kind else { return nil }
        return collection
    }
}

/// One user-created smart album, resolved for display: the saved album plus
/// its live match count and cover from `LibraryQueries`. PHAsset is not
/// Sendable but PhotoKit fetches are thread-safe, so this crosses the
/// off-main load boundary as `@unchecked Sendable` (mirrors `Snapshot`).
struct SmartAlbumTokenItem: Identifiable, @unchecked Sendable {
    let album: SmartAlbum
    let count: Int
    let coverAsset: PHAsset?

    var id: String { album.id }
}

/// Loads the album list: system smart albums, user albums, shared albums,
/// plus user-created smart albums (saved filters).
@MainActor
@Observable
final class AlbumsModel {
    private(set) var albums: [AlbumItem] = []
    private(set) var isLoading = false

    /// Enables the smart-album (saved-filter) section, which needs the DB
    /// queries. Injected at init by the root (which preloads the snapshot);
    /// still settable for the previews/tests that build the model bare.
    var dependencies: AppDependencies?

    /// `assetChangeToken` the current snapshot was built from. The screen asks
    /// for a load on every appearance and on every structural library change;
    /// rebuilding an unchanged snapshot costs a `PHAsset.fetchAssets(in:)` plus
    /// `count` per collection — 300–670ms here — so it is skipped.
    private var loadedTokens: LibraryChangeTokens?

    init(dependencies: AppDependencies? = nil) {
        self.dependencies = dependencies
        // Another set of photos each time the user comes back (FS-06.07 §2b),
        // drawn while the app is out of sight so nothing swaps under the eye.
        // Ends at the first notification after the model is gone, rather
        // than idling forever for a preview's throwaway model.
        backgroundObservation = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification) {
                guard let self else { return }
                self.reshuffleOnThisDay()
            }
        }
    }

    /// Summary for the "On This Day" hero card (today's date, previous years).
    private(set) var onThisDayCount = 0
    /// The photos the hero collage shows, lead first (FS-06.07 §2b): a
    /// shuffled pick spread over the years, at most
    /// `OnThisDayCollage.maximumPhotos`.
    private(set) var onThisDayPhotos: [PHAsset] = []
    /// Seeds both the pick and the collage's layout. Kept across reloads and
    /// in the disk cache, so the hero only changes when this does.
    private(set) var onThisDaySeed = AlbumsModel.newOnThisDaySeed()
    /// Every photo that matches today, with its year, for the next reshuffle.
    @ObservationIgnored private var onThisDayCandidates: OnThisDayCandidates?
    @ObservationIgnored private var backgroundObservation: Task<Void, Never>?
    /// Set once the first snapshot is in, so a count of zero means "nothing
    /// today" rather than "not counted yet".
    private(set) var hasLoadedOnThisDay = false

    /// User-created smart albums (saved filters), newest first.
    private(set) var smartQueryAlbums: [SmartAlbumTokenItem] = []

    var smartAlbums: [AlbumItem] { albums.filter { $0.group == .suggested } }
    var mediaTypeAlbums: [AlbumItem] { albums.filter { $0.group == .mediaType } }
    var utilityAlbums: [AlbumItem] { albums.filter { $0.group == .utility } }
    var userAlbums: [AlbumItem] { albums.filter { $0.group == .user } }
    var sharedAlbums: [AlbumItem] { albums.filter { $0.group == .shared } }

    /// Collections and counts fetched off the main thread; PHAsset fetches
    /// are thread-safe but expensive on large libraries.
    private struct Snapshot: @unchecked Sendable {
        var albums: [AlbumItem]
        var onThisDay: OnThisDayCandidates
    }

    /// Today's matches as the collage picks from them: the fetch, and each
    /// photo's id and year in fetch order.
    struct OnThisDayCandidates: @unchecked Sendable {
        var assets: PHFetchResult<PHAsset>
        var ids: [String]
        var years: [Int]
        /// The day these match; a reshuffle after midnight leaves the pick
        /// to the next load, which fetches the new day.
        var day: Date

        nonisolated init(_ assets: PHFetchResult<PHAsset>, calendar: Calendar = .current, now: Date = .now) {
            self.assets = assets
            day = calendar.startOfDay(for: now)
            var ids: [String] = []
            var years: [Int] = []
            ids.reserveCapacity(assets.count)
            years.reserveCapacity(assets.count)
            assets.enumerateObjects { asset, _, _ in
                ids.append(asset.localIdentifier)
                years.append(asset.creationDate.map { calendar.component(.year, from: $0) } ?? 0)
            }
            self.ids = ids
            self.years = years
        }

        func pick(seed: UInt64) -> [PHAsset] {
            OnThisDayCollage.pick(years: years, limit: OnThisDayCollage.maximumPhotos, seed: seed)
                .map { assets.object(at: $0) }
        }
    }

    /// A seed that survives a round trip through JSON (doubles hold 53 bits).
    nonisolated static func newOnThisDaySeed() -> UInt64 {
        UInt64.random(in: 0...UInt64(UInt32.max))
    }

    /// Takes a fresh snapshot's matches. Keeps the photos on screen while all
    /// of them still match today — a reload after an edit, or the real load
    /// landing after the cached one, must not swap the picture — and picks
    /// again with the same seed when one went away or the day turned.
    private func applyOnThisDay(_ candidates: OnThisDayCandidates) {
        onThisDayCandidates = candidates
        onThisDayCount = candidates.assets.count
        let matching = Set(candidates.ids)
        let shown = onThisDayPhotos.map(\.localIdentifier)
        let enough = min(candidates.ids.count, OnThisDayCollage.maximumPhotos)
        if shown.isEmpty || shown.count < enough || !shown.allSatisfy(matching.contains) {
            onThisDayPhotos = candidates.pick(seed: onThisDaySeed)
        }
        hasLoadedOnThisDay = true
    }

    /// A new seed and a new pick, written to the cache so a cold start opens
    /// on the same set the user would have come back to.
    func reshuffleOnThisDay() {
        guard let candidates = onThisDayCandidates, candidates.assets.count > 1,
              candidates.day == Calendar.current.startOfDay(for: .now)
        else { return }
        onThisDaySeed = Self.newOnThisDaySeed()
        onThisDayPhotos = candidates.pick(seed: onThisDaySeed)
        guard hasLoadedOnce else { return }
        let saved = AlbumsListCache.Snapshot(
            albums: albums, smartAlbums: smartQueryAlbums, onThisDayCount: onThisDayCount,
            onThisDayPhotos: onThisDayPhotos, onThisDaySeed: onThisDaySeed
        )
        Task.detached(priority: .utility) { AlbumsListCache.save(saved) }
    }

    /// Builds the snapshot unless one already exists for this structural state.
    /// `nil` token means "rebuild regardless" (a smart album was edited).
    /// Reloads unless nothing the tab draws has changed since the last one.
    ///
    /// Two tokens, not one. The asset token covers covers and membership; the
    /// collection token covers "an album was created, renamed or deleted",
    /// which moves no asset at all — a brand-new album was invisible here
    /// until the next launch because only the first was watched.
    func load(forChangeTokens tokens: LibraryChangeTokens?) {
        if let tokens, tokens == loadedTokens, !albums.isEmpty { return }
        loadedTokens = tokens
        load()
    }

    func load() {
        // A load asked for while one runs is not dropped: the running one may
        // have read the tables before the change that asked (a smart album
        // duplicated or renamed, FS-06.08 §3c A1). It runs once more after.
        guard !isLoading else {
            reloadsAfterCurrentLoad = true
            return
        }
        isLoading = true
        let deps = dependencies
        Task {
            // Cold start: the last list the app showed, from disk, before the
            // per-album counts (300–700 ms, longer on a big library) are
            // redone. The screen was blank for that long on every launch,
            // and iPadOS ends a backgrounded app often (user 2026-11-14).
            if albums.isEmpty, !hasRestoredCache {
                hasRestoredCache = true
                let smartStore = deps?.smartAlbumStore
                if let cached = await Task.detached(priority: .userInitiated, operation: {
                    AlbumsListCache.restore(smartAlbumStore: smartStore)
                }).value, albums.isEmpty {
                    albums = cached.albums
                    smartQueryAlbums = cached.smartAlbums
                    onThisDayCount = cached.onThisDayCount
                    onThisDayPhotos = cached.onThisDayPhotos
                    if let seed = cached.onThisDaySeed { onThisDaySeed = seed }
                    hasLoadedOnThisDay = true
                }
            }
            let snapshot = await Task.detached(priority: .userInitiated) {
                Self.loadSnapshot()
            }.value
            albums = snapshot.albums
            applyOnThisDay(snapshot.onThisDay)
            if let deps {
                await insertIndexedPanoramas(libraryQueries: deps.libraryQueries)
                let counted = await Self.loadSmartAlbums(
                    smartAlbumStore: deps.smartAlbumStore,
                    libraryQueries: deps.libraryQueries
                )
                // Counting takes a while: an album deleted meanwhile must not
                // come back for the length of the rerun that follows.
                switch await readSmartAlbumRows() {
                case .rows(let rows): smartQueryAlbums = Self.reconciled(counted, with: rows).items
                case .failed: smartQueryAlbums = counted
                // A newer read lined the tiles up meanwhile and these counts
                // may predate it: count once more rather than show them.
                case .superseded: reloadsAfterCurrentLoad = true
                }
                await loadSubjects(libraryQueries: deps.libraryQueries)
            }
            let saved = AlbumsListCache.Snapshot(
                albums: albums, smartAlbums: smartQueryAlbums,
                onThisDayCount: onThisDayCount,
                onThisDayPhotos: onThisDayPhotos, onThisDaySeed: onThisDaySeed
            )
            Task.detached(priority: .utility) { AlbumsListCache.save(saved) }
            hasLoadedOnce = true
            isLoading = false
            if reloadsAfterCurrentLoad {
                reloadsAfterCurrentLoad = false
                load()
            }
        }
    }

    /// Set when `load()` is called during a load (see there).
    @ObservationIgnored private var reloadsAfterCurrentLoad = false
    /// The disk copy is read once, on the first load of the process.
    @ObservationIgnored private var hasRestoredCache = false

    /// Puts the Panoramas token back into the Media Types row, counted from
    /// ShotDex's index rather than from Photos' album of the same name.
    ///
    /// The index is the only place that knows about a panorama this app
    /// stitched: it has no system pano flag, so Photos files it as an ordinary
    /// photo and its own album would never show it (FS-14 §7).
    ///
    /// Consequence, accepted: on a library that has not been indexed yet the
    /// token is empty and therefore hidden, while the PhotoKit-backed tokens
    /// beside it already have counts. It appears when the index reaches those
    /// photos.
    private func insertIndexedPanoramas(libraryQueries: LibraryQueries) async {
        var criteria = FilterCriteria()
        criteria.mediaSubtypes = [.panorama]
        // Off the main actor: a count over the whole index stalls the UI
        // while the indexer is writing.
        let counted = await Task.detached(priority: .userInitiated) { try? libraryQueries.count(matching: criteria) }.value
        guard let count = counted, count > 0 else { return }
        let coverId = try? await libraryQueries
            .gridItems(matching: criteria, sort: .dateTakenNewest, limit: 1)
            .first?.assetId
        let cover = coverId.flatMap { PhotoLibraryService.fetchAssets(ids: [$0]).first }
        let item = AlbumItem(
            id: "shotdex.capturedKind.panorama",
            title: PhotoMediaSubtype.panorama.title,
            count: count,
            kind: .capturedKind(.panorama),
            coverAsset: cover,
            group: .mediaType,
            symbolName: PhotoMediaSubtype.panorama.systemImage,
            isSmart: true
        )
        // Back where it used to sit, after Portrait, so the row does not
        // reshuffle itself around one token changing source.
        if let portrait = albums.firstIndex(where: {
            $0.group == .mediaType && $0.title == "Portrait"
        }) {
            albums.insert(item, at: albums.index(after: portrait))
        } else if let firstMediaType = albums.firstIndex(where: { $0.group == .mediaType }) {
            albums.insert(item, at: firstMediaType)
        } else {
            albums.append(item)
        }
    }

    /// Photos the opt-in subject scan found faces in. Empty until the user
    /// runs that scan from Settings, which is when the People token appears.
    private(set) var peopleAssetIds: [String] = []
    /// Photos that scan found a cat or a dog in.
    private(set) var petAssetIds: [String] = []

    // MARK: Album lifecycle

    func createAlbum(named name: String) {
        Task {
            _ = try? await photoLibraryService?.createAlbum(named: name)
            load()
        }
    }


    func rename(_ album: AlbumItem, to name: String) {
        guard case .collection(let collection) = album.kind else { return }
        Task {
            try? await photoLibraryService?.renameAlbum(collection, to: name)
            load()
        }
    }

    func delete(_ album: AlbumItem) {
        guard case .collection(let collection) = album.kind else { return }
        Task {
            try? await photoLibraryService?.deleteAlbums([collection])
            load()
        }
    }




    private var photoLibraryService: PhotoLibraryService? { dependencies?.photoLibrary }

    /// Deletes a user-created smart album and reloads.
    func deleteSmartAlbum(id: String) {
        guard (try? dependencies?.smartAlbumStore.delete(id: id)) != nil else { return }
        // Its Show in Photos App link went with it: the sync lets go of the
        // album in Photos, as a delete from the album's own screen does.
        dependencies?.photosAlbumSync.linksChanged()
        smartQueryAlbums.removeAll { $0.id == id }
        load()
    }

    /// Lines the smart album tiles up with the `smart_albums` table at once:
    /// a deleted album's tile goes and a renamed one takes its new name,
    /// without waiting for `load()`, which recounts every album in the
    /// library first and takes seconds. A delete made on the album's own
    /// screen lands while Collections is off screen and not listening, so
    /// the screen calls this whenever it comes back (row 7c, 2026-11-23).
    /// Returns true when a row has no tile yet or its conditions changed —
    /// its count is unknown, so the caller runs `load()`.
    @discardableResult
    func syncSmartAlbumRows() async -> Bool {
        guard case .rows(let rows) = await readSmartAlbumRows() else { return false }
        let result = Self.reconciled(smartQueryAlbums, with: rows)
        if result.items.map(\.album) != smartQueryAlbums.map(\.album) {
            smartQueryAlbums = result.items
        }
        return result.needsCount
    }

    /// The `smart_albums` rows, read off the main actor — or `.superseded`
    /// when a newer read started while this one ran, so an older answer
    /// finishing last never puts back a deleted tile or an old name.
    private func readSmartAlbumRows() async -> SmartAlbumRowsRead {
        guard let store = dependencies?.smartAlbumStore else { return .failed }
        rowReadGeneration &+= 1
        let generation = rowReadGeneration
        let rows = await Task.detached(priority: .userInitiated) { try? store.fetchAllOrdered() }.value
        guard generation == rowReadGeneration else { return .superseded }
        return rows.map { .rows($0) } ?? .failed
    }

    private enum SmartAlbumRowsRead {
        case rows([SmartAlbum])
        case failed
        case superseded
    }

    /// Bumped by every `readSmartAlbumRows()`; see there.
    @ObservationIgnored private var rowReadGeneration = 0

    /// True once `load()` has put the first full list on screen.
    private(set) var hasLoadedOnce = false

    /// The tiles `items` kept to the albums in `rows`, in the rows' order,
    /// each with its row's current name and conditions. `needsCount` is true
    /// when a row has no tile or its conditions moved (its count is stale).
    nonisolated static func reconciled(
        _ items: [SmartAlbumTokenItem],
        with rows: [SmartAlbum]
    ) -> (items: [SmartAlbumTokenItem], needsCount: Bool) {
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var needsCount = false
        let kept: [SmartAlbumTokenItem] = rows.compactMap { row in
            guard let item = byId[row.id] else {
                needsCount = true
                return nil
            }
            if item.album.query != row.query { needsCount = true }
            return SmartAlbumTokenItem(album: row, count: item.count, coverAsset: item.coverAsset)
        }
        return (kept, needsCount)
    }

    /// Reads the two subject collections. Both are plain indexed reads of a
    /// column the scan filled — no Vision work happens here.
    private func loadSubjects(libraryQueries: LibraryQueries) async {
        peopleAssetIds = (try? await libraryQueries.assetIdsWithFaces()) ?? []
        petAssetIds = (try? await libraryQueries.assetIdsWithAnimals()) ?? []
    }

    /// Resolves each saved smart album's live count and cover off the main
    /// thread. Both `count` and `gridItems` run on GRDB's reader pool.
    private nonisolated static func loadSmartAlbums(
        smartAlbumStore: SmartAlbumStore,
        libraryQueries: LibraryQueries
    ) async -> [SmartAlbumTokenItem] {
        guard let albums = try? smartAlbumStore.fetchAllOrdered() else { return [] }
        var models: [SmartAlbumTokenItem] = []
        for album in albums {
            let count = (try? await libraryQueries.count(matching: album.query)) ?? 0
            var cover: PHAsset?
            if let firstId = try? await libraryQueries
                .gridItems(matching: album.query, sort: .default, limit: 1)
                .first?.assetId {
                cover = PhotoLibraryService.fetchAssets(ids: [firstId]).first
            }
            models.append(SmartAlbumTokenItem(album: album, count: count, coverAsset: cover))
        }
        return models
    }

    /// One system smart album ShotDex surfaces, with the section it belongs
    /// to and the glyph its token falls back to. Order here is the order the
    /// sections render in.
    private struct SystemAlbumEntry {
        let subtype: PHAssetCollectionSubtype
        let group: AlbumGroup
        let symbolName: String
        /// Overrides PhotoKit's localized title when Photos labels it
        /// differently; `nil` keeps the system name.
        var title: String?
    }

    /// Every system smart album with a public subtype, grouped the way Photos
    /// groups them. Albums that come back empty are dropped by `item(for:)`,
    /// so a library with no screenshots never shows a Screenshots token.
    ///
    /// Panoramas is **not** here. Photos' own Panoramas album can never hold a
    /// photo ShotDex stitched, so that token is built from the index instead
    /// (`indexedPanoramasAlbum`, FS-14 §7).
    ///
    /// `.smartAlbumSpatial` is iOS 18, so it is appended conditionally.
    private nonisolated static var systemAlbumCatalog: [SystemAlbumEntry] {
        var entries: [SystemAlbumEntry] = [
            .init(subtype: .smartAlbumRecentlyAdded, group: .suggested, symbolName: "clock"),
            .init(subtype: .smartAlbumFavorites, group: .suggested, symbolName: "heart"),

            .init(subtype: .smartAlbumVideos, group: .mediaType, symbolName: "video"),
            .init(subtype: .smartAlbumSelfPortraits, group: .mediaType, symbolName: "person.crop.square"),
            .init(subtype: .smartAlbumLivePhotos, group: .mediaType, symbolName: "livephoto"),
            .init(subtype: .smartAlbumDepthEffect, group: .mediaType, symbolName: "f.cursive", title: "Portrait"),
            .init(subtype: .smartAlbumTimelapses, group: .mediaType, symbolName: "timelapse"),
            .init(subtype: .smartAlbumSlomoVideos, group: .mediaType, symbolName: "slowmo"),
            .init(subtype: .smartAlbumCinematic, group: .mediaType, symbolName: "video.badge.waveform"),
            .init(subtype: .smartAlbumBursts, group: .mediaType, symbolName: "square.stack.3d.down.right"),
            .init(subtype: .smartAlbumScreenshots, group: .mediaType, symbolName: "camera.viewfinder"),
            .init(subtype: .smartAlbumScreenRecordings, group: .mediaType, symbolName: "record.circle"),
            .init(subtype: .smartAlbumAnimated, group: .mediaType, symbolName: "square.stack.3d.forward.dottedline"),
            .init(subtype: .smartAlbumLongExposures, group: .mediaType, symbolName: "circle.dashed"),
            .init(subtype: .smartAlbumRAW, group: .mediaType, symbolName: "camera.aperture"),

            // No Hidden album: since iOS 16 the system withholds hidden assets
            // from every app but Photos. Verified on iOS 26 — fetching
            // `.smartAlbumAllHidden` returns an empty result, and a library
            // fetch with `includeHiddenAssets` reports no hidden asset either.
            // Hiding a photo still works; it simply leaves our view of the
            // library for good.
            //
            // No Recently Deleted either, and this one is not a permission
            // wall but a missing API: `PHAssetCollectionSubtype` runs
            // 200…220 and has no case for it (checked against the iOS 26.1
            // SDK's `PhotosTypes.h`). There is no public way to list, count
            // or restore a trashed asset, and no documented URL that opens
            // Photos on that album. Our own delete does say where the photos
            // go — see the Duplicates screen's "Photos move to Recently
            // Deleted" — and that is as close as a third-party app gets.
            .init(subtype: .smartAlbumUnableToUpload, group: .utility, symbolName: "exclamationmark.icloud"),
        ]
        if #available(iOS 18.0, *) {
            entries.insert(
                .init(subtype: .smartAlbumSpatial, group: .mediaType, symbolName: "cube.transparent"),
                at: entries.count - 2
            )
        }
        return entries
    }

    private nonisolated static func loadSnapshot() -> Snapshot {
        var result: [AlbumItem] = []

        let imageOptions = PHFetchOptions()
        imageOptions.predicate = PhotoLibraryService.browsableMediaPredicate
        imageOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let onThisDay = OnThisDayCandidates(OnThisDayModel.fetchAssets(for: .now))

        for entry in Self.systemAlbumCatalog {
            let collections = PHAssetCollection.fetchAssetCollections(
                with: .smartAlbum, subtype: entry.subtype, options: nil
            )
            let options = imageOptions
            collections.enumerateObjects { collection, _, _ in
                if var item = Self.item(for: collection, imageOptions: options) {
                    item.isSmart = true
                    item.group = entry.group
                    item.symbolName = entry.symbolName
                    // The catalog's own name keeps the section in the order and
                    // wording Photos uses even where PhotoKit's localized title
                    // differs ("Recents" vs "Recently Added").
                    if let title = entry.title { item.title = title }
                    result.append(item)
                }
            }
        }

        let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        userAlbums.enumerateObjects { collection, _, _ in
            if var item = Self.item(for: collection, imageOptions: imageOptions) {
                item.group = item.isShared ? .shared : .user
                result.append(item)
            }
        }

        // Albums nested in a Photos folder are listed here like any other,
        // not under a heading of their own: the tab shows albums, and a
        // second level of containers to open first is a level of nothing.
        return Snapshot(
            albums: result,
            onThisDay: onThisDay
        )
    }

    /// Leading assets of an album in detail-grid order, for prewarming its
    /// thumbnails before the album is opened. Same options as
    /// `AlbumDetailModel.init`, so the warmed assets are the ones its first
    /// page will ask for.
    nonisolated static func firstAssets(of album: AlbumItem, limit: Int) -> [PHAsset] {
        let options = PHFetchOptions()
        options.predicate = PhotoLibraryService.browsableMediaPredicate
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let fetch: PHFetchResult<PHAsset>
        switch album.kind {
        case .allPhotos:
            fetch = PHAsset.fetchAssets(with: options)
        case .collection(let collection):
            fetch = PHAsset.fetchAssets(in: collection, options: options)
        case .capturedKind:
            // Its photos come from the database, which this synchronous
            // prewarm cannot read. The album opens and warms its own first
            // page instead; the cover is already warm from the token.
            return []
        }
        var assets: [PHAsset] = []
        let upperBound = min(limit, fetch.count)
        assets.reserveCapacity(upperBound)
        for index in 0..<upperBound {
            assets.append(fetch.object(at: index))
        }
        return assets
    }


    private nonisolated static func item(for collection: PHAssetCollection, imageOptions: PHFetchOptions) -> AlbumItem? {
        let assets = PHAsset.fetchAssets(in: collection, options: imageOptions)
        guard assets.count > 0 else { return nil }
        return AlbumItem(
            id: collection.localIdentifier,
            title: collection.localizedTitle ?? "Album",
            count: assets.count,
            kind: .collection(collection),
            coverAsset: assets.firstObject,
            isShared: collection.assetCollectionSubtype == .albumCloudShared
        )
    }
}


/// Pages one album's photos, joining PHAssets with their indexed metadata.
@MainActor
@Observable
final class AlbumDetailModel: PhotoBrowsingSource {
    static let pageSize = 120

    private let metadataStore: MetadataStore
    private let database: AppDatabase
    private let photoLibrary: PhotoLibraryService
    private let indexPipeline: IndexPipeline
    private let libraryQueries: LibraryQueries?
    /// Where this album's assets come from, in the order they are shown.
    ///
    /// Two shapes because two kinds of album: PhotoKit hands back a live
    /// `PHFetchResult` for a real collection, while a capture kind served by
    /// the index is a list of ids the database ordered — and that order is the
    /// answer, so it is kept rather than handed back to PhotoKit to redo.
    private enum AssetSource {
        case fetch(PHFetchResult<PHAsset>)
        case ordered([PHAsset])

        var count: Int {
            switch self {
            case .fetch(let result): result.count
            case .ordered(let assets): assets.count
            }
        }

        func object(at index: Int) -> PHAsset {
            switch self {
            case .fetch(let result): result.object(at: index)
            case .ordered(let assets): assets[index]
            }
        }
    }

    private var source: AssetSource
    /// True once the index has been asked for a `capturedKind` album's photos,
    /// so an empty answer stays empty instead of being re-queried on every
    /// paging trigger.
    private var hasResolvedIndexedAssets = false
    /// True between asking the index for a list (a capture-kind album's, or an
    /// advanced query's) and the answer arriving.
    private var isAwaitingIndex = false
    /// True once an advanced query's list has been asked for since the last
    /// restart.
    private var hasResolvedAdvanced = false
    /// The album's ids, for counting a query inside it while the Advanced
    /// sheet is being filled. Order does not matter for a count.
    private var cachedAlbumIds: [String]?
    /// True while an advanced query's matches are still arriving chunk by
    /// chunk: the source can grow, so running out of it is not the end.
    private var isStreaming = false
    /// The lookup in flight for an advanced query, cancelled on restart.
    private var advancedTask: Task<Void, Never>?
    /// Photos ShotDex stitched into a panorama, read from the index once per
    /// model (off the main actor) for the Panoramas capture-kind filter.
    private var stitchedPanoramaIds: [String] = []
    /// Photos the original check found on this device, for the Filter menu's
    /// "Original on This iPhone" (FS-06.10 §4). Re-read as the check moves.
    /// Empty while the toggle is off: 55k ids are not read for nothing.
    private var originalOnDeviceIds: [String] = []
    /// The same ids for membership tests (`matchingIds`).
    private var originalOnDeviceIdSet: Set<String> = []
    /// Which `refreshOriginalOnDevice` read is the latest.
    private var originalReadToken = 0
    /// The Unsupported RAW filter's ids, from the index (FS-03.04b AC-13).
    private let unsupportedRAWIndex: UnsupportedRAWIndex
    /// Stars and flags, answered by identifier in the album's fetch (FS-01.12 §7).
    private let photoMarks: PhotoMarks
    let sourceAlbum: PHAssetCollection?
    /// The album this model is paging, kept so a sort change can re-fetch.
    private let albumKind: AlbumItem.Kind
    private let albumId: String
    private(set) var sortOrder: AlbumSortOrder
    /// What the Filter menu narrows the album to (FS-06.09). Owned by the
    /// screen and handed back when the model is rebuilt, so a library change
    /// does not drop it.
    private(set) var filter: AlbumFilter
    /// The album's size before filtering — the "of 40" in "12 of 40", and
    /// whether the Filter menu has anything to act on.
    private(set) var unfilteredCount = 0
    /// Bumped when the order changes. The grid reloads on a content-version
    /// change; a re-sort keeps the same photos and the same count, so nothing
    /// else would tell it the list it is showing is no longer the list.
    private(set) var contentVersion = 0

    private(set) var photos: [PhotoMetadata] = []
    private(set) var assetsById: [String: PHAsset] = [:]
    private(set) var hasMorePages = true
    /// Latest in-place deletion, published in the same update as the pruned
    /// list so the grid animates the tiles out instead of reloading.
    private(set) var lastRemoval: PhotoGridRemoval?
    /// Ids of the tail of `photos`; O(1) membership test replaces the
    /// per-tile-appear `firstIndex` scan that lagged scrolling on big grids.
    private var pageTriggerIds: Set<String> = []

    /// Paging cursor into the immutable `source` snapshot. Tracked
    /// separately from `photos.count` because deletions prune `photos`
    /// without shifting the snapshot's indexes.
    private var nextFetchIndex = 0
    /// Deleted asset ids that may still sit in the `source` snapshot;
    /// skipped when later pages reach them.
    private var deletedIds: Set<String> = []

    init(album: AlbumItem, dependencies: AppDependencies, filter: AlbumFilter = AlbumFilter()) {
        self.metadataStore = dependencies.metadataStore
        self.database = dependencies.database
        self.photoLibrary = dependencies.photoLibrary
        self.indexPipeline = dependencies.indexPipeline
        self.libraryQueries = dependencies.libraryQueries
        self.unsupportedRAWIndex = dependencies.unsupportedRAWIndex
        self.photoMarks = dependencies.photoMarks
        self.albumKind = album.kind
        self.albumId = album.id
        let order = AlbumSortStore.order(for: album.id, isSmartAlbum: album.isSmart)
        self.sortOrder = order
        self.filter = filter

        switch album.kind {
        case .allPhotos:
            self.sourceAlbum = nil
        case .collection(let collection):
            self.sourceAlbum = collection.assetCollectionType == .album
                && collection.canPerform(.addContent)
                ? collection
                : nil
        case .capturedKind:
            // A query, not a container: nothing can be added to it.
            self.sourceAlbum = nil
        }
        assert(!AlbumFilterPredicate.needsIndex(filter.criteria), "Album filters carry Photos-answerable rows only")
        self.source = .ordered([])
        self.source = makeSource()
        if case .capturedKind = album.kind {} else {
            self.unfilteredCount = filter.isActive
                ? Self.fetch(key: fetchKey, order: order, filter: nil).count
                : source.count
        }
        loadIndexFacts()
    }

    /// The index reads the album needs besides its pages — a capture-kind
    /// album's unfiltered size and the stitched-panorama ids — made off the
    /// main actor. A Panoramas filter already applied is rebuilt once the ids
    /// arrive.
    private func loadIndexFacts() {
        guard let libraryQueries else { return }
        let kind = albumKind
        Task { [weak self] in
            let stitched = (try? await libraryQueries.stitchedPanoramaIds()) ?? []
            var total: Int?
            if case .capturedKind(let subtype) = kind {
                var criteria = FilterCriteria()
                criteria.mediaSubtypes = [subtype]
                total = try? await libraryQueries.count(matchingAll: [.criteria(criteria)])
            }
            guard let self else { return }
            if let total { self.unfilteredCount = total }
            let changed = stitched != self.stitchedPanoramaIds
            self.stitchedPanoramaIds = stitched
            // Only a Photos fetch uses the ids; an index-served album already
            // matches stitched panoramas in SQL.
            let isPhotosFetch: Bool
            if case .capturedKind = self.albumKind { isPhotosFetch = false } else { isPhotosFetch = true }
            if changed, isPhotosFetch, self.filter.advancedQuery == nil,
               self.filter.criteria.mediaSubtypes.contains(.panorama) {
                self.restart()
            }
        }
        // A model rebuilt with the toggle already on (a library change)
        // reads the ids now; with it off they are never read.
        if filter.criteria.originalOnDeviceOnly {
            isAwaitingIndex = true
            Task { [weak self] in await self?.refreshOriginalOnDevice(force: true) }
        }
    }

    /// Re-reads which photos the original check has found on this device,
    /// and re-pages when that moved what "Original on This iPhone" shows
    /// (FS-06.10 §4). The screen calls it as the check advances, throttled.
    /// `force` re-pages even when the ids did not move — the toggle just
    /// turned on and the source was built without them. One read per call.
    func refreshOriginalOnDevice(force: Bool = false) async {
        guard let libraryQueries, filter.criteria.originalOnDeviceOnly else { return }
        originalReadToken &+= 1
        let token = originalReadToken
        // Sorted by the query, so equal lists compare equal.
        let onDevice = (try? await libraryQueries.originalOnDeviceIds()) ?? []
        // A newer read, or the toggle turned off while this one ran.
        guard token == originalReadToken, filter.criteria.originalOnDeviceOnly else { return }
        guard force || onDevice != originalOnDeviceIds else { return }
        originalOnDeviceIds = onDevice
        originalOnDeviceIdSet = Set(onDevice)
        restart()
    }

    /// The album, as values another thread can refetch it from — no PhotoKit
    /// object crosses into a detached task.
    private enum FetchKey: Sendable {
        case allPhotos
        case collection(localIdentifier: String)
        case indexed
    }

    private var fetchKey: FetchKey {
        switch albumKind {
        case .allPhotos: .allPhotos
        case .collection(let collection): .collection(localIdentifier: collection.localIdentifier)
        case .capturedKind: .indexed
        }
    }

    /// Whether this album has an arrangement of its own to offer. A smart
    /// album is a query, so "Album Order" would mean nothing there.
    var supportsAlbumOrder: Bool {
        if case .collection(let collection) = albumKind {
            return collection.assetCollectionType == .album
        }
        return false
    }

    /// Re-orders the album and starts its paging again from the top.
    func setSortOrder(_ order: AlbumSortOrder) {
        guard order != sortOrder else { return }
        sortOrder = order
        AlbumSortStore.setOrder(order, for: albumId)
        restart()
    }

    /// Narrows the album and starts its paging again from the top.
    func setFilter(_ newValue: AlbumFilter) {
        guard newValue != filter else { return }
        assert(!AlbumFilterPredicate.needsIndex(newValue.criteria), "Album filters carry Photos-answerable rows only")
        let turnsOnOriginal = newValue.criteria.originalOnDeviceOnly && !filter.criteria.originalOnDeviceOnly
        filter = newValue
        if !newValue.criteria.originalOnDeviceOnly {
            originalOnDeviceIds = []
            originalOnDeviceIdSet = []
        }
        if turnsOnOriginal, libraryQueries != nil {
            // The ids are read first, then the album pages once with them —
            // not once empty and again a moment later. Selection pruning waits.
            isAwaitingIndex = true
            Task { [weak self] in await self?.refreshOriginalOnDevice(force: true) }
        } else {
            restart()
        }
    }

    /// Rebuilds the source for the current order and filter and pages from
    /// the top. The content version tells the grid the list is a new list,
    /// which a same-count re-sort would not otherwise say.
    private func restart() {
        advancedTask?.cancel()
        advancedTask = nil
        isStreaming = false
        isAwaitingIndex = false
        source = makeSource()
        hasResolvedIndexedAssets = false
        hasResolvedAdvanced = false
        photos = []
        assetsById = [:]
        pageTriggerIds = []
        nextFetchIndex = 0
        hasMorePages = true
        lastRemoval = nil
        deletedIds = []
        contentVersion += 1
        loadNextPage()
    }

    /// The Photos fetch for the current order, narrowed by the quick filters
    /// Photos can answer itself. A capture-kind album's list comes from the
    /// index instead and resolves on first page.
    private func makeSource() -> AssetSource {
        // An advanced query is answered by the index: the list arrives on the
        // first page, like a capture-kind album's.
        if filter.advancedQuery != nil { return .ordered([]) }
        let predicate = AlbumFilterPredicate.predicate(
            for: filter.criteria,
            stitchedPanoramaIds: stitchedPanoramaIds,
            unsupportedRAWIds: Array(unsupportedRAWIndex.assetIds),
            // The album's own fetch has no cheaper way to ask Photos for a
            // list of ids than `localIdentifier IN` chunks. What that costs
            // with ~55k on-device ids is unmeasured (FS-06.10 T9 review).
            originalOnDeviceIds: originalOnDeviceIds,
            marks: photoMarks.filterSnapshot
        )
        return Self.fetch(key: fetchKey, order: sortOrder, filter: predicate)
    }

    /// Of `ids`, the ones the current filter still shows — how a selection
    /// sheds the photos a new filter hides (FS-01.06 §2). Asks Photos for just
    /// those ids rather than walking the whole album.
    ///
    /// Nil while a capture-kind album is still waiting on the index: the list
    /// is not known yet, and an empty answer would clear the selection.
    func matchingIds(among ids: [String]) -> Set<String>? {
        guard !ids.isEmpty else { return [] }
        if isAwaitingIndex || isStreaming { return nil }
        if case .capturedKind = albumKind {
            if !hasResolvedIndexedAssets { return nil }
        } else if filter.advancedQuery != nil, !hasResolvedAdvanced {
            return nil
        }
        switch source {
        case .ordered(let assets):
            let wanted = Set(ids)
            return Set(assets.lazy.map(\.localIdentifier).filter { wanted.contains($0) })
                .subtracting(deletedIds)
        case .fetch:
            // "Original on This iPhone" is a set test here, not a predicate:
            // embedding every on-device id in each chunk's fetch would make
            // Photos evaluate ~110 ORed IN clauses per 500 ids.
            var criteria = filter.criteria
            var ids = ids
            if criteria.originalOnDeviceOnly {
                ids = ids.filter(originalOnDeviceIdSet.contains)
                criteria.originalOnDeviceOnly = false
                if ids.isEmpty { return [] }
            }
            let narrowing = AlbumFilterPredicate.predicate(
                for: criteria,
                stitchedPanoramaIds: stitchedPanoramaIds,
                unsupportedRAWIds: Array(unsupportedRAWIndex.assetIds),
                marks: photoMarks.filterSnapshot
            )
            var result = Set<String>()
            // In chunks: a Select All over a big album is thousands of ids.
            let size = AlbumFilterPredicate.identifierChunkSize
            for start in stride(from: 0, to: ids.count, by: size) {
                let chunk = Array(ids[start..<min(start + size, ids.count)])
                let narrowed = Self.fetch(key: fetchKey, order: sortOrder, filter: narrowing, restrictedTo: chunk)
                if case .fetch(let fetched) = narrowed {
                    fetched.enumerateObjects { asset, _, _ in result.insert(asset.localIdentifier) }
                }
            }
            return result.subtracting(deletedIds)
        }
    }

    private nonisolated static func fetch(
        key: FetchKey,
        order: AlbumSortOrder,
        filter: NSPredicate?,
        restrictedTo ids: [String]? = nil
    ) -> AssetSource {
        let options = PHFetchOptions()
        var predicates = [PhotoLibraryService.browsableMediaPredicate]
        if let filter { predicates.append(filter) }
        if let ids { predicates.append(AlbumFilterPredicate.identifierPredicate(ids) ?? NSPredicate(value: false)) }
        options.predicate = predicates.count == 1
            ? predicates[0]
            : NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        options.sortDescriptors = order.sortDescriptors
        switch key {
        case .allPhotos:
            // All Photos has no arrangement of its own; unsorted there is
            // whatever order PhotoKit happens to hand back.
            options.sortDescriptors = order.sortDescriptors
                ?? [NSSortDescriptor(key: "creationDate", ascending: false)]
            return .fetch(PHAsset.fetchAssets(with: options))
        case .collection(let localIdentifier):
            guard let collection = PHAssetCollection.fetchAssetCollections(
                withLocalIdentifiers: [localIdentifier],
                options: nil
            ).firstObject else { return .ordered([]) }
            return .fetch(PHAsset.fetchAssets(in: collection, options: options))
        case .indexed:
            // Nothing to fetch yet: the list comes from the database, which
            // cannot be read synchronously here. `loadNextPage` resolves it on
            // first use and calls back in.
            return .ordered([])
        }
    }

    var totalCount: Int { source.count }

    /// Every asset in the album as shown (filter and order), read when
    /// called — off the main actor by Quick Video (FS-12.19). A fetch result
    /// is safe to read from any thread.
    func allAssetsLoader() -> @Sendable () -> [PHAsset] {
        let source = source
        return { (0..<source.count).map(source.object(at:)) }
    }

    /// False while the filtered list is still arriving from the index; the
    /// screen prunes the selection when it turns true.
    var isFilterSettled: Bool { !isAwaitingIndex && !isStreaming }

    func loadNextPage() {
        guard hasMorePages else { return }
        if case .capturedKind(let subtype) = albumKind, !hasResolvedIndexedAssets {
            resolveIndexedAssets(for: subtype)
            return
        }
        if filter.advancedQuery != nil, !hasResolvedAdvanced {
            if case .capturedKind = albumKind {} else {
                resolveAdvancedAssets()
                return
            }
        }
        let start = nextFetchIndex
        let end = min(start + Self.pageSize, source.count)
        guard start < end else {
            // Streaming: the next chunk will extend the source and page on.
            if !isStreaming { hasMorePages = false }
            return
        }

        var pageAssets: [PHAsset] = []
        pageAssets.reserveCapacity(end - start)
        for index in start..<end {
            let asset = source.object(at: index)
            guard !deletedIds.contains(asset.localIdentifier) else { continue }
            pageAssets.append(asset)
        }
        nextFetchIndex = end

        let ids = pageAssets.map(\.localIdentifier)
        let indexed = (try? fetchMetadata(ids: ids)) ?? [:]

        for asset in pageAssets {
            assetsById[asset.localIdentifier] = asset
            if let metadata = indexed[asset.localIdentifier] {
                photos.append(metadata)
            } else {
                // Asset not indexed yet — show it with PhotoKit facts only.
                photos.append(.placeholder(for: asset))
            }
        }
        hasMorePages = isStreaming || nextFetchIndex < source.count
        pageTriggerIds = Set(photos.suffix(30).map(\.assetId))
    }

    /// Asks the index which photos are this capture kind, then turns those ids
    /// into assets **once**, keeping the database's order.
    ///
    /// The order is the database's rather than PhotoKit's on purpose: a fetch
    /// by identifiers does not promise to come back in the order it was asked,
    /// and this list is already sorted by the column the user picked.
    private func resolveIndexedAssets(for subtype: PhotoMediaSubtype) {
        hasResolvedIndexedAssets = true
        guard let libraryQueries else { return }
        var criteria = FilterCriteria()
        criteria.mediaSubtypes = [subtype]
        let sort = sortOrder.librarySort
        let narrowing: LibraryQueries.IndexFilter = filter.advancedQuery.map { .query($0) }
            ?? .criteria(filter.criteria)
        let requestedFilter = filter
        isAwaitingIndex = true
        Task { [weak self] in
            let ids = (try? await libraryQueries.gridItems(
                matchingAll: [.criteria(criteria), narrowing],
                sort: sort
            ))?.map(\.assetId) ?? []
            // A newer filter or order has started its own lookup.
            guard let self, self.filter == requestedFilter, self.sortOrder.librarySort == sort else { return }
            let byId = PhotoLibraryService.fetchAssets(ids: ids)
                .reduce(into: [String: PHAsset]()) { $0[$1.localIdentifier] = $1 }
            // Ids the library no longer has simply drop out — the index can be
            // a moment behind a deletion.
            self.isAwaitingIndex = false
            self.source = .ordered(ids.compactMap { byId[$0] })
            self.loadNextPage()
        }
    }

    /// An album's Advanced Filter (FS-06.09): the album's ids walked in its
    /// current order **a chunk at a time**, the index asked which of each chunk
    /// match, and the matches appended as they come — so the first page shows
    /// after the first chunk instead of after the whole album, and Album Order
    /// still means the album's own arrangement.
    private func resolveAdvancedAssets() {
        hasResolvedAdvanced = true
        guard let libraryQueries, let advanced = filter.advancedQuery else { return }
        isAwaitingIndex = true
        isStreaming = true
        source = .ordered([])
        let key = fetchKey
        let order = sortOrder
        advancedTask = Task { [weak self] in
            var albumIds: [String] = []
            for await chunk in Self.albumIdChunks(key: key, order: order) {
                albumIds += chunk
                let matching = Set((try? await libraryQueries.gridItems(
                    matchingAll: [.query(advanced)],
                    restrictedTo: chunk,
                    sort: .default
                ))?.map(\.assetId) ?? [])
                guard !Task.isCancelled, let self else { return }
                let kept = chunk.filter(matching.contains)
                let byId = PhotoLibraryService.fetchAssets(ids: kept)
                    .reduce(into: [String: PHAsset]()) { $0[$1.localIdentifier] = $1 }
                self.appendStreamed(kept.compactMap { byId[$0] })
            }
            guard !Task.isCancelled, let self else { return }
            self.cachedAlbumIds = albumIds
            self.isStreaming = false
            self.isAwaitingIndex = false
            self.hasMorePages = self.nextFetchIndex < self.source.count
        }
    }

    /// Adds one chunk's matches to the end of the list, and pages them in when
    /// the grid has already shown everything before them.
    private func appendStreamed(_ assets: [PHAsset]) {
        guard case .ordered(let existing) = source else { return }
        let caughtUp = nextFetchIndex >= existing.count
        source = .ordered(existing + assets)
        if !assets.isEmpty, caughtUp || photos.count < Self.pageSize {
            loadNextPage()
        }
    }

    /// How many of the album's photos a query matches — the Advanced sheet's
    /// live count, inside the album rather than across the library.
    func countMatching(_ query: SmartAlbumQuery) async -> Int {
        guard let libraryQueries else { return 0 }
        if case .capturedKind(let subtype) = albumKind {
            var criteria = FilterCriteria()
            criteria.mediaSubtypes = [subtype]
            return (try? await libraryQueries.count(matchingAll: [.criteria(criteria), .query(query)])) ?? 0
        }
        let ids: [String]
        if let cachedAlbumIds {
            ids = cachedAlbumIds
        } else {
            var collected: [String] = []
            for await chunk in Self.albumIdChunks(key: fetchKey, order: sortOrder) {
                collected += chunk
            }
            ids = collected
            cachedAlbumIds = ids
        }
        return (try? await libraryQueries.count(matchingAll: [.query(query)], restrictedTo: ids)) ?? 0
    }

    /// The album's ids in display order, a chunk at a time. Walks the fetch on
    /// a detached task — only the key and the ids cross threads — and stops as
    /// soon as the consumer stops listening.
    private nonisolated static func albumIdChunks(
        key: FetchKey,
        order: AlbumSortOrder,
        size: Int = 2_000
    ) -> AsyncStream<[String]> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                guard case .fetch(let result) = fetch(key: key, order: order, filter: nil) else {
                    continuation.finish()
                    return
                }
                var start = 0
                while start < result.count, !Task.isCancelled {
                    let end = min(start + size, result.count)
                    var chunk: [String] = []
                    chunk.reserveCapacity(end - start)
                    result.enumerateObjects(at: IndexSet(integersIn: start..<end), options: []) { asset, _, _ in
                        chunk.append(asset.localIdentifier)
                    }
                    continuation.yield(chunk)
                    start = end
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func loadNextPageIfNeeded(currentItem: PhotoMetadata) {
        guard pageTriggerIds.contains(currentItem.assetId) else { return }
        loadNextPage()
    }

    // MARK: PhotoBrowsingSource

    var photoCount: Int { photos.count }

    func photoId(at index: Int) -> String? {
        photos.indices.contains(index) ? photos[index].assetId : nil
    }

    func index(of assetId: String) -> Int? {
        photos.firstIndex { $0.assetId == assetId }
    }

    func metadata(for assetId: String) -> PhotoMetadata? {
        photos.first { $0.assetId == assetId }
    }

    func asset(for assetId: String) -> PHAsset? {
        assetsById[assetId]
    }

    /// Pager variant of the paging trigger: top up when the viewer nears
    /// the end of the loaded pages.
    func loadNextPageIfNeeded(currentIndex: Int) {
        guard currentIndex >= photos.count - 30 else { return }
        loadNextPage()
    }

    /// Deletes the given assets via PhotoKit (system shows its own confirm
    /// dialog), then syncs the local index and in-memory state.
    /// Throws `PHPhotosError.userCancelled` if the user cancels.
    /// Takes assets out of this album but leaves them in the library. The grid
    /// prunes exactly like a delete — from this screen's point of view the rows
    /// are gone either way — but the photos and their indexed metadata survive,
    /// so no `metadataStore.deleteAssets` here.
    func removeFromAlbum(ids: Set<String>) async throws {
        guard let sourceAlbum else { return }
        let assets = ids.compactMap { assetsById[$0] }
        guard !assets.isEmpty else { return }
        try await photoLibrary.removeAssets(assets, from: sourceAlbum)
        deletedIds.formUnion(ids)
        unfilteredCount = max(0, unfilteredCount - ids.count)
        lastRemoval = .next(after: lastRemoval, removing: ids)
        photos.removeAll { ids.contains($0.assetId) }
        pageTriggerIds = Set(photos.suffix(30).map(\.assetId))
        for id in ids {
            assetsById.removeValue(forKey: id)
        }
    }

    func deleteAssets(ids: Set<String>) async throws {
        let assets = ids.compactMap { assetsById[$0] }
        guard !assets.isEmpty else { return }
        try await photoLibrary.deleteAssetsCheckingServer(assets)
        // PhotoKit is the source of truth; prune the DB rows right away so
        // the grid doesn't show stale entries until the next index run.
        try? metadataStore.deleteAssets(ids: Array(ids))
        deletedIds.formUnion(ids)
        unfilteredCount = max(0, unfilteredCount - ids.count)
        lastRemoval = .next(after: lastRemoval, removing: ids)
        photos.removeAll { ids.contains($0.assetId) }
        pageTriggerIds = Set(photos.suffix(30).map(\.assetId))
        for id in ids {
            assetsById.removeValue(forKey: id)
        }
    }

    func deleteAsset(id: String) async throws {
        try await deleteAssets(ids: [id])
    }

    func syncFavorite(assetId: String, isFavorite: Bool) {
        try? metadataStore.updateFavorite(assetId: assetId, isFavorite: isFavorite)
        if let index = photos.firstIndex(where: { $0.assetId == assetId }) {
            photos[index].isFavorite = isFavorite
        }
    }

    func refreshMetadataAfterDownload(assetId: String) async -> PhotoMetadata? {
        guard let updated = await indexPipeline.indexSingle(assetId: assetId) else { return nil }
        // Keep the in-memory page (this source serves metadata from `photos`).
        if let index = photos.firstIndex(where: { $0.assetId == assetId }) {
            photos[index] = updated
        }
        return updated
    }

    private func fetchMetadata(ids: [String]) throws -> [String: PhotoMetadata] {
        guard !ids.isEmpty else { return [:] }
        let rows = try database.reader.read { db in
            try PhotoMetadata.fetchAll(db, keys: ids)
        }
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.assetId, $0) })
    }
}


/// The Albums list as last shown, kept in Caches so a cold start opens on it
/// instead of an empty screen while every album is counted again. Only ids,
/// titles and counts are stored; collections and covers are fetched back by id
/// in two batched PhotoKit calls. A stale count is replaced by the real load a
/// moment later; a deleted album simply does not come back.
enum AlbumsListCache {
    struct Snapshot: @unchecked Sendable {
        var albums: [AlbumItem]
        var smartAlbums: [SmartAlbumTokenItem]
        var onThisDayCount: Int
        var onThisDayPhotos: [PHAsset]
        var onThisDaySeed: UInt64?
    }

    private struct Stored: Codable {
        struct Album: Codable {
            var id: String
            var title: String
            var count: Int
            /// "collection", "allPhotos" or "captured:<subtype>".
            var kind: String
            var group: String
            var symbolName: String?
            var isSmart: Bool
            var isShared: Bool
            var coverId: String?
        }
        struct Smart: Codable {
            var id: String
            var count: Int
            var coverId: String?
        }
        var version = 1
        var albums: [Album]
        var smart: [Smart]
        var onThisDayCount: Int
        var onThisDayPhotoIds: [String]?
        var onThisDaySeed: UInt64?
    }

    private static var url: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("albums-list.json")
    }

    private static func groupName(_ group: AlbumGroup) -> String {
        switch group {
        case .suggested: "suggested"
        case .mediaType: "mediaType"
        case .utility: "utility"
        case .user: "user"
        case .shared: "shared"
        }
    }

    private static func group(named name: String) -> AlbumGroup {
        switch name {
        case "suggested": .suggested
        case "mediaType": .mediaType
        case "utility": .utility
        case "shared": .shared
        default: .user
        }
    }

    static func save(_ snapshot: Snapshot) {
        guard let url else { return }
        let albums = snapshot.albums.map { item -> Stored.Album in
            let kind: String
            switch item.kind {
            case .allPhotos: kind = "allPhotos"
            case .collection: kind = "collection"
            case .capturedKind(let subtype): kind = "captured:" + subtype.rawValue
            }
            return Stored.Album(id: item.id, title: item.title, count: item.count, kind: kind,
                                group: groupName(item.group), symbolName: item.symbolName,
                                isSmart: item.isSmart, isShared: item.isShared,
                                coverId: item.coverAsset?.localIdentifier)
        }
        let stored = Stored(
            albums: albums,
            smart: snapshot.smartAlbums.map { .init(id: $0.album.id, count: $0.count, coverId: $0.coverAsset?.localIdentifier) },
            onThisDayCount: snapshot.onThisDayCount,
            onThisDayPhotoIds: snapshot.onThisDayPhotos.map(\.localIdentifier),
            onThisDaySeed: snapshot.onThisDaySeed
        )
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func restore(smartAlbumStore: SmartAlbumStore?) -> Snapshot? {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) != .notDetermined,
              let url, let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.version == 1
        else { return nil }
        let collectionIds = stored.albums.filter { $0.kind == "collection" }.map(\.id)
        var collections: [String: PHAssetCollection] = [:]
        if !collectionIds.isEmpty {
            PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: collectionIds, options: nil)
                .enumerateObjects { collection, _, _ in collections[collection.localIdentifier] = collection }
        }
        let coverIds = stored.albums.compactMap(\.coverId) + stored.smart.compactMap(\.coverId)
            + (stored.onThisDayPhotoIds ?? [])
        var covers: [String: PHAsset] = [:]
        for asset in PhotoLibraryService.fetchAssets(ids: Array(Set(coverIds))) {
            covers[asset.localIdentifier] = asset
        }
        let albums = stored.albums.compactMap { album -> AlbumItem? in
            let kind: AlbumItem.Kind
            if album.kind == "allPhotos" {
                kind = .allPhotos
            } else if album.kind.hasPrefix("captured:"),
                      let subtype = PhotoMediaSubtype(rawValue: String(album.kind.dropFirst("captured:".count))) {
                kind = .capturedKind(subtype)
            } else if let collection = collections[album.id] {
                kind = .collection(collection)
            } else {
                return nil
            }
            return AlbumItem(id: album.id, title: album.title, count: album.count, kind: kind,
                             coverAsset: album.coverId.flatMap { covers[$0] }, group: group(named: album.group),
                             symbolName: album.symbolName, isSmart: album.isSmart, isShared: album.isShared)
        }
        guard !albums.isEmpty else { return nil }
        let savedSmart = Dictionary(stored.smart.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let smartAlbums = ((try? smartAlbumStore?.fetchAllOrdered()) ?? []).compactMap { album -> SmartAlbumTokenItem? in
            guard let saved = savedSmart[album.id] else { return nil }
            return SmartAlbumTokenItem(album: album, count: saved.count, coverAsset: saved.coverId.flatMap { covers[$0] })
        }
        return Snapshot(albums: albums, smartAlbums: smartAlbums, onThisDayCount: stored.onThisDayCount,
                        onThisDayPhotos: (stored.onThisDayPhotoIds ?? []).compactMap { covers[$0] },
                        onThisDaySeed: stored.onThisDaySeed)
    }
}
