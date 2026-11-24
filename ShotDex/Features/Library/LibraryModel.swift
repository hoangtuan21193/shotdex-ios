import Foundation
import Photos
import SwiftUI
import os

/// Index speed and ETA, derived from progress samples over the current run.
struct IndexThroughput: Equatable {
    /// Items (photos *and* videos — both are indexed) processed per minute,
    /// averaged over the run so far.
    let photosPerMinute: Double
    /// Estimated time until the run finishes; nil until estimable.
    let remaining: Duration?

    /// `1,548 photos and videos per minute` — grouped, and spelled out rather than
    /// `photos/min`, which reads as a unit off a spec sheet.
    var rateText: String {
        let rate = Int(photosPerMinute.rounded()).formatted()
        return "\(rate) " + String(localized: "photos and videos per minute")
    }

    var remainingText: String? {
        remaining.map(Self.format)
    }

    /// Time first, speed second: the wait is what the user is actually
    /// reading for — `About 2 hr 15 min left · 1,548 photos and videos per minute`.
    /// Says it is still estimating until the first 200 items are in.
    var summaryLine: String {
        "\(remainingText ?? String(localized: "Estimating time…")) · \(rateText)"
    }

    /// e.g. "About 2 hr left", "About 1 hr 20 min left", "About 45 min left"
    /// — `TimeLeftFormat`. "About" is honest — the speed moves.
    static func format(_ duration: Duration) -> String {
        TimeLeftFormat.string(duration)
    }
}

/// Presentation state for the Library tab: the whole filtered/sorted
/// library as slim grid rows, plus index pipeline coordination.
@MainActor
@Observable
final class LibraryModel {

    private let libraryQueries: LibraryQueries
    private let filterSuggestions: FilterSuggestionCache
    private let metadataStore: MetadataStore
    private let pipeline: IndexPipeline
    private let placeIndexPass: PlaceIndexPass
    private let indexShare: IndexShareService?
    private let keywordMirror: ExtendedMetadataMirrorPass?
    private let unsupportedRAWIndex: UnsupportedRAWIndex
    private let backgroundIndex: any IndexRunAssertion
    private let photoLibrary: PhotoLibraryService
    private let networkStatus: NetworkMonitor
    private let powerStatus: PowerMonitor
    private let indexTraffic: IndexTrafficMonitor

    /// The whole filtered library as slim rows, in bottom-anchored display
    /// order: the sort's primary results sit at the END of the array = the
    /// bottom of the grid, like the system Photos app. Loaded in one query;
    /// the grid virtualizes rendering, so this is the only per-photo state.
    private(set) var items: [LibraryGridItem] = [] {
        didSet {
            videoCount = items.count { MediaKind(storedValue: $0.mediaType) == .video }
        }
    }
    /// Videos among `items`, counted once per replacement rather than on
    /// every body evaluation — the grid footer reads it while scrolling.
    private(set) var videoCount = 0
    /// Cloud placeholders among `items` (FS-19.01b §4): the grid footer adds
    /// "N in the cloud", and the photo count leaves them out.
    private(set) var cloudPlaceholderCount = 0
    /// Bumped whenever the content is replaced (filter/sort change, index
    /// run, retap). The screen re-ids its ScrollView off it so
    /// `defaultScrollAnchor(.bottom)` re-applies without a long-distance
    /// `scrollTo` (which would materialize thousands of lazy tiles).
    private(set) var contentGeneration = 0
    /// Bumped when a reload produces the SAME ordered asset list but refreshed
    /// per-tile data (an index run filling in exposure overlays). The grid
    /// re-renders visible cells in place — it must NOT re-anchor, so the user's
    /// scroll position survives an index run finishing or being cancelled.
    private(set) var contentRefreshGeneration = 0
    /// Tells the grid that PhotoKit assets for some rows have arrived.
    @ObservationIgnored let assetLoadSignal = GridAssetLoadSignal()
    /// Bumped as assets arrive, for the Mac grid, which redraws from it. The
    /// iOS Library body does not read it (it takes `assetLoadSignal`).
    private(set) var assetGeneration = 0
    /// Last time index progress was published, and badge lookups that found
    /// a row still pending — both kept off SwiftUI and the database while the
    /// grid scrolls during an index run.
    @ObservationIgnored private var progressPublishedAt: ContinuousClock.Instant?
    @ObservationIgnored private var pendingBadgeChecks: [String: ContinuousClock.Instant] = [:]
    /// Bumped every time rows are published, same list or not — the Mac grid
    /// rebuilds on this and nothing else (an asset chunk resolving bumps
    /// `contentRefreshGeneration` too, and must not rebuild 55k rows).
    private(set) var rowsGeneration = 0
    /// Latest in-place deletion, published in the same update as the pruned
    /// list so the grid animates the tiles out instead of reloading.
    private(set) var lastRemoval: PhotoGridRemoval?
    private(set) var isLoading = false
    private(set) var loadError: String?

    var matchCount: Int { items.count }

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// The search being resolved: a newer one, or an emptied field, cancels
    /// it, so a slow answer never lands over a later query.
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    /// The condition the AI Search model made of the last search, while it is
    /// still the grid's (FS-01.03c §4 "Read by …"); nil when the parser
    /// answered, or once anything else changed the condition.
    private(set) var modelReading: SmartAlbumQuery? {
        didSet { if modelReading == nil { modelReader = nil } }
    }
    /// The model that made `modelReading`: "Read by Mac Studio".
    private(set) var modelReader: String?
    /// Words of the last search nothing understood, set aside because they
    /// would have left no photo (FS-01.03b §3): the condition bar ends with
    /// the invite chip `"sunsett" not understood · Search filenames?`. Any
    /// other change to the condition drops it.
    private(set) var searchInvite: SearchInvite?
    /// The words VoiceOver last heard set aside, so the Search screen and the
    /// Library bar do not both say it for one search.
    @ObservationIgnored var announcedInvite: String?
    /// The `Filename contains …` rules the invite made, so an empty grid can
    /// offer Remove Filename Search instead of only Clear Filters.
    private(set) var inviteRuleIds: Set<UUID> = []
    /// The match mode before the invite forced "all", given back by Remove
    /// Filename Search.
    @ObservationIgnored private var modeBeforeInvite: RuleMatchMode?
    var hasInviteFilenameRules: Bool {
        advancedQuery?.rules.contains { inviteRuleIds.contains($0.id) } == true
    }
    /// SwiftUI `.task` can run again when a full-screen cover is dismissed.
    /// Initial grid loading is model-scoped and must happen only once;
    /// explicit filter/library changes still call `reload()` directly.
    @ObservationIgnored private var hasRequestedInitialLoad = false
    /// Bounded, non-blocking PHAsset resolution for grid tiles. A miss returns
    /// nil immediately, resolves the surrounding chunk off-main, then bumps
    /// `contentRefreshGeneration` so visible cells pick it up. This keeps
    /// PhotoKit fetches out of collection-view data-source/prefetch callbacks.
    @ObservationIgnored private let assetCache: AsyncChunkedLookupCache<PHAsset>
    @ObservationIgnored private var memoryWarningObserver: NSObjectProtocol?
    /// Lazy badge lookups for tiles indexed mid-run (see `lazyBadgeItem`).
    @ObservationIgnored private let badgeCache = GridBadgeCache()

    /// UI-visible indexing state. A **manual** run sets it the instant it
    /// starts — the user tapped something and needs the acknowledgement. An
    /// **automatic** run sets it only once it has found real work (a row to
    /// write or an asset to read), never merely because it is walking the
    /// library to decide: a launch on a fully-indexed library used to hold this
    /// true for ~7 s while skipping all 55k assets, which read as "still
    /// indexing" long after indexing was done. Use `isIndexRunActive` for
    /// reentrancy, not this.
    private(set) var isIndexing = false
    /// A pipeline run is in flight, whether or not it has found work — the
    /// reentrancy guard for every start path. Observed for Mac Settings'
    /// Clear Local Metadata Index, which must not land under a run still
    /// walking the library (it changes at a run's start and end only).
    private(set) var isIndexRunActive = false
    /// Bumped once per run. A run abandoned by the unwind watchdog compares
    /// this against the generation it started with, so if it ever does unwind it
    /// keeps its hands off state a newer run now owns.
    @ObservationIgnored private var runGeneration = 0
    /// The in-flight run's task. Cancelling the pipeline actor only asks it to
    /// stop; this is what lets a stuck run be cancelled outright.
    @ObservationIgnored private var runTask: Task<Void, Never>?
    /// The current run's network sampler, so an abandoned run's samples stop
    /// overwriting the next run's readout.
    @ObservationIgnored private var runSamplingTask: Task<Void, Never>?
    @ObservationIgnored private var runUnwindWatchdog: Task<Void, Never>?
    /// The current run was cancelled by the user. Its UI is already gone, so
    /// every late callback from the unwinding run (work signal, progress emit,
    /// network/thermal sample) must stay silent instead of flashing the
    /// indicator back on.
    @ObservationIgnored private var hasCancelledIndexRun = false
    /// A start was requested while a run was still in flight. Almost always this
    /// is the app returning to the foreground after the system stopped the
    /// previous run (the background-task assertion expired): that run is still
    /// unwinding, so the `isIndexRunActive` guard would swallow the request and
    /// indexing would simply stay stopped until the *next* foreground. Honoured
    /// once the current run finishes.
    @ObservationIgnored private var pendingStartAfterCurrentRun = false
    /// Whether the system is in Low Power Mode. Drives keep-awake suppression
    /// and the automatic-indexing guard.
    private(set) var isLowPowerMode = false
    /// Why automatic indexing is waiting for power, if it is (Low Power Mode,
    /// or a Mac on battery with Pause Indexing on Battery Power on, AC-75).
    private(set) var powerHold = IndexPowerPolicy.Hold.none
    @ObservationIgnored private var isOnAdapter = true
    /// True while the current run was started by an explicit user action
    /// (Settings re-index / retry). Automatic runs (library change, resume,
    /// charger auto-start) leave it false. In Low Power Mode only a manual run
    /// keeps the screen awake.
    private(set) var isManualIndexRun = false
    /// Previous charging state, so `handlePowerChange` can detect the
    /// unplugged→charging transition that auto-resumes indexing in LPM.
    @ObservationIgnored private var wasCharging = false
    /// A PhotoKit change arrived mid-run. Reloading then would cost a full
    /// library re-fetch per change (the index run itself generates changes
    /// while streaming iCloud originals), so the change is coalesced into
    /// the end-of-run reload plus one follow-up incremental run.
    @ObservationIgnored private var pendingLibraryChange = false
    private(set) var indexProgress: IndexProgress?
    /// Speed (photos/min) and ETA for the current run; nil until estimable.
    private(set) var indexThroughput: IndexThroughput?
    /// Sampled once a second while indexing: connection type, bytes streamed
    /// from iCloud this run, and the download speed derived from the delta.
    private(set) var indexNetworkStatus: IndexNetworkStatus?
    /// Thermal + iCloud read diagnostics, sampled once a second while a run
    /// is active (same tick as `indexNetworkStatus`).
    private(set) var indexDiagnostics: IndexDiagnostics?

