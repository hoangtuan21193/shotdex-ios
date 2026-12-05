import Photos
import SwiftUI

/// Library tab: permission-aware photo grid with filter, sort and search.
struct LibraryScreen: View {
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppDependencies.self) private var dependencies
    /// The coordinator whose sheets are attached above this screen — the
    /// window root's, not `dependencies.assetActions`.
    @Environment(\.assetActions) private var assetActions
    @Environment(\.presentServerUpload) private var presentServerUpload
    /// The grid's shape mode, shared with every other grid in the app.
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Owned by RootTabView so the search sheet shares the same state.
    let model: LibraryModel?

    @State private var isAdvancedSearchPresented = false
    /// The toolbar's search field in the iPad frame (FS-21.02 §2).
    @State private var frameSearch = FrameSearchModel()
    /// The iPad frame, when the window has one (FS-21): the toolbar takes the
    /// frame's shape and the inspector its column. Nil on the phone layout.
    @Environment(\.shellContext) private var shellContext
    /// The inspector column, remembered per window (FS-21.01 §4: per screen).
    @SceneStorage("library.isInspectorPresented") private var isInspectorColumnOpen = false
    /// The inspector as a sheet (700–1099pt): only when asked for, never
    /// restored — a remembered column must not pop a sheet after a rotation.
    @State private var isInspectorSheetOpen = false

    /// The inspector's open state in the window's current shape.
    private var isInspectorPresented: Binding<Bool> {
        shellContext?.layout.inspectorIsColumn == true ? $isInspectorColumnOpen : $isInspectorSheetOpen
    }
    /// Persisted density (column count), shared with Album Detail.
    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3
    @State private var viewerTarget: PhotoViewerTarget?
    /// Zoom from and back to the tapped tile (FS-02 §8 D5).
    @State private var viewerLink = PhotoViewerLink()

    /// Multi-select mode: uncapped selection of asset ids kept in pick
    /// order (Compare panes follow it); ids survive grid reloads. Held by the
    /// model so a rotation or a window crossing 700pt — each builds this
    /// screen again — keeps it (FS-21 AC-22–24).
    private var isSelecting: Bool {
        get { model?.isSelecting ?? false }
        nonmutating set { model?.isSelecting = newValue }
    }
    /// The Duo's inner display, where the system stands the toolbar up in its
    /// trailing rail. Only icon items move there, so `Select` is drawn as one.
    @State private var isDuoInner = false
    private var selectedIds: [String] {
        get { model?.selectedIds ?? [] }
        nonmutating set { model?.selectedIds = newValue }
    }
    /// What the selection holds, for the frame's inspector and toolbar line.
    @State private var selectionSummary = LibrarySelectionSummary()
    /// The frame's day headers (FS-21.02 §1, AC-50), built off the main actor.
    @State private var daySections = FrameDaySectionsModel()
    /// Go to Date… (FS-21.01b §5, row 22e): the filter menu's row, Go ›
    /// Go to Date… in the iPad menu bar.
    @State private var isGoToDatePresented = false
    @AppStorage(LibraryDayGrouping.defaultsKey) private var groupsByDay = LibraryDayGrouping.defaultValue
    /// Grid or List (FS-21.02 §1, FS-21.01b §5): the toolbar's segmented
    /// control in the frame, the filter menu's first rows on the phone, ⌘1/⌘2.
    @AppStorage(LibraryViewMode.defaultsKey) private var viewMode = LibraryViewMode.grid
    @State private var compareRequest: CompareRequest?
    @State private var compressionPresentation: CompressionPresentation?
    @State private var videoCompressionRequest: VideoCompressionRequest?
    #if DEBUG
    @MainActor private static var hasOpenedVideoCompressDemo = false
    #endif
    @State private var collagePresentation: CollagePresentation?
    @State private var videoStudioPresentation: VideoStudioPresentation?
    @State private var addToCollectionPresentation: AddToCollectionPresentation?
    /// Selection snapshot at swipe-drag start; each move re-applies the
    /// dragged range on top of it so backtracking un-does.
    @State private var swipeBaseline: [String] = []
    /// Bumped on Library-tab retap — the collection view scrolls back to
    /// the newest photos.
    @State private var retapResetCount = 0
    /// Drives the date scrubber on the grid's right edge.
    @State private var scrubberModel = PhotoGridScrubberModel()
    /// Date of the photos under the top of the grid, shown as the screen's
    /// title. Nil before the first layout and while the library is empty.
    /// The date under the top of the grid. Its own observable, read only by
    /// the title view: as screen state it re-ran this whole body every time
    /// the date changed mid-scroll.
    @State private var visibleDate = VisibleDateModel()
    @State private var multiEditPresentation: MultiEditPresentation?
    @State private var pasteEditsPresentation: PasteEditsPresentation?
    @State private var stackPresentation: PhotoStackPresentation?
    @State private var panoramaPresentation: PanoramaMergePresentation?
    @State private var showsInterruptedPanorama = false
    @State private var interruptedPanoramaFrames: [String]?
    /// Measured height of the limited-access banner plus the filter-token bar,
    /// handed to the grid as its top content inset (see `photoGrid`).
    @State private var topAccessoryHeight: CGFloat = 0
    @State private var isDeleting = false
    @State private var deletionFlow = PhotoDeletionFlow()
    @State private var isDuplicating = false
    @State private var deleteErrorMessage: String?
    /// A selection that reaches a file or a server copy, waiting on the
    /// ShotDex confirmation (FS-19.04 §2).
    @State private var sourceDeletion: DeletionTargetQueries.Request?
    /// Errors from the ⋯ actions (Export EXIF, Duplicate) — its own alert so it
    /// never collides with the delete alert.
    @State private var actionErrorMessage: String?
    /// Index indicator: a compact token in the top-leading toolbar (right of
    /// the Settings gear); tapping presents the detail popover. This drives
    /// the popover's presentation.
    @State private var isIndexPanelExpanded = false

    /// A folder, drive or server source exists: the grid has photos to show
    /// whatever Photos access says (FS-19.01 §1).
    private var hasSourcesBeyondPhotos: Bool {
        dependencies.sources.rows.contains { $0.text.kind != .photos }
    }

    /// No Photos access asked yet and no other source: the welcome cards.
    private var isShowingEmptyLibrary: Bool {
        photoLibrary.authorizationState == .notDetermined && !hasSourcesBeyondPhotos
    }

    /// The grid, or what stands in for it before Photos access.
    private var authorizedContent: some View {
        Group {
            // Folders, drives and servers need no Photos access: with one of
            // them added, the grid shows their photos either way (FS-19.01 §1).
            if !photoLibrary.authorizationState.canReadLibrary, photoLibrary.authorizationState != .notDetermined,
               hasSourcesBeyondPhotos, let model {
                libraryContent(model)
            } else {
            switch photoLibrary.authorizationState {
            case .notDetermined:
                EmptyLibraryView()
            case .denied:
                PermissionEmptyState(
                    title: "No Access to Photos",
                    message: "ShotDex needs access to your photo library to read camera and lens metadata. Your photos stay on this device unless you upload them to your own server.",
                    actionTitle: "Open Settings",
                    action: openAppSettings
                )
            case .restricted:
                PermissionEmptyState(
                    title: "Photos Access Restricted",
                    message: "Photo library access is restricted on this device, so ShotDex can't analyze your photos.",
                    actionTitle: nil,
                    action: nil
                )
            case .authorized, .limited:
                if let model {
                    libraryContent(model)
                } else {
                    ProgressView()
                }
            }
            }
        }
    }

    /// The grid with the frame's inspector, toolbar and search field.
    private var framedContent: some View {
        authorizedContent
        // The inspector before the toolbar: attached after it, `.inspector`
        // took the detail column's toolbar items with it.
        .shellInspector(
            shellContext?.layout,
            isPresented: isInspectorPresented,
            title: String(localized: "Inspector", comment: "iPad Library: title of the inspector sheet in a narrow window")
        ) {
            LibraryInspector(selectedIds: selectedIds, summaryModel: selectionSummary, selectionBar: isSelecting ? navigation.selectionBar : nil)
        }
        .modifier(FrameSelectionInspector(
            layout: shellContext?.layout,
            model: model,
            selectedIds: selectedIds,
            summary: selectionSummary,
            isColumnOpen: $isInspectorColumnOpen,
            isSheetOpen: $isInspectorSheetOpen
        ))
        .modifier(InspectorMenuBarLink(isInFrame: shellContext != nil, isPresented: isInspectorPresented))
        .task(id: dayHeadersKey) {
            guard let model, showsFrameDayHeaders(model) else { return }
            await daySections.build(model.items, generation: model.contentGeneration,
                                    granularity: GridDensity.granularity(forColumns: GridDensity.clamped(storedColumns)))
        }
        // The towns follow the index (geocoding fills them as it runs) and
        // Photos, not the filter: one whole-library read per change.
        .task(id: dayPlacesKey) {
            guard let model, showsFrameDayHeaders(model) else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await daySections.loadPlaces(queries: dependencies.libraryQueries)
        }
        .toolbar { toolbarContent }
        // After the toolbar and the inspector, like them: the field belongs to
        // the content column's bar.
        .frameSearch(frameSearch, isEnabled: shellContext != nil, libraryModel: model) {
            isAdvancedSearchPresented = true
        }
    }

    var body: some View {
        framedContent
        // Darkroom page (DESIGN.md §2a): the near-black ground behind the
        // grid's empty, indexing and limited-access states.
        .background(DarkroomTheme.background)
        .onGeometryChange(for: Bool.self) { proxy in
            let insets = proxy.safeAreaInsets
            let window = VideoStudioWindowClass.windowSize(
                content: proxy.size,
                top: insets.top,
                bottom: insets.bottom,
                leading: insets.leading,
                trailing: insets.trailing
            )
            return VideoStudioWindowClass.resolve(window: window, trailingInset: insets.trailing) == .duoInner
        } action: { isDuoInner = $0 }
        // Selection keeps the navigation bar: its ⋯ and × live there (Photos
        // does the same), so the title, the date under it and the grid's pinned
        // date header never shift when selection starts. Only the tab bar hides,
        // clearing the bottom for the floating `SelectionOverlay`.
        .toolbar(isSelecting ? .hidden : .automatic, for: .tabBar)
        .onChange(of: isSelecting) { navigation.hidesTabBar = isSelecting }
        // Publish the selection to the root tab view, which hosts the bar in the tab
        // bar's slot. Republished on any selection change so counts/thumbnails
        // stay live.
        .onChange(of: selectionSnapshot) {
            navigation.selectionBar = isSelecting ? selectionBarModel() : nil
        }
        // Re-publish on reappear: switching tabs clears the bar in onDisappear,
        // but selectionSnapshot is unchanged on return so onChange never re-fires.
        .onAppear {
            if isSelecting { navigation.selectionBar = selectionBarModel() }
        }
        .onDisappear {
            navigation.hidesTabBar = false
            if isSelecting { navigation.selectionBar = nil }
        }
        // "Original on This iPhone" keeps the original check running and the
        // grid following it (FS-06.10 §4).
        .watchesOriginalOnDevice(model?.criteria.originalOnDeviceOnly == true, isPaused: isSelecting) {
            model?.reload()
        }
        // Inline (not the default large-title) mode: keeps the bar a thin
        // translucent strip the grid scrolls under, instead of a tall empty
        // band. Matches Album Detail.
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(photoLibrary.authorizationState.canReadLibrary)-\(model != nil)-\(hasSourcesBeyondPhotos)") {
            guard photoLibrary.authorizationState.canReadLibrary || hasSourcesBeyondPhotos, let model else { return }
            // Full-screen covers can cause this task to re-enter on dismissal.
            // The model owns the one-shot guard so returning from Detail
            // never restarts the two-phase load or re-anchors the grid.
            model.loadIfNeeded()
            model.refreshFilterOptions()
            model.refreshSourceChoices()
            // RootTabView owns auto-index scheduling so first paint gets a
            // short head start and indexing remains independent of lazy tabs.
        }
        // A source added, renamed or removed: Source ▸ and its chip follow.
        .onChange(of: dependencies.sources.rows.map { "\($0.id)|\($0.name)" }) {
            model?.refreshSourceChoices()
        }
        .onChange(of: photoLibrary.assetChangeToken) {
            // Structural token only: viewing photos in Detail makes PhotoKit
            // cache renditions, and reacting to those would reload the grid and
            // start an index run every time Detail closes.
            // Reload-then-index outside a run; coalesced into the end-of-run
            // reload while indexing (see LibraryModel.libraryDidChange).
            model?.libraryDidChange()
        }
        .onChange(of: navigation.pendingPhotoToken) {
            // A photo handed over from another device. It opens through the
            // same path a freshly saved photo does, because it needs the same
            // thing: the grid has to contain the photo before its viewer can be
            // opened on it, and the grid may still be loading.
            takePendingRoutes()
        }
        .onChange(of: navigation.advancedSearchToken) {
            // Advanced search is routed here from the search tab (a sheet can't
            // present over the iOS 26 search-role tab); open it on Library.
            takePendingRoutes()
        }
        // In the iPad frame this screen is built only on a grid row, so a
        // request raised from another row arrives before it exists.
        .onAppear { takePendingRoutes() }
        .formSheet(isPresented: $isAdvancedSearchPresented) {
            if let model {
                AdvancedSearchSheet(model: model, dependencies: dependencies, onApplied: {})
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $isGoToDatePresented) {
            if let model {
                GoToDateSheet(creationDates: model.items.map(\.creationDateValue)) { index in
                    guard model.items.indices.contains(index) else { return }
                    viewerLink.jump(to: model.items[index].assetId)
                }
            }
        }
        // Pending, not a token: from another sidebar row the request lands
        // before this grid exists (R1 review).
        .onChange(of: navigation.pendingGoToDate && model != nil, initial: true) { _, pending in
            guard pending else { return }
            navigation.pendingGoToDate = false
            isGoToDatePresented = true
        }
        .photoViewerCover(item: $viewerTarget, link: viewerLink) { target in
            if let model {
                PhotoDetailScreen(model: model, currentIndex: target.startIndex)
            }
        }
        .selectionCompare($compareRequest, onDismiss: stopSelecting)
        .multiEditCover($multiEditPresentation, sourceAlbum: nil, onDismiss: stopSelecting)
        .pasteEditsSheet($pasteEditsPresentation, onDismiss: stopSelecting)
        .photoStackCover($stackPresentation, onSaved: { assetID in
            stopSelecting()
            openSavedPhoto(assetID)
        })
        .panoramaMergeCover($panoramaPresentation, onSaved: { assetID in
            stopSelecting()
            openSavedPhoto(assetID)
        })
        // A panorama save that the system interrupted left no photo behind,
        // and the photographer has no way of knowing that (FS-14.01 §6). The
        // offer is to open the same frames again, not to retry silently:
        // the save takes a minute and it is theirs to start.
        .alert(
            "Saving was interrupted",
            isPresented: $showsInterruptedPanorama,
            presenting: interruptedPanoramaFrames
        ) { frames in
            Button("Try Again") {
                PanoramaSaveRecord.finish()
                let assets = PhotoLibraryService.fetchAssets(ids: frames)
                if assets.count >= 2 {
                    panoramaPresentation = PanoramaMergePresentation(assets: assets)
                }
            }
            Button("Not Now", role: .cancel) { PanoramaSaveRecord.finish() }
        } message: { frames in
            Text("^[\(frames.count) photo](inflect: true) were being joined when ShotDex closed. Nothing was saved.")
        }
        #if DEBUG
        // `-ShotDexVideoCompressDemo`: opens Compress Videos on the newest
        // videos once, so a route on the iPad or the Duo reaches the screen
        // without driving the grid (FS-24 screenshots).
        .task(id: model?.items.count ?? 0) {
            guard ProcessInfo.processInfo.arguments.contains("-ShotDexVideoCompressDemo"),
                  !Self.hasOpenedVideoCompressDemo, let model else { return }
            // The newest five originals: copies a previous run saved
            // (`_compressed`) would only come back "Already compact".
            let candidates = model.items.filter { $0.mediaType == PHAssetMediaType.video.rawValue }.map(\.assetId)
            let originals = PhotoLibraryService.fetchAssets(ids: Array(candidates.suffix(40))).filter { asset in
                !PHAssetResource.assetResources(for: asset).contains { $0.originalFilename.contains(VideoCompressionRules.filenameSuffix) }
            }.map(\.localIdentifier)
            let videos = candidates.filter(originals.contains).suffix(5)
            guard !videos.isEmpty else { return }
            Self.hasOpenedVideoCompressDemo = true
            videoCompressionRequest = VideoCompressionRequest(selection: Array(videos), imageIDs: [])
        }
        #endif
        .task {
            guard let frames = PanoramaSaveRecord.interrupted, frames.count >= 2 else { return }
            interruptedPanoramaFrames = frames
            showsInterruptedPanorama = true
        }
        .fullScreenCover(item: $videoCompressionRequest, onDismiss: stopSelecting) { request in
            VideoCompressionScreen(request: request)
                .focusedSceneValue(\.shellIsCovered, true)
        }
        .fullScreenCover(item: $compressionPresentation, onDismiss: stopSelecting) { presentation in
            CompressionScreen(
                assets: presentation.assets,
                sourceAlbum: presentation.sourceAlbum
            )
            .focusedSceneValue(\.shellIsCovered, true)
        }
        .fullScreenCover(item: $collagePresentation) { presentation in
            CollageScreen(assets: presentation.assets, onSaved: openSavedPhoto)
                .focusedSceneValue(\.shellIsCovered, true)
        }
        .fullScreenCover(item: $videoStudioPresentation) { presentation in
            VideoStudioScreen(
                assets: presentation.assets,
                mode: presentation.mode,
                onSaved: { _ in }
            )
        }
        .sheet(item: $addToCollectionPresentation) { presentation in
            AddToCollectionSheet(
                photoIds: presentation.photoIds,
                assets: presentation.assets,
                photoLibrary: photoLibrary,
                onAdded: { withAnimation { stopSelecting() } }
            )
        }
        .photoDeletionPrompts(deletionFlow)
        .sourceDeletion($sourceDeletion) { removed, _ in
            model?.removeDeleted(ids: removed)
            if !removed.isEmpty { withAnimation { stopSelecting() } }
        }
        .alert(
            "Couldn't Delete Photos",
            isPresented: Binding(
                get: { deleteErrorMessage != nil },
                set: { if !$0 { deleteErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage ?? "")
        }
        .alert(
            "Something Went Wrong",
            isPresented: Binding(
                get: { actionErrorMessage != nil },
                set: { if !$0 { actionErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionErrorMessage ?? "")
        }
    }

    // MARK: Selection

    private func toggleSelection(of assetId: String) {
        if let existing = selectedIds.firstIndex(of: assetId) {
            selectedIds.remove(at: existing)
        } else {
            selectedIds.append(assetId)
        }
    }

    private func handleSwipeEvent(_ event: SwipeSelectEvent) {
        switch event {
        case .began:
            swipeBaseline = selectedIds
        case .changed(let rangeIds, let select):
            let updated: [String]
            if select {
                let existing = Set(swipeBaseline)
                updated = swipeBaseline + rangeIds.filter { !existing.contains($0) }
            } else {
                let range = Set(rangeIds)
                updated = swipeBaseline.filter { !range.contains($0) }
            }
            if updated != selectedIds { selectedIds = updated }
        case .ended:
            swipeBaseline = []
        }
    }

    /// Opens the Combine Photos row the user picked on the selection's photos
    /// (videos are left out).
    private func presentCombine(_ purpose: CombinePurpose, _ model: LibraryModel) {
        let selected = Set(selectedIds)
        let photoIDs = model.items
            .filter { selected.contains($0.assetId) && $0.mediaType == PHAssetMediaType.image.rawValue }
            .map(\.assetId)
        let fetched = PhotoLibraryService.fetchAssets(ids: photoIDs)
        let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.localIdentifier, $0) })
        let assets: [PHAsset] = photoIDs.compactMap { byID[$0] }
        guard assets.count >= CombinePurpose.minimumPhotoCount else { return }
        switch purpose {
        case .focusStack, .hdr, .stackExposures:
            stackPresentation = PhotoStackPresentation(assets: assets, purpose: purpose)
        case .panorama:
            panoramaPresentation = PanoramaMergePresentation(assets: assets)
        }
    }

    /// Writes the copied look onto every selected photo without opening the
    /// editor: cull to the keepers, paste, done. The clipboard persists across
    /// launches, so yesterday's look is still there.
    private func pasteEditsToSelection(_ model: LibraryModel) {
        guard let recipe = dependencies.editClipboard.recipe else { return }
        let selected = Set(selectedIds)
        let photoIDs = model.items
            .filter { selected.contains($0.assetId) && $0.mediaType == PHAssetMediaType.image.rawValue }
            .map(\.assetId)
        let fetched = PhotoLibraryService.fetchAssets(ids: photoIDs)
        let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.localIdentifier, $0) })
        let assets: [PHAsset] = photoIDs.compactMap { byID[$0] }
        guard !assets.isEmpty else { return }
        pasteEditsPresentation = PasteEditsPresentation(assets: assets, recipe: recipe)
    }

    /// Opens the editor on every selected photo. Videos are dropped — the photo
    /// editor cannot open one, and a filmstrip cell that refuses to load is worse
    /// than a shorter strip.
    private func presentMultiEdit(_ model: LibraryModel) {
        let selected = Set(selectedIds)
        let photoIDs = model.items
            .filter { selected.contains($0.assetId) && $0.mediaType == PHAssetMediaType.image.rawValue }
            .map(\.assetId)
        let fetched = PhotoLibraryService.fetchAssets(ids: photoIDs)
        let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.localIdentifier, $0) })
        let assets: [PHAsset] = photoIDs.compactMap { byID[$0] }
        guard let first = assets.first else { return }
        multiEditPresentation = MultiEditPresentation(assets: assets, first: first)
    }

    private func presentCompression(_ model: LibraryModel) {
        let selected = Set(selectedIds)
        let photoIDs = model.items
            .filter { selected.contains($0.assetId) && $0.mediaType == PHAssetMediaType.image.rawValue }
            .map(\.assetId)
        let fetched = PhotoLibraryService.fetchAssets(ids: photoIDs)
        let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.localIdentifier, $0) })
        let assets: [PHAsset] = photoIDs.compactMap { byID[$0] }
        guard !assets.isEmpty else { return }
        compressionPresentation = CompressionPresentation(
            assets: assets,
            sourceAlbum: nil
        )
    }

    /// Selected *image* asset ids, in pick order (videos dropped) — the
    /// selection itself stays mixed; Collage just ignores the videos.
    private func selectedImageIDs(_ model: LibraryModel) -> [String] {
        let imageIDs = Set(
            model.items
                .filter { $0.mediaType == PHAssetMediaType.image.rawValue }
                .map(\.assetId)
        )
        return selectedIds.filter { imageIDs.contains($0) }
    }

    private func presentCollage(_ model: LibraryModel) {
        let imageIDs = selectedImageIDs(model)
        // Only Photos Library assets come back: a photo in a folder or on a
        // server is asked about, not dropped in silence (row 22i9).
        let assets = PhotoLibraryService.fetchAssets(ids: imageIDs)
        // RAWs iOS can't read: asked once, before the collage opens (FS-03.04b AC-15).
        let unreadable = dependencies.unsupportedRAWIndex.assetIds
        Task { @MainActor in
            guard let kept = await SelectionCreatePrompt.resolve(.collage, pickedIds: imageIDs, assets: assets, unreadable: unreadable)
            else { return }
            collagePresentation = CollagePresentation(assets: kept)
        }
    }

    /// Opens the freshly-saved collage's detail once the grid reload (triggered
    /// by `publishAppCreatedAsset`) has surfaced it (§12). Polls briefly because
    /// the reload is asynchronous and the collage cover is still dismissing.
    private func openSavedPhoto(_ assetID: String) {
        guard let model else { return }
        Task { @MainActor in
            for _ in 0..<25 {
                if let index = model.index(of: assetID) {
                    viewerTarget = PhotoViewerTarget(id: assetID, startIndex: index)
                    return
                }
                try? await Task.sleep(for: .seconds(0.12))
            }
        }
    }

    private func presentVideoStudio(_ model: LibraryModel) {
        let picked = selectedIds
        let assets = PhotoLibraryService.fetchAssets(ids: selectedIds)
        // RAWs iOS can't read: asked once, before the studio opens (FS-03.04b AC-18).
        let unreadable = dependencies.unsupportedRAWIndex.assetIds
        Task { @MainActor in
            guard let kept = await SelectionCreatePrompt.resolve(.video, pickedIds: picked, assets: assets, unreadable: unreadable)
            else { return }
            videoStudioPresentation = VideoStudioPresentation(assets: kept, mode: .multiClip)
        }
    }

    private func deleteSelected(_ model: LibraryModel) {
        guard !selectedIds.isEmpty else { return }
        // A photo in several places asks which copies go (FS-19.04 §1); a failed read runs nothing.
        switch dependencies.startSourceDeletion(photoIds: selectedIds, selection: .photos) {
        case .confirm(let request):
            sourceDeletion = request
            return
        case .failed:
            return
        case .photosOnly:
            break
        }
        // Photos on a server are asked about first (FS-19.07 §9).
        isDeleting = true
        deletionFlow.delete(selectedIds, gate: dependencies.photoDeletionGate, perform: { targets in
            try await model.deleteAssets(ids: Set(targets), checkingServer: false)
        }, finished: { result in
            isDeleting = false
            switch result {
            case .success(let deleted):
                if !deleted.isEmpty { withAnimation { stopSelecting() } }
            case .failure(is CancellationError):
                break
            case .failure(let error as PHPhotosError) where error.code == .userCancelled:
                // User dismissed the system confirm — keep the selection.
                break
            case .failure(let error):
                deleteErrorMessage = error.localizedDescription
            }
        })
        if !deletionFlow.isChecking { isDeleting = false }
    }

    /// Opens the share sheet at once, like Photos: nothing is downloaded
    /// until a destination asks, then the Share modal shows the iCloud
    /// download (FS-02.06 §9).
    private func shareSelected() {
        guard !selectedIds.isEmpty else { return }
        let ids = selectedIds
        let downloads = dependencies.originalDownloads
        Task {
            let assets = PhotoLibraryService.fetchAssets(ids: ids)
            await PhotoShareSheet.share(
                assets: assets, downloads: downloads, unreadableRAW: dependencies.unsupportedRAWIndex.assetIds
            )
        }
    }

    /// ⌘/⇧-tap: starts a selection of that one tile, or toggles one / picks
    /// the run while selecting (`ModifierTapSelection`). Never opens the photo.
    /// `rows`: the List's rows top down (a local sort is not the library's
    /// order); nil for the grid, which is in library order.
    private func modifierTap(_ assetId: String, modifier: ModifierTapSelection.Modifier, model: LibraryModel,
                             rows: [String]? = nil) {
        if isIndexPanelExpanded { setIndexPanelExpanded(false) }
        guard !frameSearch.showsResults else { return }
        var selection = ModifierTapSelection(ids: selectedIds, anchor: model.selectionAnchor)
        let order = modifier == .shift && isSelecting ? (rows ?? model.items.map(\.assetId)) : []
        selection.tap(assetId, modifier: modifier, isSelecting: isSelecting, order: order)
        if !isSelecting { isSelecting = true }
        selectedIds = selection.ids
        model.selectionAnchor = selection.anchor
    }

    private func stopSelecting() {
        isSelecting = false
        selectedIds = []
        swipeBaseline = []
        model?.selectionAnchor = nil
    }

    private func isPhotoSelected(_ assetId: String) -> Bool {
        selectedIds.contains(assetId)
    }

    // MARK: Grid

    /// The grid, or — in the iPad frame while the toolbar's field holds a
    /// search — the photos it finds (FS-21.02 §2). The grid stays underneath,
    /// so its place and its selection are there when the search ends.
    @ViewBuilder
    private func libraryContent(_ model: LibraryModel) -> some View {
        if shellContext != nil {
            let showsResults = frameSearch.showsResults
            ZStack {
                gridContent(model)
                    .opacity(showsResults ? 0 : 1)
                    // Recents open: a tap beside the panel must not open a photo.
                    .allowsHitTesting(!showsResults && !frameSearch.showsRecents)
                    .disabled(showsResults)
                    .accessibilityHidden(showsResults)
                // Always in the tree: a viewer opened from a result keeps its
                // cover and its zoom link when the field empties under it.
                FrameSearchResults(search: frameSearch) { tileMenu(assetId: $0).makeMenu() }
                    .opacity(showsResults ? 1 : 0)
                    .allowsHitTesting(showsResults)
                    .disabled(!showsResults)
                    .accessibilityHidden(!showsResults)
            }
            // The field is open and empty: recent searches laid over the top
            // of the grid (FS-21 AC-51) — over it, not above it, so the grid
            // keeps its place when the field opens and closes.
            .overlay(alignment: .top) {
                if frameSearch.showsRecents {
                    FrameSearchRecents(search: frameSearch)
                        .padding(.horizontal, AppTheme.Spacing.md)
                        .padding(.top, AppTheme.Spacing.sm)
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.2), value: frameSearch.showsRecents)
            // A search replaces the grid the selection was made in: the
            // selection ends rather than act on photos out of sight.
            .onChange(of: showsResults) { _, shows in
                if shows, isSelecting { withAnimation { stopSelecting() } }
            }
        } else {
            gridContent(model)
        }
    }

    @ViewBuilder
    private func gridContent(_ model: LibraryModel) -> some View {
        gridBody(model)
            // A new filter or query replaced the grid: picks it no longer
            // shows leave the selection, so Delete and Share never act on
            // photos the user cannot see (FS-01.06 §2).
            .onChange(of: model.contentGeneration) {
                // New photos under a new filter: no place to carry to the other view.
                viewerLink.placeId = nil
                guard isSelecting, !selectedIds.isEmpty else { return }
                let showing = Set(model.items.lazy.map(\.assetId))
                let kept = selectedIds.filter(showing.contains)
                if kept.count != selectedIds.count { selectedIds = kept }
            }
            // Banner + tokens ride in the top safe-area inset (not a VStack)
            // so the grid stays the root scroll view: photos scroll under the
            // translucent nav bar chrome edge-to-edge, matching Album Detail.
            .safeAreaInset(edge: .top, spacing: 0) {
                topAccessories(model)
                    // The grid ignores the vertical safe area, so this inset
                    // never reaches it — its height is forwarded as the grid's
                    // own top content inset instead.
                    .measureHeight(into: $topAccessoryHeight)
            }
            // Grid ↔ List keeps the place (row 22f4): once the new view is in,
            // the photo the old one left in the middle goes in its middle.
            .onChange(of: viewMode) {
                Task { @MainActor in await viewerLink.restorePlace() }
            }
            .onChange(of: navigation.libraryRetapToken) {
            // The re-tap jumps to the newest end: no place left to carry.
            viewerLink.placeId = nil
            retapResetCount += 1
        }
        // Index-detail dropdown: opened from the toolbar token, drops into the
        // grid's top safe area (just below the nav bar, clear of the toolbar
        // buttons). Full-width on compact, 420pt top-right on regular; single
        // GlassPanel material.
        .overlay(alignment: .top) {
            if isIndexPanelExpanded,
               model.isIndexing || model.isIndexStreamingPaused || model.indexICloudRetryDate != nil,
               !isSelecting {
                indexDetailPanel(model)
                    // Regular width: a 420pt card under the token at the
                    // top-right, not a strip across 1000+pt (UX review
                    // 2026-11-20).
                    .frame(maxWidth: isRegularWidth ? Self.indexCardWidth : .infinity)
                    .frame(maxWidth: .infinity, alignment: isRegularWidth ? .trailing : .center)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        // Reset the expanded state once no index status is active, so a later
        // run doesn't reopen the dropdown.
        .onChange(of: model.isIndexing || model.isIndexStreamingPaused || model.indexICloudRetryDate != nil) { _, active in
            if !active { isIndexPanelExpanded = false }
        }
    }

    @ViewBuilder
    private func gridBody(_ model: LibraryModel) -> some View {
        if model.items.isEmpty {
            ScrollView {
                emptyState(model)
                    .padding(.top, 80)
            }
        } else if viewMode == .list {
            photoList(model)
        } else {
            photoGrid(model)
        }
    }

    /// Limited-access banner + active filter tokens, pinned in the top safe
    /// area above the scrolling grid. Empty (zero height, no inset) when
    /// neither applies.
    @ViewBuilder
    private func topAccessories(_ model: LibraryModel) -> some View {
        VStack(spacing: 0) {
            if photoLibrary.authorizationState == .limited {
                LimitedAccessBanner {
                    photoLibrary.presentLimitedLibraryPicker()
                }
                .padding(.top, 4)
            }

            if let advancedQuery = model.advancedQuery, !advancedQuery.isEmpty {
                AdvancedSearchBar(
                    query: advancedQuery,
                    onEdit: { isAdvancedSearchPresented = true },
                    onRemoveRule: { ruleId in
                        let updated = advancedQuery.removingCondition(ruleId)
                        model.advancedQuery = updated.isEmpty ? nil : updated
                    },
                    onClear: { model.advancedQuery = nil },
                    onToggleMatchMode: {
                        var updated = advancedQuery
                        updated.matchMode = updated.matchMode == .all ? .any : .all
                        model.advancedQuery = updated
                    },
                    invite: model.searchInvite,
                    onAcceptInvite: { model.acceptSearchInvite() },
                    onDismissInvite: { model.dismissSearchInvite() }
                )
                // Said once, when the words are set aside (FS-01.03b §3).
                .onChange(of: model.searchInvite?.quoted) { _, quoted in
                    // The Search screen said it already when Open in Library
                    // carried these words over.
                    guard let quoted else { model.announcedInvite = nil; return }
                    guard quoted != model.announcedInvite else { return }
                    model.announcedInvite = quoted
                    SearchInviteChip.announce(quoted)
                }
            } else if !model.criteria.isEmpty {
                FilterTokenBar(
                    criteria: Binding(
                        get: { model.criteria },
                        set: { model.criteria = $0 }
                    ),
                    rejectedScope: { model.items.map(\.assetId) },
                    onSourceDeletion: { model.removeDeleted(ids: $0) },
                    sourceNames: model.sourceNames
                )
            }
        }
    }

    /// Equatable digest of the selection so a single `.onChange` republishes the
    /// root-hosted bar whenever anything it shows changes.
    private struct SelectionSnapshot: Equatable {
        var isSelecting: Bool
        var ids: [String]
        var isDeleting: Bool
    }
    private var selectionSnapshot: SelectionSnapshot {
        SelectionSnapshot(
            isSelecting: isSelecting,
            ids: selectedIds,
            isDeleting: isDeleting
        )
    }

    /// The model the root tab view's floating `SelectionOverlay` renders: the full
    /// action set (Share, Close, Compare, Compress, Collage, Video, Delete, plus
    /// the ⋯ menu) with the selection thumbnail tray.
    private func selectionBarModel() -> SelectionBarModel? {
        guard let model else { return nil }
        return SelectionBarModel(
            selectionCount: selectedIds.count,
            imageSelectionCount: selectedImageIDs(model).count,
            selectedIds: selectedIds,
            photoLibrary: photoLibrary,
            libraryQueries: dependencies.libraryQueries,
            isDeleting: isDeleting,
            onShare: shareSelected,
            onClose: { withAnimation { stopSelecting() } },
            onDeselect: { toggleSelection(of: $0) },
            onDeselectAll: { selectedIds = [] },
            onCollage: { presentCollage(model) },
            onVideo: { presentVideoStudio(model) },
            onCompare: {
                compareRequest = CompareRequest(selection: selectedIds)
            },
            onCompress: { presentCompression(model) },
            onCompressVideos: {
                videoCompressionRequest = VideoCompressionRequest(selection: selectedIds, imageIDs: selectedImageIDs(model))
            },
            onEdit: { presentMultiEdit(model) },
            onPasteEdits: dependencies.editClipboard.hasContent
                ? { pasteEditsToSelection(model) }
                : nil,
            onCombine: { presentCombine($0, model) },
            onDelete: { deleteSelected(model) },
            onAddToCollection: { addToCollection() },
            onExportEXIF: { exportEXIF(model) },
            onDuplicate: { duplicateSelected() },
            onKeepOnDevice: { [selectedIds] in navigation.keepRequest = KeepRequest(ids: selectedIds) },
            onUploadToServer: presentServerUpload.map { present in { present(selectedIds, $0) } },
            offersCaptionKeywords: true,
            offersFileExport: true,
            assetActions: assetActions,
            onSelectAll: { selectedIds = model.items.map(\.assetId) },
            isOnToolbar: shellContext != nil
        )
    }

    /// The long-press menu for one tile. Share, delete and duplicate route
    /// through the shared coordinator so they behave exactly as they do from
    /// the selection bar.
    private func tileMenu(assetId: String) -> PhotoTileContextMenu {
        // The shared instance only when nothing hosts this screen (previews).
        let actions = assetActions ?? dependencies.assetActions
        let isVideo = PhotoLibraryService.fetchAssets(ids: [assetId])
            .first?.mediaType == .video
        return PhotoTileContextMenu(
            assetId: assetId,
            isVideo: isVideo,
            actions: actions,
            onShare: { actions.share(ids: [assetId]) },
            onAddToCollection: { actions.presentAddToCollection(ids: [assetId]) },
            onDuplicate: { actions.duplicate(ids: [assetId]) },
            onDelete: { actions.delete(ids: [assetId]) }
        )
    }

    // MARK: ⋯ actions

    /// Opens the album picker for the current selection.
    private func addToCollection() {
        // Every selected photo: one only in a folder or on a server has no
        // asset, and still goes into a ShotDex album (FS-19.05 §6).
        guard !selectedIds.isEmpty else { return }
        addToCollectionPresentation = AddToCollectionPresentation(photoIds: selectedIds)
    }

    /// Exports the selected *images'* indexed EXIF to a CSV and shares it.
    private func exportEXIF(_ model: LibraryModel) {
        let imageIDs = selectedImageIDs(model)
        guard !imageIDs.isEmpty else { return }
        Task {
            let byId = (try? dependencies.libraryQueries.metadata(assetIds: imageIDs)) ?? [:]
            let rows = imageIDs.compactMap { byId[$0] }
            guard !rows.isEmpty else {
                actionErrorMessage = "These photos aren't indexed yet — their EXIF isn't available."
                return
            }
            do {
                let url = try ExifCSVExporter.writeTemporaryFile(rows)
                PhotoShareSheet.present(items: [url])
            } catch {
                actionErrorMessage = error.localizedDescription
            }
        }
    }

    /// Duplicates the selected assets as new library items.
    private func duplicateSelected() {
        guard !selectedIds.isEmpty, !isDuplicating else { return }
        let assets = PhotoLibraryService.fetchAssets(ids: selectedIds)
        guard !assets.isEmpty else { return }
        isDuplicating = true
        Task {
            defer { isDuplicating = false }
            do {
                let created = try await photoLibrary.duplicateAssets(assets)
                photoLibrary.publishAppCreatedAsset()
                // The selection stays: duplicating is a step in the middle of
                // a job (copy these, then add the copies to an album, or edit
                // them), and dropping out of selection mode makes the user
                // pick the same photos again to do the next thing.
                //
                // A copy is made resource by resource, and a resource that
                // cannot be written is skipped rather than throwing — so
                // "nothing was copied" arrives here as a zero, not an error,
                // and has to be said out loud or the command looks ignored.
                if created == 0 {
                    actionErrorMessage = "Those photos couldn't be copied."
                }
            } catch {
                actionErrorMessage = error.localizedDescription
            }
        }
    }

    /// List mode (board `IP_LibraryList`): the same photos, filter and
    /// selection as the grid, as sortable rows.
    private func photoList(_ model: LibraryModel) -> some View {
        LibraryListView(
            model: model,
            isSelecting: isSelecting,
            photoLibrary: photoLibrary,
            database: dependencies.libraryQueries.database,
            viewerLink: viewerLink,
            bottomInset: isSelecting && shellContext == nil ? navigation.selectionGridInset : bottomChromeInset,
            isInFrame: shellContext != nil,
            onOpen: { assetId in
                if isIndexPanelExpanded { setIndexPanelExpanded(false) }
                guard let index = model.index(of: assetId) else { return }
                viewerTarget = PhotoViewerTarget(id: assetId, startIndex: index)
            },
            onToggle: { assetId in
                toggleSelection(of: assetId)
                model.selectionAnchor = assetId
            },
            // ⌘/⇧-click, Space and the header tick (FS-21.02 §1, row 22f4).
            onModifierTap: shellContext == nil ? nil : { assetId, modifier, rows in
                // The rows' order only for a ⇧ run (55k ids is not free).
                modifierTap(assetId, modifier: modifier, model: model, rows: modifier == .shift && isSelecting ? rows() : nil)
            },
            onSelectAll: {
                guard !frameSearch.showsResults else { return }
                if !isSelecting { isSelecting = true }
                selectedIds = model.items.map(\.assetId)
            },
            onDeselectAll: { selectedIds = [] },
            onEndSelection: { withAnimation { stopSelecting() } },
            contextMenu: { tileMenu(assetId: $0).makeMenu() },
            selectionMenu: { selectionTileMenu(model)?.makeMenu() }
        )
        .sensoryFeedback(.selection, trigger: selectedIds.count)
    }

    /// Right-click on a picked row: the tile menu's rows, on every picked
    /// photo (FS-21.02 §1, row 22f4).
    private func selectionTileMenu(_ model: LibraryModel) -> PhotoTileContextMenu? {
        guard let first = selectedIds.first else { return nil }
        let actions = assetActions ?? dependencies.assetActions
        return PhotoTileContextMenu(
            assetId: first,
            isVideo: false,
            actions: actions,
            onShare: shareSelected,
            onAddToCollection: addToCollection,
            onDuplicate: duplicateSelected,
            onDelete: { deleteSelected(model) },
            selection: selectedIds
        )
    }

    private func photoGrid(_ model: LibraryModel) -> some View {
        PhotoGridCollectionView(
            photos: model.items,
            assetProvider: { index, _ in model.asset(atFlatIndex: index) },
            // On the phone one unbroken run of photos, never split into dated
            // sections: the date the user needs is the one they are looking
            // at, and that rides in the title at the top of the screen. The
            // iPad frame has no date title, and its width has room for a day
            // row: "Monday, September 28 · Kyoto · 48 photos" (FS-21.02 §1).
            sectionMode: daySections.mode(for: model, isOn: showsFrameDayHeaders(model)),
            anchorsBottom: true,
            contentVersion: model.contentGeneration,
            contentRefreshVersion: model.contentRefreshGeneration,
            jumpToNewestToken: retapResetCount,
            columnCount: Binding(
                get: { GridDensity.clamped(storedColumns) },
                set: { storedColumns = $0 }
            ),
            isSelecting: isSelecting,
            selectedIds: selectedIds,
            // The frame has no floating selection bar: nothing to clear.
            bottomInset: isSelecting && shellContext == nil ? navigation.selectionGridInset : bottomChromeInset,
            topInset: topAccessoryHeight,
            photoLibrary: photoLibrary,
            onTap: { _, item in
                if isIndexPanelExpanded { setIndexPanelExpanded(false) }
                if isSelecting {
                    toggleSelection(of: item.assetId)
                    model.selectionAnchor = item.assetId
                } else if let index = model.index(of: item.assetId) {
                    viewerTarget = PhotoViewerTarget(id: item.assetId, startIndex: index)
                }
            },
            onLongPress: { item in
                if !isSelecting {
                    isSelecting = true
                    toggleSelection(of: item.assetId)
                }
            },
            onSwipeEvent: handleSwipeEvent,
            onNearEnd: {},
            onUserScroll: {
                if isIndexPanelExpanded { setIndexPanelExpanded(false) }
            },
            onVisibleDateChange: { [visibleDate] in visibleDate.text = $0 },
            // Always on, like Photos: the dim count sits in the gap between the
            // last row and the tab bar, so the grid does not end flush against
            // the chrome. With a query active it doubles as the match count.
            trailingFooterText: countFooter(
                photos: model.matchCount - model.videoCount - model.cloudPlaceholderCount, videos: model.videoCount,
                inCloud: model.cloudPlaceholderCount
            ),
            lazyMetadataProvider: { assetId in
                await model.lazyBadgeItem(assetId: assetId)
            },
            removal: model.lastRemoval,
            contextMenuProvider: { item in tileMenu(assetId: item.assetId).makeMenu() },
            onPullToRefresh: { model.reload() },
            scrubber: scrubberModel,
            viewerLink: viewerLink,
            assetLoadSignal: model.assetLoadSignal,
            // The frame's columns: 7 ↔ 6 as the inspector column opens and
            // closes at the default density (FS-21.01b §1, AC-4, AC-49).
            shellInspectorWidth: shellContext.map { shell in
                shell.layout.inspectorIsColumn && isInspectorColumnOpen ? ShellLayout.inspectorWidth : 0
            },
            // ⌘-tap and ⇧-tap with a pointer (FS-21.01 §5, AC-44/45).
            onModifierTap: shellContext == nil ? nil : { item, modifier in
                modifierTap(item.assetId, modifier: modifier, model: model)
            }
        )
        .overlay(alignment: .trailing) {
            if model.appliedSort.isDateOrdered {
                PhotoGridScrubber(model: scrubberModel, topInset: 12, bottomInset: 96)
            }
        }
        // Fill behind the top nav bar too (not just bottom): the collection
        // view's automatic content-inset adjustment + anchor() position items
        // below the bar, so photos scroll under the translucent chrome instead
        // of leaving a black band behind the buttons.
        //
        // Vertical only. A device can put system chrome down the *side* — the
        // iPhone Duo's cover display reserves 84pt on the right, measured — and
        // ignoring that edge slid the whole grid under it: three columns laid
        // out across 466pt while only 382pt were the app's, so the right column
        // sat behind the status bar and the tab rail.
        .ignoresSafeArea(edges: .vertical)
        .sensoryFeedback(.selection, trigger: selectedIds.count)
    }

    /// "1,234 Photos, 56 Videos · 40 in the cloud" — either half drops out
    /// when it is zero, and the cloud part when nothing is only in the cloud.
    private func countFooter(photos: Int, videos: Int, inCloud: Int = 0) -> String {
        var parts: [String] = []
        if photos > 0 || videos == 0 {
            parts.append("\(photos.formatted()) \(photos == 1 ? "Photo" : "Photos")")
        }
        if videos > 0 {
            parts.append("\(videos.formatted()) \(videos == 1 ? "Video" : "Videos")")
        }
        let counts = parts.joined(separator: ", ")
        guard inCloud > 0 else { return counts }
        return counts + " · " + String(localized: "\(inCloud.formatted()) in the cloud",
                                        comment: "Library footer: files of a folder source that are only in iCloud Drive or another cloud, not downloaded")
    }

    @ViewBuilder
    private func emptyState(_ model: LibraryModel) -> some View {
        if let retryAt = model.indexICloudRetryDate {
            VStack(spacing: 12) {
                Image(systemName: "icloud.slash")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("iCloud isn't responding")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 4) {
                    Text("Retrying automatically in")
                    Text(timerInterval: Date.now...max(Date.now, retryAt), countsDown: true)
                        .monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                Text("\(model.pendingICloudCount) items are waiting. Indexing keeps retrying on its own — cellular or a different network usually helps too.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                HStack(spacing: 12) {
                    Button("Retry Now") {
                        model.retryIncompleteAssets()
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Use Cellular") {
                        model.resumeIndexingOverCellular()
                    }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                }
            }
        } else if model.isIndexing {
            // First run: the progress is the screen — a headline, a bar the
            // width of the block, the counts and time left, Cancel (UX
            // review 2026-11-20: a 220pt bar was lost on a 13" display).
            VStack(spacing: AppTheme.Spacing.xxl) {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                    Text("Reading your library", comment: "Library first run: headline over the index progress bar")
                        .font(.title3.weight(.semibold))
                    Group {
                        if let progress = model.indexProgress, progress.total > 0 {
                            ProgressView(value: progress.fraction)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                    }
                    .padding(.vertical, AppTheme.Spacing.xs)
                    if let progress = model.indexProgress, progress.total > 0 {
                        Text("\(progress.processed.formatted()) of \(progress.total.formatted()) photos and videos · \(progress.percent)%",
                             comment: "Library first run: index progress counts under the bar")
                            .font(DarkroomTheme.label(.footnote))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Reading photo and video info…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let throughput = model.indexThroughput {
                        Text(throughput.summaryLine)
                            .font(DarkroomTheme.label(.footnote))
                            .foregroundStyle(.secondary)
                    }
                    if let network = model.indexNetworkStatus {
                        Text(network.displayLine)
                            .font(DarkroomTheme.label(.footnote))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let diagnostics = model.indexDiagnostics {
                        ForEach(diagnostics.advisories, id: \.self) { advisory in
                            Label(advisory, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button("Cancel") {
                        model.cancelIndexing()
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, AppTheme.Spacing.xs)
                }
                .frame(maxWidth: Self.indexCardWidth, alignment: .leading)
                Text("ShotDex is reading the camera, lens and exposure info from each photo and video. For items kept in iCloud it downloads only the small part of the file holding that info — nothing is saved to this iPhone. The app may feel slow until this finishes.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Self.indexCardWidth)
            }
            .padding(.horizontal, 32)
        } else if model.isIndexStreamingPaused {
            VStack(spacing: 12) {
                Image(systemName: "wifi.slash")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Indexing paused — waiting for Wi-Fi")
                    .foregroundStyle(.secondary)
                Text("\(model.pendingICloudCount) items in iCloud will finish indexing once you're on Wi-Fi. Local metadata was read without using cellular data.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button("Use Cellular") {
                    model.resumeIndexingOverCellular()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        } else if model.isLoading {
            // The full-library query is async — don't flash "No Photos"
            // while the first load is in flight.
            ProgressView()
        } else if model.hasActiveQuery {
            FilterEmptyState(onRemoveFilenameSearch: model.hasInviteFilenameRules ? {
                model.removeInviteFilenameRules()
                AccessibilityNotification.ScreenChanged().post()
            } : nil) {
                model.criteria = .empty
                model.advancedQuery = nil
            }
        } else {
            ContentUnavailableView(
                "No Photos",
                systemImage: "photo.on.rectangle",
                description: Text("Your photo library appears to be empty.")
            )
        }
    }

    /// `progress` is nil until the pipeline emits its first callback (run
    /// start, and long skip-scans of an incremental pass) — the panel must
    /// still be visible then, matching the Settings row.
    ///
    /// Compact status token living in the top-leading toolbar, right of the Settings
    /// gear; a tap opens the detail popover (progress / paused / retry).
    private func indexStatusButton(_ model: LibraryModel) -> some View {
        Button {
            setIndexPanelExpanded(!isIndexPanelExpanded)
        } label: {
            indexStatusLabel(model)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            model.indexProgress.map { "Indexing, \($0.percent) percent" } ?? "Indexing"
        )
        .accessibilityHint("Shows indexing details")
    }

    @ViewBuilder
    private func indexStatusLabel(_ model: LibraryModel) -> some View {
        let content = HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            if let progress = model.indexProgress, progress.total > 0 {
                Text("Indexing \(progress.percent)%")
                    .font(.caption.weight(.medium).monospacedDigit())
            } else {
                Text("Indexing")
                    .font(.caption.weight(.medium))
            }
        }
        // Toolbar otherwise truncates the label; take intrinsic width so the
        // full "Indexing NN%" always shows.
        .fixedSize(horizontal: true, vertical: false)

        if #available(iOS 26.0, *) {
            // Native toolbar supplies the Liquid Glass capsule + insets;
            // ToolbarSpacer already separates it from the gear.
            content
                .padding(.horizontal, 8)
        } else {
            // Pre-26 toolbar buttons are bare — give the token its own capsule
            // so it reads as a distinct control with breathing room.
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .glassBackground(Capsule())
        }
    }

    /// Detail dropdown shown under the toolbar: live progress while indexing,
    /// the countdown card when iCloud isn't responding, or the Wi-Fi-paused
    /// card. One `GlassPanel` material — no nested popover container.
    @ViewBuilder
    private func indexDetailPanel(_ model: LibraryModel) -> some View {
        if model.isIndexing {
            expandedIndexCard(model)
        } else if let retryAt = model.indexICloudRetryDate {
            // Between runs: iCloud couldn't serve, the next automatic
            // attempt is counting down. Indexing never sits dead.
            autoRetryCard(model, retryAt: retryAt)
        } else {
            // Not actively indexing, but iCloud-only photos are waiting on
            // a Wi-Fi connection (metered cellular, not opted in).
            pausedIndexCard(model)
        }
    }

    /// iCloud-not-responding card shown while the automatic retry counts
    /// down: live countdown, skip-the-wait retry, and the cellular shortcut.
    private func autoRetryCard(_ model: LibraryModel, retryAt: Date) -> some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                Label("iCloud not responding", systemImage: "icloud.slash")
                    .font(indexCardTitleFont)
                HStack(spacing: 4) {
                    Text("Retrying in")
                    Text(timerInterval: Date.now...max(Date.now, retryAt), countsDown: true)
                        .monospacedDigit()
                }
                .font(indexCardDetailFont)
                .foregroundStyle(.secondary)
                if model.pendingICloudCount > 0 {
                    Text("\(model.pendingICloudCount) items still waiting for iCloud.")
                        .font(indexCardDetailFont)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Button("Retry Now") {
                        model.retryIncompleteAssets()
                    }
                    .font(indexCardTitleFont)
                    Button("Use Cellular") {
                        model.resumeIndexingOverCellular()
                    }
                    .font(indexCardTitleFont)
                }
            }
            .padding(isRegularWidth ? AppTheme.Spacing.lg : 12)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("iCloud not responding, retrying automatically")
    }

    /// Persistent "waiting for Wi-Fi" card: no spinner (nothing is streaming),
    /// with a shortcut to opt into cellular and resume now.
    private func pausedIndexCard(_ model: LibraryModel) -> some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                Label(
                    "Indexing paused — waiting for Wi-Fi",
                    systemImage: "wifi.slash"
                )
                .font(indexCardTitleFont)
                if model.pendingICloudCount > 0 {
                    Text("\(model.pendingICloudCount) items in iCloud left to read.")
                        .font(indexCardDetailFont)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Use Cellular") {
                    model.resumeIndexingOverCellular()
                }
                .font(indexCardTitleFont)
            }
            .padding(isRegularWidth ? AppTheme.Spacing.lg : 12)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Indexing paused, waiting for Wi-Fi")
    }

    /// Expanded state (on tap): progress in words and photos, how long it has
    /// left, what it is downloading, anything holding it back, the explainer,
    /// and Cancel. Anchored top-right, width-capped; tapping it or the grid
    /// collapses back to the token.
    ///
    /// "Indexing" stays the feature's name in Settings and on the toolbar
    /// token; the live cards say what it *does* instead, and every number is
    /// labelled — the old card read `Thermal: Fair · 6 readers` and
    /// `iCloud: 4 in flight · 132 requested`, which no photographer can act on.
    private func expandedIndexCard(_ model: LibraryModel) -> some View {
        let progress = model.indexProgress
        return GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    if let progress {
                        Text("Reading photo and video info · \(progress.percent)%")
                            .font(indexCardTitleFont.monospacedDigit())
                    } else {
                        Text("Reading photo and video info…")
                            .font(indexCardTitleFont)
                    }
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(indexCardDetailFont.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress?.fraction ?? 0)
                if let progress, progress.total > 0 {
                    Text("\(progress.processed.formatted()) of \(progress.total.formatted()) photos and videos")
                        .font(DarkroomTheme.label(indexCardDetailStyle))
                        .foregroundStyle(.secondary)
                }
                if let throughput = model.indexThroughput {
                    Text(throughput.summaryLine)
                        .font(DarkroomTheme.label(indexCardDetailStyle))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let network = model.indexNetworkStatus {
                    Text(network.displayLine)
                        .font(DarkroomTheme.label(indexCardDetailStyle))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Only surfaces when something is actually holding the run
                // back (warm device, Low Power Mode, iCloud not answering).
                if let diagnostics = model.indexDiagnostics {
                    ForEach(diagnostics.advisories, id: \.self) { advisory in
                        Label(advisory, systemImage: "exclamationmark.triangle")
                            .font(indexCardDetailFont)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("ShotDex is reading the camera, lens and exposure info from each photo and video. For items kept in iCloud it downloads only the small part of the file holding that info — nothing is saved to this iPhone. The app may feel slow until this finishes.")
                    .font(indexCardDetailFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Cancel") {
                    model.cancelIndexing()
                }
                .font(indexCardTitleFont)
            }
            .padding(isRegularWidth ? AppTheme.Spacing.lg : 12)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { setIndexPanelExpanded(false) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            progress.map { "Indexing \($0.processed) of \($0.total) photos, \($0.percent) percent" }
                ?? "Indexing"
        )
        .accessibilityHint("Double tap to collapse")
    }

    private var isRegularWidth: Bool { horizontalSizeClass == .regular }

    /// The index cards and the first-run progress block: never wider than
    /// this on an iPad or the Duo's inner display.
    static let indexCardWidth: CGFloat = 420

    /// Caption sizes are a phone's dropdown; at 13" the card reads at
    /// `.subheadline` / `.footnote`.
    private var indexCardTitleFont: Font {
        isRegularWidth ? .subheadline.weight(.semibold) : .caption.weight(.medium)
    }

    private var indexCardDetailFont: Font {
        .system(indexCardDetailStyle)
    }

    /// The text style of the expanded index card's detail lines; its
    /// numbers set in `DarkroomTheme.label` of the same style.
    private var indexCardDetailStyle: Font.TextStyle {
        isRegularWidth ? .footnote : .caption2
    }

    private func setIndexPanelExpanded(_ expanded: Bool) {
        withAnimation(.snappy(duration: 0.25)) {
            isIndexPanelExpanded = expanded
        }
    }

    /// Pre-iOS 26 the floating custom chrome overlaps the content bottom.
    private var bottomChromeInset: CGFloat {
        AppTheme.Size.bottomChromeClearance
    }

    /// Opens what a handover, a Shortcut or Search asked for, once each.
    private func takePendingRoutes() {
        if let assetId = navigation.takePendingPhoto() { openSavedPhoto(assetId) }
        if navigation.takeAdvancedSearchRequest() { isAdvancedSearchPresented = true }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if let shellContext {
            frameToolbarContent(shellContext)
        } else {
            phoneToolbarContent
        }
    }

    /// The iPad frame's toolbar (FS-21.01 §3, board `Main`): the row's name
    /// over its count on the left; Filter and Sort, the inspector and Select
    /// on the right. Settings lives in the sidebar and the index's progress at
    /// its foot, so neither is here.
    @ToolbarContentBuilder
    private func frameToolbarContent(_ shell: ShellContext) -> some ToolbarContent {
        // In the toolbar's glass, unlike the board's bare title: the grid
        // scrolls under the toolbar, and a bare 13pt line over bright photos
        // could not be read (row 22a UI review).
        ToolbarItem(placement: .topBarLeading) {
            ShellToolbarTitle(title: shell.title, subtitle: frameSubtitle(shell))
                .padding(.horizontal, AppTheme.Spacing.sm)
        }
        // Grid · List (board `IP_LibraryList`), its own capsule before Filter.
        if model != nil {
            ToolbarItem(placement: .topBarTrailing) {
                viewModePicker
                    .disabled(frameSearch.showsResults)
            }
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
        }
        // Filter and Select act on the grid: dimmed while the results stand
        // in for it, kept in place so the toolbar does not reflow as one types.
        ToolbarItem(placement: .topBarTrailing) {
            if let model {
                filterMenu(model)
                    .disabled(frameSearch.showsResults)
                    .help(frameSearch.showsResults ? String(localized: "Clear the search to filter", comment: "iPad toolbar: pointer help on Filter while search results show") : "")
            }
        }
        if isSelecting, let selectionModel = selectionBarModel() {
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            SelectionToolbarItems(model: selectionModel, isInFrame: true)
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                isInspectorPresented.wrappedValue.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .tint(.primary)
            .accessibilityLabel(isInspectorPresented.wrappedValue
                ? String(localized: "Hide Inspector", comment: "iPad Library toolbar")
                : String(localized: "Show Inspector", comment: "iPad Library toolbar"))
            // ⌥⌘I is View › Show Inspector's, in the menu bar.
        }
        // The search field after the inspector, before Select (board `Main`:
        // `[Search]` **Select**). Before iOS 26 the system places it.
        if #available(iOS 26.0, *) {
            DefaultToolbarItem(kind: .search, placement: .topBarTrailing)
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        if isSelecting {
            // Select turns into Done (FS-21.01 §5); Done puts the toolbar and
            // the inspector back as they were (AC-9).
            ToolbarItem(placement: .topBarTrailing) {
                ToolbarConfirmButton("Done") {
                    withAnimation { stopSelecting() }
                }
                // Esc, as on every other grid in the frame (22i10 R1).
                .keyboardShortcut(.cancelAction)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                if model != nil {
                    Button {
                        isSelecting = true
                    } label: {
                        Text("Select")
                    }
                    .tint(.primary)
                    .accessibilityLabel("Select photos")
                    .disabled(frameSearch.showsResults)
                    .help(frameSearch.showsResults ? String(localized: "Clear the search to select", comment: "iPad toolbar: pointer help on Select while search results show") : "")
                }
            }
        }
    }

    /// Day rows in the frame only, and only where a day means something:
    /// the Group by Day choice, a date order (FS-01.05 §5.1).
    private func showsFrameDayHeaders(_ model: LibraryModel) -> Bool {
        shellContext != nil && LibraryDayGrouping.showsDayHeaders(
            groupsByDay: groupsByDay, isCollection: false, isDateOrdered: model.appliedSort.isDateOrdered, isOnThisDay: false
        )
    }

    /// Rebuilds the day rows when the photos, the density's granularity or
    /// the choice change.
    private var dayHeadersKey: String {
        guard let model, showsFrameDayHeaders(model) else { return "off" }
        return "\(model.contentGeneration)|\(model.contentRefreshGeneration)|\(model.items.count)|\(GridDensity.granularity(forColumns: GridDensity.clamped(storedColumns)))|\(daySections.placesVersion)"
    }

    private var dayPlacesKey: String {
        guard let model, showsFrameDayHeaders(model) else { return "off" }
        return "\(photoLibrary.assetChangeToken)|\(model.isIndexing)"
    }

    /// "54,027 photos · 1,204 videos"; "5 selected" while selecting; the
    /// index's progress when the sidebar is hidden (AC-47/48).
    private func frameSubtitle(_ shell: ShellContext) -> String {
        guard let model else { return "" }
        if isSelecting {
            // "5 selected · 68.4 MB" once this selection's size is read.
            return SelectionSummaryText.toolbarLine(count: selectedIds.count, summary: selectionSummary.summary(of: selectedIds))
        }
        let count = LibraryCountLine.text(shown: model.items.count, videos: model.videoCount, total: nil, isFiltered: false)
        return ToolbarSubtitle.line(
            countLine: count,
            isIndexing: model.isIndexing,
            progress: model.indexProgress,
            isSidebarVisible: shell.isSidebarVisible
        )
    }

    @ToolbarContentBuilder
    private var phoneToolbarContent: some ToolbarContent {
        // During selection the nav bar is hidden entirely (all controls live in
        // the floating overlay), so these items only ever render when browsing.
        ToolbarItem(placement: .topBarLeading) {
            // Hidden while selecting: Photos clears the bar down to the
            // selection's own controls.
            if !isSelecting {
                SettingsButton()
                    .tint(.primary)
            }
        }
        // The date of what is on screen, centred, where a screen title goes.
        // This is the only place a date appears now that the grid runs
        // unbroken, so it gets the one spot the eye already checks for
        // "where am I".
        ToolbarItem(placement: .principal) {
            // Stays while selecting on the Duo's inner display: every other
            // item is in the rail there, so without the date the bar's row
            // would empty and the grid would jump up when selection starts.
            // Under a size order neighbouring photos are years apart, so a
            // date here would only flicker; the order's name says what the
            // grid is instead (FS-01.05 §5.1).
            if isShowingEmptyLibrary, !isDuoInner {
                Text("No photos yet", comment: "Library title before any source is added")
                    .font(.headline)
                    .lineLimit(1)
            } else if let model, !model.appliedSort.isDateOrdered, !isSelecting || isDuoInner {
                Text(model.appliedSort.displayName)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityLabel("Sorted by \(model.appliedSort.displayName)")
            } else if !isSelecting || isDuoInner {
                VisibleDateTitle(model: visibleDate)
            }
        }
        // Break the shared Liquid Glass container so the indexing token reads as
        // its own control, not part of the Settings gear's tap target.
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        }
        ToolbarItem(placement: .topBarLeading) {
            if let model,
               model.isIndexing || model.isIndexStreamingPaused || model.indexICloudRetryDate != nil,
               !isSelecting {
                indexStatusButton(model)
            }
        }
        // Filter leads the trailing group and stays there while selecting, the
        // way Photos keeps it. Sort lives inside it (the two date orders on top,
        // every metric order under View Options), so there is no sort button.
        ToolbarItem(placement: .topBarTrailing) {
            if let model {
                filterMenu(model)
            }
        }
        if isSelecting, let selectionModel = selectionBarModel() {
            // ⋯ joins the filter's capsule; the item itself puts × on its own.
            SelectionToolbarItems(model: selectionModel, usesIconItems: isDuoInner)
        }
        // Select gets its own Liquid Glass capsule, split off from the filter.
        if !isSelecting {
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if model != nil {
                    // Spelled out, like Photos — except on the Duo's inner
                    // display, whose vertical toolbar takes icon items only: a
                    // word stays behind in the horizontal row on its own.
                    Button {
                        isSelecting = true
                    } label: {
                        if isDuoInner {
                            Label("Select", systemImage: "checkmark.circle")
                        } else {
                            Text("Select")
                        }
                    }
                    .tint(.primary)
                    .accessibilityLabel("Select photos")
                }
            }
        }
    }

    /// The shared filter menu (FS-01.05 §5), wired to the Library's query.
    /// Offers `SortOption.menuOrders` — the date orders and File Size; the
    /// other metric orders (ISO, focal length, aperture, shutter) stay in
    /// `SortOption` for the queries, but not in this menu.
    private func filterMenu(_ model: LibraryModel) -> some View {
        PhotoFilterMenu(
            criteria: Binding(
                get: { model.criteria },
                set: { model.criteria = $0 }
            ),
            isShowingAllItems: model.criteria.isEmpty,
            onShowAllItems: { model.criteria = FilterCriteria() },
            onAdvancedFilter: { isAdvancedSearchPresented = true },
            sources: model.sourceChoices,
            browseActions: AnyView(Group {
                // The phone's way to List mode (board `PH_LibraryMore`); the
                // frame has the toolbar's segmented control instead.
                if shellContext == nil {
                    Picker(selection: $viewMode) {
                        ForEach(LibraryViewMode.allCases, id: \.self) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    } label: {
                        Text("View", comment: "iPad Library toolbar: the Grid / List picker's name for VoiceOver")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Button {
                    isGoToDatePresented = true
                } label: {
                    Label(AppCommand.goToDate.title, systemImage: "calendar")
                }
                .disabled(model.items.isEmpty)
            })
        ) {
            Picker("Sort By", selection: Binding(
                get: {
                    SortOption.menuOrders.contains(model.sort) ? model.sort : .dateTakenNewest
                },
                set: { model.sort = $0 }
            )) {
                ForEach(SortOption.menuOrders) { option in
                    Text(option.displayName).tag(option)
                }
            }
        }
    }

    /// Grid · List as two icon segments (board `IP_LibraryList`, the Mac's
    /// toolbar picker); VoiceOver reads each segment's word.
    private var viewModePicker: some View {
        Picker(selection: $viewMode) {
            ForEach(LibraryViewMode.allCases, id: \.self) { mode in
                Label(mode.title, systemImage: mode.systemImage)
                    .labelStyle(.iconOnly)
                    .accessibilityLabel(mode.title)
                    .tag(mode)
            }
        } label: {
            Text("View", comment: "iPad Library toolbar: the Grid / List picker's name for VoiceOver")
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    // MARK: Permission states

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// Shared empty state for permission-related situations.
struct PermissionEmptyState: View {
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "photo.badge.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
    }
}

/// Banner shown when the user granted Limited Photos Access.
struct LimitedAccessBanner: View {
    var onManage: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Limited Access")
                    .font(.subheadline.weight(.semibold))
                Text("ShotDex only analyzes the photos you selected.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Manage", action: onManage)
                .font(.subheadline.weight(.medium))
        }
        .padding(12)
        .darkroomPanel()
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    let dependencies = AppDependencies.preview()
    return NavigationStack {
        LibraryScreen(model: LibraryModel(dependencies: dependencies))
    }
    .environment(dependencies)
    .environment(dependencies.photoLibrary)
    .environment(AppNavigation())
}

/// The date under the top of the Library grid (see `LibraryScreen.visibleDate`).
@MainActor
@Observable
final class VisibleDateModel {
    var text: String?
}

/// The principal toolbar date. Reads `VisibleDateModel` itself, so a new date
/// re-renders this text alone.
private struct VisibleDateTitle: View {
    let model: VisibleDateModel

    var body: some View {
        if let text = model.text {
            Text(text)
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.18), value: text)
                .accessibilityLabel("Showing photos from \(text)")
        }
    }
}

/// View › Show/Hide Inspector (⌥⌘I) in the iPad menu bar reads and toggles
/// the Library's inspector (FS-21.01 §7); nothing to toggle on the phone layout.
private struct InspectorMenuBarLink: ViewModifier {
    let isInFrame: Bool
    @Binding var isPresented: Bool
    @Environment(AppNavigation.self) private var navigation

    func body(content: Content) -> some View {
        content
            .onChange(of: isInFrame ? isPresented : nil, initial: true) { _, shown in
                navigation.frameInspectorShown = shown
            }
            .onChange(of: navigation.inspectorToggleToken) {
                guard isInFrame else { return }
                isPresented.toggle()
            }
            // Back from a viewer or a pushed screen: `initial` ran once only.
            // No reset on disappear: a row change builds the next grid first
            // and the old one's onDisappear landed after it, greying ⌥⌘I
            // (route m29e) — the frame knows when a grid is showing.
            .onAppear { navigation.frameInspectorShown = isInFrame ? isPresented : nil }
    }
}

/// When the frame's selection summary is read again: new picks, new marks,
/// or a change in Photos (a favorite).
private struct SelectionSummaryKey: Hashable {
    let selection: Int
    let marks: Int
    let library: Int
    /// A keyword added or taken off from the inspector's own field.
    let keywords: Int
}

/// The frame's inspector through a selection and a change of window shape
/// (`ShellInspectorState`, FS-21.01 §5, AC-8/9/23/24). Its memory lives on
/// the model: a rotation across 1100pt builds this screen again.
private struct FrameSelectionInspector: ViewModifier {
    let layout: ShellLayout?
    let model: LibraryModel?
    let selectedIds: [String]
    let summary: LibrarySelectionSummary
    @Binding var isColumnOpen: Bool
    @Binding var isSheetOpen: Bool

    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary

    private var selectionCount: Int { selectedIds.count }

    func body(content: Content) -> some View {
        content
            // `0`–`5`, P, X, U on the selection (FS-01.12 §6, AC-14): on the
            // phone the floating bar hosts these keys; the frame has none.
            .background {
                if layout != nil, let model, model.isSelecting {
                    PhotoMarkKeyButtons(ids: { [model] in model.selectedIds })
                }
            }
            // The frame reads what the selection holds — for its inspector and
            // the toolbar's "5 selected · 68.4 MB" — again whenever a star, flag
            // or favorite changes it (AC-14: the inspector says 4★ after `4`).
            .task(id: SelectionSummaryKey(
                selection: layout == nil ? -1 : model?.selectionVersion ?? 0,
                marks: dependencies.photoMarks.version,
                library: photoLibrary.assetChangeToken,
                keywords: summary.keywordsVersion
            )) {
                summary.load(layout == nil ? [] : selectedIds, database: dependencies.database)
            }
            .onChange(of: selectionCount, initial: true) {
                guard let layout, let model, model.isSelecting else { return }
                update { $0.selectionChanged(count: selectionCount, layout: layout) }
            }
            .onChange(of: model?.isSelecting ?? false) { _, selecting in
                guard layout != nil, !selecting else { return }
                update { $0.selectionEnded() }
            }
            // Back on a grid whose selection ended elsewhere (another sidebar
            // row ended it): the inspector goes back to how it was.
            .onAppear {
                guard layout != nil, let model, !model.isSelecting else { return }
                update { $0.selectionEnded() }
            }
            .onChange(of: layout, initial: true) {
                guard let layout, let model else { return }
                let old = model.lastShellLayout
                model.lastShellLayout = layout
                update { $0.layoutChanged(from: old, to: layout, isSelecting: model.isSelecting, selectionCount: selectionCount) }
            }
    }

    private func update(_ change: (inout ShellInspectorState) -> Void) {
        guard let model else { return }
        var state = ShellInspectorState(
            isColumnOpen: isColumnOpen,
            isSheetOpen: isSheetOpen,
            columnBeforeSelection: model.inspectorBeforeSelection
        )
        change(&state)
        if state.isColumnOpen != isColumnOpen { isColumnOpen = state.isColumnOpen }
        if state.isSheetOpen != isSheetOpen { isSheetOpen = state.isSheetOpen }
        if state.columnBeforeSelection != model.inspectorBeforeSelection {
            model.inspectorBeforeSelection = state.columnBeforeSelection
        }
    }
}

/// The iPad frame's day rows for the Library grid (FS-21.02 §1, AC-50): the
/// sections cut off the main actor as soon as the photos change, the places
/// read apart from them — once per index run or Photos change, never per
/// filter keystroke — and the rows re-cut when they land. Until the
/// sections match the photos on screen the grid stays flat: a stale cut
/// would hand the grid the wrong item counts.
@MainActor
@Observable
final class FrameDaySectionsModel {
    private(set) var sections: [PhotoGridCustomSection] = []
    /// The photos the sections were cut for: their generation and count.
    private(set) var builtFor: (generation: Int, count: Int)?
    /// Bumped when the places land: the rows are cut again with them.
    private(set) var placesVersion = 0
    @ObservationIgnored private var places: [Date: String] = [:]

    func mode(for model: LibraryModel, isOn: Bool) -> PhotoGridSectionMode {
        guard isOn, let builtFor, builtFor.generation == model.contentGeneration,
              builtFor.count == model.items.count, !sections.isEmpty else { return .flat }
        return .dayHeaders(sections)
    }

    /// The whole library's day → town, read off the main actor.
    func loadPlaces(queries: LibraryQueries) async {
        guard let read = try? await queries.placesByDay(), !Task.isCancelled else { return }
        guard read != places else { return }
        places = read
        placesVersion &+= 1
    }

    func build(_ items: [LibraryGridItem], generation: Int, granularity: PhotoGridDateGranularity) async {
        let places = places
        let cut = await Task.detached(priority: .userInitiated) {
            FrameDayHeaders.sections(
                creationDates: items.map(\.creationDateValue),
                isVideo: items.map { MediaKind(storedValue: $0.mediaType) == .video },
                granularity: granularity,
                places: places
            )
        }.value
        guard !Task.isCancelled else { return }
        sections = cut
        builtFor = (generation, items.count)
    }
}

/// Go to Date… (FS-21.01b §5, plan task 40): a day from the oldest photo's
/// to the newest's; Go scrolls the grid to that day's first photo, or the
/// nearest one when the day has none (`GoToDate`).
private struct GoToDateSheet: View {
    let creationDates: [Date?]
    let onGo: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()

    /// Read once: the picker re-renders on every day tapped.
    private let range: ClosedRange<Date>?

    init(creationDates: [Date?], onGo: @escaping (Int) -> Void) {
        self.creationDates = creationDates
        self.onGo = onGo
        self.range = GoToDate.range(of: creationDates)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let range {
                    DatePicker(String(localized: "Date", comment: "Go to Date… sheet: the day picker's label"),
                               selection: $day, in: range, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .padding(.horizontal)
                } else {
                    ContentUnavailableView(String(localized: "No Dated Photos", comment: "Go to Date… with no photo that has a date"),
                                           systemImage: "calendar.badge.exclamationmark")
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .navigationTitle(String(localized: "Go to Date", comment: "Go to Date… sheet title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ToolbarConfirmButton(String(localized: "Go", comment: "Go to Date… sheet: scroll to the chosen day")) {
                        if let index = GoToDate.index(of: day, in: creationDates) { onGo(index) }
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(range == nil)
                }
            }
        }
        // No medium detent: on the iPad's form sheet and at large text a
        // half-height sheet cut the month's last week (row 22e shot).
        .onAppear {
            // Opens on the newest day, where the Library opens.
            if let range { day = range.upperBound }
        }
    }
}

