import Photos
import SwiftUI

/// A plain grid over a computed run of photos — the photos of one person or
/// pet, the photos in one memory.
///
/// Browsing only: tap opens the viewer, long press opens the tile menu. The
/// multi-select chrome is deliberately absent, because these lists are derived
/// and a selection made here would have no obvious home; a user who wants to
/// act on many photos has Library, Album Detail and Smart Album Detail.
struct PhotoListScreen: View {
    let title: String
    var subtitle: String?
    let assetIds: [String]
    /// The film button. Off where a video is not what the list is for —
    /// Uploaded to Server is about where copies are (FS-15.02 §8).
    var showsMakeVideo = true

    @Environment(AppDependencies.self) private var dependencies
    /// The coordinator whose sheets are attached above this screen — the
    /// window root's when pushed, the sheet's own `AssetActionScope` when shown
    /// over the viewer — never `dependencies.assetActions`.
    @Environment(\.assetActions) private var assetActions
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3

    @State private var model: PhotoListModel?
    @State private var viewerTarget: PhotoViewerTarget?
    /// Zoom from and back to the tapped tile (FS-02 §8 D5).
    @State private var viewerLink = PhotoViewerLink()
    /// Date of the photos under the top of the grid, shown under the title.
    @State private var visibleDate: String?
    @State private var quickVideoLaunch: QuickVideoLaunch?

    var body: some View {
        Group {
            if let model, !model.items.isEmpty {
                grid(model)
            } else if model?.isLoading == true || model == nil {
                ProgressView().progressTint().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                emptyState
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if showsMakeVideo, let model, !model.items.isEmpty {
                    Button {
                        makeVideo(model)
                    } label: {
                        Image(systemName: "film")
                    }
                    .tint(.primary)
                    .accessibilityLabel("Make a video from these photos")
                }
            }
            ToolbarItem(placement: .principal) {
                // The date of what is on screen once there is one; the
                // caller's own subtitle (a photo count, a trip's dates) holds
                // the spot until then.
                GridNavigationTitle(title: title, subtitle: visibleDate ?? subtitle)
            }
        }
        .task {
            if model == nil {
                model = PhotoListModel(assetIds: assetIds, dependencies: dependencies)
            }
            model?.load()
        }
        .photoViewerCover(item: $viewerTarget, link: viewerLink) { target in
            if let model {
                PhotoDetailScreen(
                    model: model,
                    currentIndex: model.index(of: target.id) ?? target.startIndex
                )
            }
        }
        .fullScreenCover(item: $quickVideoLaunch) { launch in
            QuickVideoScreen(launch: launch)
                .focusedSceneValue(\.shellIsCovered, true)
        }
    }

    /// Opens this list in Quick Video (FS-12.19), in the order it is shown.
    ///
    /// A memory or a trip is already a chosen, ordered run of photos, the hard
    /// part of making a video out of them. Quick Video plays it at once, and
    /// Edit in Studio is one tap away for anyone who wants the timeline. The
    /// generator caps the run itself, so the whole list goes in.
    private func makeVideo(_ model: PhotoListModel) {
        // The list already holds its assets; no second PhotoKit fetch on main.
        let assets = model.items.compactMap { model.assetsById[$0.assetId] }
        guard !assets.isEmpty else { return }
        // RAWs iOS can't read: asked once, before the screen opens (FS-03.04b AC-18).
        let unreadable = dependencies.unsupportedRAWIndex.assetIds
        Task { @MainActor in
            guard let kept = await UnsupportedRAWBatchPrompt.resolve(assets, unreadable: unreadable),
                  !kept.isEmpty else { return }
            quickVideoLaunch = QuickVideoLaunch(assets: kept, title: title)
        }
    }

    private func grid(_ model: PhotoListModel) -> some View {
        PhotoGridCollectionView(
            photos: model.items,
            assetProvider: { _, item in model.assetsById[item.assetId] },
            // One unbroken run; the date rides in the subtitle instead.
            sectionMode: .flat,
            anchorsBottom: false,
            contentVersion: model.contentGeneration,
            contentRefreshVersion: model.contentGeneration,
            jumpToNewestToken: 0,
            columnCount: Binding(
                get: { GridDensity.clamped(storedColumns) },
                set: { storedColumns = $0 }
            ),
            isSelecting: false,
            selectedIds: [],
            bottomInset: 0,
            photoLibrary: photoLibrary,
            onTap: { flatIndex, item in
                viewerTarget = PhotoViewerTarget(id: item.assetId, startIndex: flatIndex)
            },
            onLongPress: { _ in },
            onSwipeEvent: { _ in },
            onNearEnd: {},
            onUserScroll: {},
            onVisibleDateChange: { visibleDate = $0 },
            removal: model.lastRemoval,
            contextMenuProvider: { item in tileMenu(model, assetId: item.assetId).makeMenu() },
            viewerLink: viewerLink
        )
        .ignoresSafeArea(edges: .bottom)
    }

    private var emptyState: some View {
        ThemeEmptyState("No Photos", systemImage: "photo.on.rectangle.angled",
                        description: Text("These photos are no longer in your library."))
    }

    private func tileMenu(_ model: PhotoListModel, assetId: String) -> PhotoTileContextMenu {
        // The shared instance only when nothing hosts this screen (previews).
        let actions = assetActions ?? dependencies.assetActions
        return PhotoTileContextMenu(
            assetId: assetId,
            isVideo: model.assetsById[assetId]?.mediaType == .video,
            actions: actions,
            onShare: { actions.share(ids: [assetId]) },
            onAddToCollection: { actions.presentAddToCollection(ids: [assetId]) },
            onDuplicate: { actions.duplicate(ids: [assetId]) },
            onDelete: {
                Task { try? await model.deleteAssets(ids: [assetId]) }
            }
        )
    }
}
