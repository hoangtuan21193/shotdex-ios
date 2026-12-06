import Photos
import SwiftUI

/// Route to a ShotDex album's grid. Its own type, not a `String`, so it never
/// lands on the Photos album destination (`AlbumItem.ID`).
struct ShotDexAlbumDestination: Hashable {
    let id: String
}

/// Backs a ShotDex album's grid (FS-19.05 §6): photos from any source, newest
/// capture first, loaded at once like a smart album. A Photos photo gets its
/// asset; a file or server photo has none and draws its cached thumbnail.
@MainActor
@Observable
final class ShotDexAlbumModel {
    let albumId: String
    private let store: ShotDexAlbumStore
    private let libraryQueries: LibraryQueries
    private let metadataStore: MetadataStore
    private let pipeline: IndexPipeline
    private let photoLibrary: PhotoLibraryService

    private(set) var name = ""
    private(set) var items: [LibraryGridItem] = []
    private(set) var contentGeneration = 0
    private(set) var contentRefreshGeneration = 0
    @ObservationIgnored let assetLoadSignal = GridAssetLoadSignal()
    private(set) var lastRemoval: PhotoGridRemoval?
    private(set) var isLoaded = false
    /// The album is gone (deleted elsewhere): the screen pops.
    private(set) var isMissing = false

    @ObservationIgnored private let assetCache: AsyncChunkedLookupCache<PHAsset>

    init(albumId: String, dependencies: AppDependencies) {
        self.albumId = albumId
        self.store = ShotDexAlbumStore(database: dependencies.database)
        self.libraryQueries = dependencies.libraryQueries
        self.metadataStore = dependencies.metadataStore
        self.pipeline = dependencies.indexPipeline
        self.photoLibrary = dependencies.photoLibrary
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
        assetCache.onChunkLoaded = { [weak self] in
            self?.assetLoadSignal.fire()
        }
    }

    func load() async {
        let album = (try? store.albums())?.first { $0.id == albumId }
        guard let album else {
            isMissing = true
            return
        }
        name = album.name
        let rows = (try? await store.gridItems(in: albumId)) ?? []
        isLoaded = true
        guard rows.map(\.assetId) != items.map(\.assetId) else { return }
        items = rows
        assetCache.replaceKeys(items.map(\.assetId))
        contentGeneration &+= 1
    }

    func asset(atFlatIndex index: Int) -> PHAsset? {
        assetCache.value(at: index)
    }

    func rename(to name: String) throws {
        try store.rename(albumId, to: name)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func deleteAlbum() throws {
        try store.delete(albumId)
        isMissing = true
    }

    /// Out of this album only; the photos stay in the library.
    func remove(ids: [String]) throws {
        let removed = try store.remove(photoIds: ids, from: albumId)
        drop(removed.union(ids))
    }

    private func drop(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        lastRemoval = .next(after: lastRemoval, removing: ids)
        items.removeAll { ids.contains($0.assetId) }
        assetCache.replaceKeys(items.map(\.assetId))
        contentGeneration &+= 1
    }
}

extension ShotDexAlbumModel: PhotoBrowsingSource {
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

    func loadNextPageIfNeeded(currentIndex: Int) {}

    func syncFavorite(assetId: String, isFavorite: Bool) {
        try? metadataStore.updateFavorite(assetId: assetId, isFavorite: isFavorite)
    }

    func deleteAsset(id: String) async throws {
        let assets = PhotoLibraryService.fetchAssets(ids: [id])
        guard !assets.isEmpty else { return }
        try await photoLibrary.deleteAssetsCheckingServer(assets)
        try? metadataStore.deleteAssets(ids: [id])
        drop([id])
    }

    func removeDeleted(ids: Set<String>) {
        drop(ids)
    }

