import Photos
import SwiftUI

/// Backs the smart-album detail grid. The album's photos are the result of
/// replaying its saved `FilterCriteria` through `LibraryQueries` — so this
/// mirrors `LibraryModel` (query-driven, whole set loaded once) rather
/// than `AlbumDetailModel` (paged over a `PHFetchResult`). Trimmed: no
/// index pipeline UI, no PhotoKit fast path, no auto-retry.
@MainActor
@Observable
final class SmartAlbumDetailModel {
    private let libraryQueries: LibraryQueries
    private let metadataStore: MetadataStore
    private let photoLibrary: PhotoLibraryService
    private let pipeline: IndexPipeline
    /// The saved conditions — replaced in place when the album is edited from
    /// this screen (FS-06.08 §3c D4).
    private(set) var query: SmartAlbumQuery
    private let albumId: String
    private let sourceStore: SourceStore
    private let database: AppDatabase

    /// Newest or oldest first, remembered per album (FS-06.01b §3). A smart
    /// album is a query, so there is no album order to offer.
    private(set) var sortOrder: AlbumSortOrder
    /// The Filter menu's narrowing (FS-06.09): ANDed onto the saved query,
    /// never written into it.
    private(set) var filter = AlbumFilter()
    /// Matches of the saved query alone — the "of 20" while filtering.
    private(set) var unfilteredCount = 0

    /// Matching rows in display sort order (newest first = top of the grid;
    /// top-anchored, so no reverse — unlike the bottom-anchored Library grid).
    private(set) var items: [LibraryGridItem] = [] {
        // Once per load, not per selection change (22i10 R1): the selection
        // counts its images against this set.
        didSet { imageIds = Set(items.lazy.filter { $0.mediaType == PHAssetMediaType.image.rawValue }.map(\.assetId)) }
    }
    /// The ids of `items` that are images, by the index's media type.
    @ObservationIgnored private(set) var imageIds: Set<String> = []
    /// Bumped when the content is replaced (initial load, delete) so the grid
    /// re-anchors.
    private(set) var contentGeneration = 0
    /// Bumped when an async PHAsset chunk becomes available; visible cells
    /// reconfigure in place without rebuilding/re-anchoring the grid.
    private(set) var contentRefreshGeneration = 0
    /// Tells the grid that PhotoKit assets for some rows have arrived.
    @ObservationIgnored let assetLoadSignal = GridAssetLoadSignal()
    /// Latest in-place deletion, published in the same update as the pruned
    /// list so the grid animates the tiles out instead of reloading.
    private(set) var lastRemoval: PhotoGridRemoval?
    private(set) var isLoading = false
    /// Which `load()` is the latest; earlier ones finishing late are dropped.
    @ObservationIgnored private var loadToken = 0
    /// Source names by id, for the Source chip (FS-19.07 §7).
    private(set) var sourceNames: [String: String] = [:]
    /// The on-server check's line under the conditions, when a condition
    /// is `Source is <server>` (FS-19.07 §7); empty otherwise.
    private(set) var onServerLines: [String] = []
    /// Checked out of total while photos are left to check, for the
    /// header's bar; nil once every photo has an answer or the album has no
    /// server condition.
    private(set) var onServerFraction: Double?

    var matchCount: Int { items.count }

    /// Bounded, non-blocking PHAsset resolution for grid tiles (same policy as
    /// Library). Cache misses paint placeholders while the chunk resolves.
    @ObservationIgnored private let assetCache: AsyncChunkedLookupCache<PHAsset>

    init(album: SmartAlbum, libraryQueries: LibraryQueries, metadataStore: MetadataStore,
         photoLibrary: PhotoLibraryService, pipeline: IndexPipeline, database: AppDatabase) {
        self.libraryQueries = libraryQueries
        self.metadataStore = metadataStore
        self.photoLibrary = photoLibrary
        self.pipeline = pipeline
        self.query = album.query
        self.albumId = album.id
        // Last answer first (user 2026-11-11: the bar came seconds after the
        // album opened — the count is ~3 s of SQL at 55,000 photos): the
        // cached line shows at once and the fresh one replaces it.
        if let cached = OnServerLineCache.value(albumId: album.id) {
            onServerLines = cached.lines
            onServerFraction = cached.fraction
        }
        self.sourceStore = SourceStore(database: database)
        self.database = database
        self.sortOrder = AlbumSortStore.order(for: album.id, isSmartAlbum: true)
        let assetCache = AsyncChunkedLookupCache<PHAsset>(
            chunkSize: 120,
            maxChunks: 6,
            fetch: { ids in
                var byId: [String: PHAsset] = [:]
                for asset in PhotoLibraryService.fetchAssets(ids: ids) {
                    byId[asset.localIdentifier] = asset
                }
                return byId
            }
        )
        self.assetCache = assetCache
        // Straight to the grid's tiles that lack an asset — not a version
        // bump, which re-ran the screen and every visible tile per chunk.
        assetCache.onChunkLoaded = { [weak self] in
            self?.assetLoadSignal.fire()
        }
    }

