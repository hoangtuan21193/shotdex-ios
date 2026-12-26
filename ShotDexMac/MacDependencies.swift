import Foundation
import Photos
import Observation

/// The Mac's composition root (FS-18 T1): the shared data layer, built once
/// in `ShotDexMacApp`. It provides `LibraryServices`, so the Library grid
/// runs on the same `LibraryModel` as iOS. The iOS `AppDependencies` is not
/// reused whole — it builds ~30 iOS-only services (background tasks,
/// widgets, Spotlight) the Mac does not have.
@MainActor
@Observable
final class MacDependencies: LibraryServices {
    let database: AppDatabase
    let metadataStore: MetadataStore
    let libraryQueries: LibraryQueries
    let filterSuggestions: FilterSuggestionCache
    /// Typed queries to grid state (FS-18.02 §4): the parser, then the
    /// model Settings › AI names (on Return), then free text.
    let search: SearchService
    /// The AI providers and the AI Search choice (FS-18.04 §3c).
    let aiProviders: MacAIProviders
    /// The value index the search field suggests from (FS-01.03c §8).
    let searchIndex: SearchIndexQueries
    let searchIndexer: SearchIndexer
    let indexPipeline: IndexPipeline
    let placeIndexPass: PlaceIndexPass
    /// Photos' captions and keywords mirrored into the index (FS-02.07 §8),
    /// macOS 27; nil in the demo, which reads no Photos library.
    let keywordMirror: ExtendedMetadataMirrorPass?
    /// Keyword writes to Photos (FS-02.07 §4); nil where the mirror is.
    let captionKeywords: CaptionKeywordService?
    /// File photos' stars and keywords on their way to the sidecars.
    let sidecarQueue: SidecarWriteQueue
    /// Revert to Original in the viewer (FS-18.02 §6): the iPhone's.
    let photoReverter: PhotoReverter
    let unsupportedRAWIndex: UnsupportedRAWIndex
    let indexRunAssertion: any IndexRunAssertion = MacIndexActivity()
    let photoLibrary: PhotoLibraryService
    /// Stars and flags (FS-01.12): file photos' go to their sidecars, Photos'
    /// into Photos itself (macOS 27 keeps stars there).
    let photoMarks: PhotoMarks
    /// Recently Viewed and Recently Shared for Albums' strips.
    let recentActivity = RecentActivityStore()
    let networkStatus: NetworkMonitor
    let powerStatus: PowerMonitor
    let indexTraffic: IndexTrafficMonitor
    /// Index results shared over iCloud; nil in the demo library.
    let indexShare: IndexShareService?
    let sources: SourceStore
    /// Copy to Photos Library for loose files dropped on the window (AC-28).
    let photosCopy = MacPhotosCopy()
    /// The Library window's model, for Settings › Sources › Index to read
    /// progress from; nil until the window has opened.
    var library: LibraryModel?
    let fileServers: FileServerStore
    /// Source and server names read off the main actor, for rows drawn per tick.
    let storeNames: MacStoreNames
    /// What went up to which server (FS-15.02) and the set the grid asks.
    let serverUploads: ServerUploadStore
    let serverUploadIndex: ServerUploadIndex
    let folderRoots: FolderSourceRoots
    /// Keep on This Mac (intent 2026-10-19-keep-offline Q7): copies of drive
    /// and server photos that open while those are away. Started by the
    /// window, never by the helper.
    let keepRunner: MacKeepRunner
    /// One server call at a time per connection for Backup and the On Server
    /// check (FS-19.07 §5).
    let connectionLock: ConnectionLock
    /// Backup jobs and their ledger (FS-22).
    let backups: BackupStore
    /// Runs the jobs while the app is open — until the login-item helper
    /// takes them over (FS-22.06 §2).
    let backupCoordinator: BackupCoordinator
    /// Sends job commands to the helper, or to `backupCoordinator` when the
    /// app runs the jobs itself (FS-22.06 §2).
    let backupControl: MacBackupControl
    let folderSources: FolderSourceRunner
    let serverSources: ServerSourceRefresh
    /// Sources in the sidebar: adding a server source, rescans (FS-19).
    let sourcesModel: SourcesModel
    /// FSEvents on the folder sources and drive mount notices (FS-19.01 §5,
    /// FS-19.01b §1). The app only — nil in the login-item helper.
    let sourceWatcher: MacSourceWatcher?
    /// Whether each Photos item has a byte-identical copy on a server
    /// source (FS-19.07, §11 for the Mac).
    let onServerCheck: OnServerCheck
    /// Which Photos items have every original on this Mac (FS-06.10). The
    /// app runs it while it is in front; the helper never starts it.
    let originalPresenceCheck: OriginalPresenceCheck
    /// Asks the server again before a Photos item that relies on it is
    /// deleted (FS-19.07 §9).
    let photoDeletionGate: PhotoDeletionGate
    let smartAlbums: SmartAlbumStore
    /// Help › ShotDex Support… (FS-13, FS-18.04 §6): this install's threads
    /// and the public roadmap.
    let support: SupportModel
    /// Copy Edits in the viewer (the look, never the crop): shared with iOS's.
    let editClipboard = EditClipboard()
    /// iCloud Drive files the viewer is bringing down (board `MAC_ViewerCloudDownload`).
    let cloudDownloads: MacCloudDownloads
    /// Find Common Photos runs (FS-19.08 §6): the run window and Activity
    /// read their progress here.
    let commonPhotos: MacCommonPhotosRuns
    /// Uploads under way and just finished: the Activity popover lists them (FS-15.02 §9).
    let uploads: MacUploads = {
        #if DEBUG
        // The demo keeps its rows apart from the real app's.
        if MacDemoLibrary.isOn, let demo = UserDefaults(suiteName: "com.hoangtuan.shotdex.demo") {
            // Each demo run starts with no kept rows, but the one that checks them after a relaunch.
            if MacDemoLibrary.section != "uploadAgain" { demo.removePersistentDomain(forName: "com.hoangtuan.shotdex.demo") }
            return MacUploads(defaults: demo, idsFolder: FileManager.default.temporaryDirectory.appending(path: "ShotDexDemoUploadRecords"))
        }
        #endif
        return MacUploads()
    }()
    /// The On Server check's counts for the sidebar foot (FS-19.07 §7).
    let onServerStatus = MacOnServerStatus()
    /// ShotDex Unlock on this Apple Account (FS-27): the same store as iOS —
    /// a universal purchase unlocks both. Started when the window appears.
    let purchases = PurchaseStore.live()
    /// The free week + ShotDex Unlock + the owner build flag (FS-27 §5). The
    /// hand-installed build is unlocked by the flag; a Mac App Store copy
    /// reads its own AppTransaction. Started when the window appears.
    @ObservationIgnored private(set) lazy var access = AccessStore.live(purchases: purchases, override: MacPaidWork.entitlementOverride())
    /// Tells Backup, sources, the On Server check and gathering when work
    /// held for ShotDex Unlock may run (FS-27 §5, row 29g).
    @ObservationIgnored private(set) lazy var paidWorkLock = PaidWorkLock(access: access)
    /// Exports from the editor while they write (FS-18.03 §4: in Activity, not modal).
    let exports = MacExportActivity()
    /// Memory cards and their imports (FS-20, board `MAC_Ingest`). Declared
    /// after `uploads`, whose demo run clears the demo's defaults first.
    let cards: MacIngestCards = {
        #if DEBUG
        if MacDemoLibrary.isOn, let demo = UserDefaults(suiteName: "com.hoangtuan.shotdex.demo") {
            return MacIngestCards(defaults: demo)
        }
        #endif
        return MacIngestCards()
    }()
    /// Keep gathering's passes (FS-19.08 §6c), in the helper — or here while
    /// the helper does not run jobs.
    let gatherer: MacCommonPhotosGatherer
    /// The Compare window's row and scan (FS-19.08 §6d), set by the sheet
    /// that opens it.
    var commonPhotosCompare: MacCommonPhotosCompareModel?
    /// Duplicates (FS-06.06): the same scan, verification and marks as iOS.
    let perceptualHashStore: PerceptualHashStore
    let duplicateScanPipeline: DuplicateScanPipeline
    let duplicateQualityPass: DuplicateQualityPass
    let duplicateReview: DuplicateReviewSession
    @ObservationIgnored private(set) lazy var bursts: any BurstLibrary = {
        #if DEBUG
        // The demo reads no Photos library — its bursts included: a burst
        // from the user's real library would put their photos on a demo
        // screenshot.
        if MacDemoLibrary.isOn { return MacDemoLibrary.section == "burst" ? MacDemoBursts() : MacNoBursts() }
        #endif
        // Never the fake library on the Mac: `-ShotDexFakeBursts` would make
        // bursts of the user's real photos and hand them to a delete.
        return PhotoKitBurstLibrary()
    }()
    /// The Duplicates screen's model, kept for the window's life so a check
    /// and its marks survive moving to another sidebar place and back.
    @ObservationIgnored private(set) lazy var duplicates = DuplicatesModel(dependencies: self)
    /// Settings › Sources › Scan for People and Pets: the iOS scan, reading
    /// folder and drive photos from their files as well as Photos assets.
    @ObservationIgnored private(set) lazy var subjectScan: SubjectScanModel = {
        let networkStatus = networkStatus
        return SubjectScanModel(
            pipeline: SubjectScanPipeline(store: metadataStore,
                                          reader: SubjectVisionReader(database: database, roots: folderRoots)),
            store: metadataStore,
            allowNetwork: {
                !networkStatus.isExpensivePath
                    || UserDefaults.standard.bool(forKey: SettingsKeys.allowCellularIndexing)
            }
        )
    }()
    /// The Video Studio window's project (FS-18.04 §5a): one for the app.
    @ObservationIgnored private(set) lazy var videoStudio = MacVideoStudioController(dependencies: self)