    /// Run-relative baseline for throughput: when the first sample of this run
    /// arrived and how many photos were already processed then.
    @ObservationIgnored private var indexRunStart: ContinuousClock.Instant?
    @ObservationIgnored private var indexRunStartProcessed = 0
    /// Time left over the last 200 items (FS-19 01 §4), shared with sources.
    @ObservationIgnored private var indexEstimate = IndexEstimate()

    var criteria: FilterCriteria = .empty {
        didSet {
            guard criteria != oldValue else { return }
            // Normal search/filter and advanced search are mutually exclusive:
            // activating one clears the other so the grid has a single source.
            if !criteria.isEmpty, advancedQuery != nil { advancedQuery = nil }
            reload()
        }
    }
    /// Advanced search: a smart-album-style rule query driving the grid instead
    /// of `criteria`. Non-nil (with valid rules) means advanced search is active.
    var advancedQuery: SmartAlbumQuery? {
        didSet {
            guard advancedQuery != oldValue else { return }
            // Any other writer — Reset, the filter bar, a smart album — makes
            // the condition no longer the model's answer, nor the invite's.
            modelReading = nil
            searchInvite = nil
            if advancedQuery != nil, !criteria.isEmpty { criteria = .empty }
            reload()
        }
    }
    /// The Library grid's selection mode and its picks, in pick order
    /// (Compare panes follow it). On the model, not the screen (FS-21 plan
    /// tasks 34, 36): a rotation across 1100pt and a window crossing 700pt
    /// each build the Library screen again, and the selection must survive
    /// both (AC-22–24). The Mac keeps its own selection and leaves these alone.
    var isSelecting = false
    var selectedIds: [String] = [] {
        didSet { selectionVersion &+= 1 }
    }
    /// Bumped on every change of `selectedIds`: a cheap key for work that
    /// follows the selection (a select-all of 55k ids is not hashed per render).
    private(set) var selectionVersion = 0
    /// Where the next ⇧-tap's run starts (`ModifierTapSelection`).
    var selectionAnchor: String?
    /// The iPad frame's inspector column before a selection opened it
    /// (FS-21.01 §5): Done puts it back (AC-9). Nil while the selection has
    /// not opened it.
    var inspectorBeforeSelection: Bool?
    /// Ends the grid's selection — the iPad frame moved to another sidebar
    /// row, whose grid must not inherit picks it does not show.
    func endSelection() {
        guard isSelecting || !selectedIds.isEmpty else { return }
        isSelecting = false
        selectedIds = []
        selectionAnchor = nil
    }

    /// The frame's shape the Library was last shown in: a column open
    /// mid-selection becomes the narrower window's sheet (AC-23), and comes
    /// back as a column when the window widens again (AC-24).
    var lastShellLayout: ShellLayout?

    /// A sidebar place (Mac, FS-18.01 §2): what the grid shows before any
    /// filter — Favorites, RAW, one source. Not a filter: the filter bar,
    /// the count line's "N of M" and Reset leave it alone, and the user's
    /// filters narrow inside it.
    var place: LibraryPlace? {
        didSet {
            guard place != oldValue else { return }
            reload()
        }
    }
    /// The Mac search's scope bar (FS-18.02 §4): which sources a photo must
    /// have a copy in — Photos Library, the folders, the servers — as a
    /// `Source` condition (FS-19), the same one smart albums use. Nil: all.
    /// Narrows inside a place and alongside a search or filter.
    var sourceScope: SmartAlbumQuery? {
        didSet {
            guard sourceScope != oldValue else { return }
            reload()
        }
    }
    /// Source ▸ in the iOS filter menu (FS-19.04 §5): every source, Photos
    /// Library first. The row shows with two or more.
    private(set) var sourceChoices: [SourceChoice] = []

    /// Source id → name, for the Source chip.
    var sourceNames: [String: String] {
        Dictionary(sourceChoices.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    /// Re-reads the sources. A chosen source that is gone drops out of the
    /// filter rather than hold the grid empty; a failed read changes nothing.
    func refreshSourceChoices() {
        guard let choices = try? SourceStore(database: libraryQueries.database).choices() else { return }
        if choices != sourceChoices { sourceChoices = choices }
        if let id = criteria.sourceId, !choices.contains(where: { $0.id == id }) {
            criteria.sourceId = nil
        }
    }

    /// Any filter, search, advanced query or source scope is narrowing the grid.
    var hasActiveQuery: Bool {
        !criteria.isEmpty || (advancedQuery?.isEmpty == false) || sourceScope != nil
    }
    /// Grid order. Persisted, because it is a preference and not scene state:
    /// a photographer who culls by rating expects the grid to still be in that
    /// order tomorrow, on whichever window they open.
    var sort: SortOption = LibraryModel.storedSort() {
        didSet {
            guard sort != oldValue else { return }
            UserDefaults.standard.set(sort.rawValue, forKey: SettingsKeys.librarySort)
            reload()
        }
    }

    /// The order the grid is actually in: a place with a fixed order (On
    /// This Day) keeps it whatever `sort` says. Date chrome — scrubber, title
    /// date, day headers — follows this, not `sort` (FS-01.05 §5.1).
    var appliedSort: SortOption { place?.fixedSort ?? sort }

    /// The stored order, or the default. An order from a build that no longer
    /// offers it falls back rather than leaving the grid in a state the sort
    /// menu cannot show.
    private static func storedSort() -> SortOption {
        guard let raw = UserDefaults.standard.string(forKey: SettingsKeys.librarySort),
              let sort = SortOption(rawValue: raw),
              SortOption.menuOrders.contains(sort)
        else { return .default }
        return sort
    }

    /// Filter sheet option lists.
    private(set) var availableBrands: [String] = []
    private(set) var availableBodies: [String] = []
    private(set) var availableLenses: [String] = []
    /// Reverse-geocoded place names in the library — autosuggest, the Place rule
    /// row, and the vocabulary the search parser matches a bare term against.
    private(set) var availablePlaces: [String] = []
    /// Photos keywords in the library with their photo counts (iOS 27).
    private(set) var availableKeywords: [KeywordCount] = []

    init(dependencies: any LibraryServices) {
        self.libraryQueries = dependencies.libraryQueries
        self.filterSuggestions = dependencies.filterSuggestions
        self.metadataStore = dependencies.metadataStore
        self.pipeline = dependencies.indexPipeline
        self.placeIndexPass = dependencies.placeIndexPass
        self.indexShare = dependencies.indexShare
        self.keywordMirror = dependencies.keywordMirror
        self.unsupportedRAWIndex = dependencies.unsupportedRAWIndex
        self.backgroundIndex = dependencies.indexRunAssertion
        self.photoLibrary = dependencies.photoLibrary
        self.networkStatus = dependencies.networkStatus
        self.powerStatus = dependencies.powerStatus
        self.indexTraffic = dependencies.indexTraffic
        self.isLowPowerMode = dependencies.powerStatus.isLowPowerMode
        self.isOnAdapter = dependencies.powerStatus.isCharging
        self.powerHold = IndexPowerPolicy.hold(lowPower: dependencies.powerStatus.isLowPowerMode,
                                               onAdapter: dependencies.powerStatus.isCharging,
                                               pausesOnBattery: IndexPowerPolicy.pausesOnBattery())
        self.wasCharging = dependencies.powerStatus.isCharging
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
        // Straight to the grid: a chunk lands every ~30 rows of a fling, and
        // bumping an observed version re-ran the Library body and every
        // visible tile's full configure each time.
        assetCache.onChunkLoaded = { [weak self] in
            self?.assetLoadSignal.fire()
            self?.assetGeneration &+= 1
        }
        // Under memory pressure the PHAsset chunks are the one cache we
        // hold; visible tiles re-fetch their chunk on the next request.
        #if canImport(UIKit)
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.assetCache.removeAll()
            }
        }
        #endif
        // Pause/resume iCloud streaming as the network path flips between
        // Wi-Fi and (unpermitted) cellular.
        networkStatus.setPathChangeHandler { [weak self] _, _ in
            Task { @MainActor in self?.handleNetworkChange() }
        }
        // Low Power Mode stops automatic indexing; a charger auto-resumes it.
        powerStatus.setPowerChangeHandler { [weak self] lowPower, charging in
            Task { @MainActor in self?.handlePowerChange(lowPower: lowPower, charging: charging) }
        }
    }

    deinit {
        if let memoryWarningObserver {
            NotificationCenter.default.removeObserver(memoryWarningObserver)
        }
        networkStatus.setPathChangeHandler(nil)
        powerStatus.setPowerChangeHandler(nil)
    }

    // MARK: Loading

    /// Drives the grid from the index even when PhotoKit could serve it —
    /// the Mac demo library, whose rows are not in Photos.
    var readsGridFromIndex = false

    /// Newest slice shown at first paint on the PhotoKit fast path, before
    /// the full-library enumeration lands. Covers the visible grid plus a
    /// few screens of scroll headroom at the densest column setting.
    private static let firstPaintLimit = 600

    func loadIfNeeded() {
        guard !hasRequestedInitialLoad else { return }
        hasRequestedInitialLoad = true
        reload()
    }