    /// Reads the check's progress for the album's first Also on Server
    /// condition (or a Source condition on a server, not yet rewritten) —
    /// after each batch the check runs.
    func refreshOnServer(_ check: OnServerCheck, isLimited: Bool) async {
        var progress: OnServerProgress?
        onServerLines = await Self.onServerLines(query: query, check: check, database: database,
                                                 sourceNames: sourceNames, isLimited: isLimited, progress: &progress)
        onServerFraction = progress.flatMap { $0.total > $0.checked && $0.total > 0 ? Double($0.checked) / Double($0.total) : nil }
        OnServerLineCache.store(.init(lines: onServerLines, fraction: onServerFraction), albumId: albumId)
    }

    /// The on-server check's lines for a query with a server condition
    /// (FS-19.07 §7); empty when it has none. Also the Mac's smart album
    /// header, which shows the album through the Library grid.
    static func onServerLines(query: SmartAlbumQuery, check: OnServerCheck, database: AppDatabase,
                              sourceNames: [String: String], isLimited: Bool) async -> [String] {
        var progress: OnServerProgress?
        return await onServerLines(query: query, check: check, database: database, sourceNames: sourceNames,
                                   isLimited: isLimited, progress: &progress)
    }

    /// The same, handing back the counts the lines were made from.
    static func onServerLines(query: SmartAlbumQuery, check: OnServerCheck, database: AppDatabase,
                              sourceNames: [String: String], isLimited: Bool,
                              progress found: inout OnServerProgress?) async -> [String] {
        let store = SourceStore(database: database)
        let servers = (try? await Task.detached { try store.serverConnections() }.value) ?? [:]
        guard let rule = query.cleaned.allRules.first(where: {
            ($0.field == .alsoOnServer || $0.field == .source) && servers[$0.text] != nil
        }) else {
            return []
        }
        let queries = OnServerProgressQueries(database: database)
        let folder = rule.folder
        let caught = check.caughtDevices
        let shared = SharedIndexStore(database: database)
        let sourceId = rule.text
        // One read at a time, shared with every screen that asks (OnServerReadGate).
        let progress = await OnServerReadGate.shared.value("progress:\(sourceId):\(folder ?? "")", database: database) {
            try queries.progress(sourceId: sourceId, folder: folder)
        } ?? OnServerProgress()
        found = progress
        let names = (try? await Task.detached { try shared.deviceNames(caught) }.value) ?? [:]
        let wait = check.waits[rule.text] ?? (progress.checked < progress.total ? check.photosWait : nil)
        return OnServerProgressLine.lines(.init(
            progress: progress, wait: wait, finishedAt: check.finishedAt,
            sourceName: sourceNames[rule.text] ?? "", folder: folder, isLimited: isLimited,
            mismatchFrom: caught.map { names[$0] }, thisDevice: Self.thisDevice
        ))
    }

    private static var thisDevice: OnServerProgressLine.ThisDevice {
        #if os(macOS)
        .mac
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        #endif
    }

    /// The album was edited here: new conditions, same grid, reloaded in
    /// place — no leaving and coming back (FS-06.08 §3c D4).
    func setQuery(_ newQuery: SmartAlbumQuery) async {
        guard newQuery != query else { return }
        query = newQuery
        await load()
    }

    func setSortOrder(_ order: AlbumSortOrder) async {
        guard order != sortOrder, order != .albumOrder else { return }
        sortOrder = order
        AlbumSortStore.setOrder(order, for: albumId)
        await load()
    }

    func setFilter(_ newValue: AlbumFilter) async {
        guard newValue != filter else { return }
        filter = newValue
        await load()
    }

    /// How many of the album's photos a query would leave — the Advanced
    /// sheet's live count, on top of the saved query.
    func countMatching(_ advanced: SmartAlbumQuery) async -> Int {
        (try? await libraryQueries.count(matchingAll: [.query(query), .query(advanced)])) ?? 0
    }