    /// `originalCheck`: the demo library's stand-in for the PhotoKit probe;
    /// nil everywhere else.
    init(database: AppDatabase, photoLibrary: PhotoLibraryService, sharesIndex: Bool = false,
         originalCheck: OriginalPresenceCheck.Environment? = nil, watchesOriginals: Bool = true) {
        self.database = database
        self.photoLibrary = photoLibrary
        metadataStore = MetadataStore(database: database)
        let indexTraffic = IndexTrafficMonitor()
        self.indexTraffic = indexTraffic
        let indexShare = sharesIndex ? IndexShareService(store: SharedIndexStore(database: database)) : nil
        self.indexShare = indexShare
        indexPipeline = IndexPipeline(
            metadataStore: MetadataStore(database: database),
            exifReader: ExifReader(trafficMonitor: indexTraffic),
            interactionGate: IndexInteractionGate(),
            sharedIndex: indexShare,
            readsOriginalsOnly: { IndexReadPolicy.readsOriginalsOnly }
        )
        let libraryQueries = LibraryQueries(database: database)
        self.libraryQueries = libraryQueries
        filterSuggestions = FilterSuggestionCache(libraryQueries: libraryQueries)
        // The demo keeps its keys in memory and its choice apart from the real app's.
        #if DEBUG
        let isDemo = MacDemoLibrary.isOn
        #else
        let isDemo = false
        #endif
        let aiDefaults = isDemo ? (UserDefaults(suiteName: "com.hoangtuan.shotdex.demo") ?? .standard) : .standard
        if isDemo { aiDefaults.removeObject(forKey: SettingsKeys.aiSearch) }
        let aiProviders = MacAIProviders(
            store: AIProviderStore(database: database, keys: isDemo ? InMemoryPasswordStore()
                                                                    : KeychainPasswordStore(service: KeychainPasswordStore.aiProviderKeys)),
            defaults: aiDefaults
        )
        self.aiProviders = aiProviders
        // The rows the search model reads, off the main actor; runs after the demo's seed.
        Task { await aiProviders.reload() }
        search = SearchService(filterSuggestions: filterSuggestions, recentSearches: RecentSearchStore(),
                               model: { [weak aiProviders] in aiProviders?.searchModel() })
        searchIndex = SearchIndexQueries(database: database)
        let searchIndexer = SearchIndexer(database: database)
        searchIndexer.start()
        self.searchIndexer = searchIndexer
        let placeStore = PlaceStore(database: database)
        placeIndexPass = PlaceIndexPass(store: placeStore, geocoder: PlaceGeocodingService(store: placeStore))
        unsupportedRAWIndex = UnsupportedRAWIndex(store: RAWVerdictStore(database: database))
        let perceptualHashStore = PerceptualHashStore(database: database)
        self.perceptualHashStore = perceptualHashStore
        duplicateScanPipeline = DuplicateScanPipeline(store: perceptualHashStore, reader: PerceptualHashReader())
        duplicateQualityPass = DuplicateQualityPass(store: DuplicateQualityStore(database: database),
                                                    reader: DuplicateQualityReader(), shouldPause: { false })
        duplicateReview = DuplicateReviewSession(store: DuplicateReviewStore(database: database))
        networkStatus = NetworkMonitor()
        powerStatus = PowerMonitor()
        sources = SourceStore(database: database)
        // The demo's test servers keep their passwords in memory, never in the user's Keychain.
        let fileServers = FileServerStore(database: database, passwords: isDemo ? InMemoryPasswordStore() : KeychainPasswordStore())
        self.fileServers = fileServers
        storeNames = MacStoreNames(sources: sources, fileServers: fileServers)
        let serverUploads = ServerUploadStore(database: database)
        self.serverUploads = serverUploads
        serverUploadIndex = ServerUploadIndex(store: serverUploads)
        let folderRoots = FolderSourceRoots(database: database)
        self.folderRoots = folderRoots
        let connectionLock = ConnectionLock()
        self.connectionLock = connectionLock
        let backups = BackupStore(database: database)
        self.backups = backups
        backupCoordinator = BackupCoordinator(store: backups, environment: .live(
            database: database, store: backups, servers: fileServers, roots: folderRoots, connectionLock: connectionLock
        ))
        let folderSources = FolderSourceRunner(database: database, metadataStore: metadataStore)
        self.folderSources = folderSources
        cloudDownloads = MacCloudDownloads(runner: folderSources)
        let serverSources = ServerSourceRefresh(database: database, servers: fileServers,
                                                composer: MetadataComposer(sensorLookup: SensorLookup(
                                                    records: (try? SensorDatabaseLoader().loadRecords()) ?? [],
                                                    customMappings: (try? metadataStore.customMappings()) ?? [])),
                                                thumbnails: .standard,
                                                makeClient: { server, password in
                                                    LockedRemoteFileClient(RemoteFileClientFactory.make(for: server, password: password),
                                                                           lock: connectionLock, connectionId: server.id, priority: .normal)
                                                })
        self.serverSources = serverSources
        let sourcesModel = SourcesModel(database: database, runner: folderSources, servers: serverSources, photoLibrary: photoLibrary)
        // Thumbnails written since the last launch may have passed Cache Size
        // Limit (AC-76): held to it once per launch, off the main actor.
        // The app only (the helper, built with `watchesOriginals` off, shares the
        // cache), a minute after launch: it walks every cached file, and both
        // processes doing it at once took the CPU while the window opened (2026-11-08).
        if watchesOriginals {
            Task.detached(priority: .background) {
                try? await Task.sleep(for: .seconds(60))
                PreviewCacheStore.standard.trim(to: PreviewCachePolicy.bytes(gigabytes: PreviewCachePolicy.limit()))
            }
        }
        self.sourcesModel = sourcesModel
        // The demo's paused read never reaches the real app's defaults.
        if isDemo { sourcesModel.pausedDefaults = aiDefaults }
        let sourceWatcher = watchesOriginals ? MacSourceWatcher(database: database, roots: folderRoots, sources: sourcesModel) : nil
        self.sourceWatcher = sourceWatcher
        Task { @MainActor in sourceWatcher?.start() }
        // The demo keeps its copies apart from the real app's.
        let keptFiles = isDemo
            ? KeptFileStore(root: FileManager.default.temporaryDirectory.appending(path: "ShotDexDemoKept", directoryHint: .isDirectory))
            : KeptFileStore.standard
        keepRunner = MacKeepRunner(store: KeptStore(database: database), files: keptFiles,
                                   fetcher: KeptCopyFetcher(openCopies: OpenCopyQueries(database: database), folderRoots: folderRoots,
                                                            serverLoader: ServerOriginalLoader(database: database, servers: fileServers)))
        let sidecarQueue = SidecarWriteQueue(writer: SidecarWriter(database: database) { sourceId, path in
            folderRoots.fileURL(sourceId: sourceId, relativePath: path)
        })
        self.sidecarQueue = sidecarQueue
        #if DEBUG
        // The demo's Photos edits are its own: a revert never reaches PhotoKit.
        photoReverter = PhotoReverter(database: database, sidecarQueue: sidecarQueue, photos: isDemo ? .macDemo : .live)
        #else
        photoReverter = PhotoReverter(database: database, sidecarQueue: sidecarQueue)
        #endif
        // A drive plugged back in writes the sidecars that waited for it
        // (FS-19.02 §7) — the window only: the helper shares the database
        // and would write the same files a second time.
        if watchesOriginals { sourcesModel.writesPendingSidecars(with: sidecarQueue) }
        var ratingWriter: (any PhotoPropertyWriting)?
        if #available(macOS 27, *) { ratingWriter = PhotoKitPropertyWriter() }
        #if DEBUG
        // The demo's photos have no assets: their stars wait in the pending
        // table, where the list reads them.
        if MacDemoLibrary.isOn { ratingWriter = nil }
        #endif
        photoMarks = PhotoMarks(
            store: PhotoMarksStore(database: database),
            metadataStore: metadataStore,
            ratingWriter: ratingWriter,
            readPhotosRatings: { @Sendable ids in
                PhotoLibraryService.fetchAssets(ids: ids).reduce(into: [:]) { result, asset in
                    if let rating = asset.photosStarRating { result[asset.localIdentifier] = rating }
                }
            },
            sidecarQueue: sidecarQueue
        )
        var keywordReader: (any ExtendedMetadataReading)?
        if #available(macOS 27, *) { keywordReader = PhotoKitExtendedMetadataReader() }
        #if DEBUG
        if MacDemoLibrary.isOn { keywordReader = nil }
        #endif
        // One process mirrors Photos' keywords: the window, not the helper,
        // which shares the database and would interleave the same rows.
        if !watchesOriginals { keywordReader = nil }
        if let keywordReader, let ratingWriter {
            let keywordStore = PhotoKeywordStore(database: database)
            let mirror = ExtendedMetadataMirrorPass(store: keywordStore, reader: keywordReader, shouldPause: { false })
            indexPipeline.runObservers.add { changes in await mirror.handle(changes) }
            keywordMirror = mirror
            let filterSuggestions = filterSuggestions
            captionKeywords = CaptionKeywordService(
                writer: ratingWriter, reader: keywordReader, mirror: mirror, store: keywordStore, metadataStore: metadataStore,
                keywordCatalog: { recount in
                    recount ? await filterSuggestions.refreshKeywords() : await filterSuggestions.load().keywords
                })
        } else {
            keywordMirror = nil
            captionKeywords = nil
        }
        onServerCheck = OnServerCheck(environment: .live(
            database: database, servers: fileServers, refresh: serverSources, connectionLock: connectionLock,
            // FS-19.07 §12.1: the Mac hashes everything for the other devices
            // while it shares the index.
            hashesEverything: { [hasIndexShare = indexShare != nil] in hasIndexShare && IndexShareService.sharesIndex },
            indexShare: indexShare,
            listingChanged: { await sourcesModel.serverListingChanged() }
        ))
        backupControl = MacBackupControl(coordinator: backupCoordinator, photoLibrary: photoLibrary,
                                         onServerCheck: onServerCheck, database: database)
        #if DEBUG
        OnServerMismatchDemo.seed(database: database, servers: fileServers, check: onServerCheck)
        #endif
        let originalPresenceCheck = OriginalPresenceCheck(environment: originalCheck ?? .live(database: database, gate: nil))
        self.originalPresenceCheck = originalPresenceCheck
        // The app's own: the login-item helper never runs the check, so it
        // must not write its tables behind the app's back either.
        if watchesOriginals {
            photoLibrary.onAssetsChanged = { ids in Task { await originalPresenceCheck.assetsChanged(ids) } }
        }
        photoDeletionGate = PhotoDeletionGate(
            database: database,
            connect: { connectionId in
                guard let server = try? fileServers.fetch(id: connectionId) else { return nil }
                let client = LockedRemoteFileClient(RemoteFileClientFactory.make(for: server, password: fileServers.password(for: server.id) ?? ""),
                                                    lock: connectionLock, connectionId: server.id, priority: .normal)
                return (client, server.folder)
            },
            relist: { sourceId in _ = await serverSources.rescan(sourceId: sourceId) }
        )
        photoLibrary.deletionGate = photoDeletionGate
        smartAlbums = SmartAlbumStore(database: database)
        #if DEBUG
        // The demo never talks to the support server.
        support = MacDemoLibrary.isOn
            ? .demo(service: SupportService(), metadataStore: metadataStore)
            : SupportModel(service: SupportService(), metadataStore: metadataStore)
        #else
        support = SupportModel(service: SupportService(), metadataStore: metadataStore)
        #endif
        commonPhotos = MacCommonPhotosRuns(database: database, servers: fileServers, refresh: serverSources) { server in
            LockedRemoteFileClient(RemoteFileClientFactory.make(for: server, password: fileServers.password(for: server.id) ?? ""),
                                   lock: connectionLock, connectionId: server.id, priority: .normal)
        }
        // A run's moves and copies go straight into the index: screens read it again.
        commonPhotos.indexFollowed = { sourcesModel.serverListingChanged() }
        gatherer = MacCommonPhotosGatherer(database: database, servers: fileServers, runs: commonPhotos) { server in
            LockedRemoteFileClient(RemoteFileClientFactory.make(for: server, password: fileServers.password(for: server.id) ?? ""),
                                   lock: connectionLock, connectionId: server.id, priority: .normal)
        }
        // Before anything is queued: each pass asks ShotDex Unlock at its start.
        gatePaidWork()
    }

