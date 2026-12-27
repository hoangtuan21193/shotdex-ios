import GameController
import Photos
import SwiftUI
import UIKit

/// UIKit-backed photo grid shared by every photo grid in the app — the SwiftUI
/// lazy grid could not survive this feature set at whole-library scale
/// (100k+ items): bottom-anchoring forced a full content-height estimate
/// (long black launch, tiles not rendering until first touch) and any column
/// change invalidated the entire lazy container (pinch lag, stale offsets
/// landing past the end of content).
///
/// UICollectionView is how Photos/Metapho do it:
/// - compositional layout: content size is row math, so opening anchored to
///   the bottom is O(1) — the grid renders instantly,
/// - pinch density via `UICollectionViewTransitionLayout` +
///   `startInteractiveTransition` — cells follow the fingers, UIKit
///   interpolates frames and content offset between the two layouts,
/// - `UICollectionViewDataSourcePrefetching` + `PHCachingImageManager`
///   prewarm thumbnails before they scroll on screen.
///
/// The SwiftUI-facing contract (flat photos array, flat-index callbacks,
/// `SwipeSelectEvent`) matches the old `DensityPhotoGrid`, so the screens'
/// selection/compare/delete logic is unchanged.
struct PhotoGridCollectionView<Item: PhotoGridDisplayable>: UIViewRepresentable {
    @Environment(\.isInShellFrame) private var isInShellFrame
    /// Read by the coordinator to hand each cell its theme.
    @Environment(\.theme) var theme
    /// Photos whose every original file is on a server source get a glyph
    /// (FS-15.02 §8, meaning per FS-19.07 §8). Read from the environment so
    /// no screen has to thread it through; absent in previews.
    @Environment(ServerUploadIndex.self) private var uploadIndex: ServerUploadIndex?
    /// RAWs this iOS build can't read get a warning glyph (FS-28.04 §3).
    @Environment(UnsupportedRAWIndex.self) private var unsupportedRAWIndex: UnsupportedRAWIndex?
    /// Stars and Pick/Reject (FS-01.12 §7): glyphs in the status row, the
    /// Rejected tile dimmed. Read per cell from memory, never the database.
    @Environment(PhotoMarks.self) private var photoMarks: PhotoMarks?
    let photos: [Item]
    let assetProvider: (_ flatIndex: Int, _ item: Item) -> PHAsset?
    /// Sectioning + header contract: grid-grouped by date, one flat headerless
    /// section (non-date sorts), or screen-supplied groups.
    let sectionMode: PhotoGridSectionMode
    /// Library opens at the newest photos (bottom); albums open at the top.
    let anchorsBottom: Bool
    /// Bumped when the content is *replaced* (filter/sort/index run) —
    /// triggers reload + re-anchor. Count-only growth (album paging)
    /// reloads without re-anchoring.
    let contentVersion: Int
    /// Bumped when the same ordered list needs its visible tiles re-rendered
    /// (index run filled overlays) — reloads cells in place, never re-anchors,
    /// so the scroll position is preserved.
    let contentRefreshVersion: Int
    /// Bumped on Library-tab retap: scroll back to the newest photos.
    let jumpToNewestToken: Int
    @Binding var columnCount: Int
    let isSelecting: Bool
    let selectedIds: [String]
    /// Extra scrollable space under the grid (pre-iOS 26 floating chrome).
    let bottomInset: CGFloat
    /// Extra scrollable space above the grid, for chrome the grid scrolls
    /// *under* but must not start beneath — Library's filter-token bar. The
    /// grid ignores the vertical safe area on purpose (photos run edge to edge
    /// behind the translucent nav bar), and that also discards the inset a
    /// SwiftUI `safeAreaInset(edge: .top)` would have added, so the bar has to
    /// be handed to the collection view as a content inset instead. Default 0:
    /// the album grids carry no such bar.
    var topInset: CGFloat = 0
    /// Photos' aspect-ratio grid: tiles keep the photo's shape and each row
    /// fills the width. Off is the square grid.
    ///
    /// Read here rather than passed in by each of the five screens that host
    /// a grid: it is one preference about how a photo grid looks, and five
    /// copies of the same `@AppStorage` is five chances for one of them to
    /// miss it.
    @AppStorage(SettingsKeys.aspectRatioGrid) private var showsAspectTiles = false
    let photoLibrary: PhotoLibraryService
    let onTap: (_ flatIndex: Int, _ item: Item) -> Void
    let onLongPress: (Item) -> Void
    let onSwipeEvent: (SwipeSelectEvent) -> Void
    /// Fired when cells near the end of the array display (album paging).
    let onNearEnd: () -> Void
    /// Fired on any user-initiated scroll (Library collapses the index panel).
    let onUserScroll: () -> Void
    /// The date of whatever sits under the top of the viewport, already
    /// formatted for the current density. Nil while the grid is empty.
    ///
    /// Published by the grid rather than derived by the screen because only
    /// the grid knows which row is under the top edge, and it is what lets the
    /// date live in the title now that the grid draws no headers.
    var onVisibleDateChange: ((String?) -> Void)? = nil
    /// Optional low-emphasis text rendered as a real footer after the final
    /// photo. Nil keeps the shared album grids unchanged.
    var trailingFooterText: String? = nil
    /// Optional on-display badge lookup: a cell missing exposure or source-file
    /// fields asks for a fresh row when it becomes visible, so tiles indexed
    /// mid-run fill in lazily instead of the whole grid reloading per photo.
    /// Nil (Album Detail) disables the lookup.
    var lazyMetadataProvider: ((String) async -> (any PhotoGridDisplayable)?)? = nil
    /// The list owner's latest in-place deletion (see `PhotoGridRemoval`). Set
    /// in the same update as the pruned `photos`; the grid animates those
    /// tiles out and skips the reload that `contentVersion`/count would cause.
    var removal: PhotoGridRemoval? = nil
    /// Builds the long-press context menu for one tile, as in Photos. `nil`
    /// (or a `nil` return) leaves the tile without a menu, in which case the
    /// long press falls back to entering selection mode.
    var contextMenuProvider: ((Item) -> UIMenu?)? = nil
    /// Pull-to-refresh handler. `nil` leaves the grid without a refresh
    /// control — album grids reload from PhotoKit on their own.
    var onPullToRefresh: (() -> Void)? = nil
    /// Drives the date scrubber drawn over the grid's right edge. The grid
    /// publishes its position and the date under the top of the viewport, and
    /// registers the jump closure the scrubber calls back.
    var scrubber: PhotoGridScrubberModel? = nil
    /// The viewer this grid opens zooms out of and back into its tiles
    /// (FS-02 §8 D5).
    var viewerLink: PhotoViewerLink? = nil
    /// Fires when PhotoKit assets for some rows have been fetched, so tiles
    /// drawn without one fill in (`GridAssetLoadSignal`).
    var assetLoadSignal: GridAssetLoadSignal? = nil
    /// The iPad frame's inspector column beside the grid: 360 while it is
    /// open, 0 while it is closed; nil off the frame. The frame draws its
    /// own column counts (`GridDensity.shellColumns`, FS-21.01b §1).
    var shellInspectorWidth: CGFloat? = nil
    /// A tap with ⌘ or ⇧ held (a hardware keyboard with a pointer, FS-21.01
    /// §5). Nil leaves modified taps as plain ones.
    var onModifierTap: ((Item, ModifierTapSelection.Modifier) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UICollectionView {
        let coordinator = context.coordinator
        let collectionView = GridCollectionView(
            frame: .zero,
            collectionViewLayout: coordinator.makeLayout(density: columnCount)
        )
        // SwiftUI sizes the representable after creation, and UIKit settles the
        // safe area later still — the opening anchor re-applies until the user
        // takes over the scroll position.
        collectionView.onAnchorNeeded = { [weak coordinator] in
            coordinator?.anchorIfNeeded()
        }
        // A width change (device fold, Split View, rotation) can mean a
        // different column count for the same stored density — see
        // `Coordinator.resolvedColumns`.
        collectionView.onContentWidthWillReflow = { [weak coordinator] in
            coordinator?.captureWidthAnchor()
        }
        collectionView.onContentWidthDidReflow = { [weak coordinator] in
            coordinator?.restoreWidthAnchor(finished: false)
            // The new width may also mean a new column count, which reflows
            // the rows a second time — put the photo back once more after it.
            Task { @MainActor in
                coordinator?.reapplyLayoutIfColumnsChanged()
                coordinator?.restoreWidthAnchor(finished: true)
            }
        }
        collectionView.onContentWidthChange = { [weak coordinator] in
            // Out of the layout pass: swapping the layout from inside
            // `layoutSubviews` re-enters UIKit's own layout.
            Task { @MainActor in
                coordinator?.reapplyLayoutIfColumnsChanged()
                coordinator?.refreshScrubberAfterLayout()
            }
        }
        collectionView.backgroundColor = theme.uiColor(theme.page)
        // No keyboard focus on the tiles (the grid has no arrow-key
        // navigation; Tab moves between the bars). With a keyboard or
        // trackpad attached, UIKit otherwise treats every visible cell as a
        // focus candidate and, on each focus update — a timer that fires
        // over and over while the grid scrolls or reloads — walks every
        // cell and every subview of it and checks them for occlusion. That
        // was 45% of the main thread on an iPad with a keyboard: second-long
        // stalls on tab switches and taps (trace 2026-11-14).
        collectionView.allowsFocus = false
        // A bottom-anchored grid has the newest photos at the END, so the
        // system's "scroll to top" (status-bar tap, and re-tapping the
        // selected tab) would send the user to the OLDEST photo — the
        // opposite of what both gestures mean here. Library handles the tab
        // re-tap itself, via `jumpToNewestToken`.
        collectionView.scrollsToTop = !anchorsBottom
        collectionView.contentInset.bottom = bottomInset
        collectionView.contentInset.top = topInset
        collectionView.dataSource = coordinator
        collectionView.delegate = coordinator
        collectionView.prefetchDataSource = coordinator
        collectionView.dragDelegate = coordinator
        collectionView.dragInteractionEnabled = true
        collectionView.register(PhotoGridCell.self, forCellWithReuseIdentifier: PhotoGridCell.reuseId)
        collectionView.register(
            UICollectionViewCell.self,
            forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: Coordinator.headerReuseId
        )
        collectionView.register(
            UICollectionViewCell.self,
            forSupplementaryViewOfKind: UICollectionView.elementKindSectionFooter,
            withReuseIdentifier: Coordinator.footerReuseId
        )
        coordinator.collectionView = collectionView
        if onPullToRefresh != nil {
            let refresh = UIRefreshControl()
            refresh.addTarget(
                coordinator,
                action: #selector(Coordinator.handlePullToRefresh(_:)),
                for: .valueChanged
            )
            collectionView.refreshControl = refresh
        }
        coordinator.installGestures(on: collectionView)
        scrubber?.scrollTo = { [weak coordinator] fraction in
            coordinator?.scrollToFraction(fraction)
        }
        coordinator.apply(self, isInitial: true)
        return collectionView
    }

    func updateUIView(_ collectionView: UICollectionView, context: Context) {
        collectionView.backgroundColor = theme.uiColor(theme.page)
        // In the iPad frame the toolbar is solid and carries the page title:
        // under the soft fade a day row's words read through that title
        // (Darkroom 18e shot), so every frame grid takes the hard edge.
        if #available(iOS 26.0, *) {
            let edge: UIScrollEdgeEffect.Style = isInShellFrame ? .hard : .automatic
            if collectionView.topEdgeEffect.style != edge {
                collectionView.topEdgeEffect.style = edge
            }
        }
        // Re-apply on change: the bottom inset grows in select mode (to clear
        // the full-width selection bar) and shrinks back on exit.
        if collectionView.contentInset.bottom != bottomInset {
            collectionView.contentInset.bottom = bottomInset
        }
        // Grows when a filter token appears and drops back to zero when the
        // last one is cleared.
        if collectionView.contentInset.top != topInset {
            let wasAtTop = collectionView.contentOffset.y
                <= -collectionView.adjustedContentInset.top + 1
            collectionView.contentInset.top = topInset
            // A grid already parked at the top must stay there; without this it
            // keeps its old offset and the first row hides under the new bar.
            if wasAtTop {
                collectionView.contentOffset.y = -collectionView.adjustedContentInset.top
            }
        }
        // On a server source now, not "was uploaded once" (FS-19.07 §8).
        let uploadsChanged = context.coordinator.updateUploaded(
            uploadIndex?.presentIds ?? [], version: uploadIndex?.presentVersion ?? 0
        )
        let unsupportedChanged = context.coordinator.updateUnsupportedRAW(
            unsupportedRAWIndex?.assetIds ?? [], version: unsupportedRAWIndex?.version ?? 0
        )
        let marksChanged = context.coordinator.updateMarks(photoMarks, version: photoMarks?.version ?? 0)
        context.coordinator.apply(self, isInitial: false)
        context.coordinator.registerViewerLink()
        context.coordinator.registerAssetLoadSignal()
        if uploadsChanged || unsupportedChanged || marksChanged { context.coordinator.refreshVisibleCells() }
    }

    static func dismantleUIView(_ uiView: UICollectionView, coordinator: Coordinator) {
        coordinator.cancelHighlightPreheat()
    }

