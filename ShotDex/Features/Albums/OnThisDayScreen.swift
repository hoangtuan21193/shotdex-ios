import Photos
import SwiftUI

/// "On This Day" smart album: photos taken on one calendar date across
/// previous years, grouped by year. Supports changing the date and
/// multi-select deletion. Uses the shared UIKit grid with screen-supplied
/// year sections.
struct OnThisDayScreen: View {
    /// Which day to show. A tapped reminder opens its own day; everywhere else
    /// this is today.
    var initialDate: Date = .now

    @Environment(AppDependencies.self) private var dependencies
    /// The coordinator whose sheets are attached above this screen — the
    /// window root's, not `dependencies.assetActions`.
    @Environment(\.assetActions) private var assetActions
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(\.isInShellFrame) private var isInShellFrame
    /// The iPad frame: the selection rides the toolbar (row 22i10).
    private var isFrame: Bool { isInShellFrame }

    @State private var model: OnThisDayModel?
    @State private var viewerTarget: PhotoViewerTarget?
    /// Zoom from and back to the tapped tile (FS-02 §8 D5).
    @State private var viewerLink = PhotoViewerLink()
    @State private var isDatePickerPresented = false

    /// Delete selection: asset ids in pick order, no count cap (unlike
    /// Compare), so Compare panes and the selection bar follow the taps.
    @State private var isSelecting = false
    @State private var compareRequest: CompareRequest?
    @State private var compressionPresentation: CompressionPresentation?
    @State private var videoCompressionRequest: VideoCompressionRequest?
    @State private var stackPresentation: PhotoStackPresentation?
    @State private var panoramaPresentation: PanoramaMergePresentation?
    @State private var multiEditPresentation: MultiEditPresentation?
    @State private var selectedIds: [String] = []
    @State private var swipeBaseline: [String] = []
    @State private var isDeleting = false
    @State private var deleteErrorMessage: String?

    /// Persisted density (column count), shared with the Library grid.
    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3