    private var gathersInApp = false
    private var scansSubjectsInApp = false

    /// Scan for People and Pets, when it is on: once a minute after launch,
    /// the photos indexed since the last run are looked at. Never in the
    /// helper (one process decodes the library) and never in the demo.
    func startScanningSubjectsInApp() {
        guard !scansSubjectsInApp else { return }
        scansSubjectsInApp = true
        guard UserDefaults.standard.bool(forKey: SettingsKeys.scansPeopleAndPets) else { return }
        #if DEBUG
        if MacDemoLibrary.isOn { return }
        #endif
        Task { @MainActor [weak self] in
            // Launch is busy enough: the window, the index pass and the cache trim.
            try? await Task.sleep(for: .seconds(60))
            guard let self, UserDefaults.standard.bool(forKey: SettingsKeys.scansPeopleAndPets) else { return }
            // The pass that decodes every photo does not start on battery or in
            // Low Power Mode. Checked here only: a run going keeps going, and
            // one held back starts when Settings shows the row.
            guard library?.powerHold ?? IndexPowerPolicy.Hold.none == IndexPowerPolicy.Hold.none else { return }
            subjectScan.keepUp()
        }
    }

    /// The app's side of Keep gathering (FS-19.08 §6c), once: its own
    /// passes while the helper does not run jobs, and what the helper
    /// changed read again. Never in the helper, which starts its own.
    func startGatheringInApp() {
        guard !gathersInApp else { return }
        gathersInApp = true
        let runs = commonPhotos
        gatherer.isOn = { !MacAgentLink.agentRunsJobs }
        #if DEBUG
        // The demo library's database is not the helper's: the app gathers.
        if MacDemoLibrary.isOn { gatherer.isOn = { true } }
        #endif
        gatherer.onChange = { runs.storeChanged() }
        MacAgentLink.observe(MacAgentLink.commonPhotosChanged) { runs.storeChanged() }
        gatherer.start()
        // A run that only owes its log and rescan finishes on its own.
        runs.finishOwedRuns()
    }