    func reload() {
        loadTask?.cancel()
        loadError = nil
        isLoading = true
        let criteria = self.criteria
        let advancedQuery = self.advancedQuery
        let sourceScope = self.sourceScope
        let sort = self.sort
        let libraryQueries = self.libraryQueries
        // Fast path (no metadata filter/search + an order PhotoKit itself can
        // produce): drive the grid from PhotoKit directly so the whole library
        // shows instantly, like the system Photos app, instead of waiting on the
        // EXIF index. Any active filter, advanced query, or metric sort falls
        // back to the DB query.
        // PhotoKit only knows Photos: with a folder, drive or server photo in
        // the library the grid comes from the index (FS-19.05 §3).
        let place = self.place
        // Whether the index holds file photos is read inside the task, off
        // the main actor: a click must not wait behind an index write.
        let mayUsePhotoKit = place == nil && !readsGridFromIndex && criteria.isEmpty && advancedQuery == nil && sourceScope == nil
            && sort.photoKitSortKey != nil
        // The capped first-paint phase exists only for a grid with nothing on
        // screen (enumerating a large library takes seconds). With rows already
        // showing, publishing the 600-row slice first would replace the content
        // twice — two `reloadData()`s and a content-height collapse/re-expand,
        // which is what made an index run finishing jump the grid and flicker.
        let gridIsEmpty = items.isEmpty
        loadTask = Task { [weak self] in
            do {
                let hasFilePhotos = mayUsePhotoKit
                    ? await Task.detached(priority: .userInitiated) { (try? libraryQueries.hasPhotosOutsidePhotos()) ?? false }.value
                    : false
                let usePhotoKit = mayUsePhotoKit && !hasFilePhotos
                let useFirstPaintSlice = usePhotoKit && gridIsEmpty
                if usePhotoKit {
                    var slice: [LibraryGridItem] = []
                    if useFirstPaintSlice {
                        slice = try await Self.photoKitGridItems(
                            sort: sort, libraryQueries: libraryQueries, limit: Self.firstPaintLimit
                        )
                        guard let self, !Task.isCancelled else { return }
                        self.applyLoadedRows(slice)
                    }
                    let all = try await Self.fullLibraryRows(
                        sort: sort, libraryQueries: libraryQueries, anchorSlice: slice
                    )
                    guard let self, !Task.isCancelled else { return }
                    self.applyLoadedRows(all)
                } else if let place {
                    var filters = try await place.filters()
                    if let sourceScope { filters.append(.query(sourceScope)) }
                    if let advancedQuery, !advancedQuery.isEmpty {
                        filters.append(.query(advancedQuery))
                    } else if !criteria.isEmpty {
                        filters.append(.criteria(criteria))
                    }
                    let rows = try await Self.droppingUnsharedPhotos(libraryQueries.gridItems(
                        matchingAll: filters, restrictedTo: try await place.assetIds(queries: libraryQueries), sort: place.fixedSort ?? sort
                    ), libraryQueries: libraryQueries)
                    guard let self, !Task.isCancelled else { return }
                    self.cloudPlaceholderCount = 0
                    self.applyLoadedRows(rows)
                } else if let sourceScope {
                    var filters: [LibraryQueries.IndexFilter] = [.query(sourceScope)]
                    if let advancedQuery, !advancedQuery.isEmpty {
                        filters.append(.query(advancedQuery))
                    } else if !criteria.isEmpty {
                        filters.append(.criteria(criteria))
                    }
                    let rows = try await Self.droppingUnsharedPhotos(
                        libraryQueries.gridItems(matchingAll: filters, sort: sort), libraryQueries: libraryQueries
                    )
                    guard let self, !Task.isCancelled else { return }
                    self.cloudPlaceholderCount = 0
                    self.applyLoadedRows(rows)
                } else if let advancedQuery, !advancedQuery.isEmpty {
                    let rows = try await Self.droppingUnsharedPhotos(
                        libraryQueries.gridItems(matching: advancedQuery, sort: sort), libraryQueries: libraryQueries
                    )
                    guard let self, !Task.isCancelled else { return }
                    self.cloudPlaceholderCount = 0
                    self.applyLoadedRows(rows)
                } else {
                    var rows = try await Self.droppingUnsharedPhotos(
                        libraryQueries.gridItems(matching: criteria, sort: sort), libraryQueries: libraryQueries
                    )
                    // Files only in the cloud show in the whole library, never
                    // in a filtered grid: they have no EXIF to match on.
                    let cloud = criteria.isEmpty ? try await libraryQueries.cloudPlaceholderItems() : []
                    rows = Self.merging(cloud, into: rows, sort: sort)
                    guard let self, !Task.isCancelled else { return }
                    self.cloudPlaceholderCount = cloud.count
                    self.applyLoadedRows(rows)
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled else { return }
                // A failure after the first slice painted keeps the slice on
                // screen; the error banner is for a grid with nothing to show.
                if self.items.isEmpty {
                    self.loadError = "Couldn't load photos."
                }
                self.isLoading = false
            }
        }
    }

    /// Index rows the current Photos grant can actually draw.
    ///
    /// Under `.limited` the index still holds every photo it read while
    /// access was Full (or before the user narrowed the selection), and the
    /// indexer only prunes them on its next pass. A grid read from the index
    /// — a filter, a search, a metric sort — then laid those rows out as
    /// tiles PhotoKit refuses to resolve: blank cells among the real ones.
    /// A row stays when PhotoKit hands its asset to the app, or when it has a
    /// folder, drive or server copy, which a Photos grant does not govern.
    nonisolated static func droppingUnsharedPhotos(
        _ rows: [LibraryGridItem],
        libraryQueries: LibraryQueries
    ) async throws -> [LibraryGridItem] {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited, !rows.isEmpty else { return rows }
        let outsidePhotos = try await libraryQueries.assetIdsWithCopiesOutsidePhotos()
        // A limited selection is small, so enumerating it is cheap.
        let shared = await Task.detached(priority: .userInitiated) {
            let fetch = PHAsset.fetchAssets(with: Self.browsableFetchOptions(sort: .default))
            var ids = Set<String>(minimumCapacity: fetch.count)
            fetch.enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
            return ids
        }.value
        return visibleRows(rows, sharedPhotoIds: shared, idsOutsidePhotos: outsidePhotos)
    }

    /// The pure half of `droppingUnsharedPhotos`, kept apart for tests.
    nonisolated static func visibleRows(
        _ rows: [LibraryGridItem],
        sharedPhotoIds: Set<String>,
        idsOutsidePhotos: Set<String>
    ) -> [LibraryGridItem] {
        rows.filter { sharedPhotoIds.contains($0.assetId) || idsOutsidePhotos.contains($0.assetId) }
    }

    /// Cloud placeholders placed among indexed rows by the file's date under
    /// a date sort, and after them under a metric sort — they have no value
    /// to sort on, the way a photo with no ISO sorts last.
    nonisolated static func merging(_ cloud: [LibraryGridItem], into rows: [LibraryGridItem], sort: SortOption) -> [LibraryGridItem] {
        guard !cloud.isEmpty else { return rows }
        guard sort == .dateTakenNewest || sort == .dateTakenOldest else { return rows + cloud }
        let newestFirst = sort == .dateTakenNewest
        let sortedCloud = cloud.sorted { a, b in
            switch (a.creationDate, b.creationDate) {
            case let (x?, y?): newestFirst ? x > y : x < y
            case (_?, nil): true
            default: false
            }
        }
        var merged: [LibraryGridItem] = []
        merged.reserveCapacity(rows.count + cloud.count)
        var i = 0, j = 0
        while i < rows.count, j < sortedCloud.count {
            // A row with no date sorts last; a cloud file goes before it.
            let goesFirst: Bool = switch (sortedCloud[j].creationDate, rows[i].creationDate) {
            case let (c?, r?): newestFirst ? c > r : c < r
            case (_?, nil): true
            default: false
            }
            if goesFirst { merged.append(sortedCloud[j]); j += 1 } else { merged.append(rows[i]); i += 1 }
        }
        merged += rows[i...]
        merged += sortedCloud[j...]
        return merged
    }

    /// Publishes freshly loaded rows to the grid, choosing between an
    /// in-place refresh and a full content replacement.
    private func applyLoadedRows(_ rows: [LibraryGridItem]) {
        // Reversed for the bottom-anchored grid; reversing in Swift
        // (not SQL) keeps NULLS LAST semantics = "No Date" at top.
        // `rows` is in sort order (newest-first for .dateTakenNewest)
        // from both paths, so the reverse is identical either way.
        let reversed = Array(rows.reversed())
        // Same ordered list = tiles only need their overlay refreshed
        // (typical after an index run): re-render in place, keep the
        // scroll spot. A changed list (filter/sort/library edit) is a
        // real content replacement and re-anchors to newest.
        let sameList = reversed.count == items.count
            && zip(reversed, items).allSatisfy { $0.assetId == $1.assetId }
        // Every row was just re-fetched — cached lazy-badge answers are stale.
        badgeCache.removeAll()
        items = reversed
        rowsGeneration &+= 1
        // Same ids in the same order = every resolved PHAsset chunk is still
        // valid. Re-seeding would drop them all, so `asset(atFlatIndex:)`
        // would return nil for every visible tile and each one would blank
        // and re-resolve — thumbnail flicker on an index-finish refresh.
        if !sameList {
            assetCache.replaceKeys(items.map(\.assetId))
        }
        if sameList {
            contentRefreshGeneration &+= 1
        } else {
            contentGeneration &+= 1
        }
        isLoading = false
    }

    /// The whole library for the phase that follows a first-paint slice.
    ///
    /// Materializing 55k `PHAsset`s costs ~930ms against ~350ms to decode the
    /// same rows out of SQLite, and when the index already covers every asset
    /// the enumeration learns nothing. So: read the DB, and use it only if it
    /// provably agrees with PhotoKit — same total count (O(1) on a fetch
    /// result), and the same set of ids at the anchored end as the slice that
    /// just painted. Otherwise fall back to the authoritative enumeration,
    /// which is also what every later reload uses, so a structural change can
    /// never be papered over by this shortcut.
    ///
    /// The slice's own rows are kept verbatim at the anchored end rather than
    /// the DB's: PhotoKit and SQL break creation-date ties differently (SQL
    /// falls back to `assetId`), and re-ordering a burst under the user's eyes
    /// is the thing the section-aligned slice exists to prevent.
    private static func fullLibraryRows(
        sort: SortOption,
        libraryQueries: LibraryQueries,
        anchorSlice: [LibraryGridItem]
    ) async throws -> [LibraryGridItem] {
        guard !anchorSlice.isEmpty else {
            return try await photoKitGridItems(sort: sort, libraryQueries: libraryQueries)
        }
        let rows = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: sort)
        let assetCount = await Task.detached(priority: .userInitiated) {
            PHAsset.fetchAssets(with: Self.browsableFetchOptions(sort: sort)).count
        }.value
        let agrees = rows.count == assetCount
            && rows.count >= anchorSlice.count
            && Set(rows.prefix(anchorSlice.count).map(\.assetId))
                == Set(anchorSlice.map(\.assetId))
        guard agrees else {
            return try await photoKitGridItems(sort: sort, libraryQueries: libraryQueries)
        }
        return anchorSlice + rows.dropFirst(anchorSlice.count)
    }