    var body: some View {
        Group {
            if let model {
                if model.photos.isEmpty {
                    placeholder(isLoading: model.isLoading)
                } else {
                    photoGrid(model)
                }
            } else {
                placeholder(isLoading: true)
            }
        }
        // In the frame the selecting toolbar titles itself on the left.
        .navigationTitle(isFrame && isSelecting ? "" : dateTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .frameSelectionKeys(isFrame && isSelecting)
        // Selection keeps the navigation bar (its ⋯ and × live there, Photos
        // style) so the title and the grid's pinned date header stay put; only
        // the tab bar hides, clearing the bottom for `SelectionOverlay`.
        .toolbar(isSelecting ? .hidden : .automatic, for: .tabBar)
        .disablesBackSwipe(isSelecting)
        // In the frame Done is the way out, as on the other grids.
        .navigationBarBackButtonHidden(isFrame && isSelecting)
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
        .task {
            if model == nil {
                let newModel = OnThisDayModel(dependencies: dependencies, selectedDate: initialDate)
                newModel.reload()
                model = newModel
            }
        }
        // `assetChangeToken`, not `libraryChangeToken`: only an asset added or
        // removed can change which photos belong to this day. The broader token
        // also fires for content-only changes — a favorite toggle, the viewer
        // caching a rendition, an iCloud download — and each one reloaded the
        // grid, which jumped the scroll position back to the top.
        .onChange(of: photoLibrary.assetChangeToken) {
            // Skip while selecting so an external change doesn't wipe the
            // selection mid-flow; our own deletes already prune locally.
            guard !isSelecting else { return }
            model?.reload()
        }
        .sheet(isPresented: $isDatePickerPresented) {
            datePickerSheet
        }
        .photoViewerCover(item: $viewerTarget, link: viewerLink) { target in
            if let model {
                PhotoDetailScreen(model: model, currentIndex: target.startIndex)
            }
        }
        .selectionCompare($compareRequest, onDismiss: stopSelecting)
        .multiEditCover($multiEditPresentation, sourceAlbum: nil, onDismiss: stopSelecting)
        .panoramaMergeCover($panoramaPresentation, onSaved: { assetID in
            stopSelecting()
            navigation.openPhoto(assetId: assetID)
        })
        .photoStackCover($stackPresentation, onSaved: { assetID in
            // On This Day is a query by date: open the new photo in Library
            // (FS-01.09 §3).
            stopSelecting()
            navigation.openPhoto(assetId: assetID)
        })
        .fullScreenCover(item: $videoCompressionRequest, onDismiss: stopSelecting) { request in
            VideoCompressionScreen(request: request)
        }
        .fullScreenCover(item: $compressionPresentation, onDismiss: stopSelecting) { presentation in
            CompressionScreen(
                assets: presentation.assets,
                sourceAlbum: presentation.sourceAlbum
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
        .sensoryFeedback(.selection, trigger: selectedIds.count)
    }

    private var dateTitle: String {
        (model?.selectedDate ?? .now)
            .formatted(.dateTime.month(.wide).day())
    }

    @ViewBuilder
    private func placeholder(isLoading: Bool) -> some View {
        Group {
            if isLoading {
                ProgressView().progressTint()
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 80)
    }

    // MARK: Grid

    private func photoGrid(_ model: OnThisDayModel) -> some View {
        PhotoGridCollectionView(
            photos: model.photos,
            assetProvider: { _, item in model.assetsById[item.assetId] },
            // Year groups are semantic, not derived from the date granularity
            // the grid would pick for itself.
            sectionMode: .custom(model.gridSections),
            // Newest at the bottom, opening there — the same way up as
            // Library, so moving between them does not flip the timeline.
            anchorsBottom: true,
            contentVersion: model.contentGeneration,
            contentRefreshVersion: model.contentRefreshGeneration,
            jumpToNewestToken: 0,
            columnCount: Binding(
                get: { GridDensity.clamped(storedColumns) },
                set: { storedColumns = $0 }
            ),
            isSelecting: isSelecting,
            selectedIds: selectedIds,
            bottomInset: isSelecting && !isFrame ? navigation.selectionGridInset : bottomChromeInset,
            photoLibrary: photoLibrary,
            onTap: { flatIndex, metadata in
                if isSelecting {
                    toggleSelection(of: metadata.assetId)
                } else {
                    // The grid's flat index *is* the index into
                    // `model.photos` — no lookup needed.
                    viewerTarget = PhotoViewerTarget(
                        id: metadata.assetId, startIndex: flatIndex
                    )
                }
            },
            onLongPress: { metadata in
                if !isSelecting {
                    isSelecting = true
                    toggleSelection(of: metadata.assetId)
                }
            },
            onSwipeEvent: handleSwipeEvent,
            // Everything is loaded up front — no pagination.
            onNearEnd: {},
            onUserScroll: {},
            removal: model.lastRemoval,
            contextMenuProvider: { metadata in
                tileMenu(assetId: metadata.assetId).makeMenu()
            },
            viewerLink: viewerLink
        )
        .ignoresSafeArea(edges: .bottom)
    }

    /// The long-press menu for one tile.
    private func tileMenu(assetId: String) -> PhotoTileContextMenu {
        // The shared instance only when nothing hosts this screen (previews).
        let actions = assetActions ?? dependencies.assetActions
        let isVideo = model?.assetsById[assetId]?.mediaType == .video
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

    // MARK: Selection & deletion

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

    /// Opens the editor on the whole selection.
    private func presentMultiEdit() {
        guard let model else { return }
        let assets: [PHAsset] = selectedIds.compactMap { id -> PHAsset? in
            guard let asset = model.assetsById[id], asset.mediaType == .image else { return nil }
            return asset
        }
        guard let first = assets.first else { return }
        multiEditPresentation = MultiEditPresentation(assets: assets, first: first)
    }

    private func presentCompression() {
        guard let model else { return }
        let assets: [PHAsset] = selectedIds.compactMap { id -> PHAsset? in
            guard let asset = model.assetsById[id], asset.mediaType == .image else { return nil }
            return asset
        }
        guard !assets.isEmpty else { return }
        compressionPresentation = CompressionPresentation(
            assets: assets,
            sourceAlbum: nil
        )
    }

    /// Opens the Combine Photos row the user picked on the selection's photos.
    private func presentCombine(_ purpose: CombinePurpose) {
        guard let model else { return }
        let assets: [PHAsset] = selectedIds.compactMap { id -> PHAsset? in
            guard let asset = model.assetsById[id], asset.mediaType == .image else { return nil }
            return asset
        }
        guard assets.count >= CombinePurpose.minimumPhotoCount else { return }
        switch purpose {
        case .focusStack, .hdr, .stackExposures:
            stackPresentation = PhotoStackPresentation(assets: assets, purpose: purpose)
        case .panorama:
            panoramaPresentation = PanoramaMergePresentation(assets: assets)
        }
    }

    private func stopSelecting() {
        isSelecting = false
        selectedIds = []
        swipeBaseline = []
    }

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

    /// The model the floating `SelectionOverlay` renders. On This Day stays
    /// action-lean — Share, Compare (2–4), Resize/Compress, Combine Photos,
    /// Markup and Delete; Collage, Video and the collection actions are left `nil`.
    private func selectionBarModel() -> SelectionBarModel {
        let imageCount = selectedIds.filter { model?.assetsById[$0]?.mediaType == .image }.count
        return SelectionBarModel(
            selectionCount: selectedIds.count,
            imageSelectionCount: imageCount,
            selectedIds: selectedIds,
            photoLibrary: photoLibrary,
            libraryQueries: dependencies.libraryQueries,
            isDeleting: isDeleting,
            onShare: shareSelected,
            onClose: { withAnimation { stopSelecting() } },
            onDeselect: { toggleSelection(of: $0) },
            onDeselectAll: { selectedIds = [] },
            onMarkup: {
                navigation.openMarkup(selectedIds.first, dependencies: dependencies) { saved in
                    stopSelecting()
                    if case .copy(let assetID) = saved { navigation.openPhoto(assetId: assetID) }
                }
            },
            onCompare: {
                compareRequest = CompareRequest(selection: selectedIds)
            },
            onCompress: presentCompression,
            onCompressVideos: {
                videoCompressionRequest = VideoCompressionRequest(selection: selectedIds, imageIDs: selectedIds.filter { model?.assetsById[$0]?.mediaType == .image })
            },
            onEdit: presentMultiEdit,
            onCombine: presentCombine,
            onDelete: deleteSelected,
            offersFileExport: true,
            assetActions: assetActions,
            onSelectAll: { selectedIds = (model?.photos ?? []).map(\.assetId) },
            isOnToolbar: isFrame
        )
    }

    private func shareSelected() {
        guard let model, !selectedIds.isEmpty else { return }
        let assets = selectedIds.compactMap { model.assetsById[$0] }
        let downloads = dependencies.originalDownloads
        // The share sheet opens at once; the iCloud download waits for a
        // destination, in the Share modal (FS-02.06 §9).
        Task { await PhotoShareSheet.share(
                assets: assets, downloads: downloads, unreadableRAW: dependencies.unsupportedRAWIndex.assetIds
            ) }
    }

    private func deleteSelected() {
        guard let model, !selectedIds.isEmpty else { return }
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

    private var bottomChromeInset: CGFloat {
        AppTheme.Size.bottomChromeClearance
    }

    // MARK: Date picker

    static let duoInnerPickerHeight: CGFloat = 480

    private var datePickerSheet: some View {
        NavigationStack {
            VStack {
                DatePicker(
                    "Date",
                    selection: Binding(
                        get: { model?.selectedDate ?? .now },
                        set: { model?.selectedDate = $0 }
                    ),
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .padding(.horizontal)
                Spacer()
            }
            .navigationTitle("Pick a Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Today") {
                        model?.selectedDate = .now
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        isDatePickerPresented = false
                    }
                }
            }
        }
        // The graphical calendar needs ~460pt with the bar; a medium detent on
        // the Duo's 669pt inner display cut off the last week, today included.
        // A fitted height rather than `.large`, which fills the screen for one month.
        .presentationDetents(isDuoInner ? [.height(Self.duoInnerPickerHeight)] : [.medium])
        .presentationDragIndicator(.visible)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Browsing: date picker + Select. Selecting: the shared ⋯ + × items.
        // In the frame the empty browsing items go while selecting: an empty
        // item still draws its glass capsule before the selection's (R2).
        if !(isFrame && isSelecting) {
        ToolbarItem(placement: .topBarTrailing) {
            if !isSelecting {
                Button {
                    isDatePickerPresented = true
                } label: {
                    Image(systemName: "calendar")
                }
                .tint(.primary)
                .accessibilityLabel("Change date")
            }
        }
        // Select keeps its own Liquid Glass capsule, split off from the date
        // button — Photos separates them the same way.
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            if model?.photos.isEmpty == false, !isSelecting {
                SelectPhotosButton { isSelecting = true }
            }
        }
        }
        if isSelecting {
            if isFrame {
                FrameSelectionToolbar(title: dateTitle, model: selectionBarModel())
            } else {
                SelectionToolbarItems(model: selectionBarModel())
            }
        }
    }

    // MARK: Empty state

    private var emptyState: some View {
        ThemeEmptyState {
            Label("No Photos on This Day", systemImage: "calendar.badge.clock")
        } description: {
            Text("No photos were taken on \(dateTitle) in previous years.")
        } actions: {
            Button("Pick Another Date") {
                isDatePickerPresented = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}