    /// Show in Photos App (FS-06.12 §9): the app's own, from
    /// `startKeepingInPhotos`. Nil in the login-item helper — one process
    /// writes the albums, or two would each make one — and in the demo,
    /// whose smart albums must never reach the real Photos library.
    private(set) var photosAlbumSync: PhotosAlbumSync?
    private(set) var eventAlbumsAutoUpdate: EventAlbumsAutoUpdate?
    /// Show in Photos App and Event Albums write to Photos one change at a time.
    let photoLibraryWrites = PhotoLibraryWriteQueue()
    /// The quarter turns of recipe edits, for the pictures drawn before an edit renders (AC-20).
    let rotations = MacRotations()

    /// A photo's picture is another one now (an edit written into Photos, a
    /// revert): decoded copies are kept by id and would show the old one, so
    /// they go, and the viewer, the filmstrip and the grid ask again.
    func pictureChanged(_ id: String) {
        photoLibrary.clearDecodedImageCaches()
        rotations.pictureChanged(id)
    }

    /// Starts Show in Photos App in the app, once: albums follow the library,
    /// each batch of the On Server check (the helper's, seen through its
    /// notice, or the app's own) and every save. At most one pass every 30 s:
    /// the helper says something changed several times a minute.
    func startKeepingInPhotos() {
        guard photosAlbumSync == nil else { return }
        #if DEBUG
        if MacDemoLibrary.isOn { return }
        #endif
        let photoLibrary = self.photoLibrary
        let sync = PhotosAlbumSync(database: database, writer: LivePhotosAlbumWriter(writes: photoLibraryWrites),
                                   canWrite: { photoLibrary.authorizationState == .authorized },
                                   minimumGap: .seconds(30))
        photosAlbumSync = sync
        let assetsChanged = photoLibrary.onAssetsChanged
        photoLibrary.onAssetsChanged = { ids in
            assetsChanged?(ids)
            sync.setNeedsSync()
        }
        let batch = onServerCheck.onBatch
        onServerCheck.onBatch = {
            batch?()
            sync.setNeedsSync()
        }
        _ = MacAgentLink.observe(MacAgentLink.agentChanged) { sync.setNeedsSync() }
        sync.setNeedsSync()
        // Event Albums follows library changes the same way (FS-25.02 §4).
        let events = EventAlbumsAutoUpdate(database: database,
                                           photos: LiveEventAlbumPhotos(writes: photoLibraryWrites),
                                           canWrite: { photoLibrary.authorizationState == .authorized },
                                           minimumGap: .seconds(30))
        eventAlbumsAutoUpdate = events
        let afterSync = photoLibrary.onAssetsChanged
        photoLibrary.onAssetsChanged = { ids in
            afterSync?(ids)
            events.setNeedsUpdate()
        }
        events.setNeedsUpdate()
    }