    // MARK: Coordinator

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource,
        UICollectionViewDelegate, UICollectionViewDataSourcePrefetching,
        UICollectionViewDragDelegate, UIGestureRecognizerDelegate {

        static var headerReuseId: String { "PhotoGridHeader" }
        static var footerReuseId: String { "PhotoGridFooter" }

        var parent: PhotoGridCollectionView
        weak var collectionView: UICollectionView?

        /// Sections currently driving the layout/data source, header text
        /// already resolved. One titleless full-range section when flat.
        private var sections: [ResolvedSection] = []
        /// Last screen-supplied sections, so a section-only change is detected
        /// without the screen having to bump `contentVersion`.
        private var appliedCustomSections: [PhotoGridCustomSection] = []

        /// A section as the data source sees it. `title == nil` means the
        /// section draws no header.
        private struct ResolvedSection: Equatable {
            let range: Range<Int>
            let title: String?
            /// The frame's day row: the place and the count (`dayHeaders`).
            var detail: String? = nil
            var count: String? = nil
        }
        private var appliedContentVersion: Int?
        private var appliedContentRefreshVersion: Int?
        private var appliedTrailingFooterText: String?
        /// List owners bump `contentVersion` for same-count identity/order
        /// changes. Album paging uses a stable version but changes count, so the
        /// coordinator only needs this scalar — never an O(n) id snapshot.
        private var appliedPhotoCount = 0
        private var appliedColumns = 0
        private var appliedJumpToken: Int?
        private var appliedRemovalToken: Int?
        private var appliedSelecting = false
        /// Membership snapshot for O(1) cell configuration. Selection order is
        /// owned by the screen/selection bar; the grid only needs membership.
        private var appliedSelectedIds: Set<String> = []
        /// Local-only, screen-sized detail rendition for the tile under the
        /// user's finger, warmed on highlight so the viewer's first frame is not
        /// an enlarged grid thumbnail. Only that one tile: preheating every
        /// visible cell queued up to 18 full-screen decodes on the image manager
        /// that also serves the thumbnails, and the sharp grid renditions sat
        /// behind them — the grid stayed soft for seconds after each scroll.
        private var highlightPreheat: (asset: PHAsset, requestId: PHImageRequestID)?

        // Pinch-zoom state (see `PhotoGridLayout` for the mechanic)
        /// True from the first pinch movement until the release animation has
        /// committed a column count. Layout swaps and animated removals wait.
        private(set) var isZooming = false
        /// Column count (resolved, as drawn) when the fingers went down; the
        /// live count is this divided by the recognizer's scale.
        private var zoomStartColumns: CGFloat = 0
        /// The live fractional column count.
        private var zoomColumns: CGFloat = 0
        /// The photo pinned under the pinch centroid, and where inside it the
        /// centroid sits (unit coordinates), so it stays under the fingers as
        /// its frame grows and shrinks.
        private var zoomAnchorFlatIndex: Int?
        private var zoomAnchorUnitPoint = CGPoint(x: 0.5, y: 0.5)
        /// Where the anchor point must appear, in the collection view's
        /// bounds (screen) coordinates. Follows the centroid while the fingers
        /// are down — panning while zooming — and stays put for the settle.
        private var zoomScreenPoint = CGPoint.zero
        private var zoomSettleDriver: GridDisplayLinkDriver?
        private var zoomSettleTarget: (columns: Int, density: Int)?
        private var zoomSettleLastTime: CFTimeInterval = 0

        // Swipe-select state
        private var swipeActivation = SwipeSelection.Activation.undecided
        /// Frozen once per gesture. Recomputing from the live selection would
        /// flip select→deselect after the first callback and make badges blink.
        private var shouldSelectOnSwipe: Bool?
        private var swipeStartFlatIndex: Int?
        private var swipeLastFlatIndex: Int?
        /// Physical finger location in the window. Converted back into the
        /// collection's moving content coordinates on every auto-scroll frame.
        private var swipeWindowLocation: CGPoint?
        private var swipeAutoScrollDriver: GridDisplayLinkDriver?
        /// True while the long press that *entered* selection mode is still
        /// down and driving the range itself (see handleLongPress).
        private var isLongPressDragActive = false

        /// Settings display toggles, read once per change instead of five
        /// UserDefaults lookups per cell per (re)configure. Refreshing on the
        /// defaults notification also makes Settings toggles apply live.
        private var displayOptions = GridMetadataDisplayOptions.load()
        private var defaultsObserver: NSObjectProtocol?
        private var pictureObserver: NSObjectProtocol?

        init(_ parent: PhotoGridCollectionView) {
            self.parent = parent
            super.init()
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let fresh = GridMetadataDisplayOptions.load()
                    guard fresh != self.displayOptions else { return }
                    self.displayOptions = fresh
                    if let collectionView = self.collectionView {
                        self.reconfigureVisibleCells(collectionView)
                    }
                }
            }
            // A turned photo has another shape: one-up and aspect rows are laid out again.
            pictureObserver = NotificationCenter.default.addObserver(
                forName: .photoPictureChanged, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let layout = self?.collectionView?.collectionViewLayout as? PhotoGridLayout,
                          layout.columns == 1 || layout.showsAspectTiles else { return }
                    layout.invalidateGeometry()
                }
            }
        }

        deinit {
            // Swift treats deinit as nonisolated even on an @MainActor UIKit
            // coordinator. UIViewRepresentable creates/destroys this object on
            // the main actor, so assert that isolation for display-link cleanup
            // instead of leaking an interrupted auto-scroll driver.
            MainActor.assumeIsolated {
                swipeAutoScrollDriver?.invalidate()
            }
            if let defaultsObserver {
                NotificationCenter.default.removeObserver(defaultsObserver)
            }
            if let pictureObserver { NotificationCenter.default.removeObserver(pictureObserver) }
        }

        // MARK: Input diffing

        func apply(_ newParent: PhotoGridCollectionView, isInitial: Bool) {
            guard let collectionView else {
                parent = newParent
                return
            }

            // An in-place deletion animates the tiles out and leaves the
            // scroll position alone. It consumes the version/count/section
            // change that came with it, so the reload branch below sees a
            // settled grid. Anything the note does not account for falls
            // through to that branch.
            if let removal = newParent.removal, removal.token != appliedRemovalToken {
                appliedRemovalToken = removal.token
                if !isInitial, applyRemoval(removal, newParent: newParent, in: collectionView) {
                    appliedContentVersion = newParent.contentVersion
                    appliedPhotoCount = newParent.photos.count
                    appliedCustomSections = newParent.sectionMode.customSections
                }
            }

            let contentReplaced = newParent.contentVersion != appliedContentVersion
            // A replacement while the user is reading mid-grid (a photo imported
            // or deleted elsewhere) must not teleport them to the anchor end —
            // keep the tile they were looking at. Captured before `parent` and
            // the sections are swapped, so ids and frames are the on-screen ones.
            // The same for a change of sections alone: the iPad frame's day
            // rows land a beat after their photos, and 48pt rows inserted
            // above a fixed offset would carry the reader away (R1 review).
            let sectionsWillChange = newParent.sectionMode.customSections != appliedCustomSections
            let preservedScroll = (contentReplaced || sectionsWillChange) && !isInitial
                ? preservableScroll(collectionView)
                : nil

            parent = newParent
            let previousSelectedIds = appliedSelectedIds
            let newSelectedIds = Set(newParent.selectedIds)
            appliedSelectedIds = newSelectedIds
            // List owners make same-count identity/order changes explicit via
            // contentVersion; album paging/deletion changes count. This avoids
            // materializing every asset id on all SwiftUI update paths.
            let listChanged = newParent.photos.count != appliedPhotoCount
            let columnsChanged = newParent.columnCount != appliedColumns

            if columnsChanged, !isInitial, !isZooming {
                // External column change (other screen persisted a new
                // density) — swap without animation, cache is stale.
                parent.photoLibrary.stopCachingAllThumbnails()
                gridLayout?.setColumns(resolvedColumns(newParent.columnCount))
                collectionView.layoutIfNeeded()
                // New cell sizes: re-request so a 1-column swap gets tall,
                // aspect-correct renditions rather than stale square ones.
                reconfigureVisibleCells(collectionView)
            }
            appliedColumns = newParent.columnCount
            // ⌘/⇧-taps only where the screen takes them (the iPad frame).
            if let grid = collectionView as? GridCollectionView {
                grid.tracksModifierKeys = newParent.onModifierTap != nil
            }
            // The frame's inspector opened or closed: its own pair of column
            // counts. The column changes the grid's width too, and the two
            // land in either order: re-resolve after this update and again
            // when the width settles (`onContentWidthChange`), so the last
            // resolve sees both. Measured: the width alone left 5 columns
            // beside an inspector opened by a selection.
            if newParent.shellInspectorWidth != appliedShellInspectorWidth {
                appliedShellInspectorWidth = newParent.shellInspectorWidth
                if !isInitial {
                    Task { @MainActor [weak self] in self?.reapplyLayoutIfColumnsChanged() }
                }
            }

            let refreshed = appliedContentRefreshVersion != nil
                && newParent.contentRefreshVersion != appliedContentRefreshVersion
            // Screen-supplied sections can change while the photo count and
            // contentVersion stay put (a delete that empties one year). One
            // entry per group, so comparing them per update is cheap.
            let newCustomSections = newParent.sectionMode.customSections
            let sectionsChanged = newCustomSections != appliedCustomSections
            let footerChanged = newParent.trailingFooterText != appliedTrailingFooterText
            appliedCustomSections = newCustomSections
            // Re-anchoring stays gated on `contentReplaced` — a section-only
            // change must reload in place, not jump the scroll position.
            if contentReplaced || listChanged || sectionsChanged || footerChanged || isInitial {
                rebuildSections()
                collectionView.reloadData()
                if contentReplaced || isInitial {
                    collectionView.layoutIfNeeded()
                    let restored = preservedScroll
                        .map { restoreScroll($0, in: collectionView) } ?? false
                    if !restored { anchor(collectionView) }
                } else if sectionsChanged {
                    // Same photos, new section rows: keep the tile in view,
                    // or stay at the anchored end where the reader was.
                    collectionView.layoutIfNeeded()
                    let restored = preservedScroll
                        .map { restoreScroll($0, in: collectionView) } ?? false
                    if !restored, preservedScroll == nil { anchor(collectionView) }
                }
                appliedContentVersion = newParent.contentVersion
                appliedPhotoCount = newParent.photos.count
            } else if refreshed {
                // Same list, overlays changed — re-render visible tiles in
                // place. No reloadData/anchor, so the scroll spot is kept.
                reconfigureVisibleCells(collectionView)
            }
            if gridLayout?.showsAspectTiles != newParent.showsAspectTiles {
                gridLayout?.showsAspectTiles = newParent.showsAspectTiles
                // Cells ask for a rendition shaped like their frame, so the
                // switch is not just a relayout.
                collectionView.layoutIfNeeded()
                reconfigureVisibleCells(collectionView)
            }
            appliedContentRefreshVersion = newParent.contentRefreshVersion
            appliedTrailingFooterText = newParent.trailingFooterText
            if footerChanged {
                syncLayoutMetrics()
                refreshVisibleFooter(in: collectionView)
            }

            if let token = appliedJumpToken, token != newParent.jumpToNewestToken {
                // Re-tapping the tab: go to the newest photos. The content
                // size must be current first — a pending invalidation would
                // otherwise place the jump against the previous frame's
                // height and land short of the end.
                collectionView.layoutIfNeeded()
                anchor(collectionView)
            }
            appliedJumpToken = newParent.jumpToNewestToken

            let selectionModeChanged = newParent.isSelecting != appliedSelecting
            let changedSelectionIds = previousSelectedIds.symmetricDifference(newSelectedIds)
            if selectionModeChanged || !changedSelectionIds.isEmpty {
                appliedSelecting = newParent.isSelecting
                updateVisibleSelection(
                    collectionView,
                    changedIds: selectionModeChanged ? nil : changedSelectionIds
                )
            }
            // Pinch remains available in selection mode. It uses two touches
            // while swipe-select is capped at one, so selected ids can stay
            // intact while the user changes density.
            pinchRecognizer?.isEnabled = true
            swipeRecognizer?.isEnabled = newParent.isSelecting
            // With a context menu installed, a press that is *not* already in
            // selection mode belongs to UIKit's own menu interaction — two
            // long presses on the same view would otherwise fight. Once
            // selecting, the press goes back to driving the range drag.
            longPressRecognizer?.isEnabled =
                newParent.contextMenuProvider == nil || newParent.isSelecting
            if !newParent.isSelecting, swipeActivation == .select {
                finishActiveSwipeSelection()
            }
        }

        /// Called by `GridCollectionView` on every layout/inset change until the
        /// user first touches the grid: the anchor computed in `makeUIView` ran
        /// against a zero frame and a zero safe area, so it needs re-applying as
        /// the real bounds and insets arrive.
        func anchorIfNeeded() {
            guard let collectionView else { return }
            collectionView.layoutIfNeeded()
            anchor(collectionView)
        }

        /// The user owns the scroll position from their first touch on. Stops
        /// the opening anchor from re-firing on a later inset change — entering
        /// selection mode grows the bottom inset, which would otherwise yank a
        /// user reading mid-grid down to the newest photos.
        private func endAnchorTracking() {
            (collectionView as? GridCollectionView)?.needsAnchor = false
        }

        private func anchor(_ collectionView: UICollectionView) {
            let target: CGFloat
            if parent.anchorsBottom {
                let bottom = collectionView.collectionViewLayout.collectionViewContentSize.height
                    - collectionView.bounds.height + collectionView.adjustedContentInset.bottom
                target = max(bottom, -collectionView.adjustedContentInset.top)
            } else {
                target = -collectionView.adjustedContentInset.top
            }
            // Only move when it actually differs: `setContentOffset` triggers
            // another layout pass, which asks for the anchor again while
            // `needsAnchor` is still set — this is what breaks the loop.
            guard abs(collectionView.contentOffset.y - target) > 0.5 else { return }
            collectionView.setContentOffset(CGPoint(x: 0, y: target), animated: false)
        }

        /// The photo at the top of the viewport, so a rotation, fold or Split
        /// View resize keeps the user on it instead of on whatever now sits at
        /// the old point offset.
        private struct WidthAnchor {
            /// An id, not an index: a reload between the last scroll and the
            /// rotation may have shifted the list.
            let assetId: String
            /// How far down the tile the viewport top was, as a fraction of
            /// the tile's height — the tile changes size with the width.
            let fractionDown: CGFloat
            /// Parked at the end the grid anchors to (newest photos for the
            /// Library): stays at that end rather than on a tile.
            let isAtEnd: Bool
        }
        /// Where the user last was while the width was settled. Recorded on
        /// every scroll rather than at the moment the width changes, because
        /// by then it is too late: UIKit sets the new bounds first, and a grid
        /// whose content just got shorter than the old offset has its offset
        /// clamped before any layout callback runs.
        private var settledAnchor: WidthAnchor?
        /// `settledAnchor` frozen for the length of one width change, so the
        /// scroll events the reflow itself causes do not overwrite it.
        private var reflowAnchor: WidthAnchor?

        /// Called from `scrollViewDidScroll`. Skipped mid-change (the bounds
        /// are already the new width while the frames are still the old one)
        /// and mid-pinch (the zoom keeps its own anchor).
        func recordScrollAnchor() {
            guard reflowAnchor == nil, !isZooming,
                  let collectionView = collectionView as? GridCollectionView,
                  collectionView.isWidthSettled, !collectionView.needsAnchor,
                  collectionView.bounds.height > 0
            else { return }
            let inset = collectionView.adjustedContentInset
            let offsetY = collectionView.contentOffset.y
            let isAtEnd: Bool
            if parent.anchorsBottom {
                let bottom = collectionView.collectionViewLayout.collectionViewContentSize.height
                    - collectionView.bounds.height + inset.bottom
                isAtEnd = bottom - offsetY <= 1
            } else {
                isAtEnd = offsetY + inset.top <= 1
            }
            let viewportTop = offsetY + inset.top
            // Asked of the layout, not `indexPathsForVisibleItems`: inside a
            // `setContentOffset` the visible cells are still the ones from
            // before the jump, and the topmost of those can be a screen away.
            let viewport = CGRect(
                x: 0, y: viewportTop,
                width: collectionView.bounds.width, height: collectionView.bounds.height
            )
            var best: (flatIndex: Int, frame: CGRect)?
            for attributes in collectionView.collectionViewLayout
                .layoutAttributesForElements(in: viewport) ?? []
            where attributes.representedElementCategory == .cell
                && attributes.frame.maxY > viewportTop {
                guard let flat = flatIndex(for: attributes.indexPath) else { continue }
                if best == nil || flat < best!.flatIndex { best = (flat, attributes.frame) }
            }
            guard let best else { return }
            let fraction = best.frame.height > 0
                ? (viewportTop - best.frame.minY) / best.frame.height : 0
            settledAnchor = WidthAnchor(
                assetId: parent.photos[best.flatIndex].assetId,
                fractionDown: min(max(fraction, -1), 1),
                isAtEnd: isAtEnd
            )
        }

        /// Called just before the layout reflows for a new width.
        func captureWidthAnchor() {
            guard reflowAnchor == nil,
                  (collectionView as? GridCollectionView)?.needsAnchor != true
            else { return }
            reflowAnchor = settledAnchor
        }

        /// Puts the recorded photo back at the top of the viewport after the
        /// reflow. `finished` ends the change once the column count has been
        /// re-resolved, which is the last reflow a width change causes.
        func restoreWidthAnchor(finished: Bool) {
            guard let saved = reflowAnchor, let collectionView else { return }
            defer {
                if finished {
                    reflowAnchor = nil
                    recordScrollAnchor()
                }
            }
            guard !isZooming else { return }
            if saved.isAtEnd {
                anchor(collectionView)
                return
            }
            guard let flat = parent.photos.firstIndex(where: { $0.assetId == saved.assetId }),
                  let indexPath = indexPath(forFlatIndex: flat),
                  let frame = collectionView.collectionViewLayout
                    .layoutAttributesForItem(at: indexPath)?.frame
            else { return }
            let inset = collectionView.adjustedContentInset
            let minimum = -inset.top
            let maximum = max(
                minimum,
                collectionView.collectionViewLayout.collectionViewContentSize.height
                    - collectionView.bounds.height + inset.bottom
            )
            let target = frame.minY + saved.fractionDown * frame.height - inset.top
            let offset = min(max(target, minimum), maximum)
            guard abs(collectionView.contentOffset.y - offset) > 0.5 else { return }
            collectionView.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        }

        /// A scroll position expressed as visible photo ids plus each tile's
        /// offset relative to the top of the viewport, so it survives a
        /// `reloadData` even when the list shifted (photos added or removed at
        /// either end) or the tile the user was looking at is itself gone.
        private struct PreservedScroll {
            struct Anchor {
                let assetId: String
                let offsetFromTileTop: CGFloat
            }
            /// Visible tiles top to bottom; the first one still in the list wins.
            let anchors: [Anchor]
            /// Flat index of the topmost visible tile. When every visible tile
            /// was deleted, the grid lands on whatever now occupies that spot
            /// instead of teleporting to the anchor end.
            let fallbackFlatIndex: Int
        }

        /// The spot to restore after a content replacement, or nil when the grid
        /// should re-anchor instead: nothing visible to key off, or the user was
        /// already parked at the end the grid anchors to — that's where newly
        /// added photos land, and staying there is what they expect.
        private func preservableScroll(_ collectionView: UICollectionView) -> PreservedScroll? {
            guard !isAtAnchorEnd(collectionView) else { return nil }
            let layout = collectionView.collectionViewLayout
            var anchors: [PreservedScroll.Anchor] = []
            var fallbackFlatIndex: Int?
            for indexPath in collectionView.indexPathsForVisibleItems.sorted() {
                guard let flatIndex = flatIndex(for: indexPath),
                      let frame = layout.layoutAttributesForItem(at: indexPath)?.frame
                else { continue }
                if fallbackFlatIndex == nil { fallbackFlatIndex = flatIndex }
                anchors.append(PreservedScroll.Anchor(
                    assetId: parent.photos[flatIndex].assetId,
                    offsetFromTileTop: collectionView.contentOffset.y - frame.minY
                ))
            }
            guard let fallbackFlatIndex else { return nil }
            return PreservedScroll(anchors: anchors, fallbackFlatIndex: fallbackFlatIndex)
        }

        /// False only when the new list is empty — every other case lands on
        /// a surviving visible tile, or on the tile now sitting where the
        /// topmost deleted one was.
        private func restoreScroll(
            _ preserved: PreservedScroll, in collectionView: UICollectionView
        ) -> Bool {
            guard !parent.photos.isEmpty else { return false }
            var indexById: [String: Int] = [:]
            for (index, photo) in parent.photos.enumerated() where indexById[photo.assetId] == nil {
                indexById[photo.assetId] = index
            }
            let target: (flatIndex: Int, offsetFromTileTop: CGFloat)
            if let survivor = preserved.anchors.lazy
                .compactMap({ anchor in indexById[anchor.assetId].map { ($0, anchor.offsetFromTileTop) } })
                .first {
                target = survivor
            } else {
                target = (
                    min(preserved.fallbackFlatIndex, parent.photos.count - 1),
                    preserved.anchors.first?.offsetFromTileTop ?? 0
                )
            }
            guard let indexPath = indexPath(forFlatIndex: target.flatIndex),
                  let frame = collectionView.collectionViewLayout
                    .layoutAttributesForItem(at: indexPath)?.frame
            else { return false }
            let minimum = -collectionView.adjustedContentInset.top
            let maximum = max(
                minimum,
                collectionView.collectionViewLayout.collectionViewContentSize.height
                    - collectionView.bounds.height + collectionView.adjustedContentInset.bottom
            )
            let offset = min(max(frame.minY + target.offsetFromTileTop, minimum), maximum)
            collectionView.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            return true
        }

        /// Parked at the end the grid anchors to. Bottom-anchored (Library):
        /// within one screen height of the bottom, where new photos land, so
        /// staying "at the newest" means following them. Top-anchored (albums,
        /// On This Day): only when actually at the top — these lists are short,
        /// so "within a screen of the top" was nearly always true and every
        /// reload snapped a user who had scrolled a few rows back to the start.
        private func isAtAnchorEnd(_ collectionView: UICollectionView) -> Bool {
            let height = collectionView.bounds.height
            guard height > 0 else { return true }
            guard parent.anchorsBottom else {
                return collectionView.contentOffset.y
                    + collectionView.adjustedContentInset.top <= 1
            }
            let bottom = collectionView.collectionViewLayout.collectionViewContentSize.height
                - height + collectionView.adjustedContentInset.bottom
            return bottom - collectionView.contentOffset.y <= height
        }

        /// Uploaded asset ids, and the index version they came from — the
        /// version is what is compared, so a 55k set is never diffed.
        private(set) var uploadedAssetIds: Set<String> = []
        private var uploadedVersion = -1

        /// Returns whether the set changed since the last update.
        func updateUploaded(_ ids: Set<String>, version: Int) -> Bool {
            guard version != uploadedVersion else { return false }
            let isFirst = uploadedVersion == -1
            uploadedVersion = version
            uploadedAssetIds = ids
            // The first read can already hold ids if the index loaded before
            // this grid appeared; the cells configured in makeUIView lack them.
            return !(isFirst && ids.isEmpty)
        }

        /// RAWs the decoder can't read, by the same version rule.
        private(set) var unsupportedRAWAssetIds: Set<String> = []
        private var unsupportedRAWVersion = -1

        func updateUnsupportedRAW(_ ids: Set<String>, version: Int) -> Bool {
            guard version != unsupportedRAWVersion else { return false }
            let isFirst = unsupportedRAWVersion == -1
            unsupportedRAWVersion = version
            unsupportedRAWAssetIds = ids
            return !(isFirst && ids.isEmpty)
        }

        /// Marks are read per cell from `PhotoMarks`; only the version is kept
        /// here, by the same rule as the two sets above.
        private(set) var photoMarks: PhotoMarks?
        private var marksVersion = -1

        func updateMarks(_ marks: PhotoMarks?, version: Int) -> Bool {
            photoMarks = marks
            guard version != marksVersion else { return false }
            let isFirst = marksVersion == -1
            marksVersion = version
            return !isFirst
        }

        func refreshVisibleCells() {
            guard let collectionView else { return }
            reconfigureVisibleCells(collectionView)
        }

        private func reconfigureVisibleCells(_ collectionView: UICollectionView) {
            for indexPath in collectionView.indexPathsForVisibleItems {
                guard let cell = collectionView.cellForItem(at: indexPath) as? PhotoGridCell,
                      let flatIndex = flatIndex(for: indexPath)
                else { continue }
                configure(cell, at: flatIndex)
            }
        }

        /// Updates only checkmark/border state. Re-running full `configure`
        /// during every swipe step cancels badge work and rewrites image-view
        /// state for all visible cells, which presents as thumbnail flicker.
        private func updateVisibleSelection(
            _ collectionView: UICollectionView,
            changedIds: Set<String>?
        ) {
            for indexPath in collectionView.indexPathsForVisibleItems {
                guard let cell = collectionView.cellForItem(at: indexPath) as? PhotoGridCell,
                      let flatIndex = flatIndex(for: indexPath)
                else { continue }
                let assetId = parent.photos[flatIndex].assetId
                guard changedIds?.contains(assetId) ?? true else { continue }
                cell.updateSelection(
                    isSelecting: parent.isSelecting,
                    isSelected: appliedSelectedIds.contains(assetId)
                )
            }
        }

        // MARK: Sections

        /// Recomputes the scrubber's state after a layout pass. `scrollViewDidScroll`
        /// alone is not enough: a freshly laid-out grid has never scrolled, so the
        /// handle would stay untouchable until the user scrolled by hand first.
        /// Jumps the grid to `fraction` of its scrollable span, for the date
        /// scrubber. Ends anchor tracking first: the Library opens pinned to the
        /// newest photos and re-applies that anchor until the user takes over, so
        /// without this the grid snaps straight back to the bottom.
        func scrollToFraction(_ fraction: Double) {
            guard let collectionView else { return }
            endAnchorTracking()
            let span = collectionView.contentSize.height
                - collectionView.bounds.height
                + collectionView.adjustedContentInset.top
                + collectionView.adjustedContentInset.bottom
            guard span > 0 else { return }
            let y = -collectionView.adjustedContentInset.top + span * fraction
            collectionView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        }

        func refreshScrubberAfterLayout() {
            // The visible date too: a grid without a scrubber (an album) would
            // otherwise publish its first date only once the user scrolls.
            guard parent.scrubber != nil || parent.onVisibleDateChange != nil else { return }
            // Out of the current layout pass: content size is only final once
            // UIKit has finished laying the sections out.
            Task { @MainActor [weak self] in
                guard let self, let collectionView = self.collectionView else { return }
                self.updateScrubber(collectionView)
                self.publishVisibleDate(collectionView)
            }
        }

        private func rebuildSections() {
            sections = Self.resolvedSections(
                for: parent, density: parent.columnCount
            )
            syncLayoutMetrics()
            refreshScrubberAfterLayout()
        }

        /// The layout's own copy of the section shape and footer — set here
        /// rather than queried through a delegate so its frames stay pure
        /// arithmetic (no per-item callbacks during a zoom frame).
        private func syncLayoutMetrics() {
            guard let gridLayout else { return }
            // The mode can change under one layout (a sort that is no
            // longer by date drops the frame's day rows).
            gridLayout.pinsHeaders = parent.sectionMode.pinsHeaders
            gridLayout.headerHeight = parent.sectionMode.headerHeight
            gridLayout.sections = sections.map {
                PhotoGridLayoutSection(
                    itemCount: $0.range.count,
                    hasHeader: !($0.title ?? "").isEmpty
                )
            }
            let footerText = parent.trailingFooterText ?? ""
            gridLayout.footerHeight = footerText.isEmpty ? 0 : 48
            gridLayout.invalidateGeometry()
        }

        private var gridLayout: PhotoGridLayout? {
            collectionView?.collectionViewLayout as? PhotoGridLayout
        }

        /// `density` is the stored column count, not the drawn one: a wide
        /// screen draws more columns than it was pinched to, and that must not
        /// silently regroup the photos by year.
        private static func resolvedSections(
            for parent: PhotoGridCollectionView, density: Int
        ) -> [ResolvedSection] {
            guard !parent.photos.isEmpty else { return [] }
            switch parent.sectionMode {
            case .flat:
                return [ResolvedSection(range: 0..<parent.photos.count, title: nil)]
            case .dates:
                let granularity = GridDensity.granularity(forColumns: density)
                return PhotoGridSectionBuilder.sections(
                    creationDates: parent.photos.map(\.creationDateValue),
                    granularity: granularity
                ).map {
                    ResolvedSection(
                        range: $0.range,
                        title: dateTitle(for: $0.kind, granularity: granularity)
                    )
                }
            case .custom(let supplied), .dayHeaders(let supplied):
                // The screen's sections and its photos arrive in the same
                // SwiftUI update, but clamp anyway: a momentarily stale pair
                // must degrade to fewer tiles, never to an item count that
                // indexes past the array.
                return supplied.compactMap { section in
                    let upper = min(section.range.upperBound, parent.photos.count)
                    guard section.range.lowerBound < upper else { return nil }
                    return ResolvedSection(
                        range: section.range.lowerBound..<upper, title: section.title,
                        detail: section.detail, count: section.count
                    )
                }
            }
        }

        // MARK: In-place removal

        /// Animates `removal.assetIds` out of the grid when the new list is
        /// verifiably the old one minus those ids. Every check that fails
        /// returns false with nothing touched, and the caller reloads instead:
        /// a list that emptied, a pinch mid-transition, a note whose ids or
        /// order do not match the arrays, or a section shape UIKit could not
        /// be told about as pure deletions (a surviving section whose title or
        /// remaining count is not what the old one predicts).
        private func applyRemoval(
            _ removal: PhotoGridRemoval,
            newParent: PhotoGridCollectionView,
            in collectionView: UICollectionView
        ) -> Bool {
            let oldPhotos = parent.photos
            let newPhotos = newParent.photos
            guard !newPhotos.isEmpty, !isZooming else { return false }

            // Old flat indices of the removed tiles, and the order check: the
            // survivors must be the new list, in the same order.
            var removedFlatIndices: [Int] = []
            var survivorIndex = 0
            for (flatIndex, photo) in oldPhotos.enumerated() {
                if removal.assetIds.contains(photo.assetId) {
                    removedFlatIndices.append(flatIndex)
                } else {
                    guard survivorIndex < newPhotos.count,
                          newPhotos[survivorIndex].assetId == photo.assetId
                    else { return false }
                    survivorIndex += 1
                }
            }
            guard !removedFlatIndices.isEmpty, survivorIndex == newPhotos.count else { return false }

            let oldSections = sections
            var removedPerSection = [Int](repeating: 0, count: oldSections.count)
            var removedIndexPaths: [IndexPath] = []
            for flatIndex in removedFlatIndices {
                guard let indexPath = indexPath(forFlatIndex: flatIndex) else { return false }
                removedPerSection[indexPath.section] += 1
                removedIndexPaths.append(indexPath)
            }
            var emptiedSections = IndexSet()
            for (section, resolved) in oldSections.enumerated()
            where removedPerSection[section] == resolved.range.count {
                emptiedSections.insert(section)
            }
            // UIKit rejects item deletions inside a section that is itself
            // being deleted.
            removedIndexPaths.removeAll { emptiedSections.contains($0.section) }

            let newSections = Self.resolvedSections(
                for: newParent, density: newParent.columnCount
            )
            guard newSections.count == oldSections.count - emptiedSections.count else { return false }
            var newSection = 0
            for (section, resolved) in oldSections.enumerated() where !emptiedSections.contains(section) {
                guard newSections[newSection].range.count == resolved.range.count - removedPerSection[section],
                      newSections[newSection].title == resolved.title
                else { return false }
                newSection += 1
            }

            parent = newParent
            collectionView.performBatchUpdates {
                sections = newSections
                syncLayoutMetrics()
                if !emptiedSections.isEmpty {
                    collectionView.deleteSections(emptiedSections)
                }
                if !removedIndexPaths.isEmpty {
                    collectionView.deleteItems(at: removedIndexPaths)
                }
            }
            return true
        }

        /// The count under the last row is a supplementary view an in-place
        /// removal never asks for again: it would keep saying "330 Photos"
        /// after two went. Re-set it where it is on screen.
        private func refreshVisibleFooter(in collectionView: UICollectionView) {
            let kind = UICollectionView.elementKindSectionFooter
            for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
                guard let view = collectionView.supplementaryView(forElementKind: kind, at: indexPath) as? UICollectionViewCell
                else { continue }
                view.contentConfiguration = UIHostingConfiguration {
                    GridTrailingFooter(text: parent.trailingFooterText ?? "")
                }
                .margins(.all, 0)
            }
        }

        // MARK: Viewer zoom (FS-02 §8 D5)

        /// PhotoKit assets arrived for some rows: re-render only the visible
        /// tiles that were drawn without one. Wired straight to the model, not
        /// through SwiftUI — a chunk lands every ~30 rows of a fling, and going
        /// through a published version re-ran the whole screen and every
        /// visible cell's full configure each time.
        func registerAssetLoadSignal() {
            guard let signal = parent.assetLoadSignal else { return }
            signal.handler = { [weak self] in self?.configureCellsMissingAssets() }
        }

        private func configureCellsMissingAssets() {
            guard let collectionView else { return }
            for indexPath in collectionView.indexPathsForVisibleItems {
                guard let cell = collectionView.cellForItem(at: indexPath) as? PhotoGridCell,
                      cell.isMissingAsset,
                      let flatIndex = flatIndex(for: indexPath)
                else { continue }
                configure(cell, at: flatIndex)
            }
        }

        func registerViewerLink() {
            guard let link = parent.viewerLink else { return }
            link.frameProvider = { [weak self] id in self?.tileFrameInWindow(of: id) }
            link.revealer = { [weak self] id in self?.revealTile(of: id) }
            link.jumper = { [weak self] id in self?.jumpToTile(of: id) }
            link.placer = { [weak self] id in self?.placeTile(of: id) ?? false }
        }

        /// Go to Date…: the photo's row at the top, under its day's header.
        private func jumpToTile(of assetId: String) {
            guard let collectionView,
                  let flat = flatIndex(ofAsset: assetId),
                  let indexPath = indexPath(forFlatIndex: flat),
                  let attributes = collectionView.layoutAttributesForItem(at: indexPath)
            else { return }
            let header = parent.sectionMode.hasHeaders && !parent.sectionMode.pinsHeaders ? parent.sectionMode.headerHeight : 0
            let top = attributes.frame.minY - header - collectionView.adjustedContentInset.top
            let maxOffset = max(-collectionView.adjustedContentInset.top,
                                collectionView.contentSize.height + collectionView.adjustedContentInset.bottom - collectionView.bounds.height)
            collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: min(max(top, -collectionView.adjustedContentInset.top), maxOffset)), animated: false)
            publishVisibleDate(collectionView)
            recordPlace()
        }

        private func flatIndex(ofAsset id: String) -> Int? {
            parent.photos.firstIndex { $0.assetId == id }
        }

        /// The tile's frame in window coordinates; nil when it is not laid out.
        private func tileFrameInWindow(of assetId: String) -> CGRect? {
            guard let collectionView, collectionView.window != nil,
                  let flat = flatIndex(ofAsset: assetId),
                  let indexPath = indexPath(forFlatIndex: flat),
                  let attributes = collectionView.layoutAttributesForItem(at: indexPath)
            else { return nil }
            return collectionView.convert(attributes.frame, to: nil)
        }

        /// Scrolls the tile fully into view when it is not, without animation —
        /// the viewer covers the grid while this runs.
        private func revealTile(of assetId: String) {
            guard let collectionView,
                  let flat = flatIndex(ofAsset: assetId),
                  let indexPath = indexPath(forFlatIndex: flat),
                  let attributes = collectionView.layoutAttributesForItem(at: indexPath)
            else { return }
            let visible = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
            guard !visible.contains(attributes.frame) else { return }
            collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
            collectionView.layoutIfNeeded()
            recordPlace()
        }

        private func flatIndex(for indexPath: IndexPath) -> Int? {
            guard sections.indices.contains(indexPath.section) else { return nil }
            let flat = sections[indexPath.section].range.lowerBound + indexPath.item
            return parent.photos.indices.contains(flat) ? flat : nil
        }

        private func indexPath(forFlatIndex flatIndex: Int) -> IndexPath? {
            guard let section = sections.firstIndex(where: { $0.range.contains(flatIndex) })
            else { return nil }
            return IndexPath(
                item: flatIndex - sections[section].range.lowerBound, section: section
            )
        }

        private static func dateTitle(
            for kind: PhotoGridSection.Kind, granularity: PhotoGridDateGranularity
        ) -> String {
            switch kind {
            case .undated:
                return String(localized: "No Date")
            case .date(let date):
                switch granularity {
                case .day: return MetadataFormatter.dayHeader(date)
                case .month: return MetadataFormatter.monthHeader(date)
                case .year: return MetadataFormatter.yearHeader(date)
                }
            }
        }

        // MARK: Layout

        /// Width the cells actually get: the collection view minus whatever
        /// the adjusted content inset takes horizontally. Equal to the bounds
        /// width on a plain portrait iPhone; smaller wherever a horizontal
        /// safe area exists (iPhone Duo's vertical navigation, Split View),
        /// where measuring off the bounds would size a row too wide to fit.
        private var contentWidth: CGFloat {
            guard let collectionView else { return 0 }
            return max(
                0,
                collectionView.bounds.width
                    - collectionView.adjustedContentInset.left
                    - collectionView.adjustedContentInset.right
            )
        }

        /// Columns to draw for the stored density at the current width. Identity
        /// on compact width; scaled on a regular-width display (iPhone Duo's
        /// inner screen) so tiles keep their size instead of doubling.
        func resolvedColumns(_ density: Int) -> Int {
            guard let collectionView else { return GridDensity.clamped(density) }
            return GridDensity.columns(
                forDensity: density,
                width: contentWidth,
                isRegularWidth: collectionView.traitCollection.horizontalSizeClass == .regular,
                shellInspectorWidth: parent.shellInspectorWidth
            )
        }

        /// The window grew or shrank enough to change the drawn column count —
        /// re-resolve. Never mid-pinch: the zoom owns the column count until
        /// it commits.
        func reapplyLayoutIfColumnsChanged() {
            guard let collectionView, let gridLayout, !isZooming, contentWidth > 0 else { return }
            let columns = resolvedColumns(parent.columnCount)
            guard gridLayout.columns != columns else { return }
            parent.photoLibrary.stopCachingAllThumbnails()
            gridLayout.setColumns(columns)
            collectionView.layoutIfNeeded()
            let before = sections
            rebuildSections()
            if sections != before {
                collectionView.reloadData()
            } else {
                reconfigureVisibleCells(collectionView)
            }
        }

        /// The grid's own layout (`PhotoGridLayout`): arithmetic frames and a
        /// fractional column count for the pinch. Cell heights at one column
        /// come from the photo's aspect via `itemSize`.
        func makeLayout(density: Int) -> PhotoGridLayout {
            let layout = PhotoGridLayout()
            layout.setColumns(resolvedColumns(density))
            layout.pinsHeaders = parent.sectionMode.pinsHeaders
            layout.headerHeight = parent.sectionMode.headerHeight
            layout.oneColumnHeight = { [weak self] flatIndex, width in
                self?.itemSize(width: width, columns: 1, flatIndex: flatIndex).height ?? width
            }
            layout.aspectRatio = { [weak self] flatIndex in
                self?.photoAspectRatio(flatIndex) ?? 1
            }
            layout.showsAspectTiles = parent.showsAspectTiles
            return layout
        }

        // MARK: Cell sizing

        /// Square cell side for a column count, floored to pixel precision so
        /// a row of N cells + gaps never exceeds the width (which would wrap).
        static func cellSize(width: CGFloat, columns: Int) -> CGSize {
            GridThumbnailTarget.cellSize(width: width, columns: columns)
        }

        /// Portrait cap for the 1-column aspect layout: a photo taller than
        /// this (relative to its width) is shown at this ratio so one frame
        /// never scrolls for pages. Landscape keeps its natural ratio.
        private static var oneColumnMaxAspect: CGFloat { 1.9 }

        /// One cell's point size. Square at every density except 1 column,
        /// where each cell takes the photo's own aspect ratio (full-width,
        /// natural height) — the Photos "one-up" look, scrolling vertically.
        /// Falls back to square when pixel dimensions are unknown.
        /// Width ÷ height of a photo, or 1 until the index has measured it.
        func photoAspectRatio(_ flatIndex: Int) -> CGFloat {
            guard let size = shownPixels(flatIndex) else { return 1 }
            return size.width / size.height
        }

        /// The photo's pixels as it is drawn: a turn kept in ShotDex swaps
        /// the sides the index read from the file.
        private func shownPixels(_ flatIndex: Int) -> CGSize? {
            guard parent.photos.indices.contains(flatIndex),
                  let pixelWidth = parent.photos[flatIndex].pixelWidth,
                  let pixelHeight = parent.photos[flatIndex].pixelHeight,
                  pixelWidth > 0, pixelHeight > 0
            else { return nil }
            return QuarterTurn.size(CGSize(width: pixelWidth, height: pixelHeight),
                                    turns: parent.photoLibrary.turns.turns(of: parent.photos[flatIndex].assetId))
        }

        func itemSize(width: CGFloat, columns: Int, flatIndex: Int) -> CGSize {
            // In the aspect grid a cell is as wide as its shape makes it, so
            // the rendition has to be asked for at that shape — a square
            // request into a wide cell comes back already cropped square.
            if parent.showsAspectTiles, columns > 1 {
                let side = Self.cellSize(width: width, columns: columns).height
                let aspect = JustifiedGridRows.clamped(photoAspectRatio(flatIndex))
                return CGSize(width: max(1, side * aspect), height: side)
            }
            guard columns == 1 else { return Self.cellSize(width: width, columns: columns) }
            guard let pixels = shownPixels(flatIndex) else { return CGSize(width: width, height: width) }
            let aspect = min(pixels.height / pixels.width, Self.oneColumnMaxAspect)
            let scale = ActiveDisplay.scale
            let height = max(1, (width * aspect * scale).rounded(.down) / scale)
            return CGSize(width: width, height: height)
        }

        /// Cell width in points for the current committed layout — sizes
        /// thumbnail requests and gates the metadata line.
        private var cellPointWidth: CGFloat {
            Self.cellSize(
                width: contentWidth,
                columns: resolvedColumns(parent.columnCount)
            ).width
        }

        private var thumbnailTargetSize: CGSize {
            GridThumbnailTarget.thumbnailSize(cellPointWidth: cellPointWidth)
        }

        private var detailTargetSize: CGSize { ActiveDisplay.pixelSize() }

        // MARK: UICollectionViewDataSource

        func numberOfSections(in collectionView: UICollectionView) -> Int {
            sections.count
        }

        func collectionView(
            _ collectionView: UICollectionView, numberOfItemsInSection section: Int
        ) -> Int {
            sections.indices.contains(section) ? sections[section].range.count : 0
        }

        func collectionView(
            _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
        ) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PhotoGridCell.reuseId, for: indexPath
            ) as! PhotoGridCell
            if let flatIndex = flatIndex(for: indexPath) {
                configure(cell, at: flatIndex)
            }
            return cell
        }

        private func configure(_ cell: PhotoGridCell, at flatIndex: Int) {
            cell.theme = parent.theme
            let item = parent.photos[flatIndex]
            let asset = parent.assetProvider(flatIndex, item)
            // Per-item so a 1-column cell requests a rendition at its own
            // (tall) aspect, not a square that would crop in the frame.
            let columns = resolvedColumns(parent.columnCount)
            let size = itemSize(width: contentWidth, columns: columns, flatIndex: flatIndex)
            let scale = ActiveDisplay.scale
            let target = CGSize(width: size.width * scale, height: size.height * scale)
            cell.configure(
                item: item,
                asset: asset,
                cellWidth: size.width,
                targetSize: target,
                isSelecting: parent.isSelecting,
                isSelected: appliedSelectedIds.contains(item.assetId),
                photoLibrary: parent.photoLibrary,
                displayOptions: displayOptions,
                lazyMetadataProvider: parent.lazyMetadataProvider,
                isUploaded: uploadedAssetIds.contains(item.assetId),
                isUnsupportedRAW: unsupportedRAWAssetIds.contains(item.assetId),
                marks: photoMarks?.summary(for: item.assetId, photosRating: asset?.photosStarRating)
            )
        }

        func collectionView(
            _ collectionView: UICollectionView,
            viewForSupplementaryElementOfKind kind: String,
            at indexPath: IndexPath
        ) -> UICollectionReusableView {
            if kind == UICollectionView.elementKindSectionFooter {
                let view = collectionView.dequeueReusableSupplementaryView(
                    ofKind: kind, withReuseIdentifier: Self.footerReuseId, for: indexPath
                ) as! UICollectionViewCell
                view.contentConfiguration = UIHostingConfiguration {
                    GridTrailingFooter(text: parent.trailingFooterText ?? "")
                }
                .margins(.all, 0)
                return view
            }

            let view = collectionView.dequeueReusableSupplementaryView(
                ofKind: kind, withReuseIdentifier: Self.headerReuseId, for: indexPath
            ) as! UICollectionViewCell
            let section = sections.indices.contains(indexPath.section) ? sections[indexPath.section] : nil
            let title = section?.title ?? ""
            view.contentConfiguration = UIHostingConfiguration {
                if let count = section?.count {
                    FrameDayHeaderRow(title: title, detail: section?.detail, count: count)
                } else {
                    GridSectionHeader(title: title)
                }
            }
            .margins(.all, 0)
            return view
        }

        // MARK: Drag

        /// Photos drag out of the grid into another app, and onto an album
        /// inside ShotDex (the iPad sidebar's albums, FS-21.01 §2, AC-17–19).
        ///
        /// **Touch-and-hold, then move — no Select first** (FS-21 plan Q3).
        /// With a context menu on the tiles a touch-and-hold opens the menu
        /// (AC-10), and moving the finger from there lifts the tile, as in
        /// Photos. A grid without a menu keeps the older rule: its hold
        /// enters selection and range-selects, so it drags only while
        /// selecting.
        ///
        /// From a selected tile the whole selection travels, not the one
        /// under the finger — picking photos and then dragging them somewhere
        /// is one thought. Outside selection the held tile travels alone.
        func collectionView(
            _ collectionView: UICollectionView,
            itemsForBeginning session: any UIDragSession,
            at indexPath: IndexPath
        ) -> [UIDragItem] {
            guard let flatIndex = flatIndex(for: indexPath) else { return [] }
            if parent.isSelecting, appliedSelectedIds.contains(parent.photos[flatIndex].assetId) {
                return selectedDragItems(startingAt: flatIndex)
            }
            // While selecting, a resting finger on an unpicked tile is the
            // start of a range drag, not a lift.
            guard !parent.isSelecting, parent.contextMenuProvider != nil else { return [] }
            return dragItems(for: [flatIndex])
        }

        /// Dragging another selected tile onto an existing drag is a no-op:
        /// the first lift already took the whole selection.
        func collectionView(
            _ collectionView: UICollectionView,
            itemsForAddingTo session: any UIDragSession,
            at indexPath: IndexPath,
            point: CGPoint
        ) -> [UIDragItem] {
            []
        }

        func collectionView(
            _ collectionView: UICollectionView,
            dragPreviewParametersForItemAt indexPath: IndexPath
        ) -> UIDragPreviewParameters? {
            let parameters = UIDragPreviewParameters()
            // Square, like the tiles: UIKit's default rounding would shave
            // visible slivers off the picture.
            parameters.backgroundColor = .clear
            return parameters
        }

        /// Every selected photo as a drag item, the lifted one first so the
        /// stack under the finger shows what the user grabbed.
        private func selectedDragItems(startingAt flatIndex: Int) -> [UIDragItem] {
            var ordered: [Int] = [flatIndex]
            for index in parent.photos.indices
            where index != flatIndex && appliedSelectedIds.contains(parent.photos[index].assetId) {
                ordered.append(index)
            }
            return dragItems(for: ordered)
        }

        private func dragItems(for indices: [Int]) -> [UIDragItem] {
            indices.compactMap { index in
                guard let asset = parent.assetProvider(index, parent.photos[index])
                else { return nil }
                let item = UIDragItem(itemProvider: PhotoDragItem.provider(for: asset))
                item.localObject = asset
                return item
            }
        }

        // MARK: Delegate

        func collectionView(
            _ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath
        ) {
            collectionView.deselectItem(at: indexPath, animated: false)
            guard let flatIndex = flatIndex(for: indexPath) else { return }
            // ⌘ or ⇧ held through the tap: the screen's modified tap, never
            // the plain one (which would open the photo).
            let modifier = heldModifier()
            // Consumed: a selection with no touch behind it (VoiceOver) must
            // not reuse the last touch's keys.
            lastTouchModifiers = []
            if let onModifierTap = parent.onModifierTap, let modifier {
                onModifierTap(parent.photos[flatIndex], modifier)
                return
            }
            parent.onTap(flatIndex, parent.photos[flatIndex])
        }

        func collectionView(
            _ collectionView: UICollectionView,
            willDisplay cell: UICollectionViewCell,
            forItemAt indexPath: IndexPath
        ) {
            guard let flatIndex = flatIndex(for: indexPath) else { return }
            if flatIndex >= parent.photos.count - 30 {
                parent.onNearEnd()
            }
        }

        /// Touch-down on a tile: warm the screen-sized local rendition of that
        /// one asset so a tap opens the viewer on a sharp first frame. The
        /// request is left running through unhighlight — the tap that follows
        /// is what it is for — and replaced by the next highlight.
        func collectionView(
            _ collectionView: UICollectionView, didHighlightItemAt indexPath: IndexPath
        ) {
            guard let flatIndex = flatIndex(for: indexPath),
                  let asset = parent.assetProvider(flatIndex, parent.photos[flatIndex]),
                  asset.mediaType == .image
            else { return }
            guard highlightPreheat?.asset.localIdentifier != asset.localIdentifier else { return }
            cancelHighlightPreheat()
            let requestId = parent.photoLibrary.requestBestLocalImage(
                for: asset, targetSize: detailTargetSize, contentMode: .aspectFit
            ) { _ in }
            highlightPreheat = (asset, requestId)
        }

        func cancelHighlightPreheat() {
            guard let highlightPreheat else { return }
            parent.photoLibrary.cancelThumbnailRequest(highlightPreheat.requestId)
            self.highlightPreheat = nil
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            updateScrubber(scrollView)
            recordScrollAnchor()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            endAnchorTracking()
            parent.onUserScroll()
        }

        /// Feeds the date scrubber: where the grid is, and which section title
        /// sits under the top of the viewport. Skipped while the user is
        /// dragging the handle, so the handle does not chase the scroll it is
        /// itself causing.
        func updateScrubber(_ scrollView: UIScrollView) {
            if let collectionView = scrollView as? UICollectionView {
                publishVisibleDate(collectionView)
            }
            guard let scrubber = parent.scrubber else { return }
            let span = scrollView.contentSize.height
                - scrollView.bounds.height
                + scrollView.adjustedContentInset.top
                + scrollView.adjustedContentInset.bottom
            scrubber.isScrollable = span > 1
            guard !scrubber.isScrubbing else {
                scrubber.label = visibleDateLabel(scrollView) ?? scrubber.label
                return
            }
            if span > 1 {
                let y = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
                scrubber.progress = min(max(Double(y / span), 0), 1)
            }
            scrubber.label = visibleDateLabel(scrollView) ?? ""
        }

        /// What the scrubber bubble shows: the section's own title where the
        /// grid still draws sections (On This Day), otherwise the topmost
        /// photo's date.
        private func visibleDateLabel(_ scrollView: UIScrollView) -> String? {
            if parent.sectionMode.hasHeaders,
               let title = topVisibleSectionTitle(scrollView) {
                return title
            }
            guard let collectionView = scrollView as? UICollectionView else { return nil }
            return topVisibleDateTitle(collectionView)
        }

        /// Title of the section whose items are under the top edge of the
        /// viewport — nil when the grid has no headers at all.
        /// Formatted date of the topmost visible photo, independent of whether
        /// the grid draws sections. Granularity follows the column count, the
        /// same ladder the old headers used: a day while the tiles are big, a
        /// year once they are small, so the title does not flicker every row.
        private func topVisibleDateTitle(_ collectionView: UICollectionView) -> String? {
            guard !parent.photos.isEmpty else { return nil }
            let probe = CGPoint(
                x: collectionView.adjustedContentInset.left + 8,
                y: collectionView.contentOffset.y
                    + collectionView.adjustedContentInset.top + 8
            )
            let indexPath = collectionView.indexPathForItem(at: probe)
                ?? collectionView.indexPathsForVisibleItems.min()
            guard let indexPath, let flat = flatIndex(for: indexPath) else { return nil }
            let granularity = GridDensity.granularity(forColumns: GridDensity.clamped(parent.columnCount))
            let assetId = parent.photos[flat].assetId
            // The same top photo as the last tick (most ticks of a scroll):
            // formatting a date allocates, and this runs every frame, twice.
            if let cached = dateTitleCache, cached.assetId == assetId, cached.granularity == granularity {
                return cached.title
            }
            let title: String
            if let date = parent.photos[flat].creationDateValue {
                switch granularity {
                case .day: title = MetadataFormatter.dayHeader(date)
                case .month: title = MetadataFormatter.monthHeader(date)
                case .year: title = MetadataFormatter.yearHeader(date)
                }
            } else {
                title = String(localized: "No Date")
            }
            dateTitleCache = (assetId, granularity, title)
            return title
        }

        private var dateTitleCache: (assetId: String, granularity: PhotoGridDateGranularity, title: String)?

        /// Last value handed to `onVisibleDateChange`, so an unchanged date
        /// does not re-enter SwiftUI on every scroll frame.
        private var publishedVisibleDate: String??

        func publishVisibleDate(_ collectionView: UICollectionView) {
            guard parent.onVisibleDateChange != nil else { return }
            let title = topVisibleDateTitle(collectionView)
            guard publishedVisibleDate != .some(title) else { return }
            publishedVisibleDate = .some(title)
            parent.onVisibleDateChange?(title)
        }

        private func topVisibleSectionTitle(_ scrollView: UIScrollView) -> String? {
            guard let collectionView = scrollView as? UICollectionView,
                  !sections.isEmpty
            else { return nil }
            let probe = CGPoint(
                x: collectionView.adjustedContentInset.left + 8,
                y: collectionView.contentOffset.y
                    + collectionView.adjustedContentInset.top + 8
            )
            if let indexPath = collectionView.indexPathForItem(at: probe),
               sections.indices.contains(indexPath.section) {
                return sections[indexPath.section].title
            }
            // Between rows (or over a pinned header): fall back to the topmost
            // visible cell rather than showing nothing.
            return collectionView.indexPathsForVisibleItems
                .min()
                .flatMap { sections.indices.contains($0.section) ? sections[$0.section].title : nil }
        }

        func scrollViewDidEndDragging(
            _ scrollView: UIScrollView,
            willDecelerate decelerate: Bool
        ) {
            if !decelerate {
                upgradeVisibleThumbnails(scrollView)
                recordPlace()
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            upgradeVisibleThumbnails(scrollView)
            recordPlace()
        }

        // MARK: Place (Grid ↔ List, FS-21.02 §1, row 22f4)

        /// The photo in the middle of the screen once a scroll comes to rest,
        /// for the list to open on; nil at the newest end, where both open.
        private func recordPlace() {
            guard let link = parent.viewerLink, let collectionView else { return }
            link.placeId = isAtAnchoredEnd(collectionView) ? nil : middlePhotoId(collectionView)
        }

        private func isAtAnchoredEnd(_ collectionView: UICollectionView) -> Bool {
            let inset = collectionView.adjustedContentInset
            guard parent.anchorsBottom else { return collectionView.contentOffset.y + inset.top <= 1 }
            let bottom = collectionView.collectionViewLayout.collectionViewContentSize.height
                - collectionView.bounds.height + inset.bottom
            return bottom - collectionView.contentOffset.y <= 1
        }

        private func middlePhotoId(_ collectionView: UICollectionView) -> String? {
            let inset = collectionView.adjustedContentInset
            let top = collectionView.contentOffset.y + inset.top
            let middle = CGPoint(x: collectionView.bounds.midX,
                                 y: top + (collectionView.bounds.height - inset.top - inset.bottom) / 2)
            let indexPath = collectionView.indexPathForItem(at: middle)
                ?? collectionView.indexPathsForVisibleItems.min {
                    abs((collectionView.layoutAttributesForItem(at: $0)?.frame.midY ?? 0) - middle.y)
                        < abs((collectionView.layoutAttributesForItem(at: $1)?.frame.midY ?? 0) - middle.y)
                }
            guard let indexPath, let flat = flatIndex(for: indexPath) else { return nil }
            return parent.photos[flat].assetId
        }

        /// Grid ↔ List: the photo the list showed, in the middle of the grid.
        /// The user's place from here on, as after a scroll: the opening
        /// anchor to the newest end must not take it back.
        private func placeTile(of assetId: String) -> Bool {
            guard let collectionView, collectionView.window != nil else { return false }
            collectionView.layoutIfNeeded()
            guard collectionView.bounds.height > 0, !parent.photos.isEmpty else { return false }
            // Gone from these photos: nothing to place. Not in a section yet
            // (the grid has not built them): asked again.
            guard let flat = flatIndex(ofAsset: assetId) else { return true }
            guard let indexPath = indexPath(forFlatIndex: flat),
                  indexPath.section < collectionView.numberOfSections,
                  indexPath.item < collectionView.numberOfItems(inSection: indexPath.section)
            else { return false }
            endAnchorTracking()
            collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
            collectionView.layoutIfNeeded()
            recordScrollAnchor()
            publishVisibleDate(collectionView)
            return true
        }

        func scrollViewDidScrollToTop(_ scrollView: UIScrollView) { recordPlace() }

        /// The grid came to rest: tiles whose local final was only a small
        /// iCloud proxy now fetch the cell-sized rendition over the network.
        /// Never during a scroll, so flinging through the library still costs
        /// no downloads.
        private func upgradeVisibleThumbnails(_ scrollView: UIScrollView) {
            guard let collectionView = scrollView as? UICollectionView else { return }
            for cell in collectionView.visibleCells {
                (cell as? PhotoGridCell)?.upgradeThumbnailIfIdle()
            }
        }

        // MARK: Prefetching

        func collectionView(
            _ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]
        ) {
            // Warmed at the size each cell will actually ask for, grouped so
            // one `startCachingImages` covers each distinct shape.
            //
            // A square warm-up was wasted work in the two modes where a cell
            // is not square — one column, and the aspect grid — because
            // PHCachingImageManager keys its cache on the exact target size:
            // the grid then paid a cold fetch for every tile in the very modes
            // the prefetch exists for.
            let columns = resolvedColumns(parent.columnCount)
            let scale = ActiveDisplay.scale
            // Keyed by whole pixels as SIMD2, not CGSize: CGSize is only
            // Hashable from iOS 18, and this ships to 17.
            var byTarget: [SIMD2<Double>: [PHAsset]] = [:]
            for indexPath in indexPaths {
                guard let flatIndex = flatIndex(for: indexPath),
                      parent.photos.indices.contains(flatIndex)
                else { continue }
                let item = parent.photos[flatIndex]
                let size = itemSize(width: contentWidth, columns: columns, flatIndex: flatIndex)
                // Rounded to whole pixels, and shapes within a pixel of each
                // other share one warm-up: a hundred slightly different widths
                // would be a hundred cache buckets and no hits.
                let target = SIMD2(
                    (size.width * scale).rounded(),
                    (size.height * scale).rounded()
                )
                // A cache miss here resolves nothing: prefetch is opportunistic
                // and the cell will fetch its own asset when it appears.
                guard let asset = parent.assetProvider(flatIndex, item) else { continue }
                byTarget[target, default: []].append(asset)
            }
            for (target, assets) in byTarget {
                parent.photoLibrary.startCachingThumbnails(
                    for: assets, targetSize: CGSize(width: target.x, height: target.y)
                )
            }
        }

        func collectionView(
            _ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]
        ) {
            // Do not resolve PHAssets merely to cancel prefetch: an async cache
            // miss here would start work for cells that are moving away. The
            // bounded PHCachingImageManager/cache naturally evicts these small
            // local thumbnails.
        }

        private func assets(at indexPaths: [IndexPath]) -> [PHAsset] {
            indexPaths.compactMap { indexPath in
                flatIndex(for: indexPath).flatMap { parent.assetProvider($0, parent.photos[$0]) }
            }
        }

        @objc func handlePullToRefresh(_ control: UIRefreshControl) {
            parent.onPullToRefresh?()
            // The work this kicks off is asynchronous and reports through the
            // screen's own indicator, so the spinner's job is only to
            // acknowledge the pull.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                control.endRefreshing()
            }
        }

        // MARK: Context menu

        /// Photos' tile menu: a zoomed preview of the tile plus the actions
        /// that apply to a single photo. Suppressed while selecting, where a
        /// press means "extend the range" instead.
        func collectionView(
            _ collectionView: UICollectionView,
            contextMenuConfigurationForItemAt indexPath: IndexPath,
            point: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard !parent.isSelecting,
                  let provider = parent.contextMenuProvider,
                  let flatIndex = flatIndex(for: indexPath)
            else { return nil }
            let item = parent.photos[flatIndex]
            return UIContextMenuConfiguration(identifier: item.assetId as NSString) {
                // No custom preview controller: UIKit lifts the cell itself,
                // which is the zoomed thumbnail Photos shows.
                nil
            } actionProvider: { _ in
                provider(item)
            }
        }

        // MARK: Gestures

        private var pinchRecognizer: UIPinchGestureRecognizer?
        private var longPressRecognizer: UILongPressGestureRecognizer?
        private var modifierTapRecognizer: UITapGestureRecognizer?
        /// The modifier keys of the last touch to land on the grid.
        private var lastTouchModifiers: UIKeyModifierFlags = []
        private var appliedShellInspectorWidth: CGFloat?
        private var swipeRecognizer: UIPanGestureRecognizer?

        func installGestures(on collectionView: UICollectionView) {
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            collectionView.addGestureRecognizer(pinch)
            pinchRecognizer = pinch

            let longPress = UILongPressGestureRecognizer(
                target: self, action: #selector(handleLongPress(_:))
            )
            longPress.minimumPressDuration = 0.35
            collectionView.addGestureRecognizer(longPress)
            longPressRecognizer = longPress

            // ⌘/⇧-tap: a probe that never recognizes; it only reads the
            // modifier keys of each touch as it lands (`shouldReceive`), for
            // `didSelectItemAt` to tell a modified tap from a plain one.
            let modifierProbe = UITapGestureRecognizer()
            modifierProbe.delegate = self
            modifierProbe.cancelsTouchesInView = false
            collectionView.addGestureRecognizer(modifierProbe)
            modifierTapRecognizer = modifierProbe

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSwipeSelect(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.isEnabled = false
            collectionView.addGestureRecognizer(pan)
            swipeRecognizer = pan
        }

        /// The modifier-tap recognizer hears only a press with ⌘ or ⇧ held,
        /// on a screen that handles one.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent) -> Bool {
            guard gestureRecognizer === modifierTapRecognizer else { return true }
            lastTouchModifiers = event.modifierFlags
            (collectionView as? GridCollectionView)?.claimKeysIfNeeded()
            return false
        }

        /// The modifier held during the tap now ending: the touch event's
        /// flags, or — when a pointer or a keyboard event carries none (a
        /// synthesized or a finger tap with keys held) — the hardware
        /// keyboard's own state.
        private func heldModifier() -> ModifierTapSelection.Modifier? {
            if let modifier = Self.modifier(of: lastTouchModifiers) { return modifier }
            if let held = (collectionView as? GridCollectionView)?.heldModifiers,
               let modifier = Self.modifier(of: held) { return modifier }
            guard let keyboard = GCKeyboard.coalesced?.keyboardInput else { return nil }
            func pressed(_ codes: [GCKeyCode]) -> Bool {
                codes.contains { keyboard.button(forKeyCode: $0)?.isPressed == true }
            }
            if pressed([.leftGUI, .rightGUI]) { return .command }
            if pressed([.leftShift, .rightShift]) { return .shift }
            return nil
        }

        static func modifier(of flags: UIKeyModifierFlags) -> ModifierTapSelection.Modifier? {
            if flags.contains(.command) { return .command }
            if flags.contains(.shift) { return .shift }
            return nil
        }

        /// Swipe-select pan runs alongside the collection view's own pan;
        /// the direction lock decides which one wins per drag.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            let isSwipePinchPair =
                (gestureRecognizer === swipeRecognizer && other === pinchRecognizer)
                || (gestureRecognizer === pinchRecognizer && other === swipeRecognizer)
            return gestureRecognizer === swipeRecognizer || isSwipePinchPair
        }

        /// Long press enters selection mode *and*, without lifting, keeps
        /// driving the range under the finger.
        ///
        /// The swipe pan cannot do the drag part: it is only enabled once
        /// SwiftUI has re-applied with `isSelecting == true` (see `apply`), by
        /// which time this touch is already in flight — and UIKit never hands
        /// an in-flight touch to a recognizer enabled mid-sequence, so no
        /// `.began` would ever arrive. So the long press seeds the same
        /// swipe-select state machine and feeds it from its own `.changed`.
        @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let collectionView else { return }
            switch recognizer.state {
            case .began:
                endAnchorTracking()
                guard let indexPath = collectionView.indexPathForItem(
                          at: recognizer.location(in: collectionView)
                      ),
                      let flatIndex = flatIndex(for: indexPath)
                else { return }
                // Only the press that *enters* selection mode takes over the
                // drag. Already selecting means the pan recognizer is live and
                // owns direction locking — hijacking a resting finger there
                // would turn ordinary vertical scrolling into a selection.
                let entersSelection = !parent.isSelecting
                parent.onLongPress(parent.photos[flatIndex])
                guard entersSelection else { return }
                isLongPressDragActive = true
                // No direction lock: the 0.35s hold already expressed intent,
                // so up/down drags select instead of scrolling.
                swipeActivation = .select
                swipeStartFlatIndex = flatIndex
                shouldSelectOnSwipe = true
                swipeLastFlatIndex = nil
                collectionView.isScrollEnabled = false
                let location = recognizer.location(in: collectionView)
                swipeWindowLocation = collectionView.window.map {
                    collectionView.convert(location, to: $0)
                }
                parent.onSwipeEvent(.began)
                updateSwipeRange(at: location)
                startSwipeAutoScroll()
            case .changed:
                guard isLongPressDragActive else { return }
                swipeWindowLocation = collectionView.window.map {
                    recognizer.location(in: $0)
                }
                updateSwipeRange(at: recognizer.location(in: collectionView))
            case .ended, .cancelled, .failed:
                guard isLongPressDragActive else { return }
                finishActiveSwipeSelection()
            default:
                break
            }
        }

        // MARK: Pinch zoom (continuous, Photos-style)

        /// The pinch is a live zoom: the column count is a real number that
        /// tracks the fingers (spreading = bigger cells = fewer columns), the
        /// photo under the centroid stays under the fingers, and the count is
        /// eased onto the nearest density on release. No steps, no direction
        /// lock, no dead window between columns — see `PhotoGridLayout`.
        @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let collectionView, let gridLayout else { return }
            switch recognizer.state {
            case .began:
                endAnchorTracking()
                // A pinch that starts mid-swipe ends the swipe; the ids it
                // selected stay selected.
                finishActiveSwipeSelection()
                stopZoomSettle()
                if !isZooming {
                    zoomColumns = CGFloat(gridLayout.columns)
                    parent.photoLibrary.stopCachingAllThumbnails()
                }
                isZooming = true
                zoomStartColumns = zoomColumns
                // The aspect grid's levels are a walk of the whole library;
                // build the two the pinch can reach now rather than inside a
                // frame it is already driving.
                gridLayout.warmLevels(around: Int(zoomColumns.rounded()))
                takeOverScrolling(collectionView)
                let location = recognizer.location(in: collectionView)
                zoomScreenPoint = CGPoint(
                    x: location.x - collectionView.contentOffset.x,
                    y: location.y - collectionView.contentOffset.y
                )
                captureZoomAnchor(at: location, in: collectionView)
            case .changed:
                guard isZooming else { return }
                // With one finger already lifted the centroid snaps to the
                // other finger — a jump, not a pan. Hold the last two-finger
                // point; `.ended` follows within a frame.
                if recognizer.numberOfTouches >= 2 {
                    let location = recognizer.location(in: collectionView)
                    zoomScreenPoint = CGPoint(
                        x: location.x - collectionView.contentOffset.x,
                        y: location.y - collectionView.contentOffset.y
                    )
                }
                let scale = max(0.05, recognizer.scale)
                zoomColumns = clampedZoomColumns(zoomStartColumns / scale)
                applyZoom()
            case .ended, .cancelled, .failed:
                guard isZooming else { return }
                // Project a little along the release velocity so a flick
                // lands where it was heading, like Photos.
                let velocity = recognizer.state == .ended ? recognizer.velocity : 0
                let projectedScale = max(0.05, recognizer.scale + velocity * 0.08)
                let projected = clampedZoomColumns(zoomStartColumns / projectedScale)
                startZoomSettle(toward: projected)
            default:
                break
            }
        }

        /// The zoom is the only thing allowed to move the content while the
        /// fingers are down. The scroll view's own pan recognizes alongside
        /// the pinch (two fingers drag as well as spread), and it writes an
        /// absolute offset every frame from its own start point — against the
        /// anchor's offset that is a fight, one frame each, which read as the
        /// grid jittering. Toggling the pan off and on cancels the gesture in
        /// flight without disturbing later scrolls (a recognizer never picks
        /// up touches that began while it was disabled), and the offset write
        /// stops the deceleration the cancel would otherwise start.
        private func takeOverScrolling(_ collectionView: UICollectionView) {
            let pan = collectionView.panGestureRecognizer
            if pan.state == .began || pan.state == .changed {
                pan.isEnabled = false
                pan.isEnabled = true
            }
            collectionView.setContentOffset(collectionView.contentOffset, animated: false)
        }

        /// The drawn column counts a pinch may reach — the stored density
        /// range, resolved for this width.
        private func clampedZoomColumns(_ r: CGFloat) -> CGFloat {
            let lower = CGFloat(resolvedColumns(GridDensity.columnRange.lowerBound))
            let upper = CGFloat(resolvedColumns(GridDensity.columnRange.upperBound))
            return min(max(r, lower), upper)
        }

        /// The stored density whose drawn count is nearest `r`, and that count.
        private func nearestDensity(to r: CGFloat) -> (columns: Int, density: Int) {
            var best = (columns: resolvedColumns(parent.columnCount), density: parent.columnCount)
            var bestDistance = CGFloat.infinity
            for density in GridDensity.columnRange {
                let columns = resolvedColumns(density)
                let distance = abs(CGFloat(columns) - r)
                if distance < bestDistance {
                    bestDistance = distance
                    best = (columns, density)
                }
            }
            return best
        }

        /// Pins the photo under `location` (content coordinates); falls back
        /// to the visible photo nearest to it when the point is in a gap.
        private func captureZoomAnchor(at location: CGPoint, in collectionView: UICollectionView) {
            var indexPath = collectionView.indexPathForItem(at: location)
            if indexPath == nil {
                indexPath = collectionView.indexPathsForVisibleItems.min { a, b in
                    distance(from: location, to: a, in: collectionView)
                        < distance(from: location, to: b, in: collectionView)
                }
            }
            guard let indexPath, let flatIndex = flatIndex(for: indexPath),
                  let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame,
                  frame.width > 0, frame.height > 0
            else {
                zoomAnchorFlatIndex = nil
                return
            }
            zoomAnchorFlatIndex = flatIndex
            zoomAnchorUnitPoint = CGPoint(
                x: min(max((location.x - frame.minX) / frame.width, 0), 1),
                y: min(max((location.y - frame.minY) / frame.height, 0), 1)
            )
        }

        private func distance(
            from point: CGPoint, to indexPath: IndexPath, in collectionView: UICollectionView
        ) -> CGFloat {
            guard let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame
            else { return .infinity }
            return hypot(frame.midX - point.x, frame.midY - point.y)
        }

        /// One zoom frame: blend the layout at `zoomColumns`, then move the
        /// content so the anchor point lands on `zoomScreenPoint`.
        private func applyZoom() {
            guard let collectionView, let gridLayout else { return }
            gridLayout.setZoom(columns: zoomColumns, anchorFlatIndex: zoomAnchorFlatIndex)
            // The content size must be current before the offset is placed,
            // or the clamp below reads the previous frame's height.
            collectionView.layoutIfNeeded()
            guard let flatIndex = zoomAnchorFlatIndex,
                  let indexPath = indexPath(forFlatIndex: flatIndex),
                  let frame = gridLayout.layoutAttributesForItem(at: indexPath)?.frame
            else { return }
            let anchorPoint = CGPoint(
                x: frame.minX + frame.width * zoomAnchorUnitPoint.x,
                y: frame.minY + frame.height * zoomAnchorUnitPoint.y
            )
            let minimumY = -collectionView.adjustedContentInset.top
            let maximumY = max(
                minimumY,
                gridLayout.collectionViewContentSize.height
                    - collectionView.bounds.height
                    + collectionView.adjustedContentInset.bottom
            )
            let y = min(max(anchorPoint.y - zoomScreenPoint.y, minimumY), maximumY)
            // `setContentOffset(animated: false)`, not the property: it also
            // stops any deceleration a cancelled pan left running.
            collectionView.setContentOffset(
                CGPoint(x: collectionView.contentOffset.x, y: y), animated: false
            )
        }

        /// Eases the live count onto the nearest committed density.
        private func startZoomSettle(toward projected: CGFloat) {
            let target = nearestDensity(to: projected)
            zoomSettleTarget = target
            zoomSettleLastTime = CACurrentMediaTime()
            let driver = GridDisplayLinkDriver { [weak self] in self?.zoomSettleTick() }
            zoomSettleDriver = driver
            driver.start()
        }

        private func stopZoomSettle() {
            zoomSettleDriver?.invalidate()
            zoomSettleDriver = nil
            zoomSettleTarget = nil
        }

        private func zoomSettleTick() {
            guard let target = zoomSettleTarget, let collectionView else { return }
            // The remaining finger started a scroll — hand the offset back
            // at once rather than easing against it.
            if collectionView.isDragging {
                zoomColumns = CGFloat(target.columns)
                commitZoom(target)
                return
            }
            let now = CACurrentMediaTime()
            let dt = min(max(now - zoomSettleLastTime, 1.0 / 120), 1.0 / 20)
            zoomSettleLastTime = now
            let remaining = CGFloat(target.columns) - zoomColumns
            // Critically damped: ~0.25s to land, no overshoot (an overshoot
            // would reflow rows twice).
            let step = 1 - exp(-CGFloat(dt) * 16)
            if abs(remaining) < 0.004 {
                zoomColumns = CGFloat(target.columns)
                applyZoom()
                commitZoom(target)
            } else {
                zoomColumns += remaining * step
                applyZoom()
            }
        }

        /// Lands the zoom: integer layout, persisted density, sharper tiles.
        private func commitZoom(_ target: (columns: Int, density: Int)) {
            stopZoomSettle()
            guard let collectionView, let gridLayout else { return }
            gridLayout.setColumns(target.columns)
            collectionView.layoutIfNeeded()
            isZooming = false
            appliedColumns = target.density
            if parent.columnCount != target.density {
                parent.columnCount = target.density
            }
            // Granularity follows the stored density; a change regroups.
            let before = sections
            rebuildSections()
            if sections != before {
                collectionView.reloadData()
            }
            // Thumbnails were scaled from the old renditions during the
            // gesture — request the right size once, now that it is known.
            reconfigureVisibleCells(collectionView)
            refreshScrubberAfterLayout()
        }

        // MARK: Swipe-select

        @objc private func handleSwipeSelect(_ recognizer: UIPanGestureRecognizer) {
            // The long press that opened selection mode is still down and owns
            // the range; a pan enabled mid-touch must not drive it too.
            guard !isLongPressDragActive, let collectionView else { return }
            switch recognizer.state {
            case .began:
                swipeActivation = .undecided
                resetSwipeState(keepingScrollEnabled: true)
            case .changed:
                let translation = recognizer.translation(in: collectionView)
                if swipeActivation == .undecided {
                    swipeActivation = SwipeSelection.activation(
                        translation: CGSize(width: translation.x, height: translation.y)
                    )
                    if swipeActivation == .select {
                        // Recover the touch-down point rather than using the
                        // location after UIKit's pan threshold. A fast swipe
                        // can cross a whole tile before `.began`.
                        let location = recognizer.location(in: collectionView)
                        let startPoint = CGPoint(
                            x: location.x - translation.x,
                            y: location.y - translation.y
                        )
                        guard let startPath = collectionView.indexPathForItem(at: startPoint),
                              let startIndex = flatIndex(for: startPath)
                        else {
                            swipeActivation = .scroll
                            return
                        }
                        swipeStartFlatIndex = startIndex
                        shouldSelectOnSwipe = !appliedSelectedIds.contains(
                            parent.photos[startIndex].assetId
                        )
                        collectionView.isScrollEnabled = false
                        parent.onSwipeEvent(.began)
                        updateSwipeRange(at: startPoint)
                        startSwipeAutoScroll()
                    }
                }
                guard swipeActivation == .select else { return }
                swipeWindowLocation = recognizer.location(in: collectionView.window)
                updateSwipeRange(at: recognizer.location(in: collectionView))
            case .ended, .cancelled, .failed:
                finishActiveSwipeSelection()
            default:
                break
            }
        }

        private func updateSwipeRange(at location: CGPoint) {
            guard let collectionView,
                  let startIndex = swipeStartFlatIndex,
                  let shouldSelect = shouldSelectOnSwipe,
                  let indexPath = collectionView.indexPathForItem(at: location),
                  let currentIndex = flatIndex(for: indexPath),
                  currentIndex != swipeLastFlatIndex
            else { return }
            swipeLastFlatIndex = currentIndex
            let range = min(startIndex, currentIndex)...max(startIndex, currentIndex)
            parent.onSwipeEvent(
                .changed(
                    rangeIds: parent.photos[range].map(\.assetId),
                    select: shouldSelect
                )
            )
        }

        private func startSwipeAutoScroll() {
            guard swipeAutoScrollDriver == nil else { return }
            let driver = GridDisplayLinkDriver { [weak self] in
                self?.handleSwipeAutoScrollFrame()
            }
            driver.start()
            swipeAutoScrollDriver = driver
        }

        private func handleSwipeAutoScrollFrame() {
            guard swipeActivation == .select,
                  let collectionView,
                  let window = collectionView.window,
                  let windowLocation = swipeWindowLocation
            else { return }
            let location = collectionView.convert(windowLocation, from: window)
            let delta = SwipeSelection.autoScrollDelta(
                locationY: location.y,
                visibleBounds: collectionView.bounds
            )
            guard delta != 0 else { return }
            let minimumY = -collectionView.adjustedContentInset.top
            let maximumY = max(
                minimumY,
                collectionView.collectionViewLayout.collectionViewContentSize.height
                    - collectionView.bounds.height
                    + collectionView.adjustedContentInset.bottom
            )
            let nextY = min(max(collectionView.contentOffset.y + delta, minimumY), maximumY)
            guard nextY != collectionView.contentOffset.y else { return }
            collectionView.setContentOffset(
                CGPoint(x: collectionView.contentOffset.x, y: nextY),
                animated: false
            )
            // Scrolling changes which tile sits under a stationary finger.
            updateSwipeRange(at: collectionView.convert(windowLocation, from: window))
        }

        private func resetSwipeState(keepingScrollEnabled: Bool) {
            swipeAutoScrollDriver?.invalidate()
            swipeAutoScrollDriver = nil
            shouldSelectOnSwipe = nil
            swipeStartFlatIndex = nil
            swipeLastFlatIndex = nil
            swipeWindowLocation = nil
            if !keepingScrollEnabled {
                collectionView?.isScrollEnabled = true
            }
        }

        /// Ends only the gesture lifecycle, never the selection itself. Used
        /// both on touch-up and when a second finger promotes swipe to pinch.
        private func finishActiveSwipeSelection() {
            if swipeActivation == .select {
                parent.onSwipeEvent(.ended)
            }
            isLongPressDragActive = false
            swipeActivation = .undecided
            resetSwipeState(keepingScrollEnabled: false)
        }
    }
}