    /// How many items the grid shows with nothing narrowing it — the M of
    /// the Mac's "212 of 55,231 photos" (FS-18.02 §5) — read from the same
    /// source the unfiltered grid would use: PhotoKit's browsable assets, or
    /// the index plus its cloud-only files.
    func unfilteredCount() async -> Int? {
        let queries = libraryQueries
        if let place {
            // Inside a place, M is the place: "12 of 340 photos" in Favorites.
            return try? await queries.count(
                matchingAll: try await place.filters(), restrictedTo: try await place.assetIds(queries: queries)
            )
        }
        return await wholeLibraryCount()
    }

    /// Everything the unfiltered All Photos grid would show — the sidebar's
    /// All Photos count uses this too, so the row and "N of M" agree.
    func wholeLibraryCount() async -> Int? {
        let queries = libraryQueries
        // The index read runs off the main actor: this backs a sidebar count.
        let hasFilePhotos = await Task.detached(priority: .utility) { (try? queries.hasPhotosOutsidePhotos()) ?? false }.value
        let photoKitPath = !readsGridFromIndex && sort.photoKitSortKey != nil && !hasFilePhotos
        if photoKitPath {
            let sort = self.sort
            return await Task.detached(priority: .utility) {
                PHAsset.fetchAssets(with: Self.browsableFetchOptions(sort: sort)).count
            }.value
        }
        guard let indexed = try? await Task.detached(priority: .utility, operation: { try queries.count(matching: .empty) }).value
        else { return nil }
        let cloud = (try? await queries.cloudPlaceholderItems().count) ?? 0
        return indexed + cloud
    }