    func load() async {
        // Every observed write re-renders the screen, and the live refresh
        // calls this every few seconds: write only what changed.
        if !isLoading { isLoading = true }
        loadToken &+= 1
        let token = loadToken
        let sourceStore = self.sourceStore
        let names = await Task.detached(priority: .userInitiated) {
            Dictionary(((try? sourceStore.sources()) ?? []).map { ($0.id, $0.name) }) { first, _ in first }
        }.value
        if names != sourceNames { sourceNames = names }
        var filters: [LibraryQueries.IndexFilter] = [.query(query)]
        if let advanced = filter.advancedQuery {
            filters.append(.query(advanced))
        } else if !filter.criteria.isEmpty {
            filters.append(.criteria(filter.criteria))
        }
        let requested = (filter, sortOrder)
        // A read that fails — cut off by a cancelled task, or busy while the
        // on-server check writes — keeps the grid it has. Taking it as "no
        // matches" emptied the album a few minutes into a check (iPad
        // 2026-11-11: each batch cancelled the reload of the one before).
        let rows: [LibraryGridItem]
        do {
            rows = try await libraryQueries.gridItems(matchingAll: filters, sort: sortOrder.librarySort)
        } catch {
            if token == loadToken { isLoading = false }
            return
        }
        let total = filter.isActive
            ? ((try? await libraryQueries.count(matchingAll: [.query(query)])) ?? 0)
            : rows.count
        // A newer load has started — a new filter or order, or a reload for
        // fresh data (an original-check batch, FS-06.10) — and that load, not
        // this one, says what the grid shows and when loading is over. Without
        // the token an older load finishing last would put stale rows back.
        guard token == loadToken, requested == (filter, sortOrder) else { return }
        isLoading = false
        if unfilteredCount != total { unfilteredCount = total }
        // The library-change reload after our own delete returns the list we
        // already pruned: refresh tiles in place, keep the scroll position.
        // The live refresh mostly finds nothing new: then nothing changes —
        // no observed write, no re-render of the screen or its tiles.
        if rows == items { return }
        let sameList = rows.count == items.count
            && zip(rows, items).allSatisfy { $0.assetId == $1.assetId }
        items = rows
        if sameList {
            contentRefreshGeneration &+= 1
        } else {
            assetCache.replaceKeys(items.map(\.assetId))
            contentGeneration &+= 1
        }
    }

    /// Returns immediately; a miss starts an off-main chunk lookup.
    func asset(atFlatIndex index: Int) -> PHAsset? {
        assetCache.value(at: index)
    }

    // MARK: Deletion

    /// Deletes via PhotoKit (system confirm dialog), prunes the DB, and drops
    /// the rows locally. Throws `PHPhotosError.userCancelled` on cancel.
    /// `checkingServer` false when `PhotoDeletionFlow` has already asked
    /// the server (FS-19.07 §9).
    func deleteAssets(ids: Set<String>, checkingServer: Bool = true) async throws {
        let assets = PhotoLibraryService.fetchAssets(ids: Array(ids))
        guard !assets.isEmpty else { return }
        if checkingServer {
            try await photoLibrary.deleteAssetsCheckingServer(assets)
        } else {
            try await photoLibrary.deleteAssets(assets)
        }
        try? metadataStore.deleteAssets(ids: Array(ids))
        lastRemoval = .next(after: lastRemoval, removing: ids)
        items.removeAll { ids.contains($0.assetId) }
        assetCache.replaceKeys(items.map(\.assetId))
        // The grid consumes this bump together with `lastRemoval`; it is the
        // fallback reload if the removal cannot be applied in place.
        contentGeneration &+= 1
    }

    /// After a deletion through the sources (FS-19.04 §2): a smart album
    /// matches folder and server photos too, and no PhotoKit change says
    /// they went.
    func removeDeleted(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        lastRemoval = .next(after: lastRemoval, removing: ids)
        items.removeAll { ids.contains($0.assetId) }
        assetCache.replaceKeys(items.map(\.assetId))
        contentGeneration &+= 1
    }
}

// MARK: PhotoBrowsingSource

extension SmartAlbumDetailModel: PhotoBrowsingSource {
    var photoCount: Int { items.count }

    func photoId(at index: Int) -> String? {
        items.indices.contains(index) ? items[index].assetId : nil
    }

    func index(of assetId: String) -> Int? {
        items.firstIndex { $0.assetId == assetId }
    }

    func metadata(for assetId: String) -> PhotoMetadata? {
        if let row = (try? libraryQueries.metadata(assetId: assetId)) ?? nil {
            return row
        }
        return PhotoLibraryService.fetchAssets(ids: [assetId]).first
            .map { PhotoMetadata.placeholder(for: $0) }
    }

    func asset(for assetId: String) -> PHAsset? {
        PhotoLibraryService.fetchAssets(ids: [assetId]).first
    }

    /// Whole matching set is loaded at once — nothing to page.
    func loadNextPageIfNeeded(currentIndex: Int) {}

    func syncFavorite(assetId: String, isFavorite: Bool) {
        try? metadataStore.updateFavorite(assetId: assetId, isFavorite: isFavorite)
    }

    func deleteAsset(id: String) async throws {
        try await deleteAssets(ids: [id])
    }

    func refreshMetadataAfterDownload(assetId: String) async -> PhotoMetadata? {
        await pipeline.indexSingle(assetId: assetId)
    }
}

/// The last on-server line of each smart album, kept across launches, so
/// opening the album shows it before the count is read again.
enum OnServerLineCache {
    struct Entry: Codable, Equatable {
        var lines: [String]
        var fraction: Double?
    }

    private static let key = "onServerLineCache"

    static func value(albumId: String) -> Entry? {
        all()[albumId]
    }

    static func store(_ entry: Entry, albumId: String) {
        var entries = all()
        guard entries[albumId] != entry else { return }
        entries[albumId] = entry.lines.isEmpty ? nil : entry
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
    }

    private static func all() -> [String: Entry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }
}