    /// Run Now (Activity): the helper's pass when it runs jobs, else ours.
    func gatherNow(watchId: String) {
        if MacAgentLink.agentRunsJobs {
            MacAgentLink.post(.init(action: .gatherNow, jobId: watchId))
        } else {
            gatherer.gatherNow(watchId: watchId)
        }
    }

    /// A set was turned on or off: the helper starts for it, or re-reads.
    func watchesChanged() {
        #if DEBUG
        // The demo database is not the helper's: never register it for one.
        if MacDemoLibrary.isOn { return }
        #endif
        MacAgentLink.ensureAgent(hasWork: MacCommonPhotosGatherer.hasWork(database))
        MacAgentLink.post(.init(action: .watchesChanged, jobId: nil))
    }

    /// A client for `server` whose every call waits its turn on the
    /// connection's lock (FS-19.07 §5) — what anything browsing a
    /// connection uses, never a bare `RemoteFileClientFactory.make`.
    func lockedClient(for server: FileServer, priority: ConnectionLock.Priority = .normal) -> any RemoteFileClient {
        LockedRemoteFileClient(RemoteFileClientFactory.make(for: server, password: fileServers.password(for: server.id) ?? ""),
                               lock: connectionLock, connectionId: server.id, priority: priority)
    }

    /// Move / Delete / Hide across sources (FS-19.04), as on iOS: Photos
    /// through PhotoKit's dialog, files to the Trash of their volume, NAS
    /// copies hidden — never deleted on the server.
    /// Hide, Hide in Photos and Hide in ShotDex Only (FS-19.04 §3). The
    /// demo's photos are rows: it never asks Photos to hide anything.
    var hideService: HideService {
        let photoLibrary = photoLibrary
        #if DEBUG
        if MacDemoLibrary.isOn { return HideService(database: database) { _ in } }
        #endif
        return HideService(database: database) { ids in
            try await photoLibrary.setHidden(true, for: PhotoLibraryService.fetchAssets(ids: ids))
        }
    }