    /// Every browsable-asset fetch in this type uses these: same predicate and
    /// sort, so a count taken here is comparable with a list built there.
    private nonisolated static func browsableFetchOptions(sort: SortOption) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = PhotoLibraryService.browsableMediaPredicate
        options.sortDescriptors = [
            NSSortDescriptor(key: sort.photoKitSortKey ?? "creationDate", ascending: sort.isAscending)
        ]
        return options
    }

    /// The whole library as grid rows sourced from PhotoKit, in `sort` order.
    /// Each asset uses its indexed DB row when one exists (so the exposure
    /// overlay shows) and a PhotoKit-only placeholder otherwise — so photos
    /// appear before, and regardless of, the EXIF index. The PHFetchResult
    /// enumeration runs off the main thread (it materializes every asset).
    /// `limit` takes the leading slice of the sort — the end the grid anchors
    /// to — for the first-paint phase; the capped DB read can miss overlays for
    /// assets indexed out of date order, which the full phase corrects.
    /// `nonisolated`: the 55k-row `byId` map below was built on the main
    /// actor because this static lives in a `@MainActor` class.
    private nonisolated static func photoKitGridItems(
        sort: SortOption,
        libraryQueries: LibraryQueries,
        limit: Int? = nil
    ) async throws -> [LibraryGridItem] {
        // Indexed rows keyed by id, for the exposure overlay. `.empty` +
        // matching sort reuses the existing query untouched.
        let indexed = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: sort, limit: limit)
        var byId: [String: LibraryGridItem] = [:]
        byId.reserveCapacity(indexed.count)
        for row in indexed { byId[row.assetId] = row }

        return await Task.detached(priority: .userInitiated) {
            let options = Self.browsableFetchOptions(sort: sort)
            // Deliberately no `fetchLimit`: alongside a custom sort descriptor
            // it does not mean "the newest 600" — Photos may truncate in its
            // native order and sort only that window, so the slice was not the
            // sorted prefix. The grid anchors to the slice's own end, so the
            // full phase then grew a row of genuinely newer photos there —
            // the flicker-plus-extra-row on every cold launch. `PHFetchResult`
            // is lazy, so slicing an unlimited fetch by index costs the same
            // and is a true prefix of the full phase by construction.
            let fetch = PHAsset.fetchAssets(with: options)
            var items: [LibraryGridItem] = []
            if let limit {
                let upperBound = Self.dateGroupAlignedBound(min(limit, fetch.count), in: fetch)
                items.reserveCapacity(upperBound)
                for index in 0..<upperBound {
                    let asset = fetch.object(at: index)
                    items.append(byId[asset.localIdentifier] ?? LibraryGridItem(asset: asset))
                }
            } else {
                items.reserveCapacity(fetch.count)
                fetch.enumerateObjects { asset, _, _ in
                    items.append(byId[asset.localIdentifier] ?? LibraryGridItem(asset: asset))
                }
            }
            return items
        }.value
    }

    /// Grows `bound` until it sits on a month boundary, so the first-paint
    /// slice ends on a whole date group.
    ///
    /// Tiles pack into rows from the *start of their section*, so a slice that
    /// cuts a date group in half gives that group a different item count than
    /// the full phase — the group's whole row layout then shifts when the
    /// missing members arrive, which is the grid re-flowing and losing tiles
    /// from its last row a second after launch. A true prefix is not enough;
    /// it has to be a prefix of whole sections. A month boundary is also a day
    /// boundary, so this holds for either `PhotoGridDateGranularity`.
    ///
    /// Growing (not shrinking) because the anchored end is the newest group:
    /// shrinking to the previous boundary would empty the slice whenever that
    /// one group is larger than the limit. Capped so a single enormous month
    /// can't turn the first paint back into a whole-library enumeration — past
    /// the cap the slice stays misaligned and the full phase re-packs as before.
    private nonisolated static func dateGroupAlignedBound(
        _ bound: Int,
        in fetch: PHFetchResult<PHAsset>,
        calendar: Calendar = .current
    ) -> Int {
        guard bound > 0, bound < fetch.count else { return bound }
        let boundaryDate = fetch.object(at: bound - 1).creationDate
        let cap = min(fetch.count, bound * 8)
        var aligned = bound
        while aligned < cap {
            let date = fetch.object(at: aligned).creationDate
            // nil dates form their own `.undated` group; they sort to the far
            // end, so this only matters for a library of undated assets.
            let continuesGroup = switch (boundaryDate, date) {
            case (nil, nil): true
            case let (previous?, next?): calendar.isDate(previous, equalTo: next, toGranularity: .month)
            default: false
            }
            guard continuesGroup else { return aligned }
            aligned += 1
        }
        return aligned
    }

    /// PHAsset for the tile at a flat grid index. A cache miss schedules an
    /// off-main chunk lookup and returns nil, so the cell paints a placeholder
    /// instead of blocking the scroll callback.
    func asset(atFlatIndex index: Int) -> PHAsset? {
        assetCache.value(at: index)
    }

    func refreshFilterOptions(force: Bool = false) {
        // Shared actor cache: the three DISTINCT scans never block first paint
        // and repeated search/sheet presentations reuse the same catalog.
        let filterSuggestions = self.filterSuggestions
        Task { [weak self] in
            let catalog = await filterSuggestions.load(forceRefresh: force)
            guard let self, !Task.isCancelled else { return }
            self.availableBrands = catalog.brands
            self.availableBodies = catalog.bodies
            self.availableLenses = catalog.lenses
            self.availablePlaces = catalog.places
            self.availableKeywords = catalog.keywords
        }
    }

    /// Fills the caption/keyword mirror from Photos when it still needs a
    /// full read (iOS 27: first launch, after Clear index, after a full walk),
    /// then refreshes the keyword vocabulary (FS-02.07 §8).
    func startKeywordMirror() {
        guard let mirror = keywordMirror else { return }
        Task(priority: .utility) { [weak self] in
            guard await mirror.needsFullRead() else { return }
            let summary = await mirror.runFullRead()
            guard summary.assets > 0 else { return }
            self?.refreshFilterOptions(force: true)
        }
    }

    // MARK: Search

    /// Applies a typed query to the grid.
    ///
    /// Returns immediately: the caller closes the search surface on the same tap,
    /// and the resolution — which may consult the on-device model — lands a moment
    /// later. Waiting would make the keyboard's Search key feel like it did
    /// nothing, which is worse than a grid that updates a beat behind.
    ///
    /// The one place a search becomes a grid state, so the keyboard's Search key,
    /// the "Search for …" row and a tapped suggestion cannot behave differently.
    func applySearch(_ text: String, using service: SearchService) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        modelReading = nil
        // A new search replaces the chip even when it reads to the same
        // conditions (`canon sunsett`, then `canon`).
        searchInvite = nil
        guard !trimmed.isEmpty else {
            criteria.searchText = nil
            return
        }
        // Remembered before the resolution lands, and remembered as typed: recents
        // are "what I asked for", not "what the parser made of it".
        service.recentSearches.remember(trimmed)
        searchTask = Task { [weak self] in
            let resolution = await service.resolve(trimmed)
            guard let self, !Task.isCancelled else { return }
            // `criteria` and `advancedQuery` clear each other, so exactly one of
            // these is ever set.
            if resolution.hasRules {
                // Words the parser left that find nothing would empty the grid:
                // the other conditions run, the words become the invite
                // (FS-01.03b §3). The model's reading is taken as it is.
                if resolution.modelName == nil,
                   let aside = await setAside(resolution.query, text: trimmed, using: service) {
                    guard !Task.isCancelled else { return }
                    service.recentSearches.replace(trimmed, with: SearchInvite.removing(aside.invite.words, from: trimmed))
                    advancedQuery = aside.conditions
                    searchInvite = aside.invite
                    return
                }
                guard !Task.isCancelled else { return }
                advancedQuery = resolution.query
                if let name = resolution.modelName {
                    modelReading = resolution.query
                    modelReader = name
                }
            } else {
                criteria.searchText = resolution.searchText
            }
        }
    }

    /// Hands a search already built in the Search tab — tokens plus what the
    /// parser read from the rest — to the grid: *Open in Library*
    /// (FS-01.03c §4). Remembered as the words the user sees in the field.
    ///
    /// `invite`: words the field set aside (FS-01.03b §3) — the query comes
    /// without them and the condition bar offers them as the invite chip.
    func applySearchQuery(_ query: SmartAlbumQuery, remembering text: String, invite: SearchInvite? = nil, using service: SearchService) {
        searchTask?.cancel()
        modelReading = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { service.recentSearches.remember(trimmed) }
        if query.isEmpty {
            criteria.searchText = nil
            searchInvite = nil
        } else {
            advancedQuery = query
            searchInvite = invite
        }
    }

    // MARK: Invite chip (FS-01.03b §3)

    /// The rule, for a parsed search: only when the whole query finds no photo.
    private func setAside(_ query: SmartAlbumQuery, text: String, using service: SearchService) async -> (conditions: SmartAlbumQuery, invite: SearchInvite)? {
        guard (try? await libraryQueries.count(matching: query)) == 0 else { return nil }
        return await service.setAside(tokens: [], text: text, in: libraryQueries)
    }

    /// Tapping the invite chip: the words become `Filename contains …`
    /// conditions on top of the others — the grid may well go empty, and the
    /// chips say why.
    func acceptSearchInvite() {
        guard let invite = searchInvite, var query = advancedQuery else { return }
        let added = invite.words.map { SmartAlbumRule(field: .filename, op: .contains, text: $0) }
        // Filenames narrow what the other conditions find; under "any" they
        // would widen it instead.
        modeBeforeInvite = query.matchMode
        query.matchMode = .all
        query.rules += added
        advancedQuery = query
        inviteRuleIds = Set(added.map(\.id))
    }

    /// Remove Filename Search under an empty grid: back to the photos the
    /// other conditions find.
    func removeInviteFilenameRules() {
        guard var query = advancedQuery else { return }
        query.rules.removeAll { inviteRuleIds.contains($0.id) }
        if let modeBeforeInvite { query.matchMode = modeBeforeInvite }
        modeBeforeInvite = nil
        inviteRuleIds = []
        advancedQuery = query.isEmpty ? nil : query
    }

    /// The invite chip's x: the words go; the photos stay, since they came
    /// from the other conditions already.
    func dismissSearchInvite() {
        searchInvite = nil
    }

    // MARK: Places

    /// Photos with coordinates still waiting for an address, while the pass runs.
    /// Nil when nothing is in flight.
    private(set) var placeLookupRemaining: Int?

    /// Reverse-geocodes the library into place names, after an index run has
    /// settled. Deliberately its own task rather than part of the run: this is
    /// network work at someone else's pace, and holding the "Indexing…" indicator
    /// for the quarter of an hour it can take on a first pass would misdescribe
    /// what the app is doing. Cheap when there is nothing new — the work list
    /// query is one indexed scan.
    func startPlaceLookup() {
        guard Self.looksUpPlaces else { return }
        let pass = placeIndexPass
        Task(priority: .utility) { [weak self] in
            let summary = await pass.run(
                isEnabled: { Self.looksUpPlaces },
                onProgress: { remaining in
                    Task { @MainActor in
                        self?.placeLookupRemaining = remaining > 0 ? remaining : nil
                    }
                }
            )
            guard let self else { return }
            self.placeLookupRemaining = nil
            if summary.didWork { self.pushSharedIndex() }
            // New place names mean new search vocabulary and new autosuggest
            // entries; without this refresh they only appear on the next launch.
            if summary.didWork { self.refreshFilterOptions(force: true) }
        }
    }

    /// Defaults to on, and reads through an `object(forKey:)` check because
    /// `bool(forKey:)` answers false for a key nobody has written.
    ///
    /// `nonisolated` on purpose: the place pass re-reads it from its own task on
    /// every cell, so turning the switch off stops the run in progress instead of
    /// only affecting the next one.
    nonisolated static var looksUpPlaces: Bool {
        UserDefaults.standard.object(forKey: SettingsKeys.lookUpPlaces) as? Bool ?? true
    }

    /// Autosuggest source for search: known camera, lens and place names.
    func suggestions(for query: String) -> [String] {
        guard !query.isEmpty else { return [] }
        var result: [String] = []
        result.reserveCapacity(8)
        for values in [availableBodies, availableLenses, availablePlaces, availableBrands] {
            for value in values where value.localizedCaseInsensitiveContains(query) {
                result.append(value)
                if result.count == 8 { return result }
            }
        }
        return result
    }

    // MARK: Shared index

    /// Uploads what this device read since the last push. Its own task: the
    /// run's indicator must not wait on CloudKit.
    private func pushSharedIndex() {
        guard let indexShare else { return }
        Task(priority: .utility) { await indexShare.push() }
    }

    // MARK: Indexing

    /// Streaming EXIF from iCloud is allowed on Wi-Fi; on cellular only when
    /// the user opted in via Settings. A closure — the pipeline re-evaluates
    /// it per batch, so the launch-triggered run isn't crippled by
    /// `NWPathMonitor`'s "expensive until first path update" default, and
    /// leaving Wi-Fi mid-run stops streaming at the next batch.
    private var allowNetworkForIndexing: @Sendable () -> Bool {
        let networkStatus = self.networkStatus
        return {
            // Originals-only (the Mac's switch, or an iPhone the Mac indexes
            // for) never streams from iCloud on its own — only "Index Now".
            guard !IndexReadPolicy.readsOriginalsOnly else { return false }
            return !networkStatus.isExpensivePath
                || UserDefaults.standard.bool(forKey: SettingsKeys.allowCellularIndexing)
        }
    }

    /// Entry point for structural PhotoKit changes. Membership reloads
    /// immediately even during a long index run, so a photo just saved by the
    /// user appears without waiting for that run to finish. Only the follow-up
    /// incremental index is deferred; content-only iCloud rendition changes
    /// never reach this method because PhotoLibraryService filters them out.
    func libraryDidChange() {
        reload()
        guard !isIndexRunActive else {
            pendingLibraryChange = true
            return
        }
        startIndexing()
    }

    func startIndexing(fullReindex: Bool = false, manual: Bool = false) {
        if isIndexRunActive {
            // A tap must not queue behind a run that has hours of work left, and
            // must not vanish: it preempts, and the indicator says so now.
            if manual {
                enqueueManualRun(fullReindex ? .fullReindex : .incremental)
            } else {
                IndexTrafficMonitor.health("automatic start deferred: a run is already in flight")
                pendingStartAfterCurrentRun = true
            }
            return
        }
        // No automatic indexing in Low Power Mode. The user can still start it
        // by hand (`manual`), and a charger connecting resumes it through
        // `resumeIndexingForCharger` (which drives `runPipeline` directly).
        guard manual || powerHold == .none else { return }
        let allowNetwork = allowNetworkForIndexing
        runPipeline(
            allowsNetwork: allowNetwork,
            manual: manual,
            trigger: fullReindex ? "fullReindex" : (manual ? "manual" : "incremental")
        ) { pipeline, onWorkFound, onProgress in
            try await pipeline.run(
                fullReindex: fullReindex, allowNetwork: allowNetwork,
                onWorkFound: onWorkFound, onProgress: onProgress
            )
        }
    }

    /// Re-reads only the assets stuck at `pendingICloud`/`error`
    /// (auto-retry, "Retry Now", and Settings → Continue Indexing when every
    /// unread row is one of those). Always uses the network.
    func reindexIncompleteAssets(manual: Bool = false) {
        if isIndexRunActive {
            // Same as `startIndexing`: a tap preempts, an automatic call yields.
            // This used to `return` outright — the Settings button and "Retry Now"
            // simply did nothing whenever a run happened to be in flight.
            if manual { enqueueManualRun(.incomplete) }
            return
        }
        guard manual || powerHold == .none else { return }
        runPipeline(
            allowsNetwork: { true },
            manual: manual,
            trigger: manual ? "incomplete-manual" : "incomplete-auto"
        ) { pipeline, onWorkFound, onProgress in
            try await pipeline.reindexIncomplete(onWorkFound: onWorkFound, onProgress: onProgress)
        }
    }

    /// A charger connected while in Low Power Mode — the one automatic resume
    /// allowed there. Runs an incremental pass without keeping the screen awake
    /// (`manual: false`), bypassing the LPM start-guard by driving the pipeline
    /// directly.
    private func resumeIndexingForCharger() {
        guard !isIndexRunActive else { return }
        let allowNetwork = allowNetworkForIndexing
        runPipeline(allowsNetwork: allowNetwork, manual: false, trigger: "charger") { pipeline, onWorkFound, onProgress in
            try await pipeline.run(
                fullReindex: false, allowNetwork: allowNetwork,
                onWorkFound: onWorkFound, onProgress: onProgress
            )
        }
    }

    /// `allowsNetwork` mirrors what the pipeline run may do, so the status
    /// line can show speed/total (even at zero) whenever streaming is possible.
    /// `trigger` names what started the run on the health log — the indexing
    /// indicator is visible for exactly this run's lifetime, so an unexpected
    /// indicator has to be traceable back to its cause.
    private func runPipeline(
        allowsNetwork: @escaping @Sendable () -> Bool,
        manual: Bool,
        trigger: String,
        _ operation: @escaping @Sendable (
            IndexPipeline,
            @escaping @Sendable () -> Void,
            @escaping @Sendable (IndexProgress) -> Void
        ) async throws -> IndexRunSummary
    ) {
        isIndexRunActive = true
        runGeneration += 1
        let generation = runGeneration
        hasCancelledIndexRun = false
        pendingStartAfterCurrentRun = false
        // A run the user asked for shows its state **immediately**: the Settings
        // row and the toolbar token are the only acknowledgement of the tap, and
        // a full reindex needs seconds of scanning before its first batch. Only
        // automatic runs wait for `onWorkFound`, since those are the ones that
        // must stay invisible when there is nothing to do.
        isIndexing = manual
        isManualIndexRun = manual
        pendingLibraryChange = false
        indexProgress = nil
        indexThroughput = nil
        indexRunStart = nil
        indexEstimate = IndexEstimate()
        cancelScheduledAutoRetry()
        startRetryTask?.cancel()
        let pipeline = self.pipeline
        let networkStatus = self.networkStatus
        // .utility: parse/compose/DB writes and PhotoKit XPC servicing must
        // not compete with interactive image loads at UI priority.
        let indicatorStart = ContinuousClock.now
        // `[self]`, spelled out: the run already holds the model strongly
        // through every `self.` below, and the nested `[weak self]` assertion
        // callback reads as a lifetime decision only when the outer capture
        // is visible next to it.
        runTask = Task(priority: .utility) { [self] in
            // Resolve the real network path before showing status, so the
            // indicator reflects Wi-Fi/cellular from the first frame rather
            // than `NWPathMonitor`'s metered-until-first-update default.
            await networkStatus.awaitInitialPath()
            self.indexTraffic.reset()
            IndexTrafficMonitor.health(
                "run start [\(trigger)]: connection \(networkStatus.connectionType.displayName), expensivePath \(networkStatus.isExpensivePath), allowCellularSetting \(UserDefaults.standard.bool(forKey: SettingsKeys.allowCellularIndexing)), allowNetwork \(allowsNetwork())"
            )
            if !self.hasCancelledIndexRun {
                self.indexNetworkStatus = IndexNetworkStatus(
                    connection: networkStatus.connectionType,
                    bytesDownloaded: 0,
                    bytesPerSecond: nil,
                    isNetworkAllowed: allowsNetwork()
                )
            }
            self.refreshPausedState()
            // The pipeline may already be owned by a BGProcessingTask run, which
            // drives the actor directly (a background launch has no model to go
            // through). Take it back before starting, or `run` refuses and the
            // app shows nothing while work remains.
            guard await self.claimPipelineFromBackgroundRun(trigger: trigger) else {
                // Declared before this run's `defer`, so clean up by hand.
                self.isIndexRunActive = false
                self.isIndexing = false
                self.isManualIndexRun = false
                self.indexNetworkStatus = nil
                self.indexDiagnostics = nil
                self.scheduleStartRetry(after: Self.busyPipelineRetryDelay)
                return
            }
            let samplingTask = self.startNetworkSampling(allowsNetwork: allowsNetwork)
            self.runSamplingTask = samplingTask
            // Keeps the run alive through a brief trip to the background;
            // on expiry it cancels cleanly and hands off to the BGProcessingTask.
            self.backgroundIndex.beginRunAssertion { [weak self] in
                guard let self else { return }
                // System stopped the run because the app left the foreground.
                // Drop the indicator now rather than when the suspended task
                // eventually unwinds — otherwise reopening the app shows
                // "Indexing…" for a run that ended minutes earlier.
                self.isIndexing = false
                self.indexProgress = nil
                self.indexThroughput = nil
                self.indexNetworkStatus = nil
                self.indexDiagnostics = nil
                // The task above is only *asked* to stop. If it never unwinds it
                // keeps `isIndexRunActive` set, which silently swallows every
                // later start — this releases the latch by force.
                self.armRunUnwindWatchdog()
            }
            defer {
                samplingTask.cancel()
                // Span of the whole run, which is wider than the pipeline's own
                // summary (network path resolution at the head, grid reload +
                // filter refresh at the tail).
                let elapsed = indicatorStart.duration(to: .now)
                let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
                // A `defer` block cannot `return`, and the abandoned-run case
                // needs an early out — so the rest lives in a method.
                self.finishRun(trigger: trigger, seconds: seconds, generation: generation)
            }
            // Other devices' results first (at most 30 s): every photo they
            // already read is then composed from theirs instead of opened here.
            if let indexShare = self.indexShare {
                await indexShare.pull(waitingAtMost: .seconds(30))
            }
            var summary: IndexRunSummary?
            do {
                summary = try await operation(
                    pipeline,
                    {
                        // First real work of the run: only now does the UI say
                        // "Indexing…". A no-op run never gets here, and neither
                        // does a run the user already cancelled — nor an
                        // abandoned one, whose late callbacks would otherwise
                        // flash the indicator on over the run that replaced it.
                        Task { @MainActor in
                            guard self.runGeneration == generation, !self.hasCancelledIndexRun else { return }
                            self.isIndexing = true
                        }
                    },
                    { progress in
                        Task { @MainActor in
                            guard self.runGeneration == generation, !self.hasCancelledIndexRun else { return }
                            // At most twice a second (and always the last one):
                            // the Library body reads this, and every write while
                            // the user scrolls re-ran it.
                            let now = ContinuousClock.now
                            if let last = self.progressPublishedAt, now - last < .milliseconds(500),
                               progress.processed < progress.total {
                                return
                            }
                            self.progressPublishedAt = now
                            self.indexProgress = progress
                        }
                    }
                )
            } catch {
                self.loadError = "Indexing failed."
            }
            // Rows this run left waiting (no local original, or the network
            // was off) take what other devices shared, and this run's reads go
            // up for them.
            if self.indexShare != nil, summary?.didNotStart != true {
                _ = try? await pipeline.adoptSharedResults()
                self.pushSharedIndex()
            }
            self.reload()
            self.refreshFilterOptions(force: true)
            self.startPlaceLookup()
            self.startKeywordMirror()
            // New RAW cameras in the index are judged now, not at next launch.
            self.unsupportedRAWIndex.runPass()
            // A local-only run leaves iCloud-only photos pending; surface a
            // persistent "waiting for Wi-Fi" state when they can't stream now.
            self.refreshPausedState()
            if summary?.didNotStart == true {
                // Lost a race for the actor (a background run claimed it between
                // the check above and the call). Not a finished run — retry.
                IndexTrafficMonitor.health("run [\(trigger)] refused by the pipeline — retrying in \(Int(Self.busyPipelineRetryDelay.components.seconds))s")
                self.scheduleStartRetry(after: Self.busyPipelineRetryDelay)
            } else {
                self.scheduleAutoRetryIfNeeded(after: summary)
            }
        }
    }

    /// End of one run: clears its state and hands over to whatever was requested
    /// while it was in flight. `seconds` is the indicator's whole lifetime and
    /// `generation` identifies the run, so a run the unwind watchdog already gave
    /// up on reports the late unwind and then keeps out of the way — the state it
    /// would otherwise reset now belongs to the run that replaced it.
    private func finishRun(trigger: String, seconds: Double, generation: Int) {
        guard runGeneration == generation else {
            IndexTrafficMonitor.health(
                "run end [\(trigger)]: \(String(format: "%.1f", seconds))s, unwound after being abandoned"
            )
            return
        }
        // `indicator` says whether any of the run was ever visible as
        // "Indexing…" — a run that found no work must report false.
        IndexTrafficMonitor.health(
            "run end [\(trigger)]: \(String(format: "%.1f", seconds))s, indicator \(isIndexing)"
        )
        runUnwindWatchdog?.cancel()
        runUnwindWatchdog = nil
        runSamplingTask = nil
        runTask = nil
        isIndexRunActive = false
        isIndexing = false
        isManualIndexRun = false
        indexProgress = nil
        indexThroughput = nil
        indexNetworkStatus = nil
        indexDiagnostics = nil
        backgroundIndex.endRunAssertion()
        // New rows are in: the original check looks at them (FS-06.10 §4).
        NotificationCenter.default.post(name: .indexRunEnded, object: nil)
        startPendingRequestAfterRun()
    }

    /// Starts whatever was requested while the run that just ended was still in
    /// flight — a tap that preempted it (Re-index, Retry Now, Use Cellular), a
    /// start deferred by the reentrancy guard, or a library change. Always on the
    /// next tick, so the finished run's task fully unwinds first, and with the
    /// indicator held on across the handover: dropping it for one frame reads as
    /// "the tap did nothing".
    private func startPendingRequestAfterRun() {
        if let request = pendingManualRun {
            pendingManualRun = nil
            isIndexing = true
            isManualIndexRun = true
            // User-initiated — allowed even in Low Power Mode.
            Task { @MainActor in self.startManualRun(request) }
        } else if pendingStartAfterCurrentRun, !hasCancelledIndexRun {
            // Usually the foreground return after a system stop. Cheap when
            // there is nothing to do (the change-token path settles in ~60 ms
            // and never shows the indicator).
            pendingStartAfterCurrentRun = false
            Task { @MainActor in self.startIndexing() }
        } else if pendingLibraryChange {
            // A library change arrived mid-run (deferred by libraryDidChange).
            // The end-of-run reload has already re-fetched the grid; one
            // incremental run picks up whatever the change added.
            pendingLibraryChange = false
            Task { @MainActor in self.startIndexing() }
        }
    }

    /// Time before a run that couldn't get the pipeline tries again.
    static let busyPipelineRetryDelay: Duration = .seconds(15)
    /// How long to wait for a cancelled background run to unwind. Cancelling
    /// stops new reads being spawned but never kills reads in flight, and an
    /// iCloud read can sit on the 8 s stall watchdog — so the wait has to
    /// outlast a full in-flight batch draining, not a single read.
    private static let pipelineHandoverTimeout: Duration = .seconds(30)
    /// How long a cancelled run gets to unwind before the reentrancy latch is
    /// released by force. Cancelling stops new reads being spawned but never
    /// kills reads in flight, so this has to outlast a full in-flight batch
    /// draining — the same reasoning as `pipelineHandoverTimeout`, with room to
    /// spare because releasing early would run two pipelines at once.
    private static let runUnwindTimeout: Duration = .seconds(45)

    /// Arms the release of `isIndexRunActive` for a run that has been asked to
    /// stop. `pipeline.cancel()` is cooperative: it cannot promise the run's
    /// task ever returns, and a read parked forever used to leave the latch set
    /// for the life of the process. Every later start — including both Settings
    /// buttons — then hit the reentrancy guard and returned before `runPipeline`,
    /// so nothing ran and nothing was logged. Force-quitting was the only cure.
    private func armRunUnwindWatchdog() {
        guard isIndexRunActive else { return }
        let generation = runGeneration
        runUnwindWatchdog?.cancel()
        runUnwindWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.runUnwindTimeout)
            guard !Task.isCancelled, let self else { return }
            self.abandonStuckRun(generation: generation)
        }
    }

    /// Gives up on a run that did not unwind: releases the latch and starts
    /// whatever the user asked for while it was stuck.
    private func abandonStuckRun(generation: Int) {
        guard isIndexRunActive, runGeneration == generation else { return }
        IndexTrafficMonitor.health(
            "run abandoned: still in flight \(Int(Self.runUnwindTimeout.components.seconds))s after being cancelled — releasing the latch"
        )
        runUnwindWatchdog = nil
        // Escalation: the pipeline was already asked to stop, so cancel the task
        // itself — the reads it is parked in may honour cancellation even when
        // the actor's own flag didn't reach them. Bumping the generation makes
        // its `defer` a no-op if it ever does unwind.
        runTask?.cancel()
        runTask = nil
        runSamplingTask?.cancel()
        runSamplingTask = nil
        runGeneration += 1
        isIndexRunActive = false
        isIndexing = false
        isManualIndexRun = false
        indexProgress = nil
        indexThroughput = nil
        indexNetworkStatus = nil
        indexDiagnostics = nil
        backgroundIndex.endRunAssertion()
        // Same handover as the end of a healthy run: a tap made while the run was
        // stuck is the whole reason this matters.
        startPendingRequestAfterRun()
    }

    @ObservationIgnored private var startRetryTask: Task<Void, Never>?

    /// Retries `startIndexing` after a delay. Separate from the iCloud
    /// auto-retry: this one means "the pipeline was busy", shows no countdown
    /// card, and always resumes the full incremental run rather than the
    /// iCloud-only subset.
    private func scheduleStartRetry(after delay: Duration) {
        startRetryTask?.cancel()
        startRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, !self.isIndexRunActive else { return }
            self.startIndexing()
        }
    }

    /// Stops a `BGProcessingTask` run so the foreground can index, and waits for
    /// the actor to come free.
    ///
    /// The background task has to drive `IndexPipeline` directly — the app can be
    /// launched into the background with no `LibraryModel` at all — so the actor
    /// can be busy with a run this model knows nothing about. `IndexPipeline.run`
    /// then refuses, and before `didNotStart` existed that refusal looked exactly
    /// like "the library is fully indexed": no indicator, no progress, no retry,
    /// with 42k rows still unread (observed on device, 2026-07-27).
    ///
    /// The foreground wins the tie-break: it has a UI to report progress in, and
    /// the background run is rescheduled on the way out anyway. Nothing is lost
    /// by cancelling — rows are written per batch.
    ///
    /// - Returns: whether the pipeline is free to run.
    private func claimPipelineFromBackgroundRun(trigger: String) async -> Bool {
        guard await pipeline.isActive else { return true }
        IndexTrafficMonitor.health("run start [\(trigger)]: a background run owns the pipeline — cancelling it")
        await pipeline.cancel()
        let deadline = ContinuousClock.now.advanced(by: Self.pipelineHandoverTimeout)
        while await pipeline.isActive {
            guard ContinuousClock.now < deadline else {
                IndexTrafficMonitor.health("run start [\(trigger)]: background run still unwinding after \(Int(Self.pipelineHandoverTimeout.components.seconds))s — deferring")
                return false
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return true
    }

    /// Averages photos-per-minute over the run; the time left comes from
    /// `IndexEstimate` (the last 200 items, nothing before 200). Baselined on
    /// the first sample so a resumed/incremental run measures only its own
    /// work, not the skipped-scan head start. Called once a second from
    /// `startNetworkSampling` (a reliable observed-property tick), not from the
    /// pipeline callback.
    private func updateThroughput() {
        guard let progress = indexProgress, progress.total > 0 else { return }
        let now = ContinuousClock.now
        guard let start = indexRunStart else {
            indexRunStart = now
            indexRunStartProcessed = progress.processed
            return
        }
        let doneThisRun = progress.processed - indexRunStartProcessed
        indexEstimate.record(processed: doneThisRun)
        let elapsed = start.duration(to: now)
        let elapsedSeconds =
            Double(elapsed.components.seconds)
            + Double(elapsed.components.attoseconds) / 1e18
        guard doneThisRun > 0, elapsedSeconds >= 1 else { return }
        let perSecond = Double(doneThisRun) / elapsedSeconds
        let remainingCount = max(0, progress.total - progress.processed)
        let remaining: Duration? = indexEstimate.secondsLeft(remaining: remainingCount).map { .seconds($0) }
        indexThroughput = IndexThroughput(
            photosPerMinute: perSecond * 60,
            remaining: remaining
        )
    }

    // MARK: Cellular pause

    /// True when iCloud-only photos remain unread and can't stream: on a
    /// metered cellular path the user hasn't opted into. Local metadata reads
    /// still complete (they cost no data), so this only gates iCloud streaming.
    /// Drives a persistent "Indexing paused — waiting for Wi-Fi" indicator.
    private(set) var isIndexStreamingPaused = false
    /// Count of `pendingICloud` rows genuinely awaiting an iCloud/network read
    /// — **excludes** `error`. Local `error` rows (unreadable/hard-fail) are
    /// non-network and converge to `noExif` via the give-up cap on incremental
    /// runs, so they must not drive the "iCloud not responding" auto-retry/card
    /// (doing so popped that dialog for corrupt *local* files).
    private(set) var pendingICloudCount = 0
    /// Rows whose read hasn't finished for **any** reason — the iCloud tail plus
    /// `pendingRead` placeholders and `error` rows. What decides whether
    /// indexing is done; `pendingICloudCount` only decides whether *iCloud* is
    /// what it's waiting on.
    private(set) var unfinishedCount = 0
    /// Of `unfinishedCount`, how many `reindexIncomplete` would actually re-read
    /// (`pendingICloud` + `error`). When it's short of `unfinishedCount` the
    /// targeted retry can't finish the job and a full incremental run must run.
    @ObservationIgnored private var retryableCount = 0

    // MARK: Auto-retry
    //
    // A run can end with work still unread: photos `pendingICloud` on an allowed
    // network (iCloud auth dead — accountsd Code=7 — or a Wi-Fi that can't serve
    // originals), or `pendingRead` placeholders a stopped run never reached.
    // Indexing must never sit dead in either state: the model schedules an
    // automatic retry every 30 s, and the UI shows a small "retrying in Ns" card
    // instead of the old dead-end "iCloud not downloading over Wi-Fi" banner. A
    // fixed interval, no backoff — a failed attempt is cheap (the breaker trips
    // within ~12 reads), and picking iCloud up seconds after it recovers matters
    // more.
    //
    // The retry keys off `unfinishedCount`, not `pendingICloudCount`: keying off
    // the iCloud count meant a backlog of 42k `pendingRead` rows armed nothing at
    // all, and even when it did arm, `reindexIncomplete` reads only
    // `pendingICloud`/`error` — so those rows would never have been picked up.

    static let autoRetryDelay: Duration = .seconds(30)

    /// When the next automatic retry fires — drives the countdown card.
    /// nil when no retry is scheduled.
    private(set) var indexAutoRetryDate: Date?

    /// The countdown as the UI should use it: a card that says "iCloud isn't
    /// responding" may only appear when iCloud is in fact what the run is
    /// waiting on. A retry armed for `pendingRead` rows (a stopped run's
    /// leftovers) runs silently — there is nothing for the user to do about it.
    var indexICloudRetryDate: Date? {
        pendingICloudCount > 0 ? indexAutoRetryDate : nil
    }
    @ObservationIgnored private var autoRetryTask: Task<Void, Never>?

    /// Called at the end of every uncancelled run. Schedules a follow-up
    /// incomplete pass when iCloud work remains and the network is allowed.
    private func scheduleAutoRetryIfNeeded(after summary: IndexRunSummary?) {
        guard let summary, !summary.wasCancelled else { return }
        guard unfinishedCount > 0 else { return }
        // Metered cellular without opt-in: the paused card owns this state.
        guard allowNetworkForIndexing() else { return }
        IndexTrafficMonitor.healthLogger.log("auto-retry scheduled in \(Int(Self.autoRetryDelay.components.seconds))s — \(self.unfinishedCount) unread (\(self.pendingICloudCount) pending iCloud)")
        armAutoRetry(after: Self.autoRetryDelay)
    }

    private func armAutoRetry(after delay: Duration) {
        indexAutoRetryDate = Date().addingTimeInterval(TimeInterval(delay.components.seconds))
        autoRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.indexAutoRetryDate = nil
            // A run in flight reschedules on its own when it ends.
            guard !self.isIndexRunActive else { return }
            // Network became disallowed mid-countdown (left Wi-Fi, no
            // cellular opt-in): keep the loop armed instead of dying —
            // `reindexIncompleteAssets` always streams, so firing it here
            // would burn cellular data against the user's setting.
            guard self.allowNetworkForIndexing() else {
                self.armAutoRetry(after: delay)
                return
            }
            self.resumeUnfinishedWork()
        }
    }

    /// Picks the cheapest run that can actually finish what's left.
    /// `reindexIncomplete` only reads `pendingICloud`/`error` rows, so it is the
    /// right (and much cheaper) choice only when every unread row is one of
    /// those. Anything else left — `pendingRead` placeholders from a run that was
    /// stopped part-way, version-bumped rows — needs the incremental run.
    private func resumeUnfinishedWork(manual: Bool = false) {
        if retryableCount >= unfinishedCount {
            reindexIncompleteAssets(manual: manual)
        } else {
            IndexTrafficMonitor.healthLogger.log("resuming with a full incremental run — \(self.unfinishedCount) unread, only \(self.retryableCount) of them iCloud/error retryable")
            startIndexing(manual: manual)
        }
    }

    /// Settings' "Continue Indexing": finish the reading that's left without
    /// throwing away what's already read. Counts are re-read first — Settings
    /// keeps its own copy and this decides which run to start from them.
    func continueIndexing() {
        cancelScheduledAutoRetry()
        refreshPausedState()
        guard unfinishedCount > 0 else { return }
        resumeUnfinishedWork(manual: true)
    }

    private func cancelScheduledAutoRetry() {
        autoRetryTask?.cancel()
        autoRetryTask = nil
        indexAutoRetryDate = nil
    }

    /// Recomputes the unread counts and `isIndexStreamingPaused` from the DB and
    /// the current network path. Cheap queries; called at run edges and on path
    /// changes (both rare).
    func refreshPausedState() {
        pendingICloudCount = (try? metadataStore.pendingICloudReadCount()) ?? 0
        unfinishedCount = (try? metadataStore.unfinishedCount()) ?? 0
        retryableCount = (try? metadataStore.retryableCount()) ?? 0
        isIndexStreamingPaused = networkStatus.isExpensivePath
            && !UserDefaults.standard.bool(forKey: SettingsKeys.allowCellularIndexing)
            && pendingICloudCount > 0
    }

    /// Invoked (on the main actor) whenever the network path changes. Refreshes
    /// the paused state and, once back on an allowed path with iCloud work
    /// still pending, resumes streaming exactly those rows.
    private func handleNetworkChange() {
        let wasPaused = isIndexStreamingPaused
        // A path change while an auto-retry is counting down is exactly the
        // signal that iCloud might serve now (different Wi-Fi, cellular) —
        // skip the wait and retry immediately.
        let retryWasScheduled = indexAutoRetryDate != nil
        refreshPausedState()
        // Resume on a genuine paused → allowed transition, or a path change
        // during a retry countdown — but not on the plain first path update
        // of a healthy launch run (guarded below), so the launch index run
        // (a full incremental diff, not just the incomplete rows) isn't
        // pre-empted by an eager reindex.
        if (wasPaused || retryWasScheduled), !isIndexStreamingPaused, unfinishedCount > 0,
           !isIndexRunActive, allowNetworkForIndexing() {
            cancelScheduledAutoRetry()
            resumeUnfinishedWork()
        }
    }

    /// What the user asked for while a run was still in flight.
    private enum ManualIndexRun {
        case fullReindex
        case incremental
        case incomplete
    }

    /// Set while cancelling the run a tap preempted, so the completion starts
    /// what the user actually asked for. Survives `hasCancelledIndexRun` (it is
    /// checked before that guard) — the cancel here is ours, not the user's.
    @ObservationIgnored private var pendingManualRun: ManualIndexRun?

    /// Acknowledges a tap that arrived mid-run: stop the current run and hold the
    /// request until the pipeline is free.
    ///
    /// The indicator is turned **on optimistically**, because the honest wait is
    /// not short: `cancel()` stops new reads being spawned but never kills reads
    /// in flight, and an iCloud read can sit on the 8 s stall watchdog. Without
    /// this the user tapped Re-index and the screen sat unchanged for seconds
    /// (or, when the request was silently dropped, forever).
    private func enqueueManualRun(_ request: ManualIndexRun) {
        // A tap that lands on the reentrancy guard used to leave no trace at all,
        // which is exactly what made a stuck run so hard to tell apart from a
        // network fault: the buttons greyed out and the log stayed empty.
        IndexTrafficMonitor.health("manual run queued behind the run in flight: \(request)")
        pendingManualRun = request
        cancelIndexing()
        isIndexing = true
        isManualIndexRun = true
    }

    private func startManualRun(_ request: ManualIndexRun) {
        switch request {
        case .fullReindex: startIndexing(fullReindex: true, manual: true)
        case .incremental: startIndexing(manual: true)
        case .incomplete: reindexIncompleteAssets(manual: true)
        }
    }

    /// "Retry Now" action from the auto-retry card: skips the countdown and
    /// tries the incomplete iCloud reads again *now*. A (futile) run still
    /// walking is preempted by `reindexIncompleteAssets` itself.
    func retryIncompleteAssets() {
        cancelScheduledAutoRetry()
        reindexIncompleteAssets(manual: true)
    }

    /// "Use Cellular" action from the paused/stalled indicator: opts into
    /// cellular indexing and resumes now. A futile Wi-Fi run in flight is
    /// preempted by the manual start paths themselves.
    func resumeIndexingOverCellular() {
        UserDefaults.standard.set(true, forKey: SettingsKeys.allowCellularIndexing)
        refreshPausedState()
        guard unfinishedCount > 0 else { return }
        resumeUnfinishedWork(manual: true)
    }

    /// Once a second, snapshots the traffic counter and the network path;
    /// the byte delta between ticks is the displayed download speed.
    private func startNetworkSampling(allowsNetwork: @escaping @Sendable () -> Bool) -> Task<Void, Never> {
        let networkStatus = self.networkStatus
        let indexTraffic = self.indexTraffic
        return Task {
            var previousBytes: Int64 = 0
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                tick += 1
                guard !Task.isCancelled else { break }
                // Cancelled runs unwind with their UI already cleared; keep the
                // sampler quiet so it can't repaint the status it just lost.
                guard !self.hasCancelledIndexRun else { continue }
                let total = indexTraffic.totalBytes
                let speed = max(0, total - previousBytes)
                self.indexNetworkStatus = IndexNetworkStatus(
                    connection: networkStatus.connectionType,
                    bytesDownloaded: total,
                    bytesPerSecond: speed,
                    isNetworkAllowed: allowsNetwork()
                )
                let thermalState = ProcessInfo.processInfo.thermalState
                let isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
                self.indexDiagnostics = IndexDiagnostics(
                    thermalState: thermalState,
                    readConcurrency: IndexPipeline.readConcurrency(thermal: thermalState, isLowPowerMode: isLowPowerMode),
                    isLowPowerMode: isLowPowerMode,
                    networkReadsStarted: indexTraffic.networkReadsStarted,
                    networkReadsInFlight: indexTraffic.networkReadsInFlight,
                    stallCount: indexTraffic.stallCount,
                    breakerCooldownRemaining: indexTraffic.breakerCooldownRemaining
                )
                self.updateThroughput()
                // Health snapshot every 10 s — one line correlating progress,
                // traffic, breaker, and thermal state, on the same category
                // as the monitor's stall/trip events. Replaces the old
                // per-second "net sample" debug spam.
                if tick % 10 == 0, let diagnostics = self.indexDiagnostics {
                    let progress = self.indexProgress.map { "\($0.processed)/\($0.total)" } ?? "-"
                    // Which fallback is answering, on the 10 s tick as well as
                    // per batch: at iCloud speeds a batch line can be ten
                    // minutes apart, far too slow to judge a change by.
                    let mix = ExifReader.currentMetrics
                    IndexTrafficMonitor.health(
                        "reads: localOriginal \(mix.viaLocalOriginal), localDerivative \(mix.viaLocalDerivative), netOriginal \(mix.viaNetwork)"
                    )
                    IndexTrafficMonitor.health(
                        "health: \(progress) · \(networkStatus.connectionType.displayName) \(speed) B/s, total \(total) B · \(diagnostics.iCloudLine) · \(diagnostics.thermalLine) · allowNetwork \(allowsNetwork())"
                    )
                }
                previousBytes = total
            }
        }
    }

    /// Cancels the run and clears the indexing UI **at once**. The pipeline
    /// itself takes seconds to unwind — up to 12 reads are in flight, each with
    /// its own stall window, and the end-of-run grid reload follows — so waiting
    /// for it left the spinner and progress up long after the tap, reading as an
    /// ignored Cancel. The tail of the run keeps going in the background: rows
    /// already read are still saved and the grid still reloads when it lands.
    func cancelIndexing() {
        hasCancelledIndexRun = true
        isIndexing = false
        isManualIndexRun = false
        indexProgress = nil
        indexThroughput = nil
        indexNetworkStatus = nil
        indexDiagnostics = nil
        let pipeline = self.pipeline
        Task { await pipeline.cancel() }
        // The cancel above may never land. Guarantee the latch is released so a
        // preempting tap can't be queued behind a run that never ends.
        armRunUnwindWatchdog()
    }

    /// Reacts to Low Power Mode / charging changes (from `PowerMonitor`):
    /// entering LPM stops any running index; connecting a charger while in LPM
    /// auto-resumes it. The user may always start indexing by hand in LPM.
    private func handlePowerChange(lowPower: Bool, charging: Bool) {
        let pluggedIn = charging && !wasCharging
        isLowPowerMode = lowPower
        wasCharging = charging
        isOnAdapter = charging
        applyPowerHold()
        // A charger in Low Power Mode lets one run go, as before.
        if pluggedIn, lowPower, !isIndexRunActive {
            resumeIndexingForCharger()
        }
    }

    /// Mac Settings changed Pause Indexing on Battery Power.
    func powerSettingsChanged() {
        applyPowerHold()
    }

    /// Entering a hold stops an automatic run; leaving the battery hold
    /// picks indexing up again (AC-75).
    private func applyPowerHold() {
        let previous = powerHold
        powerHold = IndexPowerPolicy.hold(lowPower: isLowPowerMode, onAdapter: isOnAdapter,
                                          pausesOnBattery: IndexPowerPolicy.pausesOnBattery())
        switch IndexPowerPolicy.step(from: previous, to: powerHold, isRunActive: isIndexRunActive, isManualRun: isManualIndexRun) {
        case .cancel: cancelIndexing()
        case .resume: resumeIndexingForCharger()
        case .none: break
        }
    }

    // MARK: Deletion

    /// Deletes the given assets via PhotoKit (system shows its own confirm
    /// dialog), then syncs the local index and in-memory state.
    /// Throws `PHPhotosError.userCancelled` if the user cancels.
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
        // PhotoKit is the source of truth; prune the DB rows right away so
        // the grid doesn't show stale entries until the next index run.
        try? metadataStore.deleteAssets(ids: Array(ids))
        lastRemoval = .next(after: lastRemoval, removing: ids)
        items.removeAll { ids.contains($0.assetId) }
        // Indexes shifted; rebuild the id list (drops cached chunks). No
        // contentGeneration bump — the user should keep their scroll spot.
        assetCache.replaceKeys(items.map(\.assetId))
    }

    /// After a deletion through the sources (FS-19.04 §2): drops what no
    /// copy shows any more, keeping the scroll spot.
    func removeDeleted(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        lastRemoval = .next(after: lastRemoval, removing: ids)
        items.removeAll { ids.contains($0.assetId) }
        assetCache.replaceKeys(items.map(\.assetId))
    }

    // MARK: Favorites

    /// DB only — slim grid rows carry no favorite flag (the grid never
    /// rendered it; favorites filtering is query-side).
    func syncFavorite(assetId: String, isFavorite: Bool) {
        try? metadataStore.updateFavorite(assetId: assetId, isFavorite: isFavorite)
    }
}