/// CADisplayLink retains its target. This small driver owns the link while its
/// callback captures the grid coordinator weakly, preventing an interrupted
/// selection gesture from keeping the whole collection view alive.
@MainActor
private final class GridDisplayLinkDriver {
    private let onFrame: @MainActor () -> Void
    private var displayLink: CADisplayLink?

    init(onFrame: @escaping @MainActor () -> Void) {
        self.onFrame = onFrame
    }

    func start() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 30,
            maximum: 60,
            preferred: 60
        )
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func invalidate() {
        displayLink?.invalidate()
        displayLink = nil
    }

    deinit {
        displayLink?.invalidate()
    }

    @objc private func tick() {
        onFrame()
    }
}

// MARK: - Collection view subclass

/// Asks the coordinator to (re-)apply the opening anchor on every layout,
/// safe-area and adjusted-inset change until the user first touches the grid.
///
/// One shot is not enough: the representable is created with a zero frame,
/// and even at the first pass with real bounds UIKit has not necessarily
/// propagated the window safe area yet. The screens `.ignoresSafeArea()` and
/// let automatic content-inset adjustment clear the tab bar, so anchoring
/// against a not-yet-settled `adjustedContentInset` put the newest row behind
/// the tab bar — and the next unrelated `anchor()` (the full-library phase
/// replacing the first-paint slice) then shifted the whole grid by that
/// amount, which read as the grid re-flowing seconds after launch.
private final class GridCollectionView: UICollectionView {
    var onAnchorNeeded: (() -> Void)?