    /// "Moved 1 file to the Trash. Hid 1 photo on NAS Home." — the front
    /// window shows it for a few seconds (`MacToast`).
    static let showToast: (String) -> Void = { text in
        NotificationCenter.default.post(name: .macToast, object: text)
    }

    var sourceDeletion: SourceDeletionContext {
        let database = database
        let photoLibrary = photoLibrary
        let roots = folderRoots
        #if DEBUG
        // The demo's copies are rows: nothing is trashed, removed or deleted
        // in Photos — the run only writes what it would have done.
        if MacDemoLibrary.isOn {
            return SourceDeletionContext(
                makeService: {
                    var service = DeletionService(database: database, deletePhotosAssets: { _ in },
                                                  root: { _ in FileManager.default.temporaryDirectory })
                    service.trash = { _ in }
                    service.remove = { _ in }
                    return service
                },
                makeQueries: { DeletionTargetQueries(database: database, hasTrash: { _ in true }) },
                showBanner: Self.showToast
            )
        }
        #endif
        return SourceDeletionContext(
            makeService: {
                DeletionService(
                    database: database,
                    deletePhotosAssets: { ids in try await photoLibrary.deleteAssetsCheckingServer(PhotoLibraryService.fetchAssets(ids: ids)) },
                    root: { roots.root($0) }
                )
            },
            makeQueries: { DeletionTargetQueries(database: database, hasTrash: { roots.hasTrash($0) }) },
            showBanner: Self.showToast
        )
    }