// MARK: PhotoBrowsingSource

extension LibraryModel: PhotoBrowsingSource {
    var photoCount: Int { items.count }

    func photoId(at index: Int) -> String? {
        items.indices.contains(index) ? items[index].assetId : nil
    }

    func index(of assetId: String) -> Int? {
        items.firstIndex { $0.assetId == assetId }
    }

    func deleteAsset(id: String) async throws {
        try await deleteAssets(ids: [id])
    }

    /// Badge fields for one tile, fetched on display (grid cells call this
    /// while an index run fills the DB, instead of the whole grid reloading
    /// per indexed photo). Final answers are cached; rows still pending are
    /// retried on the next display. Returns nil when there is nothing (yet)
    /// to show.
    func lazyBadgeItem(assetId: String) async -> LibraryGridItem? {
        if let cached = badgeCache.cachedEntry(for: assetId) {
            if case .badge(let item) = cached { return item }
            return nil
        }
        // A row found still pending is not asked again for a few seconds: a
        // tile scrolling past, or reconfigured, fired a read every time.
        let now = ContinuousClock.now
        if let checked = pendingBadgeChecks[assetId], now - checked < .seconds(3) { return nil }
        let libraryQueries = self.libraryQueries
        let row = await Task.detached(priority: .utility) {
            (try? libraryQueries.metadata(assetId: assetId)) ?? nil
        }.value
        let item = badgeCache.record(row, assetId: assetId)
        if item == nil {
            if pendingBadgeChecks.count > 2_000 {
                pendingBadgeChecks = pendingBadgeChecks.filter { now - $0.value < .seconds(3) }
            }
            pendingBadgeChecks[assetId] = now
        } else {
            pendingBadgeChecks[assetId] = nil
        }
        return item
    }

    func metadata(for assetId: String) -> PhotoMetadata? {
        if let row = (try? libraryQueries.metadata(assetId: assetId)) ?? nil {
            return row
        }
        // Not indexed yet (PhotoKit fast path): synthesize PhotoKit-only
        // metadata so the detail viewer still shows favorite/share/info
        // chrome and Compare keeps the photo instead of silently dropping it.
        return PhotoLibraryService.fetchAssets(ids: [assetId]).first
            .map { PhotoMetadata.placeholder(for: $0) }
    }

    func asset(for assetId: String) -> PHAsset? {
        PhotoLibraryService.fetchAssets(ids: [assetId]).first
    }

    /// Whole library is loaded as slim rows — nothing to page.
    func loadNextPageIfNeeded(currentIndex: Int) {}

    func refreshMetadataAfterDownload(assetId: String) async -> PhotoMetadata? {
        // Persisted to the DB; `metadata(for:)` re-reads it on the next refresh.
        await pipeline.indexSingle(assetId: assetId)
    }
}
