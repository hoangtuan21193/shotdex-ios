import Photos
import SwiftUI

/// Paginated grid of one album, on the shared UIKit grid. Tapping opens the
/// fullscreen viewer; multi-select (tap, long-press or swipe) offers
/// Compare (2–4 photos) and Delete.
struct AlbumDetailScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    /// The coordinator whose sheets are attached above this screen — the
    /// window root's, not `dependencies.assetActions`.
    @Environment(\.assetActions) private var assetActions
    @Environment(\.presentServerUpload) private var presentServerUpload
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.isInShellFrame) private var isInShellFrame

    let album: AlbumItem

    @State private var model: AlbumDetailModel?
    @State private var viewerTarget: PhotoViewerTarget?
    /// Zoom from and back to the tapped tile (FS-02 §8 D5).
    @State private var viewerLink = PhotoViewerLink()
    /// Date of the photos under the top of the grid, shown under the title.
    @State private var visibleDate: String?

    /// Multi-select: uncapped asset ids, kept in pick order (Compare panes
    /// follow it).
    @State private var isSelecting = false
    @State private var selectedIds: [String] = []
    /// The Filter menu's choice (FS-06.09). Screen state, not the model's: the
    /// model is rebuilt when the library changes and must get it back, and the
    /// next visit to the album starts from All Items.
    @State private var filter = AlbumFilter()
    @State private var isAdvancedFilterPresented = false
    @State private var compareRequest: CompareRequest?
    @State private var compressionPresentation: CompressionPresentation?
    @State private var videoCompressionRequest: VideoCompressionRequest?
    @State private var multiEditPresentation: MultiEditPresentation?
    @State private var collagePresentation: CollagePresentation?
    @State private var stackPresentation: PhotoStackPresentation?
    @State private var panoramaPresentation: PanoramaMergePresentation?
    @State private var quickVideoLaunch: QuickVideoLaunch?
    @State private var addToCollectionPresentation: AddToCollectionPresentation?
    @State private var swipeBaseline: [String] = []
    @State private var isDeleting = false
    @State private var isDuplicating = false
    @State private var deleteErrorMessage: String?
    /// Errors from the ⋯ actions (Export EXIF, Duplicate).
    @State private var actionErrorMessage: String?

    /// Persisted density (column count), shared with the Library grid.
    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3

    var body: some View {
        advancedFilterSheet(screenChrome(gridContent))
        .photoViewerCover(item: $viewerTarget, link: viewerLink) { target in
            if let model {
                PhotoDetailScreen(model: model, currentIndex: target.startIndex)
            }
        }
        .selectionCompare($compareRequest, onDismiss: stopSelecting)
        .multiEditCover($multiEditPresentation, sourceAlbum: model?.sourceAlbum, onDismiss: stopSelecting)
        .fullScreenCover(item: $videoCompressionRequest, onDismiss: stopSelecting) { request in
            VideoCompressionScreen(request: request)
        }
        .fullScreenCover(item: $compressionPresentation, onDismiss: stopSelecting) { presentation in
            CompressionScreen(
                assets: presentation.assets,
                sourceAlbum: presentation.sourceAlbum
            )
        }
        .fullScreenCover(item: $collagePresentation) { presentation in
            CollageScreen(assets: presentation.assets)
        }
        .photoStackCover($stackPresentation, onSaved: showSavedCombine)
        .panoramaMergeCover($panoramaPresentation, onSaved: showSavedCombine)
        .fullScreenCover(item: $quickVideoLaunch) { launch in
            QuickVideoScreen(launch: launch)
                .focusedSceneValue(\.shellIsCovered, true)
        }
        .sheet(item: $addToCollectionPresentation) { presentation in
            AddToCollectionSheet(
                photoIds: presentation.photoIds,
                assets: presentation.assets,
                photoLibrary: photoLibrary,
                onAdded: { withAnimation { stopSelecting() } }
            )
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
        .sensoryFeedback(.selection, trigger: selectedIds.count)
    }

    /// The grid, or a spinner until the model exists; the empty-filter state
    /// sits over the grid.
    @ViewBuilder
    private var gridContent: some View {
        if let model {
            photoGrid(model)
                .overlay {
                    // Only once the lookup has finished, so a capture-kind
                    // album resolving from the index does not flash it.
                    if filter.isActive, model.photos.isEmpty, !model.hasMorePages {
                        FilterEmptyState { filter.clear() }
                    }
                }
        } else {
            ProgressView().progressTint()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 80)
        }
    }

    /// Title, toolbar, selection and filter wiring, and the model's lifecycle —
    /// split from `body` so the compiler can type-check each half.
    private func screenChrome(_ content: some View) -> some View {
        content
        // Empty while selecting, or the bar falls back to it once the
        // principal title below is cleared.
        .navigationTitle(isSelecting ? "" : album.title)
        .navigationBarTitleDisplayMode(.inline)
        // Title plus the date of what is on screen. The grid draws no date
        // headers any more, so this is where "when am I" lives.
        .toolbar {
            // Cleared while selecting, as in Library: the selection's own
            // Compare / Edit / ⋯ / × need the width, and on the pre-26 bar the
            // title otherwise lands against Edit and reads as part of it.
            ToolbarItem(placement: .principal) {
                if !isSelecting {
                    GridNavigationTitle(title: album.title, subtitle: visibleDate)
                }
            }
        }

        .toolbar { toolbarContent }
        // Selection keeps the navigation bar (its ⋯ and × live there, Photos
        // style) so the title and the grid's pinned date header stay put; only
        // the tab bar hides, clearing the bottom for `SelectionOverlay`.
        .toolbar(isSelecting ? .hidden : .automatic, for: .tabBar)
        .disablesBackSwipe(isSelecting)
        // Selection is left with ×, as in Photos: Back would walk out
        // mid-selection, and without it the bar holds exactly Library's
        // Compare · Edit · Filter · ⋯ · × — with it, × is pushed off a 402pt bar.
        .navigationBarBackButtonHidden(isSelecting)
        .onChange(of: isSelecting) { navigation.hidesTabBar = isSelecting }
        .onChange(of: selectionSnapshot) {
            navigation.selectionBar = isSelecting ? selectionBarModel() : nil
        }
        .onAppear {
            if isSelecting { navigation.selectionBar = selectionBarModel() }
        }
        .onDisappear {
            navigation.hidesTabBar = false
            if isSelecting { navigation.selectionBar = nil }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            topAccessories
        }
        .frameSelectionKeys(isFrame && isSelecting)
        .onChange(of: filter) {
            model?.setFilter(filter)
            pruneSelectionToFilter()
        }
        .watchesOriginalOnDevice(filter.criteria.originalOnDeviceOnly, isPaused: isSelecting) {
            await model?.refreshOriginalOnDevice()
        }
        // An index-served list (capture kind, Advanced) arrives later.
        .onChange(of: model?.isFilterSettled) {
            pruneSelectionToFilter()
        }
        .task {
            if model == nil {
                let newModel = AlbumDetailModel(album: album, dependencies: dependencies, filter: filter)
                newModel.loadNextPage()
                model = newModel
            }
        }
        .onChange(of: photoLibrary.assetChangeToken) {
            guard !isSelecting else { return }
            let refreshed = AlbumDetailModel(album: album, dependencies: dependencies, filter: filter)
            refreshed.loadNextPage()
            model = refreshed
        }
    }

    // MARK: Grid

    private func photoGrid(_ model: AlbumDetailModel) -> some View {
        PhotoGridCollectionView(
            photos: model.photos,
            assetProvider: { _, item in model.assetsById[item.assetId] },
            // Date headers only make sense while the album is in date order;
            // in the album's own arrangement they would cut the user's
            // sequence into groups it does not have.
            // Always one unbroken run. The album's date now rides in the
            // subtitle under its name, so a header every few rows would only
            // repeat it while pushing photos off screen.
            sectionMode: .flat,
            anchorsBottom: false,
            // Otherwise constant: album content is only ever appended (paging)
            // or pruned (delete), and count changes reload on their own.
            contentVersion: model.contentVersion,
            contentRefreshVersion: 0,
            jumpToNewestToken: 0,
            columnCount: Binding(
                get: { GridDensity.clamped(storedColumns) },
                set: { storedColumns = $0 }
            ),
            isSelecting: isSelecting,
            selectedIds: selectedIds,
            bottomInset: isSelecting && !isFrame ? navigation.selectionGridInset : bottomChromeInset,
            photoLibrary: photoLibrary,
            onTap: { _, metadata in
                if isSelecting {
                    toggleSelection(of: metadata.assetId)
                } else if let index = model.index(of: metadata.assetId) {
                    viewerTarget = PhotoViewerTarget(id: metadata.assetId, startIndex: index)
                }
            },
            onLongPress: { metadata in
                if !isSelecting {
                    isSelecting = true
                    toggleSelection(of: metadata.assetId)
                }
            },
            onSwipeEvent: handleSwipeEvent,
            onNearEnd: { model.loadNextPage() },
            onUserScroll: {},
            onVisibleDateChange: { visibleDate = $0 },
            // Only while filtering: how much of the album the filter left.
            trailingFooterText: filter.isActive ? filteredCountFooter(model) : nil,
            removal: model.lastRemoval,
            contextMenuProvider: { metadata in
                tileMenu(model, assetId: metadata.assetId).makeMenu()
            },
            viewerLink: viewerLink
        )
        .ignoresSafeArea(edges: .bottom)
    }

    private func filteredCountFooter(_ model: AlbumDetailModel) -> String {
        FilteredCountLabel.text(shown: model.totalCount, of: model.unfilteredCount)
    }

    /// Library's Limited Access banner, then the Filter menu's chips while a
    /// filter is on (FS-06.09 §3–4). Empty — zero height — when neither applies.
    private var topAccessories: some View {
        VStack(spacing: 0) {
            // An album can only show the photos the user granted; without the
            // banner a short album — shorter still once filtered — reads as
            // missing photos.
            if photoLibrary.authorizationState == .limited {
                LimitedAccessBanner {
                    photoLibrary.presentLimitedLibraryPicker()
                }
                .padding(.top, 4)
            }
            if let advanced = filter.advancedQuery {
                AdvancedSearchBar(
                    query: advanced,
                    onEdit: { isAdvancedFilterPresented = true },
                    onRemoveRule: { ruleId in
                        let updated = advanced.removingCondition(ruleId)
                        filter.setAdvancedQuery(updated)
                    },
                    onClear: { filter.clear() },
                    onToggleMatchMode: {
                        var updated = advanced
                        updated.matchMode = updated.matchMode == .all ? .any : .all
                        filter.setAdvancedQuery(updated)
                    }
                )
            } else if !filter.criteria.isEmpty {
                FilterTokenBar(
                    criteria: Binding(
                        get: { filter.criteria },
                        set: { filter.setCriteria($0) }
                    ),
                    rejectedScope: { model?.allPhotoIds() ?? [] }
                )
            }
        }
    }

    /// Advanced Filter inside the album (FS-06.09 §4): Library's sheet, with
    /// Apply, the album's own count, and no Save as Smart Album.
    private func advancedFilterSheet(_ content: some View) -> some View {
        content.formSheet(isPresented: $isAdvancedFilterPresented) {
            if let model {
                AdvancedSearchSheet(
                    initialQuery: filter.advancedQuery,
                    dependencies: dependencies,
                    confirmTitle: "Apply",
                    allowsSaveAsSmartAlbum: false,
                    countMatches: { query in await model.countMatching(query) },
                    onApply: { query in filter.setAdvancedQuery(query) }
                )
            }
        }
    }

    // MARK: Selection

    /// Picks the filter now hides leave the selection, so Delete and Share
    /// never act on photos the user cannot see (FS-01.06 §2).
    private func pruneSelectionToFilter() {
        guard isSelecting, !selectedIds.isEmpty,
              let kept = model?.matchingIds(among: selectedIds)
        else { return }
        let pruned = selectedIds.filter(kept.contains)
        if pruned.count != selectedIds.count { selectedIds = pruned }
    }

    private func isPhotoSelected(_ assetId: String) -> Bool {
        selectedIds.contains(assetId)
    }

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

    /// Opens the editor on the whole selection. Same run a shoot lives in: an
    /// album is where a day's frames land, so batch editing has to reach here.
    private func presentMultiEdit(_ model: AlbumDetailModel) {
        let assets: [PHAsset] = selectedIds.compactMap { id -> PHAsset? in
            guard let asset = model.assetsById[id], asset.mediaType == .image else { return nil }
            return asset
        }
        guard let first = assets.first else { return }
        multiEditPresentation = MultiEditPresentation(assets: assets, first: first)
    }

    private func presentCompression(_ model: AlbumDetailModel) {
        let assets: [PHAsset] = selectedIds.compactMap { id -> PHAsset? in
            guard let asset = model.assetsById[id], asset.mediaType == .image else { return nil }
            return asset
        }
        guard !assets.isEmpty else { return }
        compressionPresentation = CompressionPresentation(
            assets: assets,
            sourceAlbum: model.sourceAlbum
        )
    }

    /// Selected *image* asset ids in pick order (videos dropped) for Collage.
    private func selectedImageIDs(_ model: AlbumDetailModel) -> [String] {
        selectedIds.filter { model.assetsById[$0]?.mediaType == .image }
    }

    private func presentCollage(_ model: AlbumDetailModel) {
        let imageIDs = selectedImageIDs(model)
        let assets = imageIDs.compactMap { model.assetsById[$0] }
        // RAWs iOS can't read: asked once, before the collage opens (FS-03.04b AC-15).
        let unreadable = dependencies.unsupportedRAWIndex.assetIds
        Task { @MainActor in
            guard let kept = await SelectionCreatePrompt.resolve(.collage, pickedIds: imageIDs, assets: assets, unreadable: unreadable)
            else { return }
            collagePresentation = CollagePresentation(assets: kept)
        }
    }

    /// Opens the Combine Photos row the user picked on the selection's photos.
    private func presentCombine(_ purpose: CombinePurpose, _ model: AlbumDetailModel) {
        let assets = selectedImageIDs(model).compactMap { model.assetsById[$0] }
        guard assets.count >= CombinePurpose.minimumPhotoCount else { return }
        switch purpose {
        case .focusStack, .hdr, .stackExposures:
            stackPresentation = PhotoStackPresentation(assets: assets, purpose: purpose)
        case .panorama:
            panoramaPresentation = PanoramaMergePresentation(assets: assets)
        }
    }

    /// Where a freshly combined photo opens (FS-01.09 §3). It lands in the
    /// library, not in this album: a user album takes it in and opens it
    /// here, beside the frames it was made from; anything the photo cannot be
    /// put into hands it to the Library tab.
    private func showSavedCombine(_ assetID: String) {
        stopSelecting()
        let album = model?.sourceAlbum
        Task { @MainActor in
            if let album, let asset = PhotoLibraryService.fetchAssets(ids: [assetID]).first {
                do {
                    try await photoLibrary.addAssets([asset], to: album)
                } catch {
                    actionErrorMessage = String(
                        localized: "The photo was saved to your library, but it couldn't be added to this album.",
                        comment: "Combine Photos: saved, but adding the new photo to the open album failed"
                    )
                    navigation.openPhoto(assetId: assetID)
                    return
                }
            }
            openSaved(assetID, opensHere: showsNewPhotos)
        }
    }

    /// A user album takes a new photo in; All Photos shows every one.
    private var showsNewPhotos: Bool {
        if case .allPhotos = album.kind { return true }
        return model?.sourceAlbum != nil
    }

    private func openSaved(_ assetID: String, opensHere: Bool) {
        guard opensHere else { return navigation.openPhoto(assetId: assetID) }
        Task { @MainActor in
            // The album reloads on the library change the save and the add
            // caused; wait for the new photo to be in it before opening.
            for _ in 0..<25 {
                if let model, let index = model.index(of: assetID) {
                    viewerTarget = PhotoViewerTarget(id: assetID, startIndex: index)
                    return
                }
                try? await Task.sleep(for: .seconds(0.12))
            }
            // Not on a loaded page yet (a long album): open it in Library.
            navigation.openPhoto(assetId: assetID)
        }
    }

    private func presentVideoStudio(_ model: AlbumDetailModel) {
        let picked = selectedIds
        let assets = selectedIds.compactMap { model.assetsById[$0] }
        // RAWs iOS can't read: asked once, before the studio opens (FS-03.04b AC-18).
        let unreadable = dependencies.unsupportedRAWIndex.assetIds
        Task { @MainActor in
            guard let kept = await SelectionCreatePrompt.resolve(.video, pickedIds: picked, assets: assets, unreadable: unreadable)
            else { return }
            // FS-12.19: a selection gets the quick screen, never the bare studio.
            quickVideoLaunch = QuickVideoLaunch(assets: kept, title: album.title)
        }
    }

    private func stopSelecting() {
        isSelecting = false
        selectedIds = []
        swipeBaseline = []
    }

    private func shareSelected(_ model: AlbumDetailModel) {
        guard !selectedIds.isEmpty else { return }
        let assets = selectedIds.compactMap { model.assetsById[$0] }
        let downloads = dependencies.originalDownloads
        // The share sheet opens at once; the iCloud download waits for a
        // destination, in the Share modal (FS-02.06 §9).
        Task { await PhotoShareSheet.share(
                assets: assets, downloads: downloads, unreadableRAW: dependencies.unsupportedRAWIndex.assetIds
            ) }
    }

    /// Removes the selection from this album without deleting the photos.
    private func removeFromAlbum(_ model: AlbumDetailModel, album: PHAssetCollection) {
        guard !selectedIds.isEmpty else { return }
        let ids = Set(selectedIds)
        Task {
            do {
                try await model.removeFromAlbum(ids: ids)
                withAnimation { stopSelecting() }
            } catch {
                deleteErrorMessage = error.localizedDescription
            }
        }
    }

    private func deleteSelected(_ model: AlbumDetailModel) {
        guard !selectedIds.isEmpty else { return }
        let ids = Set(selectedIds)
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await model.deleteAssets(ids: ids)
                withAnimation { stopSelecting() }
            } catch let error as PHPhotosError where error.code == .userCancelled {
                // User dismissed the system confirm — keep the selection.
            } catch {
                deleteErrorMessage = error.localizedDescription
            }
        }
    }

    // MARK: Selection bar & toolbar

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
    /// action set plus the selection thumbnail tray.
    private func selectionBarModel() -> SelectionBarModel? {
        guard let model else { return nil }
        return SelectionBarModel(
            selectionCount: selectedIds.count,
            imageSelectionCount: selectedImageIDs(model).count,
            selectedIds: selectedIds,
            photoLibrary: photoLibrary,
            libraryQueries: dependencies.libraryQueries,
            isDeleting: isDeleting,
            onShare: { shareSelected(model) },
            onClose: { withAnimation { stopSelecting() } },
            onDeselect: { toggleSelection(of: $0) },
            onDeselectAll: { selectedIds = [] },
            onCollage: { presentCollage(model) },
            onVideo: { presentVideoStudio(model) },
            onMarkup: {
                navigation.openMarkup(selectedIds.first, album: model.sourceAlbum, dependencies: dependencies) { saved in
                    stopSelecting()
                    // Markup put the copy in this album already.
                    if case .copy(let assetID) = saved { openSaved(assetID, opensHere: showsNewPhotos) }
                }
            },
            onCompare: {
                compareRequest = CompareRequest(selection: selectedIds)
            },
            onCompress: { presentCompression(model) },
            onCompressVideos: {
                videoCompressionRequest = VideoCompressionRequest(selection: selectedIds, imageIDs: selectedImageIDs(model))
            },
            onEdit: { presentMultiEdit(model) },
            onCombine: { presentCombine($0, model) },
            onDelete: { deleteSelected(model) },
            onAddToCollection: { addToCollection(model) },
            onExportEXIF: { exportEXIF(model) },
            onDuplicate: { duplicateSelected(model) },
            onKeepOnDevice: { [selectedIds] in navigation.keepRequest = KeepRequest(ids: selectedIds) },
            onUploadToServer: presentServerUpload.map { present in { present(selectedIds, $0) } },
            offersCaptionKeywords: true,
            offersFileExport: true,
            assetActions: assetActions,
            onSelectAll: { selectedIds = model.photos.map(\.assetId) },
            // Only a real, mutable user album offers this; "All Photos" and
            // smart albums have no membership to remove from.
            onRemoveFromAlbum: model.sourceAlbum.map { album in
                { removeFromAlbum(model, album: album) }
            },
            isOnToolbar: isFrame
        )
    }

    /// The iPad frame: the selection rides the toolbar (row 22i10).
    private var isFrame: Bool { isInShellFrame }

    private var bottomChromeInset: CGFloat {
        AppTheme.Size.bottomChromeClearance
    }

    /// The long-press menu for one tile. Album Detail is the only screen that
    /// can also take a photo out of the album it is showing.
    private func tileMenu(_ model: AlbumDetailModel, assetId: String) -> PhotoTileContextMenu {
        // The shared instance only when nothing hosts this screen (previews).
        let actions = assetActions ?? dependencies.assetActions
        let isVideo = model.assetsById[assetId]?.mediaType == .video
        return PhotoTileContextMenu(
            assetId: assetId,
            isVideo: isVideo,
            actions: actions,
            onShare: { actions.share(ids: [assetId]) },
            onAddToCollection: { actions.presentAddToCollection(ids: [assetId]) },
            onDuplicate: { actions.duplicate(ids: [assetId]) },
            onDelete: {
                Task { try? await model.deleteAssets(ids: [assetId]) }
            },
            onRemoveFromAlbum: model.sourceAlbum == nil ? nil : {
                Task { try? await model.removeFromAlbum(ids: [assetId]) }
            }
        )
    }

    // MARK: ⋯ actions

    private func addToCollection(_ model: AlbumDetailModel) {
        let assets = selectedIds.compactMap { model.assetsById[$0] }
        guard !assets.isEmpty else { return }
        addToCollectionPresentation = AddToCollectionPresentation(assets: assets)
    }

    private func exportEXIF(_ model: AlbumDetailModel) {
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

    private func duplicateSelected(_ model: AlbumDetailModel) {
        guard !selectedIds.isEmpty, !isDuplicating else { return }
        let assets = selectedIds.compactMap { model.assetsById[$0] }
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

    /// The shared filter menu (FS-06.09). Sort By offers Album Order only
    /// where the album has an arrangement of its own; the order is still
    /// remembered per album.
    private func filterMenu(_ model: AlbumDetailModel) -> some View {
        PhotoFilterMenu(
            criteria: Binding(
                get: { filter.criteria },
                set: { filter.setCriteria($0) }
            ),
            isShowingAllItems: !filter.isActive,
            onShowAllItems: { filter.clear() },
            onAdvancedFilter: { isAdvancedFilterPresented = true },
            setActions: albumSetActions
        ) {
            Picker("Sort By", selection: Binding(
                get: { model.sortOrder },
                set: { model.setSortOrder($0) }
            )) {
                ForEach(AlbumSortOrder.allCases) { order in
                    if order != .albumOrder || model.supportsAlbumOrder {
                        Text(order.displayName).tag(order)
                    }
                }
            }
        }
    }

    /// In the filter menu rather than a ⋯ of its own: a third button cut the
    /// album's name short in the bar.
    private var albumSetActions: AnyView? {
        guard case .collection(let collection) = album.kind else { return nil }
        return AnyView(keepAlbumRow(collection))
    }

    /// Keep the whole album on this iPhone, or stop.
    @ViewBuilder
    private func keepAlbumRow(_ collection: PHAssetCollection) -> some View {
        if (try? dependencies.kept.album(id: collection.localIdentifier)) != nil {
            Button(role: .destructive) {
                dependencies.keepRunner.removeAlbum(id: collection.localIdentifier)
            } label: {
                Label(String(localized: "Remove Album from \(KeepDevice.name)", comment: "Album menu: delete the kept copies of this album"), systemImage: "minus.circle")
            }
        } else {
            Button {
                navigation.keepRequest = KeepRequest(
                    ids: KeepRunner.members(ofAlbum: collection.localIdentifier),
                    album: .init(id: collection.localIdentifier, title: album.title)
                )
            } label: {
                Label(KeepRequest.menuTitle, systemImage: "arrow.down.circle")
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Filter leads the trailing group and stays while selecting, as in
        // Library; the selection's ⋯ joins its capsule.
        ToolbarItem(placement: .topBarTrailing) {
            // On the album's size, not what is showing: a filter that leaves
            // nothing must still be undoable from here.
            if let model, model.unfilteredCount > 0 {
                filterMenu(model)
            }
        }
        if isSelecting, let selectionModel = selectionBarModel() {
            if isFrame {
                FrameSelectionToolbar(title: album.title, model: selectionModel)
            } else {
                SelectionToolbarItems(model: selectionModel)
            }
        }
        // Select gets its own Liquid Glass capsule, split off from the filter.
        if !isSelecting {
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if model?.photos.isEmpty == false {
                    SelectPhotosButton { isSelecting = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let model, model.unfilteredCount > 0 {
                    Menu {
                        Button {
                            quickVideoLaunch = QuickVideoLaunch(title: album.title, loadAssets: model.allAssetsLoader())
                        } label: {
                            Label(String(localized: "Make Video", comment: "Album ⋯ menu (FS-12.19)"), systemImage: "play.rectangle.on.rectangle")
                        }
                        .disabled(model.totalCount < 2 || !model.isFilterSettled)
                    } label: {
                        Label(String(localized: "More", comment: "Album ⋯ menu button"), systemImage: "ellipsis")
                    }
                }
            }
        }
    }
}