    func refreshMetadataAfterDownload(assetId: String) async -> PhotoMetadata? {
        await pipeline.indexSingle(assetId: assetId)
    }
}

/// A ShotDex album (FS-19.05 §6, AC-61): the same grid as a Photos album, its
/// photos from any source. Selecting gives Remove from Album where a Photos
/// album has it; the ⋯ menu renames or deletes the album (the photos stay).
struct ShotDexAlbumScreen: View {
    let albumId: String

    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.assetActions) private var assetActions
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isInShellFrame) private var isInShellFrame
    /// The iPad frame: the selection rides the toolbar (row 22i10).
    private var isFrame: Bool { isInShellFrame }

    @State private var model: ShotDexAlbumModel?
    @State private var viewerTarget: PhotoViewerTarget?
    @State private var viewerLink = PhotoViewerLink()
    @State private var isSelecting = false
    @State private var selectedIds: [String] = []
    @State private var swipeBaseline: [String] = []
    @State private var errorMessage: String?
    @State private var isRenaming = false
    @State private var enteredName = ""
    @State private var isConfirmingDelete = false
    @State private var deletionFlow = PhotoDeletionFlow()
    /// A selection with a copy in a folder, drive or server: the copy
    /// checklist asks which copies go (FS-19.04 §1).
    @State private var sourceDeletion: DeletionTargetQueries.Request?
    @State private var isDeleting = false

    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3

    var body: some View {
        content
            .navigationTitle(isSelecting ? "" : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if !(isFrame && isSelecting) {
                        GridNavigationTitle(title: title, subtitle: isSelecting ? selectedCaption : subtitle)
                    }
                }
                if isSelecting, let selectionModel = selectionBarModel() {
                    if isFrame {
                        FrameSelectionToolbar(title: title, model: selectionModel)
                    } else {
                        SelectionToolbarItems(model: selectionModel)
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                enteredName = model?.name ?? ""
                                isRenaming = true
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                isConfirmingDelete = true
                            } label: {
                                Label("Delete Album", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .tint(.primary)
                        .accessibilityLabel(String(localized: "Album options", comment: "VoiceOver: a ShotDex album's ⋯ menu"))
                    }
                    if model?.items.isEmpty == false {
                        ToolbarItem(placement: .topBarTrailing) {
                            SelectPhotosButton { isSelecting = true }
                        }
                    }
                }
            }
            .toolbar(isSelecting ? .hidden : .automatic, for: .tabBar)
            .disablesBackSwipe(isSelecting)
            .navigationBarBackButtonHidden(isSelecting)
            .frameSelectionKeys(isFrame && isSelecting)
            .onChange(of: isSelecting) { navigation.hidesTabBar = isSelecting }
            .onChange(of: selectedIds) {
                navigation.selectionBar = isSelecting ? selectionBarModel() : nil
            }
            .onChange(of: isSelecting) {
                navigation.selectionBar = isSelecting ? selectionBarModel() : nil
            }
            .onDisappear {
                navigation.hidesTabBar = false
                if isSelecting { navigation.selectionBar = nil }
            }
            .task {
                if model == nil {
                    let newModel = ShotDexAlbumModel(albumId: albumId, dependencies: dependencies)
                    await newModel.load()
                    model = newModel
                }
                // Photos added from another screen (Add to Collection on a
                // viewer pushed from here) show on return.
                for await _ in DatabaseChangeSignal.changes(in: dependencies.database,
                                                            tables: ["shotdex_albums", "shotdex_album_members"]) {
                    guard !Task.isCancelled else { return }
                    await model?.load()
                    // A photo that left the album meanwhile leaves the selection.
                    if let shown = model.map({ Set($0.items.map(\.assetId)) }) {
                        selectedIds.removeAll { !shown.contains($0) }
                    }
                }
            }
            .onChange(of: model?.isMissing) { _, missing in
                if missing == true { dismiss() }
            }
            .photoViewerCover(item: $viewerTarget, link: viewerLink, onDismiss: reload) { target in
                if let model {
                    PhotoDetailScreen(model: model, currentIndex: target.startIndex)
                }
            }
            .alert(String(localized: "Rename Album"), isPresented: $isRenaming) {
                TextField("Name", text: $enteredName)
                Button("Cancel", role: .cancel) {}
                Button(String(localized: "Rename")) { rename() }
                    .disabled(enteredName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .alert(String(localized: "Delete “\(model?.name ?? "")”?"), isPresented: $isConfirmingDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { deleteAlbum() }
            } message: {
                Text(String(localized: "The photos stay in your library."))
            }
            .alert(
                String(localized: "Couldn't Change Album", comment: "ShotDex album: a rename, delete or remove failed"),
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .photoDeletionPrompts(deletionFlow)
            .sourceDeletion($sourceDeletion) { removed, _ in
                model?.removeDeleted(ids: removed)
                if !removed.isEmpty { withAnimation { stopSelecting() } }
            }
            .sensoryFeedback(.selection, trigger: selectedIds.count)
    }

    private var title: String { model?.name ?? "" }

    /// What sets this album apart from a Photos album, under its name.
    private var subtitle: String? {
        guard let model, model.isLoaded else { return nil }
        return String(localized: "ShotDex Album · \(model.items.count) Photos",
                      comment: "ShotDex album subtitle: the album kind and how many photos it shows")
    }

    private var selectedCaption: String {
        String(localized: "\(selectedIds.count) selected", comment: "ShotDex album subtitle while selecting")
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.isLoaded && model.items.isEmpty {
                ThemeEmptyState {
                    Label(String(localized: "No Photos", comment: "Empty ShotDex album: title"), systemImage: AddToCollectionSheet.shotDexAlbumSymbol)
                } description: {
                    Text("Select photos in the library and choose Add to Collection.",
                         comment: "Empty ShotDex album: how to fill it")
                }
            } else {
                photoGrid(model)
            }
        } else {
            ProgressView().progressTint()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 80)
        }
    }

    private func photoGrid(_ model: ShotDexAlbumModel) -> some View {
        PhotoGridCollectionView(
            photos: model.items,
            assetProvider: { index, _ in model.asset(atFlatIndex: index) },
            sectionMode: .flat,
            anchorsBottom: false,
            contentVersion: model.contentGeneration,
            contentRefreshVersion: model.contentRefreshGeneration,
            jumpToNewestToken: 0,
            columnCount: Binding(
                get: { GridDensity.clamped(storedColumns) },
                set: { storedColumns = $0 }
            ),
            isSelecting: isSelecting,
            selectedIds: selectedIds,
            bottomInset: isSelecting && !isFrame ? navigation.selectionGridInset : AppTheme.Size.bottomChromeClearance,
            photoLibrary: photoLibrary,
            onTap: { _, item in
                if isSelecting {
                    toggleSelection(of: item.assetId)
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
            onUserScroll: {},
            trailingFooterText: String(localized: "\(model.items.count) Photos", comment: "ShotDex album footer: photo count"),
            removal: model.lastRemoval,
            viewerLink: viewerLink,
            assetLoadSignal: model.assetLoadSignal
        )
        .ignoresSafeArea(edges: .bottom)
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

    private func stopSelecting() {
        isSelecting = false
        selectedIds = []
        swipeBaseline = []
    }

    private func removeSelected() {
        guard let model, !selectedIds.isEmpty else { return }
        do {
            try model.remove(ids: selectedIds)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        withAnimation { stopSelecting() }
    }

    /// Delete from the library, the way the Library's Delete does: copies
    /// outside Photos go through the copy checklist, Photos copies through
    /// the system confirm.
    private func deleteSelected() {
        guard let model, !selectedIds.isEmpty else { return }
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
        isDeleting = true
        let photoLibrary = self.photoLibrary
        deletionFlow.delete(selectedIds, gate: dependencies.photoDeletionGate, perform: { targets in
            let assets = PhotoLibraryService.fetchAssets(ids: targets)
            guard !assets.isEmpty else { return }
            try await photoLibrary.deleteAssets(assets)
            model.removeDeleted(ids: Set(targets))
        }, finished: { result in
            isDeleting = false
            switch result {
            case .success(let deleted):
                if !deleted.isEmpty { withAnimation { stopSelecting() } }
            case .failure(is CancellationError):
                break
            case .failure(let error as PHPhotosError) where error.code == .userCancelled:
                break
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        })
        if !deletionFlow.isChecking { isDeleting = false }
    }

    private func rename() {
        let name = enteredName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do { try model?.rename(to: name) } catch { errorMessage = error.localizedDescription }
    }

    private func deleteAlbum() {
        do { try model?.deleteAlbum() } catch { errorMessage = error.localizedDescription }
    }

    private func reload() {
        guard let model else { return }
        Task { await model.load() }
    }

    private func selectionBarModel() -> SelectionBarModel? {
        guard model != nil else { return nil }
        let actions = assetActions ?? dependencies.assetActions
        return SelectionBarModel(
            selectionCount: selectedIds.count,
            selectedIds: selectedIds,
            photoLibrary: photoLibrary,
            libraryQueries: dependencies.libraryQueries,
            isDeleting: isDeleting,
            onShare: { [selectedIds] in actions.share(ids: selectedIds) },
            onClose: { withAnimation { stopSelecting() } },
            onDeselect: { toggleSelection(of: $0) },
            onDeselectAll: { selectedIds = [] },
            onDelete: { deleteSelected() },
            onAddToCollection: { [selectedIds] in actions.presentAddToCollection(ids: selectedIds) },
            onRemoveFromAlbum: { removeSelected() },
            isOnToolbar: isFrame
        )
    }
}