    /// `inHelper`: the login-item helper's copy, which leaves the
    /// original check alone (FS-06.10).
    static func live(inHelper: Bool = false) -> MacDependencies {
        let database: AppDatabase
        do {
            database = try AppDatabase.makeShared()
        } catch {
            assertionFailure("Failed to open database: \(error)")
            database = (try? AppDatabase.makeEmpty()) ?? { fatalError("Cannot create database") }()
        }
        return MacDependencies(database: database, photoLibrary: PhotoLibraryService(), sharesIndex: true,
                               watchesOriginals: !inHelper)
    }
}

/// An index run on the Mac: an activity that keeps App Nap from throttling
/// it while the window is in the background. Nothing expires it.
@MainActor
final class MacIndexActivity: IndexRunAssertion {
    private var activity: NSObjectProtocol?

    func beginRunAssertion(onExpiry: @escaping @MainActor () -> Void) {
        guard activity == nil else { return }
        // App Nap never throttles a run; the Mac stays awake for it only when
        // Settings › Sources › Prevent Sleep While Indexing is on.
        // On unless turned off (an overnight index of a whole library should finish).
        let preventsSleep = UserDefaults.standard.object(forKey: SettingsKeys.preventsSleepWhileIndexing) as? Bool ?? true
        activity = ProcessInfo.processInfo.beginActivity(options: preventsSleep ? .userInitiated : .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Indexing the photo library")
    }

    func endRunAssertion() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }
}