    // MARK: Modifier keys (FS-21.01 §5, AC-44/45)

    /// The grid takes ⌘/⇧-taps: it stands in the responder chain so the
    /// modifier keys' own presses reach it — a touch does not always carry
    /// them (a synthesized tap, a finger with keys held).
    var tracksModifierKeys = false {
        didSet {
            guard tracksModifierKeys != oldValue else { return }
            if !tracksModifierKeys {
                heldModifiers = []
                if isFirstResponder { resignFirstResponder() }
            } else {
                claimKeysIfFree()
            }
        }
    }
    /// ⌘ and ⇧ as their presses left them.
    private(set) var heldModifiers: UIKeyModifierFlags = []

    override var canBecomeFirstResponder: Bool { tracksModifierKeys }

    /// After this update, if nothing else holds the keys.
    private func claimKeysIfFree() {
        Task { @MainActor [weak self] in
            guard let self, self.window != nil, UIResponder.currentFirstResponder == nil else { return }
            self.claimKeysIfNeeded()
        }
    }

    /// Called as a touch lands: back in the chain if a field took it away.
    func claimKeysIfNeeded() {
        guard tracksModifierKeys, window != nil, !isFirstResponder else { return }
        becomeFirstResponder()
    }

    // Claimed on the first touch (the probe), and on appearing only when
    // nothing else holds the keys: a grid swapped in under a focused search
    // field must not take its typing.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { heldModifiers = [] }
        if tracksModifierKeys { claimKeysIfFree() }
        if window != nil, resignObserver == nil {
            resignObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.heldModifiers = [] }
            }
        }
    }

    private var resignObserver: NSObjectProtocol?

    deinit {
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }

    /// A key-up that lands elsewhere (⌘F moving to the field, a sheet, the
    /// app going inactive) must not leave ⌘ held for the next plain tap.
    @discardableResult
    override func resignFirstResponder() -> Bool {
        heldModifiers = []
        return super.resignFirstResponder()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        track(presses, isDown: true)
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        track(presses, isDown: false)
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        track(presses, isDown: false)
        super.pressesCancelled(presses, with: event)
    }

    private func track(_ presses: Set<UIPress>, isDown: Bool) {
        for press in presses {
            let flag: UIKeyModifierFlags
            switch press.key?.keyCode {
            case .keyboardLeftGUI?, .keyboardRightGUI?: flag = .command
            case .keyboardLeftShift?, .keyboardRightShift?: flag = .shift
            default: continue
            }
            if isDown { heldModifiers.insert(flag) } else { heldModifiers.remove(flag) }
        }
    }
    /// Fired when the width available to cells changes (fold, Split View,
    /// rotation), so the coordinator can re-resolve the column count.
    var onContentWidthChange: (() -> Void)?
    /// Bracket the layout pass that reflows the grid for a new width. The
    /// first fires before the layout re-prepares, while it still holds the
    /// old frames, so the coordinator can note which photo is at the top;
    /// the second fires right after, so it can put that photo back before
    /// the frame is drawn. Without them the scroll offset stays the same
    /// number of points while every row above it changes height, and a
    /// rotation lands on photos far from the ones being looked at.
    var onContentWidthWillReflow: (() -> Void)?
    var onContentWidthDidReflow: (() -> Void)?
    private var reportedContentWidth: CGFloat = 0
    private var laidOutContentWidth: CGFloat = 0
    /// The width the layout's frames were last built for is the width the
    /// view has now — false between a resize landing and the layout pass
    /// that reflows for it.
    var isWidthSettled: Bool {
        laidOutContentWidth > 0 && currentContentWidth == laidOutContentWidth
    }
    /// Cleared by the coordinator on the first user interaction — from then on
    /// the scroll position belongs to the user, not to the anchor.
    var needsAnchor = true

    private var currentContentWidth: CGFloat {
        bounds.width - adjustedContentInset.left - adjustedContentInset.right
    }

    override func layoutSubviews() {
        let width = currentContentWidth
        let reflows = laidOutContentWidth > 0 && width > 0 && width != laidOutContentWidth
        if reflows { onContentWidthWillReflow?() }
        super.layoutSubviews()
        if width > 0 { laidOutContentWidth = width }
        if reflows { onContentWidthDidReflow?() }
        reportContentWidthIfChanged()
        requestAnchor()
    }

    /// Nothing in the grid takes keyboard focus (see `allowsFocus` in
    /// `makeUIView`), so the focus engine is told so up front instead of
    /// asking each cell and each of its subviews on every focus update.
    override func focusItems(in rect: CGRect) -> [any UIFocusItem] { [] }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        reportContentWidthIfChanged()
        requestAnchor()
    }

    override func adjustedContentInsetDidChange() {
        super.adjustedContentInsetDidChange()
        reportContentWidthIfChanged()
        requestAnchor()
    }

    private func reportContentWidthIfChanged() {
        let width = currentContentWidth
        guard width > 0, width != reportedContentWidth else { return }
        reportedContentWidth = width
        onContentWidthChange?()
    }

    private func requestAnchor() {
        guard needsAnchor, bounds.height > 0 else { return }
        onAnchorNeeded?()
    }
}

