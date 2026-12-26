import Photos
import SwiftUI

/// Grid of the photos matching a smart album's saved criteria, with the
/// conditions shown as read-only tokens at the top. Structurally a sibling of
/// `AlbumDetailScreen` (same viewer / multi-select / compare / delete), but
/// driven by a `SmartAlbumDetailModel` (criteria query) instead of a
/// PhotoKit collection.
struct SmartAlbumDetailScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    /// The coordinator whose sheets are attached above this screen — the
    /// window root's, not `dependencies.assetActions`.
    @Environment(\.assetActions) private var assetActions
    @Environment(\.presentServerUpload) private var presentServerUpload
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppNavigation.self) private var navigation

    /// The album as saved — replaced in place when it is edited or renamed
    /// from this screen or anywhere else (FS-06.08 §3c D4, A1).
    @State var album: SmartAlbum
    @Environment(\.dismiss) private var dismiss
    /// ⋯ menu (FS-06.08 §3c D4/D5).
    @State private var isEditingAlbum = false
    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var isConfirmingDelete = false
    /// The album ShotDex shows in Photos, if any — the delete prompt says it stays.
    @State private var keptPhotosAlbum = false
    /// When the database signal last reloaded the grid (throttle, §3c A1).
    @State private var lastLiveReload = Date.distantPast
    @State private var lastLiveReloadDuration: TimeInterval = 0
    /// When the original check last reloaded the grid (throttle, FS-06.10).
    @State private var lastOriginalReload = Date.distantPast

    @State private var model: SmartAlbumDetailModel?
    /// Show in Photos App link, re-read after each sync pass (FS-06.12 §3).
    @State private var photosLink: SmartAlbumPhotosAlbum?
    @State private var viewerTarget: PhotoViewerTarget?
    /// Zoom from and back to the tapped tile (FS-02 §8 D5).
    @State private var viewerLink = PhotoViewerLink()
    /// Date of the photos under the top of the grid, shown under the title.
    @State private var visibleDate: String?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.isInShellFrame) private var isInShellFrame
    /// The iPad frame: the selection rides the toolbar (row 22i10).
    private var isFrame: Bool { isInShellFrame }
    /// Regular width: the name and date sit at the right end of the
    /// conditions bar, and the bar's own title row goes (user 2026-11-11).
    private var titleInBar: Bool { horizontalSizeClass == .regular && !album.query.isEmpty }

    @State private var isSelecting = false
    @State private var selectedIds: [String] = []
    /// The Filter menu's narrowing (FS-06.09) — screen state, so the next
    /// visit starts from the whole album.
    @State private var filter = AlbumFilter()
    @State private var isAdvancedFilterPresented = false
    @State private var compareRequest: CompareRequest?
    @State private var compressionPresentation: CompressionPresentation?
    @State private var videoCompressionRequest: VideoCompressionRequest?
    @State private var stackPresentation: PhotoStackPresentation?
    @State private var panoramaPresentation: PanoramaMergePresentation?
    @State private var multiEditPresentation: MultiEditPresentation?
    @State private var collagePresentation: CollagePresentation?
    @State private var quickVideoLaunch: QuickVideoLaunch?
    @State private var addToCollectionPresentation: AddToCollectionPresentation?
    @State private var swipeBaseline: [String] = []
    @State private var isDeleting = false
    @State private var deletionFlow = PhotoDeletionFlow()
    @State private var isDuplicating = false
    @State private var deleteErrorMessage: String?
    /// A selection that reaches a file or a server copy (FS-19.04 §2).
    @State private var sourceDeletion: DeletionTargetQueries.Request?
    /// Errors from the ⋯ actions (Export EXIF, Duplicate).
    @State private var actionErrorMessage: String?
    /// Set with `actionErrorMessage` when the failure has a better title than
    /// "Something Went Wrong" — e.g. *Name Already Used* after a rename.
    @State private var actionErrorTitle: String?
    /// A rename was refused for its name: OK on that alert reopens Rename
    /// with the text as typed, to fix one word rather than retype it.
    @State private var reopensRenameAfterAlert = false

    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3

    var body: some View {
        albumActions(filterWiring(content))
        // Empty while selecting, or the bar falls back to it once the
        // principal title below is cleared.
        .navigationTitle(isSelecting || titleInBar ? "" : album.name)
        .navigationBarTitleDisplayMode(.inline)
        // Title plus the date of what is on screen. The grid draws no date
        // headers any more, so this is where "when am I" lives.
        .toolbar {
            // Cleared while selecting, as in Library: the selection's own
            // Compare / Edit / ⋯ / × need the width, and on the pre-26 bar the
            // title otherwise lands against Edit and reads as part of it.
            ToolbarItem(placement: .principal) {
                if !isSelecting, !titleInBar {
                    GridNavigationTitle(title: album.name, subtitle: visibleDate)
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
        .frameSelectionKeys(isFrame && isSelecting)
        .onChange(of: selectionSnapshot) {
            navigation.selectionBar = isSelecting ? selectionBarModel() : nil
        }
        .onAppear {
            if isSelecting { navigation.selectionBar = selectionBarModel() }
            // An album on the Original rule asks for fresh answers (FS-06.10 §4).
            if album.query.usesOriginal { dependencies.originalPresenceCheck.screenOpened() }
        }
        .onDisappear {
            navigation.hidesTabBar = false
            if isSelecting { navigation.selectionBar = nil }
            if album.query.usesOriginal { dependencies.originalPresenceCheck.screenClosed() }
        }
        .safeAreaInset(edge: .top) {
            topAccessories
        }
        .task {
            if model == nil {
                let newModel = SmartAlbumDetailModel(album: album, dependencies: dependencies)
                await newModel.load()
                model = newModel
            }
        }
        .onChange(of: photoLibrary.assetChangeToken) {
            guard !isSelecting, let model else { return }
            Task {
                await model.load()
            }
        }
        .task(id: dependencies.photosAlbumSync.generation) {
            let links = SmartAlbumPhotosAlbumStore(database: dependencies.database)
            let id = album.id
            let link = await Task.detached { try? links.link(id) }.value
            // A newer generation's task replaced this one: keep its answer.
            guard !Task.isCancelled else { return }
            photosLink = link
        }
        // Each batch of the on-server check can move photos in or out of a
        // `Source is <server>` album, and moves its progress line (FS-19.07 §7).
        .task(id: "\(dependencies.onServerCheck.generation)-\(model != nil)") {
            guard let model else { return }
            await model.refreshOnServer(dependencies.onServerCheck, isLimited: photoLibrary.authorizationState == .limited)
            // Not tied to this task, for the same reason as below: the next
            // batch re-keys it.
            if !model.onServerLines.isEmpty, !isSelecting, !Task.isCancelled { Task { await model.load() } }
        }
        // Each batch of the original check can move photos in or out of an
        // `Original is …` album (FS-06.10 §3). At most one reload every 3 s:
        // a pass runs ~275 batches, and a grid reloading on each one
        // flickers. Other albums never read the check's generation.
        .task(id: "\(album.query.usesOriginal ? dependencies.originalPresenceCheck.generation : 0)-\(model != nil)-\(isSelecting)") {
            guard album.query.usesOriginal, let model, !isSelecting else { return }
            let wait = 3 - Date().timeIntervalSince(lastOriginalReload)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            lastOriginalReload = Date()
            // Not tied to this task: the next batch re-keys it, and a load
            // cut off half-way would drop the rows it had not read yet.
            Task { await model.load() }
        }
        // The Filter menu's "Original on This iPhone" on an album whose own
        // query does not already use the rule (that case is handled above).
        .watchesOriginalOnDevice(filter.criteria.originalOnDeviceOnly && !album.query.usesOriginal,
                                 isPaused: isSelecting) {
            await model?.load()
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
            // A smart album is a query the new photo may not match: open it in
            // Library (FS-01.09 §3).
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
        .fullScreenCover(item: $collagePresentation) { presentation in
            CollageScreen(assets: presentation.assets)
        }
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
            actionErrorTitle ?? String(localized: "Something Went Wrong"),
            isPresented: Binding(
                get: { actionErrorMessage != nil },
                set: { if !$0 { actionErrorMessage = nil; actionErrorTitle = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                if reopensRenameAfterAlert {
                    reopensRenameAfterAlert = false
                    isRenaming = true
                }
            }
        } message: {
            Text(actionErrorMessage ?? "")
        }
        .sensoryFeedback(.selection, trigger: selectedIds.count)
    }

    // MARK: Album actions (FS-06.08 §3c)

    /// The ⋯ menu's sheets and prompts, and the live refresh — kept out of
    /// `body` so it type-checks.
    private func albumActions(_ content: some View) -> some View {
        content
            // Live (FS-06.08 §3c A1): an index batch, a mark, an edit or rename of
            // this album from anywhere — the grid and the name follow without
            // leaving. Bursts fold into one read, at most one every 2 s, and not
            // while selecting (the selection must not shift under the finger).
            .task(id: model != nil) {
                guard let model else { return }
                for await _ in DatabaseChangeSignal.changes(in: dependencies.database,
                                                            tables: ["photo_metadata", "smart_albums", "photo_flag", "pending_photo_rating"]) {
                    // At least 2 s apart, and at least four times as long as
                    // the last read took: an Also on Server album at 55,000
                    // photos reads for seconds, and re-reading it after every
                    // index batch kept the reader pool and the screen busy.
                    let spacing = max(2, lastLiveReloadDuration * 4)
                    let wait = spacing - Date().timeIntervalSince(lastLiveReload)
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                    guard !Task.isCancelled else { return }
                    if isSelecting { continue }
                    lastLiveReload = Date()
                    await refreshFromStore(model)
                    lastLiveReloadDuration = Date().timeIntervalSince(lastLiveReload)
                }
            }
            .formSheet(isPresented: $isEditingAlbum) {
                // Saving writes `smart_albums`; the live signal above brings the
                // new conditions and name into this screen.
                SmartAlbumEditorSheet(existing: album, dependencies: dependencies) {}
            }
            .alert(String(localized: "Rename Smart Album", comment: "Alert title"), isPresented: $isRenaming) {
                TextField(String(localized: "Name", comment: "Rename smart album field"), text: $renameText)
                Button("Cancel", role: .cancel) {}
                Button(String(localized: "Rename", comment: "Rename smart album: confirm")) { rename() }
                    .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog(
                String(localized: "Delete “\(album.name)”?", comment: "Delete smart album prompt"),
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button(String(localized: "Delete Smart Album", comment: "Delete smart album: confirm"), role: .destructive) { deleteAlbum() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(keptPhotosAlbum
                    ? String(localized: "This deletes the smart album. The album “\(album.name)” stays in the Photos app, but it no longer updates.", comment: "Delete smart album that is shown in Photos")
                    : String(localized: "The photos stay in your library and in other albums.", comment: "Delete smart album prompt message"))
            }
    }

    /// Re-reads the album row and the grid after the database moved: a new
    /// name or new conditions land in place; a deleted album closes.
    private func refreshFromStore(_ model: SmartAlbumDetailModel) async {
        let store = dependencies.smartAlbumStore
        let id = album.id
        let fresh = await Task.detached(priority: .userInitiated) { try? store.fetch(id: id) }.value
        guard let fresh else {
            dismiss()
            return
        }
        if fresh != album { album = fresh }
        if fresh.query != model.query {
            await model.setQuery(fresh.query)
        } else {
            await model.load()
        }
    }

    private var albumMenu: some View {
        Menu {
            Button {
                isEditingAlbum = true
            } label: {
                Label(String(localized: "Edit Smart Album…", comment: "Smart album ⋯ menu"), systemImage: "slider.horizontal.3")
            }
            Button {
                renameText = album.name
                isRenaming = true
            } label: {
                Label(String(localized: "Rename…", comment: "Smart album ⋯ menu"), systemImage: "pencil")
            }
            Button {
                duplicateAlbum()
            } label: {
                Label(String(localized: "Duplicate", comment: "Smart album ⋯ menu"), systemImage: "plus.square.on.square")
            }
            Button {
                let ids = model?.items.map(\.assetId) ?? []
                quickVideoLaunch = QuickVideoLaunch(title: album.name) { PhotoLibraryService.fetchAssets(ids: ids) }
            } label: {
                Label(String(localized: "Make Video", comment: "Smart album ⋯ menu (FS-12.19)"), systemImage: "play.rectangle.on.rectangle")
            }
            .disabled((model?.items.count ?? 0) < 2)
            Divider()
            Button(role: .destructive) {
                let links = SmartAlbumPhotosAlbumStore(database: dependencies.database)
                let id = album.id
                Task {
                    let link = await Task.detached { try? links.link(id) }.value
                    keptPhotosAlbum = link?.collectionLocalId != nil
                    isConfirmingDelete = true
                }
            } label: {
                Label(String(localized: "Delete Smart Album", comment: "Smart album ⋯ menu"), systemImage: "trash")
            }
        } label: {
            Label(String(localized: "More", comment: "Smart album ⋯ button"), systemImage: "ellipsis")
        }
        .accessibilityLabel(String(localized: "More", comment: "Smart album ⋯ button"))
    }

    private func rename() {
        do {
            if let renamed = try dependencies.smartAlbumStore.rename(id: album.id, to: renameText) {
                album = renamed
                dependencies.photosAlbumSync.setNeedsSync()
            }
        } catch {
            // `renameText` keeps what was typed; OK reopens the prompt with it.
            reopensRenameAfterAlert = error is SmartAlbumStore.NameError
            showAlbumActionFailure(error)
        }
    }

    private func duplicateAlbum() {
        do {
            try dependencies.smartAlbumStore.duplicate(id: album.id)
            dependencies.photosAlbumSync.setNeedsSync()
        } catch {
            showAlbumActionFailure(error)
        }
    }

    private func deleteAlbum() {
        do {
            try dependencies.smartAlbumStore.delete(id: album.id)
            dependencies.photosAlbumSync.linksChanged()
            dismiss()
        } catch {
            showAlbumActionFailure(error)
        }
    }

    /// A rename, duplicate or delete failed: a taken or empty name says so
    /// in its own title, with the name as typed (FS-06.08 AC-32).
    private func showAlbumActionFailure(_ error: Error) {
        let alert = SmartAlbumStore.failureAlert(
            for: error,
            fallbackTitle: String(localized: "Couldn’t Change Smart Album", comment: "Alert title: rename or duplicate failed"))
        actionErrorTitle = alert.title
        actionErrorMessage = alert.message
    }

    // MARK: Grid

    @ViewBuilder
    private var content: some View {
        if let model {
            photoGrid(model)
                .overlay {
                    if filter.isActive, model.items.isEmpty, !model.isLoading {
                        FilterEmptyState { filter.clear() }
                    }
                }
        } else {
            ProgressView().progressTint()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 80)
        }
    }

    /// Filter state into the model, and picks the new filter hides out of the
    /// selection (FS-01.06 §2) — kept out of `body` so it type-checks.
    private func filterWiring(_ content: some View) -> some View {
        content
            .formSheet(isPresented: $isAdvancedFilterPresented) {
                if let model {
                    // Inside the album: Apply, the album's own count, no Save.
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
            // SwiftUI cancels the previous call when the filter changes again
            // or the screen goes away.
            .task(id: filter) {
                await model?.setFilter(filter)
            }
            .onChange(of: model?.contentGeneration) {
                guard isSelecting, !selectedIds.isEmpty, let model else { return }
                let showing = Set(model.items.lazy.map(\.assetId))
                let kept = selectedIds.filter(showing.contains)
                if kept.count != selectedIds.count { selectedIds = kept }
            }
    }

    /// The original check's progress, for an album on the Original rule.
    /// `In Photos · 8,412 photos · Updated 2 min ago`, or what it is doing.
    private var photosAlbumLine: PhotosAlbumSyncLine.Line? {
        guard let photosLink else { return nil }
        return PhotosAlbumSyncLine.line(
            state: photosLink.state, isEnabled: photosLink.isEnabled, assetCount: photosLink.assetCount,
            lastSyncedAt: photosLink.lastSyncedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            progress: dependencies.photosAlbumSync.progress[album.id])
    }

    private var originalLine: String? {
        guard album.query.usesOriginal || filter.criteria.originalOnDeviceOnly else { return nil }
        let check = dependencies.originalPresenceCheck
        return OriginalPresenceProgressLine.text(checked: check.progress.checked, total: check.progress.total,
                                                 finishedAt: check.pass?.finishedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) })
    }

    /// Library's Limited Access banner, then the saved conditions with the
    /// Filter menu's chips on the same row (FS-06.09 §4).
    private var topAccessories: some View {
        VStack(spacing: 0) {
            if photoLibrary.authorizationState == .limited {
                LimitedAccessBanner {
                    photoLibrary.presentLimitedLibraryPicker()
                }
                .padding(.top, 4)
            }
            if !album.query.isEmpty {
                SmartAlbumConditionsBar(
                    query: album.query,
                    matchCount: model?.matchCount ?? 0,
                    unfilteredCount: filter.isActive ? model?.unfilteredCount : nil,
                    filterChips: filterChips,
                    sourceNames: model?.sourceNames ?? [:],
                    statusLines: model?.onServerLines ?? [],
                    checkingFraction: model?.onServerFraction,
                    originalLine: originalLine,
                    photosAlbumLine: photosAlbumLine,
                    title: titleInBar && !isSelecting ? album.name : nil,
                    subtitle: titleInBar ? visibleDate : nil,
                    onEditConditions: { isEditingAlbum = true },
                    onEditFilter: filter.advancedQuery != nil ? { isAdvancedFilterPresented = true } : nil,
                    onClearFilter: filter.isActive ? { filter.clear() } : nil
                )
            } else if let advanced = filter.advancedQuery {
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

    private var filterChips: [SmartAlbumConditionsBar.FilterChip] {
        if let advanced = filter.advancedQuery {
            let names = model?.sourceNames ?? [:]
            return advanced.validRules.map { rule in
                SmartAlbumConditionsBar.FilterChip(
                    id: rule.id.uuidString,
                    label: rule.compactDisplaySummary(naming: names),
                    removalAccessibilityLabel: "Remove condition: \(rule.displaySummary(naming: names))",
                    onRemove: { filter.setAdvancedQuery(advanced.removingCondition(rule.id)) }
                )
            } + advanced.validGroups.map { group in
                SmartAlbumConditionsBar.FilterChip(
                    id: group.id.uuidString,
                    label: group.displaySummary(naming: names, compact: true),
                    removalAccessibilityLabel: "Remove condition: \(group.displaySummary(naming: names))",
                    onRemove: { filter.setAdvancedQuery(advanced.removingCondition(group.id)) }
                )
            }
        }
        return FilterTokenBar.tokens(for: filter.criteria).map { token in
            SmartAlbumConditionsBar.FilterChip(
                id: token.id,
                label: token.label,
                removalAccessibilityLabel: token.removalAccessibilityLabel,
                onRemove: {
                    var criteria = filter.criteria
                    token.clear(&criteria)
                    filter.setCriteria(criteria)
                }
            )
        }
    }

    private func filterMenu(_ model: SmartAlbumDetailModel) -> some View {
        PhotoFilterMenu(
            criteria: Binding(
                get: { filter.criteria },
                set: { filter.setCriteria($0) }
            ),
            isShowingAllItems: !filter.isActive,
            onShowAllItems: { filter.clear() },
            onAdvancedFilter: { isAdvancedFilterPresented = true }
        ) {
            Picker("Sort By", selection: Binding(
                get: { model.sortOrder },
                set: { order in Task { await model.setSortOrder(order) } }
            )) {
                ForEach(AlbumSortOrder.allCases.filter { $0 != .albumOrder }) { order in
                    Text(order.displayName).tag(order)
                }
            }
        }
    }

    private func photoGrid(_ model: SmartAlbumDetailModel) -> some View {
        PhotoGridCollectionView(
            photos: model.items,
            assetProvider: { index, _ in model.asset(atFlatIndex: index) },
            // One unbroken run; the date rides in the subtitle instead.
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
            bottomInset: isSelecting && !isFrame ? navigation.selectionGridInset : bottomChromeInset,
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
            onVisibleDateChange: { visibleDate = $0 },
            removal: model.lastRemoval,
            contextMenuProvider: { item in
                tileMenu(assetId: item.assetId).makeMenu()
            },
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

    /// Opens the editor on the whole selection — a smart album ("Sony A7IV +
    /// 35mm, last 7 days") is exactly the run a photographer wants to grade as
    /// one.
    private func presentMultiEdit(_ model: SmartAlbumDetailModel) {
        let assets: [PHAsset] = selectedIds.compactMap { id -> PHAsset? in
            guard let asset = model.asset(for: id), asset.mediaType == .image else { return nil }
            return asset
        }
        guard let first = assets.first else { return }
        multiEditPresentation = MultiEditPresentation(assets: assets, first: first)
    }

    private func presentCompression(_ model: SmartAlbumDetailModel) {
        let assets: [PHAsset] = selectedIds.compactMap { id -> PHAsset? in
            guard let asset = model.asset(for: id), asset.mediaType == .image else { return nil }
            return asset
        }
        guard !assets.isEmpty else { return }
        compressionPresentation = CompressionPresentation(
            assets: assets,
            sourceAlbum: nil
        )
    }

    private func selectedImageItemCount(_ model: SmartAlbumDetailModel) -> Int {
        return selectedIds.filter(model.imageIds.contains).count
    }

    /// Selected *image* asset ids in pick order (videos dropped) for Collage.
    private func selectedImageIDs(_ model: SmartAlbumDetailModel) -> [String] {
        selectedIds.filter { model.asset(for: $0)?.mediaType == .image }
    }

    private func presentCollage(_ model: SmartAlbumDetailModel) {
        // A smart album lists indexed photos from every source; only those
        // in Photos Library go in, and the rest are asked about (row 22i9).
        let picked = selectedIds.filter(model.imageIds.contains)
        // One fetch for the whole selection, not one per id (22i9 R1).
        let assets = PhotoLibraryService.fetchAssets(ids: selectedIds).filter { $0.mediaType == .image }
        // RAWs iOS can't read: asked once, before the collage opens (FS-03.04b AC-15).
        let unreadable = dependencies.unsupportedRAWIndex.assetIds
        Task { @MainActor in
            guard let kept = await SelectionCreatePrompt.resolve(.collage, pickedIds: picked, assets: assets, unreadable: unreadable)
            else { return }
            collagePresentation = CollagePresentation(assets: kept)
        }
    }

    /// Opens the Combine Photos row the user picked on the selection's photos.
    private func presentCombine(_ purpose: CombinePurpose, _ model: SmartAlbumDetailModel) {
        let assets = selectedImageIDs(model).compactMap { model.asset(for: $0) }
        guard assets.count >= CombinePurpose.minimumPhotoCount else { return }
        switch purpose {
        case .focusStack, .hdr, .stackExposures:
            stackPresentation = PhotoStackPresentation(assets: assets, purpose: purpose)
        case .panorama:
            panoramaPresentation = PanoramaMergePresentation(assets: assets)
        }
    }

    private func presentVideoStudio(_ model: SmartAlbumDetailModel) {
        // Items from other sources count as picked and are said to be left
        // out (row 22i9).
        let picked = selectedIds
        let assets = PhotoLibraryService.fetchAssets(ids: selectedIds)
        // RAWs iOS can't read: asked once, before the studio opens (FS-03.04b AC-18).
        let unreadable = dependencies.unsupportedRAWIndex.assetIds
        Task { @MainActor in
            guard let kept = await SelectionCreatePrompt.resolve(.video, pickedIds: picked, assets: assets, unreadable: unreadable)
            else { return }
            // FS-12.19: a selection gets the quick screen, never the bare studio.
            quickVideoLaunch = QuickVideoLaunch(assets: kept, title: album.name)
        }
    }

    private func stopSelecting() {
        isSelecting = false
        selectedIds = []
        swipeBaseline = []
    }

    private func shareSelected(_ model: SmartAlbumDetailModel) {
        guard !selectedIds.isEmpty else { return }
        let assets = selectedIds.compactMap { model.asset(for: $0) }
        let downloads = dependencies.originalDownloads
        // The share sheet opens at once; the iCloud download waits for a
        // destination, in the Share modal (FS-02.06 §9).
        Task { await PhotoShareSheet.share(
                assets: assets, downloads: downloads, unreadableRAW: dependencies.unsupportedRAWIndex.assetIds
            ) }
    }

    private func deleteSelected(_ model: SmartAlbumDetailModel) {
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
            // By the index's media type, as Library counts it: a photo from a
            // folder counts, and Collage then says it is left out (row 22i9)
            // instead of dimming with no reason — and no PhotoKit fetch per id.
            imageSelectionCount: selectedImageItemCount(model),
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
                navigation.openMarkup(selectedIds.first, dependencies: dependencies) { saved in
                    stopSelecting()
                    if case .copy(let assetID) = saved { navigation.openPhoto(assetId: assetID) }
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
            onSelectAll: { selectedIds = model.items.map(\.assetId) },
            isOnToolbar: isFrame
        )
    }

    private var bottomChromeInset: CGFloat {
        AppTheme.Size.bottomChromeClearance
    }

    /// The long-press menu for one tile.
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

    private func addToCollection(_ model: SmartAlbumDetailModel) {
        guard !selectedIds.isEmpty else { return }
        addToCollectionPresentation = AddToCollectionPresentation(photoIds: selectedIds)
    }

    private func exportEXIF(_ model: SmartAlbumDetailModel) {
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

    private func duplicateSelected(_ model: SmartAlbumDetailModel) {
        guard !selectedIds.isEmpty, !isDuplicating else { return }
        let assets = selectedIds.compactMap { model.asset(for: $0) }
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

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Filter leads the trailing group and stays while selecting, as in
        // Library; the selection's ⋯ joins its capsule.
        ToolbarItem(placement: .topBarTrailing) {
            if let model, model.unfilteredCount > 0 || filter.isActive || !model.items.isEmpty {
                filterMenu(model)
            }
        }
        if isSelecting, let selectionModel = selectionBarModel() {
            if isFrame {
                FrameSelectionToolbar(title: album.name, model: selectionModel)
            } else {
                SelectionToolbarItems(model: selectionModel)
            }
        }
        if !isSelecting {
            // Filter · ⋯ · Select (board PH_SmartAlbum, FS-06.08 §3c D4).
            ToolbarItem(placement: .topBarTrailing) {
                albumMenu
            }
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if model?.items.isEmpty == false {
                    SelectPhotosButton { isSelecting = true }
                }
            }
        }
    }
}

extension SmartAlbumDetailModel {
    convenience init(album: SmartAlbum, dependencies: AppDependencies) {
        self.init(album: album, libraryQueries: dependencies.libraryQueries, metadataStore: dependencies.metadataStore,
                  photoLibrary: dependencies.photoLibrary, pipeline: dependencies.indexPipeline, database: dependencies.database)
    }
}