extension MacDependencies: DuplicatesServices {
    /// The Mac has no app banner: the Duplicates footer shows the model's
    /// `lastDeleteSummary` instead.
    func showDuplicatesDeleted(_ text: String) {}
    /// The window toast, which also reads the line to VoiceOver.
    func showDuplicatesNote(_ text: String) { Self.showToast(text) }
    /// The Mac checks only when asked (no index-run observer here yet).
    var duplicateAutoCheck: DuplicateAutoCheck? { nil }
}

#if DEBUG
/// `-ShotDexSection burst`: one 24-frame burst of demo photos (stills of
/// Sep 28), Photos suggesting frames 9 and 15.
@MainActor
final class MacDemoBursts: BurstLibrary {
    static let burstId = "demo-burst"
    /// Capture order: the demo's photos of a day go back in time as n grows.
    static let frameIds: [String] = Array((0..<30).filter { $0 % 17 != 5 }.prefix(24).map { "demo-0-\($0)" }.reversed())
    func bursts() async -> [BurstSummary] { [BurstSummary(id: Self.burstId, coverId: Self.frameIds[0], date: nil)] }
    func frames(ofBurst id: String) async -> [BurstFrame] {
        guard id == Self.burstId else { return [] }
        return Self.frameIds.enumerated().map { BurstFrame(id: $0.element, isSuggested: $0.offset == 8 || $0.offset == 14, isPickedInPhotos: false) }
    }
    func burstId(of assetId: String) -> String? { Self.frameIds.contains(assetId) ? Self.burstId : nil }
    func asset(for frameId: String) -> PHAsset? { nil }
}
#endif

/// No bursts at all: the demo library's stand-in for PhotoKit's.
@MainActor
final class MacNoBursts: BurstLibrary {
    func bursts() async -> [BurstSummary] { [] }
    func frames(ofBurst id: String) async -> [BurstFrame] { [] }
    func burstId(of assetId: String) -> String? { nil }
    func asset(for frameId: String) -> PHAsset? { nil }
}