// MARK: - Section header

/// Pinned section header: a compact glass capsule token, legible over
/// scrolling photos without covering the full row width. Hosted in the
/// collection view's supplementary views via UIHostingConfiguration.
struct GridSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .themeCaps(.caption, tight: true)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, AppTheme.Spacing.sm)
            .padding(.vertical, 5)
            .glassBackground(Capsule())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The iPad frame's day header (FS-21.02 §1, board `Main`): "Monday,
/// September 28" 20 semibold, the place in secondary beside it, the count at
/// the row's end — a plain row that scrolls with its photos, as on the Mac.
struct FrameDayHeaderRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let detail: String?
    let count: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm) {
            Text(title)
                .font(.title3.weight(.semibold))
                .layoutPriority(1)
                // The row is the layout's fixed 48: at the accessibility
                // sizes the words shrink before they cut.
                .minimumScaleFactor(0.6)
            // At the accessibility sizes the fixed row has room for the
            // date and the count only: the place gives way (R2 a11y).
            if let detail, !dynamicTypeSize.isAccessibilitySize {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: AppTheme.Spacing.md)
            Text(count)
                .font(theme.label(.subheadline))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, AppTheme.Spacing.sm)
        .padding(.bottom, AppTheme.Spacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Low-priority informational footer shown only after the final grid item.
/// Tertiary system text adapts to Light/Dark Mode without competing with the
/// photos or the active-condition controls.
private struct GridTrailingFooter: View {
    let text: String

    var body: some View {
        Text(text)
            .themeCaps(.caption, tight: true)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .accessibilityLabel(text)
    }
}

// MARK: - Cell

/// One square grid cell, pure UIKit for scroll performance: thumbnail +
/// file-type badge + bottom metadata line over a gradient + video duration +
/// selection UI.
final class PhotoGridCell: UICollectionViewCell {
    static var reuseId: String { "PhotoGridCell" }

    /// Cells narrower than this hide the metadata line.
    private static var metadataMinCellWidth: CGFloat { 90 }
    /// The metadata line's font, shared with the fit measurement in
    /// `fittedMetadataLine(_:width:)`. Monospaced: the camera's readout
    /// (DESIGN.md §2a), and `f/1.8` and `f/11` line up tile to tile.
    private static let metadataFont = UIFont.monospacedSystemFont(ofSize: 10, weight: .medium)
    /// Horizontal inset of the metadata line on each side of the cell.
    private static var metadataInset: CGFloat { 6 }
    /// What the metadata line gives up on its trailing side while selecting:
    /// the selection circle sits on the same baseline, 26pt in from the edge.
    private static var selectionBadgeClearance: CGFloat { 24 }

    private let imageView = UIImageView()
    private let gradient = CAGradientLayer()
    private let metadataLabel = UILabel()
    private let fileTypeBadge = UILabel()
    private let videoBadge = UILabel()
    /// Favorite / Live Photo / Portrait / RAW-pair status glyphs, as Photos
    /// stamps on a tile. Sits bottom-left, clear of the metadata line's text.
    private let statusBadges = UIStackView()
    private let selectionBorder = UIView()
    private let selectionBadge = UIImageView()
    /// A file only in the cloud (FS-19.01b §4): no picture until the user
    /// opens it, so the tile shows the cloud glyph and the file's name.
    private let cloudGlyph = UIImageView(image: UIImage(systemName: "icloud.and.arrow.down"))
    private let cloudName = UILabel()
    private var accessibilityCloudName: String?

    private var requestId: PHImageRequestID?
    private var requestedAssetId: String?
    private var lastRequestedPixelWidth: CGFloat = 0
    /// The asset and pixel size of the current request, kept so the idle-time
    /// network upgrade asks for exactly what the local pass asked for.
    private var requestedAsset: PHAsset?
    private var requestedTargetSize: CGSize = .zero
    /// The size asked of a tile that has no asset of its own.
    private var fileTileSize: CGSize = .zero
    /// Next rung of the thumbnail ladder (see `PhotoLibraryService.requestThumbnail`)
    /// for a tile whose last final was undersized. Runs only while the grid is
    /// at rest; each rung is attempted once per configure, so an offline
    /// device does not retry the same tile at every scroll stop.
    private enum UpgradePass {
        case exactLocal
        case network
    }
    private var pendingUpgrade: UpgradePass?
    private var upgradeRequestId: PHImageRequestID?
    private weak var photoLibrary: PhotoLibraryService?
    /// Identity + in-flight lookup of the lazy badge fill: the fetch result
    /// only applies while the cell still shows the asset it was started for.
    private var configuredAssetId: String?
    /// Drawn without its PHAsset (the chunk was still loading): the tile the
    /// asset-load signal re-renders.
    private(set) var isMissingAsset = false
    private var badgeFetchTask: Task<Void, Never>?
    private var accessibilityMediaLabel = "Photo"
    private var accessibilityUploaded = false
    private var accessibilityUnsupportedRAW = false
    private var accessibilityMarks: String?
    /// A Rejected tile shows its photo at 45 % (FS-01.12 §7).
    private var isRejected = false
    private var isSelectedForDim = false
    private static let rejectedImageAlpha: CGFloat = 0.45
    private var accessibilityMetadataLine: String?
    /// The metadata values the line is fitted from, kept so the line can be
    /// refitted when the selection circle comes and goes.
    private var metadataFragments: [String] = []
    private var metadataCellWidth: CGFloat = 0
    private var showsSelectionBadge = false
    private var accessibilityFileType: String?

    override init(frame: CGRect) {
        super.init(frame: frame)

        // A pointer over a tile should say which tile it is over. This is the
        // screen a photographer with a Magic Keyboard and trackpad spends the
        // most time on, and it was the one surface with no pointer feedback
        // at all. `.highlight` rather than `.lift`: a tile is flush with its
        // neighbours, and lifting one out of a dense mosaic reads as a drag
        // already having started.
        if #available(iOS 17.0, *) {
            hoverStyle = .init(effect: .highlight)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(pictureChanged), name: .photoPictureChanged, object: nil)

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        contentView.addSubview(imageView)

        gradient.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.55).cgColor,
        ]
        contentView.layer.addSublayer(gradient)

        metadataLabel.font = Self.metadataFont
        metadataLabel.textColor = .white
        contentView.addSubview(metadataLabel)

        fileTypeBadge.font = .monospacedSystemFont(ofSize: 9, weight: .bold)
        fileTypeBadge.textColor = .white
        // The same tag `PhotoOverlayPill(.tag)` draws in SwiftUI; its colour
        // comes with the theme (`applyTheme`).
        fileTypeBadge.layer.cornerRadius = PhotoOverlayPillMetrics.tagRadius
        fileTypeBadge.clipsToBounds = true
        fileTypeBadge.textAlignment = .center
        contentView.addSubview(fileTypeBadge)

        videoBadge.font = .monospacedSystemFont(ofSize: 10, weight: .semibold)
        videoBadge.textColor = .white
        videoBadge.layer.cornerRadius = 8
        videoBadge.clipsToBounds = true
        videoBadge.textAlignment = .center
        contentView.addSubview(videoBadge)

        statusBadges.axis = .horizontal
        statusBadges.spacing = 3
        statusBadges.alignment = .center
        contentView.addSubview(statusBadges)

        selectionBorder.layer.borderWidth = 3
        selectionBorder.isUserInteractionEnabled = false
        contentView.addSubview(selectionBorder)

        selectionBadge.preferredSymbolConfiguration = .init(pointSize: 18, weight: .semibold)
        selectionBadge.backgroundColor = .clear
        contentView.addSubview(selectionBadge)

        cloudGlyph.preferredSymbolConfiguration = .init(pointSize: 22, weight: .regular)
        cloudGlyph.contentMode = .center
        cloudGlyph.isHidden = true
        contentView.insertSubview(cloudGlyph, aboveSubview: imageView)
        cloudName.font = .preferredFont(forTextStyle: .caption2)
        cloudName.textAlignment = .center
        cloudName.lineBreakMode = .byTruncatingMiddle
        cloudName.isHidden = true
        contentView.insertSubview(cloudName, aboveSubview: cloudGlyph)

        contentView.clipsToBounds = true
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Set by the grid on every configure; a cell has no environment.
    var theme: Theme = .darkroom {
        didSet { if theme.id != oldValue.id { applyTheme() } }
    }

    /// Everything on the tile a theme decides: the placeholder behind a
    /// loading photo, the badges over it, the selection outline, the
    /// not-downloaded glyph.
    private func applyTheme() {
        imageView.backgroundColor = theme.uiColor(theme.surface)
        fileTypeBadge.backgroundColor = theme.uiColor(theme.overlayPill)
        videoBadge.backgroundColor = theme.uiColor(theme.overlayPill)
        selectionBorder.layer.borderColor = theme.uiColor(theme.accent).cgColor
        cloudGlyph.tintColor = theme.uiColor(theme.textSecondary)
        cloudName.textColor = theme.uiColor(theme.textSecondary)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = contentView.bounds
        selectionBorder.frame = contentView.bounds
        cloudGlyph.frame = contentView.bounds
        cloudName.frame = CGRect(x: 4, y: contentView.bounds.height - 18, width: contentView.bounds.width - 8, height: 14)
        let labelHeight: CGFloat = 20
        metadataLabel.frame = CGRect(
            x: Self.metadataInset, y: contentView.bounds.height - labelHeight + 1,
            width: Self.metadataLineWidth(cellWidth: contentView.bounds.width, isSelecting: showsSelectionBadge),
            height: labelHeight - 5
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = CGRect(
            x: 0, y: contentView.bounds.height - 24,
            width: contentView.bounds.width, height: 24
        )
        CATransaction.commit()
        let fileTypeSize = fileTypeBadge.intrinsicContentSize
        let fileTypeWidth = fileTypeBadge.isHidden
            ? 0
            : min(fileTypeSize.width + 10, contentView.bounds.width - 8)
        fileTypeBadge.frame = CGRect(
            x: 4, y: 4,
            width: max(0, fileTypeWidth), height: 16
        )

        let badgeSize = videoBadge.intrinsicContentSize
        let videoWidth = min(badgeSize.width + 10, contentView.bounds.width - 8)
        let videoX = contentView.bounds.width - videoWidth - 4
        // Dense grids cannot fit both labels on one line. Keep file type in
        // its promised top-left position and drop duration to the next row.
        let videoY: CGFloat = videoX < fileTypeBadge.frame.maxX + 4 ? 22 : 4
        videoBadge.frame = CGRect(
            x: videoX, y: videoY,
            width: max(0, videoWidth), height: 16
        )
        selectionBadge.frame = CGRect(
            x: contentView.bounds.width - 26, y: contentView.bounds.height - 26,
            width: 22, height: 22
        )

        let statusSize = statusBadges.systemLayoutSizeFitting(
            UIView.layoutFittingCompressedSize
        )
        // Above the metadata line when there is one, otherwise on the bottom
        // edge itself — either way the glyphs stay over the dark gradient.
        let statusBottom = metadataLabel.isHidden
            ? contentView.bounds.height - 4
            : metadataLabel.frame.minY - 2
        statusBadges.frame = CGRect(
            x: 5,
            y: max(0, statusBottom - statusSize.height),
            width: statusSize.width,
            height: statusSize.height
        )
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelRequest()
        imageView.image = nil
        imageView.alpha = 1
        isRejected = false
        isSelectedForDim = false
        accessibilityMarks = nil
        requestedAssetId = nil
        requestedAsset = nil
        requestedTargetSize = .zero
        lastRequestedPixelWidth = 0
        pendingUpgrade = nil
        badgeFetchTask?.cancel()
        badgeFetchTask = nil
        configuredAssetId = nil
        fileTypeBadge.text = nil
        fileTypeBadge.isHidden = true
        accessibilityMetadataLine = nil
        accessibilityFileType = nil
    }

    func configure(
        item: some PhotoGridDisplayable,
        asset: PHAsset?,
        cellWidth: CGFloat,
        targetSize: CGSize,
        isSelecting: Bool,
        isSelected: Bool,
        photoLibrary: PhotoLibraryService,
        displayOptions: GridMetadataDisplayOptions,
        lazyMetadataProvider: ((String) async -> (any PhotoGridDisplayable)?)? = nil,
        isUploaded: Bool = false,
        isUnsupportedRAW: Bool = false,
        marks: PhotoMarkSummary? = nil
    ) {
        self.photoLibrary = photoLibrary
        configuredAssetId = item.assetId
        isMissingAsset = asset == nil
        badgeFetchTask?.cancel()
        badgeFetchTask = nil
        let isCloudPlaceholder = photoLibrary.fileThumbnails.isCloudPlaceholder(item.assetId)
        applyCloudPlaceholder(isCloudPlaceholder ? (item.originalFilename ?? "") : nil, showsName: cellWidth >= 60)

        let showsBadge = cellWidth >= Self.metadataMinCellWidth && !isCloudPlaceholder
        metadataCellWidth = cellWidth
        showsSelectionBadge = isSelecting
        applyBadge(fragments: showsBadge ? Self.metadataFragments(for: item, options: displayOptions) : [])
        accessibilityMediaLabel = item.mediaType == 2 ? "Video" : "Photo"
        applyFileTypeBadge(
            displayOptions.showsFileTypeBadge && !isCloudPlaceholder ? item.fileTypeBadgeText : nil
        )

        // Item is missing exposure or source filename fields — typically a
        // tile the index run hasn't reached (or has filled since this list
        // loaded). Ask for a fresh row and update just this cell when it arrives.
        if let lazyMetadataProvider, !isCloudPlaceholder,
           Self.needsLazyMetadata(item, options: displayOptions, showsMetadataLine: showsBadge) {
            let assetId = item.assetId
            badgeFetchTask = Task { [weak self] in
                guard let fetched = await lazyMetadataProvider(assetId) else { return }
                guard let self, !Task.isCancelled,
                      self.configuredAssetId == assetId else { return }
                if showsBadge {
                    self.applyBadge(fragments: Self.metadataFragments(for: fetched, options: displayOptions))
                }
                self.applyFileTypeBadge(
                    displayOptions.showsFileTypeBadge ? fetched.fileTypeBadgeText : nil
                )
            }
        }

        applyStatusBadges(for: asset, isUploaded: isUploaded, isUnsupportedRAW: isUnsupportedRAW, marks: marks)
        isRejected = marks?.flag == .reject

        if let asset, asset.mediaType == .video {
            videoBadge.text = asset.duration > 0
                ? "▶ \(MetadataFormatter.duration(asset.duration))" : "▶"
            videoBadge.isHidden = false
        } else {
            videoBadge.isHidden = true
        }

        updateSelection(isSelecting: isSelecting, isSelected: isSelected)

        requestThumbnail(asset: asset, targetSize: targetSize)
        setNeedsLayout()
    }

    /// Lightweight swipe-select update. Deliberately leaves the thumbnail,
    /// metadata task and video badge untouched.
    func updateSelection(isSelecting: Bool, isSelected: Bool) {
        if showsSelectionBadge != isSelecting {
            showsSelectionBadge = isSelecting
            refitMetadataLine()
            setNeedsLayout()
        }
        selectionBorder.isHidden = !(isSelecting && isSelected)
        selectionBadge.isHidden = !isSelecting
        // Selected thumbnail dims slightly, iOS Photos style, so the accent
        // border and check read clearly over it.
        isSelectedForDim = isSelecting && isSelected
        applyImageAlpha()
        // The check is drawn, so VoiceOver needs it said.
        if isSelecting && isSelected {
            accessibilityTraits.insert(.selected)
        } else {
            accessibilityTraits.remove(.selected)
        }
        let base = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        if isSelected {
            // White check on an accent-filled disc, iOS Photos style. Palette:
            // layer 0 = check (white), layer 1 = filled circle (accent).
            selectionBadge.image = UIImage(systemName: "checkmark.circle.fill")
            selectionBadge.preferredSymbolConfiguration = base.applying(
                UIImage.SymbolConfiguration(
                    paletteColors: [.white, theme.uiColor(theme.accent)]
                )
            )
        } else {
            selectionBadge.image = UIImage(systemName: "circle")
            selectionBadge.preferredSymbolConfiguration = base
            selectionBadge.tintColor = .white
        }
    }

    /// Rejected dims harder than a selection, and wins over it.
    private func applyImageAlpha() {
        imageView.alpha = isRejected ? Self.rejectedImageAlpha : (isSelectedForDim ? 0.82 : 1)
    }

    /// Single write point for the metadata overlay (sync configure and the
    /// async lazy fill), so label, gradient, and accessibility stay in step.
    /// VoiceOver reads every value; only the drawn line is fitted.
    private func applyBadge(fragments: [String]) {
        metadataFragments = fragments
        accessibilityMetadataLine = MetadataFormatter.metadataLine(fragments)
        refitMetadataLine()
        updateAccessibilityLabel()
    }

    private func refitMetadataLine() {
        let width = Self.metadataLineWidth(cellWidth: metadataCellWidth, isSelecting: showsSelectionBadge)
        let line = Self.fittedMetadataLine(metadataFragments, width: width)
        metadataLabel.text = line
        metadataLabel.isHidden = line == nil
        gradient.isHidden = line == nil
    }

    private static func metadataLineWidth(cellWidth: CGFloat, isSelecting: Bool) -> CGFloat {
        cellWidth - metadataInset * 2 - (isSelecting ? selectionBadgeClearance : 0)
    }

    /// Status glyphs for one asset. Everything here reads a property PhotoKit
    /// already has in memory (`isFavorite`, `mediaSubtypes`), so it costs
    /// nothing on a scrolling grid.
    ///
    /// No "edited" glyph: PhotoKit exposes no adjustment flag on `PHAsset`, and
    /// the only way to tell is to enumerate `PHAssetResource`s per asset, which
    /// is far too expensive per cell.
    private func applyStatusBadges(
        for asset: PHAsset?, isUploaded: Bool, isUnsupportedRAW: Bool, marks: PhotoMarkSummary? = nil
    ) {
        for view in statusBadges.arrangedSubviews {
            statusBadges.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        accessibilityUploaded = isUploaded && asset != nil
        accessibilityUnsupportedRAW = isUnsupportedRAW && asset != nil
        accessibilityMarks = marks.flatMap { MarkCopy.accessibility($0) }
        updateAccessibilityLabel()
        guard let asset else {
            statusBadges.isHidden = statusBadges.arrangedSubviews.isEmpty
            return
        }
        var symbols: [String] = []
        // First: the one glyph that says something is wrong (FS-28.04 §3).
        // A mark only — the tile still opens the viewer.
        if isUnsupportedRAW { symbols.append("exclamationmark.triangle.fill") }
        // Then the user's own marks (FS-01.12 §7): flag, heart, ★N.
        if let flag = marks?.flag { symbols.append(flag == .pick ? "flag.fill" : "xmark") }
        if asset.isFavorite { symbols.append("heart.fill") }
        let starIndex = symbols.count
        let stars = marks?.rating ?? 0
        let subtypes = asset.mediaSubtypes
        if subtypes.contains(.photoLive) { symbols.append("livephoto") }
        if subtypes.contains(.photoDepthEffect) { symbols.append("camera.aperture") }
        if subtypes.contains(.photoPanorama) { symbols.append("pano") }
        if subtypes.contains(.photoHDR) { symbols.append("sparkles") }
        if subtypes.contains(.videoHighFrameRate) { symbols.append("slowmo") }
        if subtypes.contains(.videoTimelapse) { symbols.append("timelapse") }
        // Last, after what the photo *is*: this is where a copy of it lives.
        if isUploaded { symbols.append("externaldrive.fill.badge.checkmark") }

        guard !symbols.isEmpty || stars > 0 else {
            statusBadges.isHidden = statusBadges.arrangedSubviews.isEmpty
            setNeedsLayout()
            return
        }
        let configuration = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        for (index, symbol) in symbols.enumerated() {
            if index == starIndex, stars > 0 { statusBadges.addArrangedSubview(Self.starBadge(stars, configuration)) }
            let view = UIImageView(image: UIImage(systemName: symbol, withConfiguration: configuration))
            view.tintColor = .white
            view.contentMode = .center
            // A hairline shadow keeps white glyphs readable on a pale photo,
            // the same trick the metadata line's gradient does for its text.
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = 0.6
            view.layer.shadowRadius = 1.5
            view.layer.shadowOffset = .zero
            statusBadges.addArrangedSubview(view)
        }
        if starIndex == symbols.count, stars > 0 {
            statusBadges.addArrangedSubview(Self.starBadge(stars, configuration))
        }
        statusBadges.isHidden = false
        setNeedsLayout()
    }

    /// `★4`: a 10pt star and the count in caption2 semibold, white with the
    /// same hairline shadow as every status glyph.
    private static func starBadge(_ stars: Int, _ configuration: UIImage.SymbolConfiguration) -> UIView {
        let star = UIImageView(image: UIImage(systemName: "star.fill", withConfiguration: configuration))
        star.tintColor = .white
        star.contentMode = .center
        let count = UILabel()
        count.text = "\(stars)"
        count.font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption2).pointSize, weight: .semibold)
        count.textColor = .white
        let badge = UIStackView(arrangedSubviews: [star, count])
        badge.axis = .horizontal
        badge.spacing = 1
        badge.alignment = .center
        for view in [star, count] { applyGlyphShadow(to: view) }
        return badge
    }

    /// A hairline shadow keeps a light glyph readable on a pale photo — the
    /// same trick the metadata line's gradient does for its text.
    private static func applyGlyphShadow(to view: UIView) {
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.6
        view.layer.shadowRadius = 1.5
        view.layer.shadowOffset = .zero
    }

    private func applyCloudPlaceholder(_ name: String?, showsName: Bool) {
        cloudGlyph.isHidden = name == nil
        cloudName.isHidden = name == nil || !showsName
        cloudName.text = name
        accessibilityCloudName = name
        if name != nil { fileTypeBadge.isHidden = true }
        updateAccessibilityLabel()
    }

    private func applyFileTypeBadge(_ text: String?) {
        fileTypeBadge.text = text
        fileTypeBadge.isHidden = text == nil
        accessibilityFileType = text
        updateAccessibilityLabel()
        setNeedsLayout()
    }

    private func updateAccessibilityLabel() {
        isAccessibilityElement = true
        let components: [String?] = [
            accessibilityMediaLabel,
            accessibilityFileType.map { "file type \($0)" },
            accessibilityMetadataLine,
            accessibilityUnsupportedRAW ? String(localized: "RAW not supported by iOS", comment: "VoiceOver: grid tile of a RAW photo this iOS version can't decode") : nil,
            accessibilityUploaded ? String(localized: "On server", comment: "VoiceOver: grid tile of a photo whose every original file is on a server source (FS-19.07 §8)") : nil,
            accessibilityMarks,
        ]
        if let accessibilityCloudName {
            accessibilityLabel = String(localized: "\(accessibilityCloudName), in iCloud, not downloaded",
                                        comment: "VoiceOver: grid tile of a folder file that is only in the cloud; the argument is its file name")
            return
        }
        accessibilityLabel = components.compactMap { $0 }.joined(separator: ", ")
    }

    /// Requests the thumbnail sized to the cell. Re-requests only when the
    /// asset changed or the cell grew materially (density step to fewer
    /// columns) — the old image stays visible until the sharper one arrives.
    /// A photo only in a folder, on a drive or on a server has no asset: its
    /// tile comes from the shared preview cache (FS-19.01b §5), decoded off
    /// the main thread once.
    private func paintFileThumbnail() {
        guard let photoLibrary, let id = configuredAssetId else { return }
        if photoLibrary.fileThumbnails.photosCopyId(of: id) != nil { return paintPhotosCopy(of: id, from: photoLibrary) }
        guard photoLibrary.fileThumbnails.hasThumbnail(for: id) else { return }
        let index = photoLibrary.fileThumbnails
        Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) { index.image(for: id) }.value
            guard let self, self.configuredAssetId == id else { return }
            self.imageView.image = image.map { photoLibrary.turned($0, of: id) }
        }
    }

    /// A photo in a folder and in Photos that goes by the folder's id: the
    /// Photos copy has the edit the file lacks (FS-05.05 AC-98). The picture
    /// on the tile stays until the new one comes.
    private func paintPhotosCopy(of id: String, from photoLibrary: PhotoLibraryService) {
        let size = fileTileSize
        Task { [weak self] in
            guard let copy = await photoLibrary.photosCopyForTile(of: id),
                  let self, self.configuredAssetId == id, self.requestedAsset == nil else { return }
            self.cancelRequest()
            self.requestId = photoLibrary.requestThumbnail(
                for: copy, targetSize: size, allowNetwork: false
            ) { [weak self] image, delivery in
                guard let self, self.configuredAssetId == id, self.requestedAsset == nil else { return }
                if let image { self.imageView.image = photoLibrary.turned(image, of: id) }
                if delivery.isFinal { self.requestId = nil }
            }
        }
    }

    /// Same photo, new picture (Rotate, Revert to Original): the tile's id did not
    /// change, so nothing else would ask for it again.
    @objc private func pictureChanged(_ note: Notification) {
        guard let id = note.object as? String, id == configuredAssetId else { return }
        guard let requestedAsset, id == requestedAssetId else { return paintFileThumbnail() }
        let size = requestedTargetSize
        requestedAssetId = nil
        requestThumbnail(asset: requestedAsset, targetSize: size)
    }

    private func requestThumbnail(asset: PHAsset?, targetSize: CGSize) {
        guard let asset, let photoLibrary else {
            cancelRequest()
            imageView.image = nil
            // Clear the request identity too: the asset is only missing because
            // its chunk is still resolving, and leaving the id set would make
            // the re-configure that follows look like "same asset, nothing to
            // do" — the tile would stay grey until it was reused.
            requestedAssetId = nil
            requestedAsset = nil
            requestedTargetSize = .zero
            lastRequestedPixelWidth = 0
            pendingUpgrade = nil
            fileTileSize = targetSize
            paintFileThumbnail()
            return
        }
        let assetChanged = asset.localIdentifier != requestedAssetId
        let needsUpgrade = targetSize.width > lastRequestedPixelWidth * 1.4
        guard assetChanged || needsUpgrade else { return }
        cancelRequest()
        pendingUpgrade = nil
        // A sharp rendition of this exact size already delivered once: paint it
        // now instead of clearing to grey and letting opportunistic delivery
        // fade a soft preview in first. This is what keeps a `reloadData` (the
        // first-paint slice growing into the whole library) from softening
        // every visible tile — cells are reused for different tiles there, so
        // they all clear and re-request at once.
        requestedAssetId = asset.localIdentifier
        requestedAsset = asset
        requestedTargetSize = targetSize
        lastRequestedPixelWidth = targetSize.width
        if let cached = photoLibrary.cachedThumbnail(
            for: asset.localIdentifier, width: targetSize.width
        ) {
            // Right asset, right pixel size — nothing left to ask PhotoKit for.
            imageView.image = cached
            return
        }
        if assetChanged { imageView.image = nil }
        // First rung: PhotoKit's nearest ready-made rendition, local-only — the
        // same request the prefetcher warms, so a scrolled-into tile is
        // usually a cache hit. Scrolling never triggers iCloud downloads.
        requestId = photoLibrary.requestThumbnail(
            for: asset, targetSize: targetSize, resizeMode: .fast, allowNetwork: false
        ) { [weak self] image, delivery in
            guard let self, self.requestedAssetId == asset.localIdentifier else { return }
            if let image {
                self.imageView.image = image
            }
            guard delivery.isFinal else { return }
            self.requestId = nil
            // Nearest rendition came up short of the cell. Keep it on screen
            // and climb the ladder once the grid is not moving.
            if !delivery.isSharp {
                self.pendingUpgrade = .exactLocal
                self.upgradeThumbnailIfIdle()
            }
        }
    }

    /// Runs the pending ladder rung — exact local, then network — for a tile
    /// whose last final was undersized. Only while the grid is at rest: the
    /// coordinator calls it when scrolling stops, and a final callback calls
    /// it directly when the grid was already still.
    func upgradeThumbnailIfIdle() {
        guard let pass = pendingUpgrade, upgradeRequestId == nil,
              let asset = requestedAsset, let photoLibrary
        else { return }
        if let scrollView = superview as? UIScrollView,
           scrollView.isDragging || scrollView.isDecelerating {
            return
        }
        pendingUpgrade = nil
        let allowNetwork = pass == .network
        upgradeRequestId = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: requestedTargetSize,
            resizeMode: .exact,
            allowNetwork: allowNetwork
        ) { [weak self] image, delivery in
            guard let self, self.requestedAssetId == asset.localIdentifier else { return }
            // Opportunistic delivery repeats the proxy first; only a rendition
            // with the cell's pixels is worth repainting over what is shown.
            if let image, delivery.isSharp {
                self.imageView.image = image
            }
            guard delivery.isFinal else { return }
            self.upgradeRequestId = nil
            // Exact local still short: the on-device best is an Optimize
            // Storage proxy, so the last rung fetches the cell-sized rendition.
            if !delivery.isSharp, !allowNetwork {
                self.pendingUpgrade = .network
                self.upgradeThumbnailIfIdle()
            }
        }
    }

    private func cancelRequest() {
        if let requestId {
            photoLibrary?.cancelThumbnailRequest(requestId)
        }
        requestId = nil
        if let upgradeRequestId {
            photoLibrary?.cancelThumbnailRequest(upgradeRequestId)
        }
        upgradeRequestId = nil
    }

    /// Only real values — never placeholders like `ISO -- · --mm`.
    private static func metadataFragments(
        for item: some PhotoGridDisplayable, options: GridMetadataDisplayOptions
    ) -> [String] {
        let focalValue = options.showsEquivalentFocalLength
            ? (item.equivalentFocalLength ?? item.focalLength)
            : item.focalLength
        return [
            options.showsISO ? item.iso.flatMap(MetadataFormatter.iso) : nil,
            options.showsFocal ? focalValue.flatMap(MetadataFormatter.focalLength) : nil,
            options.showsAperture ? item.aperture.flatMap(MetadataFormatter.aperture) : nil,
            options.showsShutter ? item.shutterSpeedDisplay : nil,
            options.showsMegapixels ? item.megapixels.flatMap(MetadataFormatter.megapixels) : nil,
            options.showsFileSize ? item.fileSize.flatMap(MetadataFormatter.fileSize) : nil,
        ].compactMap { $0 }
    }

    /// Trailing fields drop off whole until the line fits `width`, so a tile
    /// shows `ISO 400 · 35mm` rather than `ISO 400 · 35m…` — a cut value reads
    /// as a wrong one. The first field always stays; if even that is too long
    /// the label truncates it as before.
    private static func fittedMetadataLine(_ fragments: [String], width: CGFloat) -> String? {
        var fragments = fragments
        while fragments.count > 1,
              let line = MetadataFormatter.metadataLine(fragments),
              (line as NSString).size(withAttributes: [.font: metadataFont]).width > width {
            fragments.removeLast()
        }
        return MetadataFormatter.metadataLine(fragments)
    }

    /// Whether the visible cell needs one lazy row refresh. A data check, not
    /// a formatted-line check: hidden display fields must not cause needless
    /// fetches for rows that are already filled.
    private static func needsLazyMetadata(
        _ item: some PhotoGridDisplayable,
        options: GridMetadataDisplayOptions,
        showsMetadataLine: Bool
    ) -> Bool {
        let needsOverlay = showsMetadataLine
            && item.iso == nil && item.aperture == nil && item.shutterSpeedDisplay == nil
            && item.focalLength == nil && item.equivalentFocalLength == nil
        let needsFileType = options.showsFileTypeBadge && item.originalFilename == nil
        return needsOverlay || needsFileType
    }
}

