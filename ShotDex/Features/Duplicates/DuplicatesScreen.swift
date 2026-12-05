import Photos
import SwiftUI

/// Navigation value for the Duplicates utility, pushed from the Collections tab.
struct DuplicatesDestination: Hashable {}

/// Duplicates utility (tier A, DESIGN.md §2; FS-06.06 §7). A pinned band —
/// kind filter, then a fixed-height slot for the check's progress or its
/// status — over a list of **decision cards**: every photo the same size, the
/// suggested keeper marked "Keep" with why, the copies saying what they lack; a hold on a photo
/// offers Keep all and Not duplicates. A decided group folds to one line. Marks
/// gather in a floating bar with Delete. Pinch changes photos per row.
/// Nothing is marked until the user taps, and nothing rescans unless asked.
struct DuplicatesScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @AppStorage(SettingsKeys.duplicateCopyColumnsCompact)
    private var compactColumns = DuplicateCardMetrics.compactColumns
    @AppStorage(SettingsKeys.duplicateCopyColumnsRegular)
    private var regularColumns = DuplicateCardMetrics.regularColumns

    @State private var model: DuplicatesModel?
    @State private var containerWidth: CGFloat = 0
    @State private var containerHeight: CGFloat = 0
    /// Magnification at the last density step of the pinch in progress.
    @State private var pinchAnchor: CGFloat = 1
    @State private var isPinching = false
    @State private var hudVisible = false
    @State private var hudTask: Task<Void, Never>?
    /// The Quick clean or Suggested picks preview, when open.
    @State private var cleanupSheet: DuplicatesCleanup?
    @State private var showsSelected = false
    /// The group a hardware keyboard moves with ↑/↓ (FS-06.06 §14.8); nil
    /// until the first arrow, so touch users never see the ring.
    @State private var keyboardGroupId: String?

    private var isRegular: Bool { horizontalSizeClass == .regular }

    /// Where the kind filter goes at this width (Duo row D1).
    private var filterPlacement: DuplicatesFilterPlacement {
        .placement(width: containerWidth, isRegular: isRegular)
    }

    /// The group at the top of the list, kept in place when groups above it
    /// come or go (Duo row D3).
    @State private var scrollAnchor: String?
    @State private var lastScrollAnchor: String?

    /// A5: say how much of the library the screen can see.
    private func permissionAccess(_ model: DuplicatesModel) -> DuplicatesPermissionBanner.Access? {
        switch photoLibrary.authorizationState {
        case .limited: .limited(visible: model.coverage.indexedPhotos)
        case .denied, .restricted: .denied
        default: nil
        }
    }

    private var copyColumns: Int {
        get { isRegular ? regularColumns : compactColumns }
        nonmutating set {
            let clamped = min(max(newValue, DuplicateCardMetrics.columnRange.lowerBound),
                              DuplicateCardMetrics.columnRange.upperBound)
            if isRegular { regularColumns = clamped } else { compactColumns = clamped }
        }
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .background(DarkroomTheme.background)
        .navigationTitle("Duplicates")
        .navigationBarTitleDisplayMode(.inline)
        // Only while the principal slot is empty: with the filter there the
        // bar has no title to show, and removing the title in the iPad frame
        // took the filter out with it (row 22i5, measured on iPad 26.5).
        .modifier(WideTitleRemoval(isRegular: isRegular,
                                    removesTitle: filterPlacement != .principal || (model?.presentFilters.isEmpty ?? true)))
        .task {
            guard model == nil else { return }
            #if DEBUG
            if DuplicatesDemoSeed.isOn { DuplicatesModel.demoGroupIds = await DuplicatesDemoSeed.groups() }
            #endif
            model = DuplicatesModel(dependencies: dependencies)
        }
        // §14.3: the automatic check rewrote the cache while the list is open.
        .onReceive(NotificationCenter.default.publisher(for: .duplicateGroupsDidChange)) { _ in
            model?.reloadAfterAutomaticCheck()
        }
    }

    @ViewBuilder
    private func content(_ model: DuplicatesModel) -> some View {
        @Bindable var model = model
        let hasMarks = model.markedCount > 0
        ScrollViewReader { proxy in
        ScrollView {
            cardList(model)
                .padding(.horizontal, AppTheme.Size.screenMargin)
                .padding(.top, AppTheme.Spacing.md)
                // Room for the floating Delete bar, which only the phone
                // has: growing the list on a wide screen when the first mark
                // lands, and shrinking it after a delete, moved the list
                // under the finger (Duo row D3).
                .padding(.bottom, hasMarks && !isRegular ? 96 : AppTheme.Spacing.lg)
            if #unavailable(iOS 26.0) {
                Color.clear.frame(height: hasMarks && !isRegular ? 0 : 90)
            }
        }
        .scrollPosition(id: $scrollAnchor, anchor: .top)
        .background { keyboardCommands(model, proxy: proxy) }
        }
        // A group that leaves (deleted, kept whole and filtered out) while it
        // is the one at the top: the next one takes its place; one that lost
        // a photo keeps it under its new id (Duo row D3). The last anchor is
        // kept too, in case the scroll view cleared the binding first.
        .onChange(of: scrollAnchor) { _, anchor in
            if let anchor { lastScrollAnchor = anchor }
        }
        .onChange(of: model.sortedGroups) { old, new in
            let anchor = scrollAnchor ?? lastScrollAnchor
            let next = DuplicateScrollAnchor.next(anchor: anchor, old: old, new: new)
            // Only when the anchored group itself changed: never scroll back
            // to an old anchor the binding let go of.
            guard next != anchor else { return }
            scrollAnchor = next
        }
        #if DEBUG
        // `-ShotDexDuplicatesScrollTo <n>`: opens scrolled to the n-th group,
        // for a driver that cannot scroll the Duo inner (its drags land in
        // the portrait frame).
        .onChange(of: model.sortedGroups.count) { _, count in
            let arguments = ProcessInfo.processInfo.arguments
            guard scrollAnchor == nil, let index = arguments.firstIndex(of: "-ShotDexDuplicatesScrollTo"),
                  arguments.indices.contains(index + 1), let target = Int(arguments[index + 1]), target < count else { return }
            scrollAnchor = model.sortedGroups[target].id
        }
        #endif
        .onGeometryChange(for: CGSize.self) { $0.size } action: { containerWidth = $0.width; containerHeight = $0.height }
        .simultaneousGesture(pinch)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if let access = permissionAccess(model) {
                    DuplicatesPermissionBanner(access: access)
                        .padding(.horizontal, AppTheme.Size.screenMargin)
                        .padding(.vertical, AppTheme.Spacing.sm)
                        .frame(maxWidth: .infinity)
                        .background(DarkroomTheme.background)
                }
                // Wide enough: the filter and the progress ride the
                // navigation bar instead (user, 2026-11-16 on the iPad board;
                // Duo row D1 for where).
                if filterPlacement == .band {
                    DuplicatesHeaderBand(model: model, isRegular: false)
                }
            }
        }
        .overlay(alignment: .top) {
            if hudVisible {
                Text("\(copyColumns + 1) per row", comment: "Duplicates: HUD while pinching, photos per row on a card")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .frame(height: 36)
                    .glassBackground(Capsule())
                    .padding(.top, AppTheme.Spacing.lg)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        // Wide screens delete from the group card (§7.4a): no bottom bar,
        // and the tab bar stays so the header never jumps.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasMarks && !isRegular {
                deleteBar(model)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Wide screens: no tab bar here, so the filter shares the row with
        // Back and the title as the board draws it (iPadOS 26 puts the tab
        // bar in that row and pushed the filter below it).
        .toolbar(hasMarks || isRegular ? .hidden : .automatic, for: .tabBar)
        .onChange(of: hasMarks) { navigation.hidesTabBar = hasMarks || isRegular }
        .onAppear { if isRegular { navigation.hidesTabBar = true } }
        // Opening or closing the Duo while the screen is up (D5 duo-ux-review).
        .onChange(of: isRegular) { navigation.hidesTabBar = hasMarks || isRegular }
        .onDisappear {
            navigation.hidesTabBar = false
            // Not a user Stop: back from a pushed screen carries on, unless
            // the user stopped the check (D30) — then its note stays too.
            model.stopScoring()
        }
        // VoiceOver hears that the check stopped short, not only sees it (D7).
        .onChange(of: model.stoppedCheck) { _, stopped in
            guard stopped != nil else { return }
            AccessibilityNotification.Announcement(
                String(localized: "Check stopped", comment: "VoiceOver: Duplicates wide bar, the check the user stopped before it finished")
            ).post()
        }
        .sensoryFeedback(.selection, trigger: copyColumns)
        .task {
            guard photoLibrary.authorizationState.canReadLibrary else { return }
            model.loadIfNeeded()
            // Back from a pushed screen: carry on scoring.
            model.startScoring()
        }
        .task(id: photoLibrary.assetChangeToken) {
            guard photoLibrary.authorizationState.canReadLibrary else { return }
            model.refreshPendingCount()
        }
        .sheet(item: $cleanupSheet) { cleanup in
            DuplicatesQuickCleanSheet(model: model, cleanup: cleanup)
        }
        .sheet(isPresented: $showsSelected, onDismiss: {
            guard model.deletesAfterSheetCloses else { return }
            model.deletesAfterSheetCloses = false
            Task { _ = await model.deleteMarked() }
        }) {
            DuplicatesSelectedSheet(model: model)
                .environment(photoLibrary)
        }
        .photoStackCover($model.stackPresentation, onSaved: { _ in model.loadCache() })
        .fullScreenCover(item: $model.framePicker) { request in
            BurstFramesScreen(
                request: request,
                onDone: { kept in model.didChooseFrames(request, kept: kept) },
                groupDelete: { ids in await model.delete(ids: Set(ids)) }
            )
            .environment(dependencies)
            .environment(photoLibrary)
        }
        .toolbar {
            if isRegular {
                // The principal filter hides the title on iPad: the title
                // goes next to Back, as the board draws it. Narrower (the Duo
                // inner), the filter follows the title in the same group, so
                // it can never slide under it (row D1).
                let leading = filterPlacement == .leading
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .topBarLeading) { leadingGroup(model, includesFilter: leading) }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarLeading) { leadingGroup(model, includesFilter: leading) }
                }
                if filterPlacement == .principal {
                    ToolbarItem(placement: .principal) {
                        DuplicatesHeaderBand(model: model, isRegular: true).toolbarRow(showsProgressText: true, isCentred: true)
                    }
                }
            }
            // Sort, then Check Again — the only two controls up top (user,
            // 2026-10-22: no ⋯, no Ignored, no Clear Selection), each its own
            // glass button, not one shared capsule (user, 2026-10-23).
            ToolbarItem(placement: .topBarTrailing) {
                sortMenu(model)
            }
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                rescanButton(model)
            }
        }
        .fullScreenCover(item: $model.comparePresentation) { presentation in
            PhotoCompareScreen(source: DuplicateCompareSource(model: model, startId: presentation.startId, groupId: presentation.groupId,
                                                       openedWith: presentation.memberIds, kind: presentation.kind),
                               startId: presentation.startId)
                .environment(photoLibrary)
                // Delete N runs from Compare: its notices show over it, not
                // under the cover where they cannot present.
                .modifier(DuplicatesAlerts(model: model, isOnCompare: true))
        }
        .modifier(DuplicatesAlerts(model: model))
        // A Delete that reaches files or server copies (FS-19.04 §2).
        .sourceDeletion($model.sourceDeletionRequest, onCancelled: model.sourceDeletionCancelled) { _, summary in
            Task { await model.sourceDeletionFinished(summary) }
        }
        .sensoryFeedback(.success, trigger: model.deleteSuccessCount)
        .animation(AppTheme.Motion.standard, value: hasMarks)
        .animation(AppTheme.Motion.standard, value: hudVisible)
    }

    /// Title, then — when the bar is too narrow to centre it — the filter
    /// and the progress, left to right after Back.
    @ViewBuilder
    private func leadingGroup(_ model: DuplicatesModel, includesFilter: Bool) -> some View {
        if includesFilter {
            HStack(spacing: AppTheme.Spacing.md) {
                wideTitle
                // With the Source popup there is no room for the words too:
                // the ring alone, its words for VoiceOver.
                DuplicatesHeaderBand(model: model, isRegular: true)
                    .toolbarRow(showsProgressText: !model.showsSourcePopup && containerWidth >= Self.leadingProgressTextMinWidth,
                                isCentred: false)
            }
        } else {
            wideTitle
        }
    }

    /// Below this the leading group has no slack for the words (Back,
    /// title, filter, words, Sort, ✕ ≈ 830pt): the ring alone. 860 keeps the
    /// words on the Duo inner with the 27.1 vertical bar (867pt, D23).
    static let leadingProgressTextMinWidth: CGFloat = 860

    /// The title beside Back on wide screens: plain text, never a glass
    /// button, never truncated.
    private var wideTitle: some View {
        Text("Duplicates", comment: "Duplicates screen title, beside Back on wide screens")
            .font(.headline)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    private func sortMenu(_ model: DuplicatesModel) -> some View {
        @Bindable var model = model
        return Menu {
            Picker("Sort", selection: $model.sort) {
                ForEach(DuplicateSort.allCases) { sort in
                    Text(sort.title).tag(sort)
                }
            }
            // Quick clean and Suggested picks live here, not in a band over
            // the cards (user, 2026-11-16: the band was too much).
            let cleanups = availableCleanups(model)
            if !cleanups.isEmpty {
                Section {
                    ForEach(cleanups) { cleanup in
                        Button {
                            cleanupSheet = cleanup
                        } label: {
                            Label {
                                Text(cleanup.menuTitle)
                                Text(cleanup.menuDetail(model))
                            } icon: {
                                Image(systemName: cleanup.symbol)
                            }
                        }
                        .disabled(model.isBusy)
                    }
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .tint(.primary)
        .disabled(model.isScanning)
        .accessibilityLabel(String(localized: "Sort groups", comment: "VoiceOver: the Duplicates sort menu"))
        .accessibilityValue(model.sort.title)
    }

    @ViewBuilder
    private func rescanButton(_ model: DuplicatesModel) -> some View {
        // Wide screens: while a check runs over a list, ↻ turns into Stop
        // Checking (stop.circle, user 2026-12-01, row D6 — a bare ✕ beside
        // Back read as "close") beside the progress in the bar (FS-06.06 §7.3).
        // The phone stops from the band's Cancel.
        if filterPlacement != .band, let step = model.checkStep, !model.presentFilters.isEmpty {
            Button(action: model.cancelScan) {
                Image(systemName: "stop.circle")
            }
            .tint(.primary)
            .keyboardShortcut(.cancelAction)
            // Grouping cannot stop; the button stays so the bar keeps its shape.
            .disabled(step == .grouping)
            .help(step == .grouping
                ? String(localized: "Grouping can't be stopped; it takes a moment.", comment: "VoiceOver hint: Stop Checking is unavailable while photos are being grouped")
                : String(localized: "Stop Checking", comment: "Duplicates wide screens: stop the check in progress"))
            .accessibilityLabel(String(localized: "Stop Checking", comment: "Duplicates wide screens: stop the check in progress"))
            .accessibilityHint(step == .grouping
                ? String(localized: "Grouping can't be stopped; it takes a moment.", comment: "VoiceOver hint: Stop Checking is unavailable while photos are being grouped")
                : String(localized: "Keeps what was checked so far.", comment: "VoiceOver hint: what Stop Checking does, whichever step is running"))
        } else {
            checkAgainButton(model)
        }
    }

    private func checkAgainButton(_ model: DuplicatesModel) -> some View {
        Button {
            model.startScan()
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .tint(.primary)
        // Wide screens: a moment after Stop, so a second tap aimed at the ✕
        // does not start a whole new check (row D7).
        .disabled(model.isBusy || !photoLibrary.authorizationState.canReadLibrary || model.holdsCheckAgain)
        .accessibilityLabel(String(localized: "Check Again", comment: "Duplicates toolbar: scan the library again"))
    }

    // MARK: Cards

    @ViewBuilder
    private func cardList(_ model: DuplicatesModel) -> some View {
        if model.sortedGroups.isEmpty {
            // First check on a wide screen: the progress is the screen. Only
            // while the bar has no filter to sit beside — otherwise the bar
            // shows the check (one progress, one Stop).
            if filterPlacement != .band, model.presentFilters.isEmpty, let step = model.checkStep {
                DuplicatesCheckProgress(step: step, cancel: model.cancelScan, isCard: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, AppTheme.Spacing.xxl * 2)
            } else {
                VStack(spacing: AppTheme.Spacing.lg) {
                    // A first check stopped on a wide screen: the bar has no
                    // filter to show the note beside, so it goes here (D7).
                    if filterPlacement != .band, model.presentFilters.isEmpty, let stopped = model.stoppedCheck {
                        DuplicatesToolbarStopped(stopped: stopped)
                    }
                    emptyState(model)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, AppTheme.Spacing.xxl)
            }
        } else if isRegular {
            // The running check is one line in the bar (ring, "Comparing ·
            // 72 of 21,096", ✕), never a card over the list: the card came
            // and went with every pass and pushed the list down under the
            // finger (Duo rows D2, D3).
            groupRows(model)
        } else {
            cards(model)
        }
    }

    /// Wide screens (iPad, Duo inner): a vertical list, one row per group —
    /// its photos big, side by side, scrolling sideways when they do not fit,
    /// facts under each (FS-06.06 §7.4a — user 2026-11-16, after Immich's
    /// screen, then "one group at a time wastes space").
    private func groupRows(_ model: DuplicatesModel) -> some View {
        let tile = DuplicateRowCard.tile(containerHeight: containerHeight)
        let rowWidth = max(0, containerWidth - AppTheme.Size.screenMargin * 2 - DuplicateRowCard.padding * 2)
        return LazyVStack(spacing: AppTheme.Spacing.md) {
            ForEach(model.sortedGroups) { group in
                Group {
                    if model.isCollapsed(group) {
                        DuplicateCollapsedRow(group: group, model: model)
                    } else {
                        DuplicateRowCard(group: group, model: model, preferredTile: tile, rowWidth: rowWidth)
                    }
                }
                .overlay {
                    if keyboardGroupId == group.id {
                        // Concentric with the 8pt card, drawn 2pt outside it.
                        RoundedRectangle.app(AppTheme.Radius.sm + 2)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .padding(-2)
                            .allowsHitTesting(false)
                    }
                }
                .id(group.id)
            }
        }
        .scrollTargetLayout()
    }

    /// The shortcuts the sort menu offers: only those with something
    /// left to do, whatever the filter.
    private func availableCleanups(_ model: DuplicatesModel) -> [DuplicatesCleanup] {
        var cleanups: [DuplicatesCleanup] = []
        if model.pendingQuickClean.copies > 0 { cleanups.append(.quickClean) }
        if model.pendingSuggestedPicks.photos > 0 { cleanups.append(.suggestedPicks) }
        return cleanups
    }

    /// Cards in rows of equal columns, in list order. Not masonry: a
    /// masonry layout re-dealt every card to another column whenever one
    /// folded or a group changed, so the card under the finger moved.
    private func cards(_ model: DuplicatesModel) -> some View {
        let contentWidth = max(0, containerWidth - AppTheme.Size.screenMargin * 2)
        let columnCount = DuplicateCardMetrics.cardColumns(contentWidth: contentWidth, isRegular: isRegular)
        let cardWidth = DuplicateCardMetrics.cardWidth(contentWidth: contentWidth, columns: columnCount)
        let metrics = DuplicateCardMetrics(
            innerWidth: cardWidth - DuplicateCardMetrics.cardPadding * 2,
            copyColumns: copyColumns
        )
        let columns = Array(repeating: GridItem(.flexible(), spacing: DuplicateCardMetrics.cardSpacing, alignment: .top),
                            count: columnCount)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: AppTheme.Spacing.md) {
            ForEach(model.sortedGroups) { group in
                groupView(group, model: model, metrics: metrics)
                    .overlay {
                        if keyboardGroupId == group.id {
                            // Concentric with the 8pt card, drawn 2pt outside it.
                            RoundedRectangle.app(AppTheme.Radius.sm + 2)
                                .strokeBorder(Color.accentColor, lineWidth: 2)
                                .padding(-2)
                                .allowsHitTesting(false)
                        }
                    }
                    .id(group.id)
            }
        }
        .scrollTargetLayout()
    }

    @ViewBuilder
    private func groupView(_ group: DuplicateGroup, model: DuplicatesModel, metrics: DuplicateCardMetrics) -> some View {
        if model.isCollapsed(group) {
            DuplicateCollapsedRow(group: group, model: model)
        } else if group.sourceSet != nil {
            DuplicateSourceSetCard(group: group, model: model, metrics: metrics)
        } else {
            DuplicateDecisionCard(group: group, model: model, metrics: metrics)
        }
    }

    // MARK: Keyboard (§14.8)

    /// iPad with a keyboard, after Immich: ↑/↓ move between groups, K keeps
    /// the group, R moves all but the suggested keeper to Trash (protected
    /// photos stay, A2), Space opens it; ⌘⌫ is the Delete bar's own. Plain
    /// letters: the screen has no text field. Each is listed when ⌘ is held.
    private func keyboardCommands(_ model: DuplicatesModel, proxy: ScrollViewProxy) -> some View {
        // Each action reads the list and the selection when the key is
        // pressed — a key command can keep the closure it was first built
        // with (PhotoMarkMenus' trap).
        func current() -> DuplicateGroup? { model.sortedGroups.first { $0.id == keyboardGroupId } }
        func move(_ step: Int) {
            let groups = model.sortedGroups
            guard !groups.isEmpty else { return }
            let index = current().flatMap { groups.firstIndex(of: $0) }.map { $0 + step } ?? 0
            let next = groups[min(max(index, 0), groups.count - 1)]
            keyboardGroupId = next.id
            withAnimation(AppTheme.Motion.standard) { proxy.scrollTo(next.id, anchor: .center) }
        }
        /// The selected group, or the first one when nothing is selected yet.
        func target() -> DuplicateGroup? {
            if let group = current() { return group }
            move(0)
            return current()
        }
        // Nothing reaches the list while Compare, Choose frames or a sheet
        // is up: R behind a cover would mark photos out of sight.
        let isFront = model.comparePresentation == nil && model.framePicker == nil
            && cleanupSheet == nil && !showsSelected
        return Group {
            if isFront {
                Button(String(localized: "Next Group", comment: "Duplicates keyboard shortcut: move to the next group")) { move(1) }
                    .keyboardShortcut(.downArrow, modifiers: [])
                Button(String(localized: "Previous Group", comment: "Duplicates keyboard shortcut: move to the previous group")) { move(-1) }
                    .keyboardShortcut(.upArrow, modifiers: [])
                Button(String(localized: "Keep All in Group", comment: "Duplicates keyboard shortcut: keep every photo of the selected group")) {
                    guard let group = target(), !model.isKeptAll(group) else { return }
                    withAnimation(AppTheme.Motion.standard) { model.toggleKeepAll(group) }
                }
                .keyboardShortcut("k", modifiers: [])
                Button(String(localized: "Move Others to Trash", comment: "Duplicates keyboard shortcut: mark every photo of the selected group but the suggested one")) {
                    guard let group = target() else { return }
                    Task { await model.markOthers(in: group) }
                }
                .keyboardShortcut("r", modifiers: [])
                Button(String(localized: "Open Group", comment: "Duplicates keyboard shortcut: open the selected group in Compare or Choose frames")) {
                    guard let group = target() else { return }
                    if group.kind == .burst { model.openFrames(group) } else { model.compare(group) }
                }
                .keyboardShortcut(.space, modifiers: [])
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    // MARK: Pinch

    /// Pinch out for bigger tiles (fewer per row), in for more — the Library
    /// grid's gesture, in whole steps.
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if !isPinching {
                    isPinching = true
                    pinchAnchor = 1
                    showHUD()
                }
                let ratio = value.magnification / pinchAnchor
                if ratio > 1.25, copyColumns > DuplicateCardMetrics.columnRange.lowerBound {
                    withAnimation(AppTheme.Motion.standard) { copyColumns -= 1 }
                    pinchAnchor = value.magnification
                    showHUD()
                } else if ratio < 0.8, copyColumns < DuplicateCardMetrics.columnRange.upperBound {
                    withAnimation(AppTheme.Motion.standard) { copyColumns += 1 }
                    pinchAnchor = value.magnification
                    showHUD()
                }
            }
            .onEnded { _ in
                isPinching = false
                showHUD()
            }
    }

    private func showHUD() {
        hudVisible = true
        hudTask?.cancel()
        hudTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, !isPinching else { return }
            hudVisible = false
        }
    }

    // MARK: Bottom bar

    private func deleteBar(_ model: DuplicatesModel) -> some View {
        let count = model.markedCount
        let bytes = DuplicatesScreen.byteFormatter.string(fromByteCount: Int64(model.markedBytes))
        let inAlbums = model.markedInAlbumsCount
        return HStack(spacing: AppTheme.Spacing.sm) {
            // The pill opens the list of what will go (06b §3).
            Button {
                showsSelected = true
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(count) selected · \(bytes) ›", comment: "Duplicates: floating bar, number of marked photos and their size; opens the list")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(inAlbums == 1
                         ? String(localized: "1 is in an album · kept photo joins it", comment: "Duplicates: floating bar, one marked photo is in an album")
                         : inAlbums > 1
                         ? String(localized: "\(inAlbums) are in albums · kept photo joins them", comment: "Duplicates: floating bar, marked photos that are in albums")
                         : model.marksReachSources
                         // Files and server copies: the confirmation says where each goes (FS-19.04 §2).
                         ? String(localized: "You'll confirm where files go", comment: "Duplicates: floating bar, the marks include files or server copies; the next dialog says where each goes")
                         : String(localized: "Recently Deleted keeps them 30 days", comment: "Duplicates: floating bar, where deleted photos go"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .minimumScaleFactor(0.85)
                }
                .lineLimit(1)
                .padding(.horizontal, AppTheme.Spacing.lg)
                .frame(maxWidth: isRegular ? nil : .infinity, minHeight: 48, alignment: .leading)
                .glassBackground(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(localized: "Shows the photos that will be deleted", comment: "VoiceOver hint on the Duplicates selection pill"))

            Button {
                Task { await model.deleteMarked() }
            } label: {
                Label {
                    Text("Delete \(count)", comment: "Duplicates: floating bar button, deletes the marked photos")
                } icon: {
                    Image(systemName: "trash")
                }
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, AppTheme.Spacing.xl)
                .frame(height: 48)
                .background(Color.red, in: Capsule())
                .shadow(color: .black.opacity(0.18), radius: 7, y: 4)
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
            .accessibilityLabel(count == 1
                ? String(localized: "Delete 1 photo", comment: "VoiceOver: the Delete button")
                : String(localized: "Delete \(count) photos", comment: "VoiceOver: the Delete button"))
        }
        .padding(.horizontal, AppTheme.Size.screenMargin)
        .padding(.bottom, AppTheme.Spacing.sm)
        .background {
            LinearGradient(
                colors: [DarkroomTheme.background.opacity(0), DarkroomTheme.background.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    // MARK: Empty

    private func emptyDescription(_ model: DuplicatesModel) -> String {
        let scanned = model.coverage.hashedPhotos
        if scanned == 1 {
            return String(localized: "Nothing to compare with one photo.", comment: "Duplicates: empty list, one photo checked")
        }
        return String(localized: "No duplicates among \(scanned.formatted()) photos.", comment: "Duplicates: empty list")
    }

    @ViewBuilder
    private func emptyState(_ model: DuplicatesModel) -> some View {
        if !photoLibrary.authorizationState.canReadLibrary {
            // The banner above says why and links to Settings; no scan runs.
            ContentUnavailableView(
                String(localized: "No Access to Photos", comment: "Duplicates empty state when Photos access is denied"),
                systemImage: "eye.slash"
            )
        } else if model.isScanning, model.sourceFilter == nil {
            // The progress is in the band or the bar. With a source chosen
            // whose groups are all of another kind, the list would be blank
            // under a 16pt ring: say so below instead (Duo row D12).
            EmptyView()
        } else if model.phase == .grouping, model.sourceFilter == nil {
            ProgressView(String(localized: "Grouping…", comment: "Duplicates wide bar: check step 2 of 3, finding photos that look alike"))
        } else if model.phase == .loading {
            ProgressView()
        } else if model.coverage.indexedPhotos == 0, !model.isScanning, model.phase != .grouping {
            ContentUnavailableView {
                Label(String(localized: "No Photos", comment: "Duplicates: the index has read no photo yet"),
                      systemImage: "photo.on.rectangle.angled")
            } description: {
                Text(String(localized: "Photos in your library show up here once ShotDex has read them.",
                            comment: "Duplicates: the index has read no photo yet"))
            } actions: {
                // A next step, not a wait (D22): the check reads the library itself.
                Button(String(localized: "Check Library", comment: "Duplicates: run the first check")) {
                    model.startScan()
                }
                .buttonStyle(.borderedProminent)
                // The same size as Backup's empty-state buttons (Duo row 41).
                .controlSize(.large)
                .disabled(model.isBusy || model.holdsCheckAgain)
            }
        } else if model.sourceFilter != nil, model.sortedGroups.isEmpty {
            // A source chosen in the popup with nothing of this kind: say
            // which, and offer the way out — Check Again would scan Photos.
            ContentUnavailableView {
                Label(String(localized: "Nothing in \(model.sourceFilterTitle)", comment: "Duplicates: the chosen source has no group of this kind"),
                      systemImage: "externaldrive")
            } description: {
                // While a check still runs this is no verdict yet (round-2 review).
                Text(model.isBusy
                     ? String(localized: "No \(model.filter.title) groups in this source so far. Still checking…",
                              comment: "Duplicates: empty list for one source and kind while a check is still running")
                     : String(localized: "No \(model.filter.title) groups in this source.", comment: "Duplicates: empty list for one source and kind"))
            } actions: {
                ForEach(model.presentFilters.filter { $0 != model.filter && model.groupCount($0) > 0 }, id: \.self) { filter in
                    Button(String(localized: "Show \(filter.title) (\(model.groupCount(filter)))",
                                  comment: "Duplicates All reviewed: a kind that still has groups")) {
                        model.filter = filter
                    }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                }
                Button(String(localized: "Show All Sources", comment: "Duplicates: empty source filter, back to every source")) {
                    model.sourceFilter = nil
                }
                .buttonStyle(.bordered)
                    .tint(.secondary)
            }
        } else if model.freedToday > 0, model.sortedGroups.isEmpty {
            // AC-D8: the list ran out because the user cleared it.
            ContentUnavailableView {
                Label(String(localized: "All reviewed", comment: "Duplicates: nothing left to decide"), systemImage: "checkmark.seal")
            } description: {
                Text(String(localized: "\(DuplicatesScreen.byteFormatter.string(fromByteCount: Int64(model.freedToday))) freed today",
                            comment: "Duplicates: space deleted from Duplicates today"))
            } actions: {
                ForEach(model.presentFilters.filter { $0 != model.filter && model.groupCount($0) > 0 }, id: \.self) { filter in
                    Button(String(localized: "Show \(filter.title) (\(model.groupCount(filter)))",
                                  comment: "Duplicates All reviewed: a kind that still has groups")) {
                        model.filter = filter
                    }
                    .buttonStyle(.bordered)
                }
            }
        } else if model.hasNeverScanned {
            ContentUnavailableView {
                Label(String(localized: "Not Checked Yet", comment: "Duplicates: the library was never checked"), systemImage: "square.on.square")
            } description: {
                Text(String(localized: "Check your library once. The results are saved, and you can check again any time.", comment: "Duplicates: before the first check"))
            } actions: {
                Button(String(localized: "Check Library", comment: "Duplicates: run the first check")) {
                    model.startScan()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.holdsCheckAgain)
            }
        } else {
            ContentUnavailableView {
                Label(String(localized: "No Duplicates", comment: "Duplicates: nothing found"), systemImage: "checkmark.circle")
            } description: {
                Text(emptyDescription(model))
            } actions: {
                Button(String(localized: "Check Again", comment: "Duplicates: scan the library again")) { model.startScan() }
                    .buttonStyle(.bordered)
                    .disabled(model.isBusy || model.holdsCheckAgain)
            }
        }
    }

    static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    static func dateText(_ group: DuplicateGroup) -> String? {
        let newest = DuplicateReview.newestDate(group)
        guard newest > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(newest)).formatted(date: .abbreviated, time: .omitted)
    }
}

/// Wide screens draw the title beside Back (`wideTitle`): the bar's own
/// title goes, or with no filter in the principal slot it shows a second
/// *Duplicates* in the middle — and VoiceOver reads both (row 13b).
private struct WideTitleRemoval: ViewModifier {
    let isRegular: Bool
    /// False while the filter holds the principal slot; one view structure
    /// either way, so the list is not rebuilt when the cache loads (R1).
    let removesTitle: Bool

    func body(content: Content) -> some View {
        if isRegular, #available(iOS 18.0, *) {
            content.toolbar(removing: removesTitle ? .title : nil)
        } else {
            content
        }
    }
}

// MARK: - Header band

/// The pinned band under the navigation bar: kind filter, scan progress
/// and what is still unchecked. Sort and Check Again sit in the navigation
/// bar. Cards scroll beneath it.
private struct DuplicatesHeaderBand: View {
    @Bindable var model: DuplicatesModel
    let isRegular: Bool

    var body: some View {
        // Nothing to filter and nothing running: no empty band.
        if !model.presentFilters.isEmpty || model.checkStep != nil || statusText != nil {
            band
        }
    }

    private var band: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            if !model.presentFilters.isEmpty { filterRow }
            // One slot of fixed height for the progress or the status, so
            // the list under the band never moves when a check starts or
            // ends — a tap aimed at a ring must land on that ring.
            if model.checkStep != nil || statusText != nil {
                Group {
                    if let step = model.checkStep {
                        DuplicatesCheckProgress(step: step, cancel: model.cancelScan)
                    } else if let status = statusText {
                        HStack(spacing: AppTheme.Spacing.sm) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(status.title)
                                    .font(.footnote.weight(.semibold))
                                Text(status.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .monospacedDigit()
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            // Compact: the Source popup shares the status row
                            // (board PH_Duplicates); wide screens put it
                            // beside the filter.
                            if !isRegular, model.showsSourcePopup {
                                DuplicatesSourceMenu(model: model)
                            }
                        }
                    }
                }
                .frame(maxWidth: isRegular ? 420 : .infinity, alignment: .leading)
                .frame(height: DuplicatesCheckProgress.height, alignment: .top)
                .padding(.horizontal, AppTheme.Size.screenMargin)
            }
        }
        .padding(.vertical, AppTheme.Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The page colour and a hairline, not the grey bar material (DESIGN.md §2a).
        .background(DarkroomTheme.background)
        .overlay(alignment: .bottom) {
            DarkroomTheme.hairline.frame(height: DarkroomTheme.hairlineWidth)
        }
    }

    /// Regular width (FS-06.06 §7.3, user 2026-11-16): the segmented filter
    /// in the navigation bar — no band under the bar — with a running check
    /// beside it as a ring and one line.
    @ViewBuilder
    func toolbarRow(showsProgressText: Bool, isCentred: Bool) -> some View {
        if !model.presentFilters.isEmpty {
            let row = HStack(spacing: AppTheme.Spacing.md) {
                filterPicker
                    .frame(width: Self.toolbarFilterWidth)
                if model.showsSourcePopup { DuplicatesSourceMenu(model: model) }
            }
            // The running check: a ring and one line, Stop is the ✕ beside
            // Sort (rows D2; §7.3 "a small spinner right of the filter").
            if isCentred {
                // Hung off the right edge, outside the item's size: inside
                // it, the centred filter slid 90pt left whenever a check
                // started and back when it ended (iPad, 2026-12-01).
                row.overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        progress(showsText: showsProgressText)
                            .fixedSize()
                            .frame(height: proxy.size.height)
                            .offset(x: proxy.size.width + AppTheme.Spacing.md)
                    }
                }
            } else {
                HStack(spacing: AppTheme.Spacing.md) {
                    row
                    if model.checkStep != nil || model.stoppedCheck != nil {
                        progress(showsText: showsProgressText)
                    }
                }
            }
        } else if #unavailable(iOS 18.0) {
            // Not Checked Yet, No Duplicates: no filter, but the principal
            // slot must still hold something, or the bar centres the
            // navigation title and *Duplicates* shows twice — beside Back
            // and in the middle (row 13b). iOS 18 removes the title instead
            // (`WideTitleRemoval`); here VoiceOver may still find it.
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityHidden(true)
        }
    }

    static let toolbarFilterWidth: CGFloat = 340

    /// The running check, else the one the user stopped (row D7), else nothing.
    @ViewBuilder
    private func progress(showsText: Bool) -> some View {
        if let step = model.checkStep {
            DuplicatesToolbarProgress(step: step, showsText: showsText)
        } else if let stopped = model.stoppedCheck {
            DuplicatesToolbarStopped(stopped: stopped, showsText: showsText)
        }
    }

    /// One segment per filter that has something — Exact · Similar · Burst,
    /// no All (§7.3); a PhotoKit burst is a Burst group (§4). A segmented
    /// control, not pills (user, 2026-10-22): always exactly one is chosen.
    private var filterRow: some View {
        filterPicker
            .frame(maxWidth: isRegular ? 420 : .infinity)
            .padding(.horizontal, AppTheme.Size.screenMargin)
    }

    private var filterPicker: some View {
        Picker("Kind", selection: $model.filter) {
            ForEach(model.presentFilters, id: \.self) { filter in
                Text("\(filter.title) \(model.groupCount(filter).formatted())")
                    .monospacedDigit()
                    .accessibilityLabel("\(filter.title), \(model.groupCount(filter))")
                    .tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(model.phase == .loading)
    }

    /// "Checked 2 min ago · 148 photos only in iCloud — will check on Wi-Fi";
    /// the band shows it only when something waits (A4).
    private var statusText: (title: String, detail: String)? {
        // The check the user stopped (row D29): the same note as the wide
        // bar's, until Check Again — not "Every photo checked".
        let stopped = model.stoppedCheck.map {
            String(localized: "Stopped · \($0.processed.formatted()) of \($0.total.formatted())",
                   comment: "Duplicates wide bar: the check the user stopped; photos done of all photos. Stays until the next check")
        }
        guard let scanState = model.scanState else {
            // Stopped before a first check ever finished: nothing was checked yet.
            return stopped.map {
                (String(localized: "Check stopped", comment: "VoiceOver: Duplicates wide bar, the check the user stopped before it finished"), $0)
            }
        }
        let detail: String
        if let stopped {
            detail = stopped
        } else if !model.canUseNetwork, model.cloudOnlyCount > 0 {
            detail = model.cloudOnlyCount == 1
                ? String(localized: "1 photo only in iCloud — will check on Wi-Fi", comment: "Duplicates header: photos whose thumbnails need the network")
                : String(localized: "\(model.cloudOnlyCount.formatted()) photos only in iCloud — will check on Wi-Fi",
                         comment: "Duplicates header: photos whose thumbnails need the network")
        } else if model.pendingCount > 0 {
            detail = model.pendingCount == 1
                ? String(localized: "1 photo not checked yet", comment: "Duplicates header: photos a rescan would cover")
                : String(localized: "\(model.pendingCount.formatted()) photos not checked yet",
                         comment: "Duplicates header: photos a rescan would cover")
        } else {
            detail = String(localized: "Every photo checked", comment: "Duplicates header: nothing left for a rescan")
        }
        let checked = String(localized: "Checked \(scanState.scannedAt.formatted(.relative(presentation: .named)))",
                             comment: "Duplicates header: when the last scan ran")
        return (checked, detail)
    }
}

// MARK: - Decision card

/// One group as a decision: every photo in a same-size square cell, in the
/// group's fixed order; the suggested keeper carries "Keep" and one reason,
/// the copies say what they lack. No button row (2026-10-21): the ring marks,
/// a tap opens Compare (Choose frames on a burst), a hold offers Keep all and
/// Not duplicates (FS-06.06 §7.4).
private struct DuplicateDecisionCard: View {
    let group: DuplicateGroup
    let model: DuplicatesModel
    let metrics: DuplicateCardMetrics

    var body: some View {
        let keeper = model.keeper(of: group)
        // Only photos and the words on them (2026-10-21): no title, no
        // "to free", no notes, and every photo shown — no Show all. Every
        // photo the same size, in the group's own order (2026-11-10).
        let metrics = metrics.fitting(photoCount: group.count)
        VStack(alignment: .leading, spacing: DuplicateCardMetrics.barGap) {
            // A group outside Photos Library says where it is (FS-19.04 §4).
            if let title = model.sourceTitle(of: group) {
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DuplicateGroupBar(group: group, model: model)
            ZStack(alignment: .topLeading) {
                ForEach(Array(group.members.enumerated()), id: \.element.id) { index, member in
                    let origin = metrics.origin(at: index)
                    VStack(alignment: .leading, spacing: DuplicateCardMetrics.infoGap) {
                        tile(member, side: metrics.tile, radius: AppTheme.Radius.sm, keeper: keeper)
                        if metrics.showsInfo {
                            info(member)
                                .frame(width: metrics.tile, height: DuplicateCardMetrics.infoHeight, alignment: .topLeading)
                        }
                    }
                    .offset(x: origin.x, y: origin.y)
                }
            }
            .frame(height: metrics.gridHeight(photoCount: group.count), alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DuplicateCardMetrics.cardPadding)
        .darkroomPanel()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.sourceTitle(of: group).map { "\($0), \(group.count) photos" }
                            ?? String(localized: "\(group.sourceSet?.title ?? group.kind.title), \(group.count) photos",
                                      comment: "VoiceOver: a Duplicates card, which shows no title on screen"))
        .onAppear { model.loadTraits(for: group) }
    }

    private func toggleMark(_ member: HashedPhoto) {
        withAnimation(AppTheme.Motion.standard) { model.toggleMark(member.assetId, in: group) }
    }

    /// The keeper's reasons, or "Checking…" while the pass has not reached
    /// this group (§3 step 5). One chip: the cells are all the same size now.
    private func keeperChips(_ keeper: HashedPhoto?) -> [String] {
        if model.isChecking(group) {
            return [String(localized: "Checking…", comment: "Duplicates: chip on the kept photo while the group is being compared")]
        }
        return Array(model.reasons(for: group, keeper: keeper).map(\.title).prefix(1))
    }

    /// File name over "4032 × 3024 · 2.3 MB" under a big tile — what tells
    /// two copies apart at a glance (Immich does the same).
    private func info(_ member: HashedPhoto) -> some View {
        // A line the index does not know (a PhotoKit burst frame has no
        // file name) is left out, not drawn as a dash.
        let size = facts(member)
        return VStack(alignment: .leading, spacing: 1) {
            if let name = DuplicateReview.fileName(of: member, traits: model.traits(of: member.assetId)) {
                Text(name)
                    .font(.footnote.weight(.semibold))
                    .truncationMode(.middle)
            }
            if size != "—" {
                // Pixels and bytes: a readout (DESIGN.md §2a).
                Text(size)
                    .darkroomValue(.caption)
                    // Mono runs wider; a small tile shrinks it before it cuts the bytes.
                    .lineLimit(1)
                    .minimumScaleFactor(DuplicateRowLayout.factMinimumScale)
            }
        }
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private func facts(_ member: HashedPhoto) -> String {
        var parts: [String] = []
        if let dimensions = DuplicateReview.dimensions(member) { parts.append(dimensions) }
        if let size = DuplicateReview.fileSize(of: member, traits: model.traits(of: member.assetId)) {
            parts.append(DuplicatesScreen.byteFormatter.string(fromByteCount: Int64(size)))
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    /// The caption inside a copy (§7.4): plain words, at most two lines,
    /// none on the keeper — its chips speak for it.
    private func captionLines(_ member: HashedPhoto, keeper: HashedPhoto?) -> [String] {
        member.assetId == keeper?.assetId ? [] : model.caption(of: member, in: group, keeper: keeper)
    }

    private func tile(_ member: HashedPhoto, side: CGFloat, radius: CGFloat, keeper: HashedPhoto?) -> some View {
        let isKeeper = member.assetId == keeper?.assetId
        let isMarked = model.isMarked(member.assetId)
        return DuplicateThumbnail(
            asset: model.assetsById[member.assetId],
            photoId: model.photoId(ofMember: member.assetId),
            side: side,
            radius: radius,
            isMarked: isMarked,
            showsKeep: isKeeper && !isMarked,
            onToggleMark: { toggleMark(member) },
            factLines: captionLines(member, keeper: keeper),
            chips: isKeeper && !isMarked ? keeperChips(keeper) : [],
            isKeeper: isKeeper
        )
        // D7: a tap looks, the Keep/Trash pill marks. A burst is looked at frame by
        // frame (2026-10-21: the card has no button row any more).
        .onTapGesture { open(member) }
        .sensoryFeedback(.selection, trigger: isMarked)
        .contextMenu {
            Button {
                withAnimation(AppTheme.Motion.standard) { model.keepOnly(member.assetId, in: group) }
            } label: {
                Label(String(localized: "Keep just this one", comment: "Duplicates tile menu: keep this photo, mark the rest"),
                      systemImage: "checkmark.circle")
            }
            Button {
                toggleMark(member)
            } label: {
                Label(isMarked
                      ? String(localized: "Keep", comment: "Duplicates tile menu: take the Trash mark away, keep the photo")
                      : String(localized: "Move to Trash", comment: "Duplicates tile menu: mark the photo for deletion"),
                      systemImage: isMarked ? "trash.slash" : "trash")
            }
            if model.canCompare(group) {
                Button {
                    model.compare(group)
                } label: {
                    Label("Compare", systemImage: "rectangle.split.2x1")
                }
            }
            Divider()
            // Keep all and Not duplicates left the card's button row for
            // this menu (2026-10-21).
            let keptAll = model.isKeptAll(group)
            Button {
                withAnimation(AppTheme.Motion.standard) { model.toggleKeepAll(group) }
            } label: {
                Label(keptAll
                      ? String(localized: "Keeping all", comment: "Duplicates tile menu: the group is kept whole; tap to undo")
                      : String(localized: "Keep all", comment: "Duplicates tile menu: keep every photo of the group"),
                      systemImage: keptAll ? "checkmark" : "checkmark.circle.badge.plus")
            }
            Button {
                withAnimation(AppTheme.Motion.standard) { model.dismiss(group) }
            } label: {
                Label(String(localized: "Not duplicates", comment: "Duplicates card: these photos are not duplicates; never show them again"),
                      systemImage: "eye.slash")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(member, keeper: keeper, isMarked: isMarked))
        // The label ends in "Trash" or "Keep": a Selected trait on top said
        // "selected" for a photo about to go (D28).
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(member) }
        .accessibilityAction(named: isMarked
                             ? String(localized: "Keep", comment: "VoiceOver action on a tile marked Trash: keep it")
                             : String(localized: "Move to Trash", comment: "VoiceOver action on a tile: mark it for deletion")) {
            toggleMark(member)
        }
    }

    private func open(_ member: HashedPhoto) {
        if model.isSourceGroup(group) {
            // A source's files have no side by side: a tap marks, as the pill does.
            toggleMark(member)
        } else if group.kind == .burst {
            model.openFrames(group, at: member.assetId)
        } else {
            model.compare(group, from: member.assetId)
        }
    }

    private func accessibilityLabel(_ member: HashedPhoto, keeper: HashedPhoto?, isMarked: Bool) -> String {
        let isKeeper = member.assetId == keeper?.assetId
        var parts: [String] = []
        if isKeeper { parts.append(String(localized: "Suggested to keep", comment: "VoiceOver: the photo the Duplicates card suggests keeping")) }
        parts.append(facts(member))
        let traits = model.traits(of: member.assetId)
        if traits.isFavorite { parts.append(String(localized: "favorite")) }
        if traits.isEdited { parts.append(String(localized: "edited")) }
        if traits.hasRAW { parts.append(String(localized: "RAW")) }
        if traits.isLive { parts.append(String(localized: "Live Photo")) }
        if !isKeeper { parts += model.caption(of: member, in: group, keeper: keeper) }
        // The pill's word, as VoiceOver hears it: the tile is one element.
        parts.append(isMarked
                     ? String(localized: "Trash", comment: "VoiceOver: state of a tile marked for deletion")
                     : String(localized: "Keep", comment: "VoiceOver: state of a tile that stays"))
        return parts.joined(separator: ", ")
    }
}

// MARK: - Folded row

/// A decided group folded to one line: up to three thumbnails (marked ones
/// dimmed with a red edge), what is kept and deleted, and a chevron to open it.
private struct DuplicateCollapsedRow: View {
    let group: DuplicateGroup
    let model: DuplicatesModel

    var body: some View {
        Button {
            withAnimation(AppTheme.Motion.standard) { model.expand(group) }
        } label: {
            HStack(spacing: AppTheme.Spacing.md) {
                HStack(spacing: AppTheme.Spacing.xs) {
                    ForEach(group.members.prefix(3)) { member in
                        let marked = model.isMarked(member.assetId)
                        DuplicateThumbnail(
                            asset: model.assetsById[member.assetId],
                            photoId: model.photoId(ofMember: member.assetId),
                            side: 32,
                            radius: 6,
                            isMarked: marked,
                            showsKeep: false,
                            showsMarkBadge: false
                        )
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    title
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .monospacedDigit()
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(height: 56)
            .frame(maxWidth: .infinity)
            .darkroomPanel()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Expand")
    }

    private var marked: Int { model.markedCount(in: group) }

    private var title: Text {
        if model.isKeptAll(group) {
            return Text("Keeping all \(group.count)", comment: "Duplicates folded row: the group is kept whole")
        }
        let keeping = Text("Keeping \(group.count - marked)", comment: "Duplicates folded row: photos kept")
        let deleting = Text(" · deleting \(marked)", comment: "Duplicates folded row: photos marked, follows 'Keeping N'")
            .foregroundStyle(.red)
        return keeping + deleting
    }

    private var detail: String {
        var parts: [String] = []
        if let title = model.sourceTitle(of: group) {
            parts.append(title)
        } else if let date = DuplicatesScreen.dateText(group) {
            parts.append(date)
        }
        if model.isKeptAll(group) {
            parts.append(String(localized: "nothing to delete", comment: "Duplicates folded row of a group kept whole"))
        } else {
            let bytes = group.members
                .filter { model.isMarked($0.assetId) }
                .reduce(0) { $0 + ($1.fileSize ?? 0) }
            parts.append(String(localized: "\(DuplicatesScreen.byteFormatter.string(fromByteCount: Int64(bytes))) to free",
                                comment: "Duplicates folded row: size of the marked photos"))
        }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        let date = DuplicatesScreen.dateText(group) ?? ""
        if model.isKeptAll(group) {
            return String(localized: "Reviewed group, \(date): keeping all \(group.count)")
        }
        return String(localized: "Reviewed group, \(date): keeping \(group.count - marked), deleting \(marked)")
    }
}

// MARK: - Thumbnail

/// Square thumbnail. Top right, a Keep / Trash pill that flips on a tap
/// (FS-06.06 §14.6); a marked tile also has a 3pt red edge and its image at
/// 45% (red is destructive, apart from the grid's accent "selected" tick).
/// The suggested keeper carries a "Suggested" chip.
struct DuplicateThumbnail: View {
    @Environment(PhotoLibraryService.self) private var photoLibrary

    let asset: PHAsset?
    /// The photo, for its cached file thumbnail when it has no Photos asset
    /// (a group of a folder, a drive or a server — FS-19.04 §4).
    var photoId: String? = nil
    let side: CGFloat
    let radius: CGFloat
    let isMarked: Bool
    let showsKeep: Bool
    var showsMarkBadge = true
    /// The pill's action. Its hit area is 44pt tall though it draws 24–26pt
    /// (AC-C2); the rest of the tile belongs to the tap that opens Compare.
    var onToggleMark: (() -> Void)?
    /// Pixel size and file size (or a series frame's seconds), on the photo
    /// rather than under it (board `PH_DuplicatesLargeGroup`).
    var factLines: [String] = []
    /// The keeper's reasons — Edited, RAW, Favorite — bottom left, above "Suggested".
    var chips: [String] = []
    var isKeeper = false

    @State private var image: UIImage?
    @State private var requestId: PHImageRequestID?
    @State private var requestedSide: CGFloat = 0

    var body: some View {
        Color(.tertiarySystemBackground)
            .frame(width: side, height: side)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .opacity(isMarked ? 0.45 : 1)
                } else {
                    Image(systemName: "photo")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                }
            }
            .clipShape(RoundedRectangle.app(radius))
            .overlay {
                if isMarked {
                    RoundedRectangle.app(radius)
                        .strokeBorder(.red, lineWidth: showsMarkBadge ? 3 : 2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsMarkBadge {
                    // FS-06.06 §14.6 (after Immich): the tile says in words
                    // what will happen to it — Keep or Trash — and a tap flips
                    // it. 44pt tall to hit, drawn 26 (24 on a small cell).
                    // Under 76pt the words would reach the tile's left edge
                    // ("Trash" ≈ 62pt drawn): the symbol alone.
                    let compact = side < 76
                    let pill = KeepTrashPill(isTrash: isMarked, compact: compact, small: side < 90)
                        .padding(5)
                    if let onToggleMark {
                        // VoiceOver reaches the toggle through the tile's own
                        // named action; the tile is one element.
                        Button(action: onToggleMark) { pill }
                            .buttonStyle(.plain)
                            .minimumHitTarget(drawnHeight: side < 90 ? 34 : 36)
                            .padding(.horizontal, compact ? 5 : 0)
                            .contentShape(Rectangle())
                            .padding(.horizontal, compact ? -5 : 0)
                    } else {
                        pill.accessibilityHidden(true)
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    // The keeper's reasons sit above "Suggested": the top
                    // corner belongs to the Keep/Trash pill. Under 100pt the
                    // chip has no room; "Suggested" alone says which one stays.
                    if !chips.isEmpty, side >= 100 {
                        HStack(spacing: AppTheme.Spacing.xs) {
                            ForEach(chips, id: \.self) { chip in
                                Text(chip)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .padding(.horizontal, 7)
                                    .frame(height: 20)
                                    .background(Color.black.opacity(0.55), in: Capsule())
                            }
                        }
                    }
                    // A cell under 76pt is all photo: the pill says Keep or
                    // Trash and VoiceOver reads the rest from the tile.
                    if side >= 76 {
                    HStack(alignment: .bottom, spacing: 6) {
                        if showsKeep {
                            Text(String(localized: "Suggested", comment: "Duplicates: chip on the photo the app suggests keeping"))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                .padding(.horizontal, AppTheme.Spacing.sm)
                                .frame(minHeight: 24)
                                .background(Color.black.opacity(0.55), in: Capsule())
                        }
                        if !factLines.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(factLines.enumerated()), id: \.offset) { index, line in
                                    Text(line)
                                        .fontWeight(index == 0 ? .semibold : .regular)
                                        .opacity(index == 0 ? 1 : 0.85)
                                }
                            }
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    }
                }
                .frame(maxWidth: max(0, side - 10), alignment: .leading)
                .padding(side > 120 ? AppTheme.Spacing.sm : 5)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .onAppear(perform: loadThumbnail)
            .onChange(of: side) { loadThumbnail() }
            .onDisappear(perform: cancelThumbnail)
    }

    /// Asks again whenever the tile grows — a pinch to fewer photos per row
    /// makes every cell bigger, and the small image would otherwise stay,
    /// scaled up and soft. Not gated on a request in flight: PhotoKit often
    /// answers the degraded pass synchronously, before the id is stored.
    private func loadThumbnail() {
        guard let asset else {
            if image == nil, let photoId { image = photoLibrary.fileThumbnails.image(for: photoId) }
            return
        }
        guard side > requestedSide + 1 || image == nil else { return }
        cancelThumbnail()
        let size = side
        requestedSide = size
        request(asset, size: size, allowNetwork: false)
    }

    /// Local first; a final answer that is only the Optimize Storage proxy
    /// asks iCloud for the real pixels — a soft tile cannot be judged
    /// against its neighbour. The network pass waits for a free slot.
    private func request(_ asset: PHAsset, size: CGFloat, allowNetwork: Bool, attempt: Int = 0) {
        let pixels = size * ActiveDisplay.scale
        requestId = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: pixels, height: pixels),
            allowNetwork: allowNetwork
        ) { result, delivery in
            // A late answer to a smaller request must not replace a sharper one.
            guard size == requestedSide else { return }
            if let result { image = result }
            guard !delivery.isDegraded, !delivery.isSharp, attempt < 5 else { return }
            if result != nil, allowNetwork { return }
            // Local proxy only, or the network gate was full: try iCloud.
            Task { @MainActor in
                if allowNetwork || result == nil { try? await Task.sleep(for: .seconds(1)) }
                guard size == requestedSide, requestId != nil else { return }
                request(asset, size: size, allowNetwork: true, attempt: attempt + 1)
            }
        }
    }

    private func cancelThumbnail() {
        if let requestId {
            photoLibrary.cancelThumbnailRequest(requestId)
        }
        requestId = nil
    }
}

/// The screen's alerts, out of `content` so the type checker keeps up.
private struct DuplicatesAlerts: ViewModifier {
    @Bindable var model: DuplicatesModel
    /// Attached to the Compare cover too: there it shows only the notices of
    /// a Delete N run from Compare, and the list's copy waits until Compare
    /// is closed, so one notice never presents twice.
    var isOnCompare = false

    private var isFront: Bool { isOnCompare == (model.comparePresentation != nil) }

    func body(content: Content) -> some View {
        content
            .alert(
            model.notice?.title ?? "",
            isPresented: Binding(
                get: { isFront && model.notice != nil },
                set: { if !$0 { model.notice = nil } }
            ),
            presenting: model.notice
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
            // D22: what happened and the next step; the raw error is in the log.
            .alert(
            String(localized: "Couldn't Check for Duplicates", comment: "Duplicates: alert title when the check failed"),
            isPresented: Binding(
                // A failed check belongs to the list: Try Again regroups.
                get: { !isOnCompare && model.comparePresentation == nil && model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button(String(localized: "Try Again", comment: "Duplicates: alert button, run the failed check again")) {
                model.errorMessage = nil
                model.startScan()
            }
            Button(String(localized: "Cancel", comment: "Duplicates: alert button, dismiss the failed check"), role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

/// Keep or Trash, in words, on a duplicate (FS-06.06 §14.6): dark glass with
/// a check while it stays, red with a bin once it is marked. A cell under
/// 76pt keeps only the symbol.
struct KeepTrashPill: View {
    let isTrash: Bool
    var compact = false
    var small = false

    var body: some View {
        let height: CGFloat = small ? 24 : 26
        HStack(spacing: 4) {
            Image(systemName: isTrash ? "trash" : "checkmark")
                .font(.system(size: small ? 10 : 11, weight: .bold))
            if !compact {
                Text(isTrash
                     ? String(localized: "Trash", comment: "Duplicates: pill on a photo marked for deletion; tap to keep it")
                     : String(localized: "Keep", comment: "Duplicates: pill on a photo that stays; tap to mark it for deletion"))
                    .font(.system(size: small ? 12 : 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, compact ? 0 : 8)
        .frame(minWidth: height, minHeight: height, maxHeight: height)
        .background(isTrash ? AnyShapeStyle(Color.red) : AnyShapeStyle(Color.black.opacity(0.55)), in: Capsule())
        .shadow(color: .black.opacity(0.35), radius: 2)
    }
}


/// The bar over every group's photos, on every device (FS-06.06 §7.4,
/// §7.4a — user 2026-11-16): All Keep / All Trash on the left, Keep All or
/// Delete N on the right, the switch and the pill the same height.
struct DuplicateGroupBar: View {
    static let height: CGFloat = 32

    let group: DuplicateGroup
    let model: DuplicatesModel
    /// Wide rows: where the group is, after the switch (board IP_Duplicates).
    var title: String? = nil

    private var markedIds: [String] {
        group.members.map(\.assetId).filter { model.isMarked($0) }
    }

    var body: some View {
        let marked = markedIds
        let everyKept = marked.isEmpty
        let everyTrashed = marked.count == group.count
        return HStack(spacing: AppTheme.Spacing.md) {
            // Words when they fit, glyphs when they do not: beside "Keep All
            // 3 Photos" on a 402pt phone the words cut to "All…" (row 22b).
            // VoiceOver reads the words either way.
            ViewThatFits(in: .horizontal) {
                selectSwitch(everyKept: everyKept, everyTrashed: everyTrashed, showsTitles: true)
                selectSwitch(everyKept: everyKept, everyTrashed: everyTrashed, showsTitles: false)
            }
            .layoutPriority(1)
            if let title {
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            if marked.isEmpty {
                Button {
                    withAnimation(AppTheme.Motion.standard) { model.toggleKeepAll(group) }
                } label: {
                    // Says how many it keeps (FS-21 Q6, AC-56): "Keep All 3 Photos".
                    Label(String(localized: "Keep All \(group.count) Photos", comment: "Duplicates card: keep every photo of this group; the number is the group's size (always 2 or more)"),
                          systemImage: "checkmark")
                        .barPill(fill: .accentColor)
                }
                .buttonStyle(.plain)
            } else {
                Button(role: .destructive) {
                    let ids = Set(marked)
                    Task { await model.delete(ids: ids) }
                } label: {
                    Label(String(localized: "Delete \(marked.count)", comment: "Duplicates card: delete this group's photos marked Trash"),
                          systemImage: "trash")
                        .barPill(fill: .red)
                }
                .buttonStyle(.plain)
                .disabled(model.isDeleting)
            }
        }
        .frame(height: DuplicateGroupBar.height)
    }

    private func selectSwitch(everyKept: Bool, everyTrashed: Bool, showsTitles: Bool) -> some View {
        HStack(spacing: 0) {
            selectButton(String(localized: "All Keep", comment: "Duplicates card: take every Trash mark off this group"),
                         symbol: "checkmark", isOn: everyKept, showsTitle: showsTitles) {
                withAnimation(AppTheme.Motion.standard) { model.keepEvery(in: group) }
            }
            selectButton(String(localized: "All Trash", comment: "Duplicates card: mark every photo of this group for Trash"),
                         symbol: "trash", isOn: everyTrashed, showsTitle: showsTitles) {
                withAnimation(AppTheme.Motion.standard) { model.markAll(in: group) }
            }
        }
        .padding(2)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .fixedSize()
    }

    private func selectButton(
        _ title: String,
        symbol: String,
        isOn: Bool,
        showsTitle: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(BarSwitchLabelStyle(showsTitle: showsTitle))
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, AppTheme.Spacing.md)
                .frame(height: DuplicateGroupBar.height - 4)
                .background(isOn ? Color(.systemFill) : .clear, in: Capsule())
                .contentShape(Capsule())
                .minimumHitTarget(drawnHeight: DuplicateGroupBar.height - 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

}

/// Title and icon, or the icon alone with the title kept for VoiceOver.
private struct BarSwitchLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        if showsTitle {
            Label(configuration)
        } else {
            configuration.icon
        }
    }
}

// MARK: - Wide-screen group rows (FS-06.06 §7.4a)

/// One group on a wide screen, one row of the list: All Keep / All Trash on
/// the left, the resolving button on the right, the photos side by side —
/// shrunk until the whole group fits, down to 150pt; a bigger group scrolls
/// sideways with the hidden edge fading out (Duo row D4) — and under each
/// the facts that tell copies apart.
private struct DuplicateRowCard: View {
    static let padding: CGFloat = 12
    static let photoGap: CGFloat = DuplicateRowLayout.gap
    /// 240 on an iPad, smaller on the Duo's 669pt-tall inner screen, so two
    /// groups and more fit on screen.
    static func tile(containerHeight: CGFloat) -> CGFloat {
        min(240, max(160, ((containerHeight - 320) / 2).rounded(.down)))
    }

    let group: DuplicateGroup
    let model: DuplicatesModel
    /// The height-based size (`tile(containerHeight:)`).
    let preferredTile: CGFloat
    /// The card's width inside its padding.
    let rowWidth: CGFloat

    private var tile: CGFloat {
        DuplicateRowLayout.tile(preferred: preferredTile, count: group.count, rowWidth: rowWidth)
    }

    var body: some View {
        let keeper = model.keeper(of: group)
        let tile = tile
        VStack(alignment: .leading, spacing: 10) {
            DuplicateGroupBar(group: group, model: model, title: model.sourceTitle(of: group))
            // Not lazy: a group is a handful of photos, and every one of them
            // is measured for the fade.
            VideoOverflowScrollRow(fadeColor: DarkroomTheme.panel) {
                HStack(alignment: .top, spacing: Self.photoGap) {
                    ForEach(group.members) { member in
                        VStack(spacing: 6) {
                            photo(member, keeper: keeper, tile: tile)
                            DuplicateRowFacts(member: member, model: model, isMarked: model.isMarked(member.assetId), showsIcons: tile >= 220)
                        }
                        .frame(width: tile)
                    }
                }
            }
        }
        // Fixed 26pt fact rows on 150–160pt tiles, the 32/28pt group bar and
        // its pills cannot reflow: past xxLarge they clipped (D26). VoiceOver
        // reads every value in full; the rest of the screen still scales.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(Self.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .darkroomPanel()
        .onAppear { model.loadTraits(for: group) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.sourceTitle(of: group).map { "\($0), \(group.count) photos" }
                            ?? String(localized: "\(group.kind.title), \(group.count) photos",
                                      comment: "VoiceOver: a Duplicates group row on a wide screen"))
    }

    private func photo(_ member: HashedPhoto, keeper: HashedPhoto?, tile: CGFloat) -> some View {
        let isKeeper = member.assetId == keeper?.assetId
        let isMarked = model.isMarked(member.assetId)
        return DuplicateThumbnail(
            asset: model.assetsById[member.assetId],
            photoId: model.photoId(ofMember: member.assetId),
            side: tile,
            radius: AppTheme.Radius.sm,
            isMarked: isMarked,
            showsKeep: isKeeper && !isMarked,
            onToggleMark: { withAnimation(AppTheme.Motion.standard) { model.toggleMark(member.assetId, in: group) } },
            // The facts under the tile name the albums (row D11).
            factLines: isKeeper ? [] : model.caption(of: member, in: group, keeper: keeper, includesAlbum: false),
            chips: isKeeper && !isMarked ? Array(model.reasons(for: group, keeper: keeper).map(\.title).prefix(1)) : [],
            isKeeper: isKeeper
        )
        .contentShape(Rectangle())
        .onTapGesture { open(member) }
        // One element, as on the phone card: a bare tap gesture is no button
        // to VoiceOver, so Compare (Choose frames) had no way in (D5 a11y).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel(member, isKeeper: isKeeper, isMarked: isMarked, keeper: keeper))
        // The label ends in "Trash" or "Keep": a Selected trait on top said
        // "selected" for a photo about to go (D28).
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(member) }
        .accessibilityAction(named: isMarked
                             ? String(localized: "Keep", comment: "VoiceOver action on a tile marked Trash: keep it")
                             : String(localized: "Move to Trash", comment: "VoiceOver action on a tile: mark it for deletion")) {
            withAnimation(AppTheme.Motion.standard) { model.toggleMark(member.assetId, in: group) }
        }
    }

    private func open(_ member: HashedPhoto) {
        if model.isSourceGroup(group) {
            // A source's files have no side by side: a tap marks.
            withAnimation(AppTheme.Motion.standard) { model.toggleMark(member.assetId, in: group) }
        } else if group.kind == .burst {
            model.openFrames(group, at: member.assetId)
        } else {
            model.compare(group, from: member.assetId)
        }
    }

    /// File name, whether it is the suggestion, what it lacks, and the
    /// pill's word; the facts under it are their own element.
    private func spokenLabel(_ member: HashedPhoto, isKeeper: Bool, isMarked: Bool, keeper: HashedPhoto?) -> String {
        var parts: [String] = []
        if let name = DuplicateReview.fileName(of: member, traits: model.traits(of: member.assetId)) { parts.append(name) }
        if isKeeper { parts.append(String(localized: "Suggested to keep", comment: "VoiceOver: the photo the Duplicates card suggests keeping")) }
        if !isKeeper { parts += model.caption(of: member, in: group, keeper: keeper, includesAlbum: false) }
        parts.append(isMarked
                     ? String(localized: "Trash", comment: "VoiceOver: state of a tile marked for deletion")
                     : String(localized: "Keep", comment: "VoiceOver: state of a tile that stays"))
        return parts.joined(separator: ", ")
    }
}

private extension View {
    /// The group bar's action pill, as tall as the switch beside it.
    func barPill(fill: Color) -> some View {
        font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(height: DuplicateGroupBar.height)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
            // The pill says what it does in full; the switch beside it is
            // the one that gives way (to glyphs).
            .fixedSize()
            .minimumHitTarget(drawnHeight: DuplicateGroupBar.height)
    }
}

/// The rows under a photo on the wide card: what tells two copies apart.
///
/// Darkroom exception (DESIGN.md §2a): the values stay proportional with
/// monospaced digits, not the mono readout face. `DuplicateRowLayout` sizes
/// the column from these widths and its tests measure them in en-US and
/// de-DE; the wider mono face would push the file name into truncation.
private struct DuplicateRowFacts: View {
    let member: HashedPhoto
    let model: DuplicatesModel
    let isMarked: Bool
    /// Off on the Duo's smaller tiles, so Size and Date fit (board DI_Duplicates).
    var showsIcons = true

    var body: some View {
        let albums = model.traits(of: member.assetId).albums
        VStack(spacing: 0) {
            row("doc", String(localized: "File", comment: "Duplicates wide card: file name row"),
                DuplicateReview.fileName(of: member, traits: model.traits(of: member.assetId)) ?? "—")
            Divider()
            row("aspectratio", String(localized: "Size", comment: "Duplicates wide card: dimensions and file size row"), size)
            Divider()
            row("calendar", String(localized: "Date", comment: "Duplicates wide card: capture date row"), date)
            Divider()
            row("rectangle.stack", String(localized: "Albums", comment: "Duplicates wide card: albums row"),
                albums.isEmpty
                    ? String(localized: "None", comment: "Duplicates wide card: the photo is in no album")
                    : albums.count == 1 ? albums[0]
                    : String(localized: "In \(albums.count) albums", comment: "Duplicates wide card: number of albums the photo is in"))
        }
        // A well sunk into the panel: the page colour, not a lighter grey box.
        .background(isMarked ? Color.red.opacity(0.1) : DarkroomTheme.background,
                    in: RoundedRectangle.app(AppTheme.Radius.sm))
        // One stop, "File, IMG_0042.HEIC, Size, …", not eight (D5 a11y).
        .accessibilityElement(children: .combine)
    }

    private var size: String {
        // Megapixels, not 6240×4160: the full dimensions do not fit a 160pt
        // Duo tile beside the file size (Duo screenshot 2026-11-16).
        var parts: [String] = []
        if let width = member.width, let height = member.height {
            let megapixels = (Double(width * height) / 1_000_000).formatted(.number.precision(.fractionLength(0...1)))
            parts.append(String(localized: "\(megapixels) MP", comment: "Duplicates wide card: photo resolution in megapixels"))
        }
        if let bytes = DuplicateReview.fileSize(of: member, traits: model.traits(of: member.assetId)) {
            parts.append(DuplicatesScreen.byteFormatter.string(fromByteCount: Int64(bytes)))
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    private var date: String {
        guard let seconds = member.creationDate else { return "—" }
        return DuplicateRowLayout.factDate(Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    private func row(_ symbol: String, _ label: String, _ value: String) -> some View {
        // Spacing and padding are `DuplicateRowLayout`'s, which the tests
        // measure the date against in en-US and de-DE (row D10).
        HStack(spacing: DuplicateRowLayout.factSpacing) {
            if showsIcons {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }
            Text(label)
                .foregroundStyle(.secondary)
                .fixedSize()
            // The HStack's two gaps already part label and value.
            Spacer(minLength: 0)
            Text(value)
                .lineLimit(1)
                .minimumScaleFactor(DuplicateRowLayout.factMinimumScale)
                .layoutPriority(1)
                .truncationMode(.middle)
                .allowsTightening(true)
                .monospacedDigit()
        }
        .font(.footnote)
        .padding(.horizontal, showsIcons ? AppTheme.Spacing.md : DuplicateRowLayout.factPadding)
        .frame(height: 26)
    }
}

/// The Source popup (FS-19.04 §4, AC-72): which source's groups show. All
/// Sources shows each source's groups side by side; groups never mix
/// sources. The note under the choices says why.
struct DuplicatesSourceMenu: View {
    @Bindable var model: DuplicatesModel

    var body: some View {
        Menu {
            Picker(String(localized: "Source", comment: "Duplicates: the Source popup"), selection: $model.sourceFilter) {
                Text(DuplicateSourceQueries.allSources).tag(String?.none)
                ForEach(model.sourceOptions) { option in
                    Text(option.name).tag(Optional(option.id))
                }
            }
            // The note under the choices: a menu shows plain text as a row
            // nobody can choose (a titled section around the picker was dropped).
            Section {
                Text(DuplicateSourceQueries.menuNote)
            }
        } label: {
            HStack(spacing: AppTheme.Spacing.xs) {
                Text(model.sourceFilterTitle)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(height: Self.height)
            .background(Color(.tertiarySystemFill), in: Capsule())
            .minimumHitTarget(drawnHeight: Self.height)
        }
        .tint(.primary)
        .layoutPriority(1)
        .accessibilityLabel(String(localized: "Source", comment: "VoiceOver: the Duplicates Source popup"))
        .accessibilityValue(model.sourceFilterTitle)
        .accessibilityHint(String(localized: "Shows groups from one source", comment: "VoiceOver hint: the Duplicates Source popup"))
    }

    /// A tier A/B pill (DESIGN.md: 32 drawn, 44 to hit).
    static let height: CGFloat = 32
}