/// Snapshot of the Settings display toggles for the tile overlay (same
/// UserDefaults keys as the Settings screen's @AppStorage). Loaded once and
/// refreshed on the defaults-change notification instead of five defaults
/// reads per cell configure.
struct GridMetadataDisplayOptions: Equatable {
    var showsFileTypeBadge: Bool
    var showsISO: Bool
    var showsAperture: Bool
    var showsShutter: Bool
    var showsFocal: Bool
    var showsMegapixels: Bool
    var showsFileSize: Bool
    var showsEquivalentFocalLength: Bool

    static func load(from defaults: UserDefaults = .standard) -> GridMetadataDisplayOptions {
        func flag(_ key: String, default defaultValue: Bool) -> Bool {
            defaults.object(forKey: key) as? Bool ?? defaultValue
        }
        return GridMetadataDisplayOptions(
            showsFileTypeBadge: flag(SettingsKeys.showFileTypeBadge, default: true),
            showsISO: flag("display.showISO", default: true),
            showsAperture: flag("display.showAperture", default: true),
            showsShutter: flag("display.showShutter", default: false),
            showsFocal: flag("display.showFocal", default: true),
            showsMegapixels: flag("display.showMegapixels", default: false),
            showsFileSize: flag("display.showFileSize", default: false),
            showsEquivalentFocalLength: flag("display.focalStyleEquivalent", default: false)
        )
    }
}

extension UIResponder {
    private static weak var foundFirstResponder: UIResponder?

    /// The responder holding the keys now, if any — found by sending a
    /// nil-targeted action, which UIKit delivers to the first responder.
    /// Also the Library list's (it claims the keys the grid's way).
    static var currentFirstResponder: UIResponder? {
        foundFirstResponder = nil
        UIApplication.shared.sendAction(#selector(captureFirstResponder(_:)), to: nil, from: nil, for: nil)
        return foundFirstResponder
    }

    @objc fileprivate func captureFirstResponder(_ sender: Any?) {
        UIResponder.foundFirstResponder = self
    }
}
