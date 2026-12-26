import SwiftUI

/// Root container: a ZStack holding one NavigationStack per tab plus the
/// floating glass chrome. Tabs stay alive (and keep their navigation state)
/// when switching, like the system TabView.
struct RootTabView: View {
    @Environment(\.theme) private var theme
    @Environment(AppDependencies.self) private var dependencies

    @State private var navigation = AppNavigation()
    @State private var isSearchPresented = false
    @State private var libraryModel: LibraryModel?
    /// Owned here, not by `AlbumsScreen`, so the album snapshot can be built in
    /// the background after Library first paint instead of when the user taps
    /// the tab — enumerating every collection's assets took 300–670ms, which
    /// was dead time on every visit.
    @State private var albumsModel: AlbumsModel?
    /// Pre-iOS 26 keeps a custom ZStack so visited tabs preserve navigation
    /// state, but mounts each tab only on first selection. Hidden, never-visited
    /// Albums/Statistics screens therefore do no PhotoKit/aggregate work during
    /// Library first paint.
    @State private var mountedLegacyTabs: Set<AppTab> = [.library]
    @State private var hasPassedInitialIndexDelay = false
    @State private var hasScheduledAlbumCoverPreheat = false
    /// Albums is the only tab pushed programmatically (a tapped "On This Day"
    /// reminder), so it is the only one that needs a bound path.
    @State private var albumsPath = NavigationPath()
    /// Utilities is pushed by Shortcuts (Statistics).
    @State private var utilitiesPath = NavigationPath()

    /// State restoration: the tab this *window* was left on. `@SceneStorage`
    /// rather than `@AppStorage` because it is per-window — on iPad two
    /// windows can be left in two different places, and the system restores
    /// each one to its own. (The grid's sort order is a preference and lives
    /// in `SettingsKeys.librarySort` instead.)
    ///
    /// The search tab is deliberately never restored: coming back to a cold
    /// launch with an empty field and no results reads as a broken app, and it
    /// is not where the user was looking — it is where they typed.
    @SceneStorage("scene.selectedTab") private var restoredTab = ""
    /// The iPad frame's sidebar row, restored the same way (FS-01.07).
    @SceneStorage("scene.sidebarItem") private var restoredSidebarItem = ""
    /// The layout the window's width picks (FS-21.01b §1), stored as the
    /// bucket rather than the width so a Stage Manager drag re-renders the
    /// root only when it crosses 700 or 1100pt. Nil on an iPad until the
    /// first layout pass measures it.
    @State private var measuredLayout: ShellLayout?
    @State private var hasRestoredScene = false

    /// This window's own action coordinator. Per-scene for the same reason
    /// `restoredTab` is: the coordinator holds which sheet is up, and two
    /// windows sharing one instance means a sheet raised in this window is
    /// bound to state the other window is also hosting.
    @State private var assetActions: AssetActionsCoordinator?
    /// Upload to Server for this window (FS-15.02).
    @State private var uploadRequest: ServerUploadRequest?

    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.scenePhase) private var scenePhase

    /// Starts indexing whenever the library is readable. Lives at the root
    /// (always alive) rather than in `LibraryScreen` — on iOS 26 tab content
    /// is built lazily, so a launch into any other tab would otherwise never
    /// trigger indexing. Idempotent: `startIndexing` guards on `isIndexing`.
    private func autoIndex() {
        guard photoLibrary.authorizationState.canReadLibrary else { return }
        libraryModel?.startIndexing()
    }

    /// Albums is mounted lazily, but its snapshot — the hero collage's picks
    /// included — should already be built when the user first opens the tab. Both start
    /// after the launch frame so this PhotoKit work does not delay initial
    /// interaction.
    private func preheatAlbumCoverIfNeeded() {
        guard photoLibrary.authorizationState.canReadLibrary,
              !hasScheduledAlbumCoverPreheat
        else { return }
        hasScheduledAlbumCoverPreheat = true
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            albumsModel?.load(forChangeTokens: photoLibrary.collectionsTabTokens)
        }
    }

    /// Puts the scene back where it was left. Runs once per scene, after the
    /// models exist and before first paint settles, so the restored tab is the
    /// one that mounts rather than Library mounting and then being replaced.
    /// Records and replays the tab, on both the iOS 26 tab view and the legacy
    /// one. Written as a wrapper rather than modifiers on each branch: the two
    /// bodies have drifted apart before, and restoration that works on one
    /// iOS version and silently not the other is the worst version of this
    /// feature.
    private func withSceneRestoration(_ content: some View) -> some View {
        content
            .onChange(of: navigation.selectedTab) { _, tab in
                guard tab != .search else { return }
                restoredTab = tab.rawValue
            }
            .onChange(of: navigation.sidebarItem) { _, item in
                restoredSidebarItem = item.storageKey
            }
            .task { restoreScene() }
    }

    private func restoreScene() {
        guard !hasRestoredScene else { return }
        hasRestoredScene = true
        assetActions = dependencies.makeAssetActions()
        if let tab = AppTab(rawValue: restoredTab), tab != .search {
            navigation.selectedTab = tab
            mountedLegacyTabs.insert(tab)
        }
        // After the tab, so a row of that tab wins over the tab's first row.
        if let item = SidebarItem(storageKey: restoredSidebarItem) {
            navigation.sidebarItem = item
        }
    }

    /// The device family for `ShellLayout`: the Duo and every iPhone are
    /// phones whatever their width (FS-21 plan R1).
    private var idiom: ShellLayout.Idiom {
        UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
    }

    /// An iPhone (the Duo included) is the phone layout from the first frame;
    /// an iPad waits one layout pass for its width.
    private var shellLayout: ShellLayout? {
        idiom == .phone ? .phone : measuredLayout
    }

    private nonisolated static func layout(forWidth width: CGFloat, idiom: ShellLayout.Idiom) -> ShellLayout {
        #if DEBUG
        // `-ShotDexShellLayout pinnedSidebar|overlaySidebar|phone`: the layout
        // a width would pick, for a simulator that will not rotate.
        if idiom == .pad, let forced = Self.forcedShellLayout { return forced }
        #endif
        return ShellLayout.resolve(windowWidth: width, idiom: idiom)
    }

    #if DEBUG
    private nonisolated static let forcedShellLayout: ShellLayout? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-ShotDexShellLayout"), flag + 1 < arguments.count else { return nil }
        return ShellLayout(rawValue: arguments[flag + 1])
    }()
    #endif

    /// Upload to Server needs ShotDex Unlock after the free week (FS-27
    /// §3.2, intent question 6): asked at the menu row, before the sheet;
    /// bought from the Unlock sheet, the upload sheet opens on its own.
    private func presentServerUpload(_ assetIds: [String], _ target: ServerUploadTarget) {
        Task {
            await dependencies.access.runPaid(.uploadToServer, present: { navigation.unlockRequest = $0 }) {
                uploadRequest = ServerUploadRequest(assetIds: assetIds, target: target)
            }
        }
    }

    /// DEBUG `-ShotDexUnlockSheet <state>`: the Unlock sheet at launch, in
    /// the board state a UI script photographs (FS-27 row 29e).
    private func presentUnlockDemo() {
        #if DEBUG
        if let demo = UnlockDemo.current, navigation.unlockRequest == nil {
            navigation.unlockRequest = UnlockRequest(prompt: demo.prompt)
        }
        #endif
    }

    /// Rebuilds the week of "On This Day" reminders. Safe to call blindly — the
    /// scheduler bails on one `UserDefaults` read when the reminder is off.
    private func refreshOnThisDayNotifications() {
        Task { await dependencies.onThisDayNotifications.refresh() }
    }

    /// Picks up a reminder tapped before this view existed (cold launch straight
    /// from the notification, where the delegate fires while the UI is still
    /// being built and no `.onChange` is installed yet).
    /// Applies a request left by a Shortcut, a Siri phrase or a Spotlight
    /// result, then clears it so it is acted on once.
    /// A Shortcut, a Siri phrase or a Spotlight tap leaves one request in a
    /// process-wide slot, and every open window watches it. Only a window
    /// that is actually on screen may take it: a backgrounded one used to be
    /// able to consume the request first and navigate where nobody is
    /// looking, leaving the visible window on whatever it was showing.
    ///
    /// This is not a complete answer — iPadOS can hold two windows active at
    /// once in Stage Manager, and the intent carries no scene of its own to
    /// route by — but it removes the case where the window that wins is not
    /// even visible.
    private func drainPendingIntent(_ request: IntentRouter.Request?, phase: ScenePhase) {
        guard let request, phase == .active else { return }
        navigation.handle(request, albumsPath: &albumsPath, utilitiesPath: &utilitiesPath)
        // The tab's own stack has it; widening the window later must not.
        if shellLayout == .phone { navigation.wantsWidgetLibraryInFrame = false }
        IntentRouter.shared.pending = nil
    }

    private func drainPendingOnThisDayOpen() {
        guard let date = dependencies.onThisDayNotifications.consumePendingOpenDate() else { return }
        navigation.openOnThisDay(date: date)
    }

    /// Pushes On This Day onto the Albums tab. Replaces the path rather than
    /// appending: a tap while already on the screen for another day must not
    /// stack a second copy.
    private func handleOnThisDayPush() {
        guard let date = navigation.pendingOnThisDayDate else { return }
        albumsPath = NavigationPath([OnThisDayDestination(date: date)])
        navigation.pendingOnThisDayDate = nil
    }

    @AppStorage(OnboardingScreen.hasContinuedKey) private var hasContinuedOnboarding = false
    /// DEBUG `-ShotDexOnboarding`: the welcome screen once more on a sim
    /// that granted Photos long ago (resetting the grant on iOS 26 strands
    /// the sim at denied); Continue closes it for this launch.
    @State private var showsOnboardingDemo: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-ShotDexOnboarding")
        #else
        return false
        #endif
    }()

    /// Granting Photos access from the welcome screen is a first run, so
    /// the library opens the way the boards draw it: newest first. A sort
    /// order left in the defaults by an earlier install (or from before a
    /// privacy reset brought the welcome screen back) otherwise survived —
    /// the user met a grid titled "File Size (Smallest)" that could only
    /// show what the EXIF index had already read, instead of the whole
    /// library straight from PhotoKit.
    private func resetLibraryForFirstRun() {
        UserDefaults.standard.removeObject(forKey: SettingsKeys.librarySort)
        libraryModel?.sort = .default
    }

    var body: some View {
        // Once only: Continue goes to the empty library and asks nothing
        // (FS-21 §3). A source added since keeps it away for good.
        Group {
            if showsOnboardingDemo || (photoLibrary.authorizationState == .notDetermined && !hasContinuedOnboarding) {
                OnboardingScreen(onContinue: { showsOnboardingDemo = false })
            } else if shellLayout == nil {
                // One frame, before the window is measured: neither root yet,
                // so a wide iPad never builds the tab bar only to drop it.
                theme.page
            } else if let shellLayout, shellLayout.usesFrame {
                // The iPad frame (FS-21): sidebar · content · inspector, on
                // iOS 26 and on 17/18 alike — the system draws each its own way.
                withSceneRestoration(rootServices(
                    ShellSplitView(layout: shellLayout, libraryModel: libraryModel, albumsModel: albumsModel),
                    hostsSelectionOverlay: false
                ))
            } else if #available(iOS 26.0, *) {
                withSceneRestoration(nativeTabView)
                    .resolvesDuoInner()
            } else {
                withSceneRestoration(legacyTabView)
                    .resolvesDuoInner()
            }
        }
        .onChange(of: photoLibrary.authorizationState) { oldState, newState in
            if oldState == .notDetermined, newState.canReadLibrary {
                resetLibraryForFirstRun()
            }
        }
        .onGeometryChange(for: ShellLayout.self) { [idiom] proxy in
            Self.layout(forWidth: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing, idiom: idiom)
        } action: { layout in
            measuredLayout = layout
        }
        .onChange(of: shellLayout?.usesFrame) { _, usesFrame in
            // The phone's Library tab has no sidebar to say which place it is
            // on: narrowing the window under 700pt shows the whole library.
            if usesFrame == false { libraryModel?.place = nil }
        }
    }

    /// iOS 26: system TabView with Liquid Glass chrome. The search tab uses
    /// the `.search` role so it renders as the separate pill with a
    /// bottom-anchored search field, like the Music app.
    /// Selection binding that also reports same-tab re-taps (the system
    /// TabView calls the setter on every tab tap). A Library re-tap jumps
    /// the grid to the newest photos. Re-tap also pops the tab's
    /// NavigationStack, but Library never pushes — detail/compare are
    /// fullScreenCovers — so no at-root guard is needed.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { navigation.selectedTab },
            set: { newValue in
                if newValue == .library, navigation.selectedTab == .library {
                    navigation.resetLibraryToRoot()
                }
                navigation.selectedTab = newValue
            }
        )
    }

    /// Mounts a legacy tab before publishing the selection, avoiding a blank
    /// intermediate frame on its first tap.
    private var legacyTabSelection: Binding<AppTab> {
        Binding(
            get: { navigation.selectedTab },
            set: { newValue in
                if newValue != .search {
                    mountedLegacyTabs.insert(newValue)
                }
                navigation.selectedTab = newValue
            }
        )
    }

    @available(iOS 26.0, *)
    private var nativeTabView: some View {
        rootServices(TabView(selection: tabSelection) {
            Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: .library) {
                NavigationStack { LibraryScreen(model: libraryModel) }
            }
            Tab(AppTab.albums.title, systemImage: AppTab.albums.systemImage, value: .albums) {
                NavigationStack(path: $albumsPath) { IndexingReader(library: libraryModel) { AlbumsScreen(model: albumsModel, isLibraryIndexing: $0) } }
            }
            Tab(AppTab.utilities.title, systemImage: AppTab.utilities.systemImage, value: .utilities) {
                NavigationStack(path: $utilitiesPath) { IndexingReader(library: libraryModel) { UtilitiesScreen(model: albumsModel, isLibraryIndexing: $0) } }
            }
            Tab(value: .search, role: .search) {
                NavigationStack {
                    if let libraryModel {
                        SearchTab(
                            model: libraryModel,
                            dependencies: dependencies,
                            onApply: { navigation.selectedTab = .library },
                            onAdvanced: { navigation.openAdvancedSearch() }
                        )
                    } else {
                        ProgressView().progressTint()
                    }
                }
            }
        }
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.never)
        )
    }

    /// Everything the window root hosts whatever its layout: Settings, the
    /// selection chrome, the sheets every grid raises, banners, indexing and
    /// the Shortcut and notification routes. Shared by the iOS 26 tab view
    /// and the iPad frame so the two cannot drift apart.
    /// `hostsSelectionOverlay`: the floating selection bar sits over the
    /// whole window; the iPad frame hosts it over its content column
    /// instead, clear of the sidebar (the inspector column is part of that
    /// column until the selection moves to the toolbar, row 22d).
    private func rootServices(_ content: some View, hostsSelectionOverlay: Bool = true) -> some View {
        content
        // Settings is presented here, before the selection overlay and its
        // animation: a full-screen cover attached after them crashed SwiftUI in
        // a preference-update loop (a bus error deep in HostPreferencesTransform).
        .settingsSheet(isPresented: $navigation.isSettingsSheetPresented, libraryModel: libraryModel)
        // Selection chrome is one floating bottom bar above every tab's content
        // and the tab bar. The selecting screen hides only the tab bar and keeps
        // its navigation bar, which carries the selection ⋯ and ×.
        .overlay {
            if hostsSelectionOverlay, let model = navigation.selectionBar {
                SelectionOverlay(model: model)
                    .transition(.opacity)
            }
        }
        // Only around the overlay it hosts: the frame animates its own, and
        // this wrapped every sidebar and toolbar change as selection began.
        .animation(hostsSelectionOverlay ? .snappy(duration: 0.25) : nil, value: navigation.selectionBar != nil)
        .keepScreenAwakeWhileIndexing(libraryModel: libraryModel)
        // Hosts the Adjust Date & Time / Adjust Location sheets and the error
        // alert for every grid, so the four selecting screens don't each carry
        // their own copy. The host also hands this coordinator down as
        // `\.assetActions`, which is how the screens reach it.
        .assetActionHost(assetActions ?? dependencies.assetActions)
        .appBannerHost(dependencies.banner, bottomInset: 120)
        // FS-26 §6: the cable came out — the screen in hand does not change.
        .externalDisplayDisconnectToast(top: 64)
        .formSheet(item: $uploadRequest) { ServerUploadHost(request: $0) }
        .cullPresenter($navigation.cullRequest)
        .keepOnIPhonePresenter($navigation.keepRequest)
        .captionKeywordsPresenter($navigation.captionKeywordsRequest)
        .fileExportPresenter($navigation.fileExportRequest)
        .markupPresenter($navigation.markupRequest)
        .unlockSheet(item: $navigation.unlockRequest)
        .refundNotice(access: dependencies.access, banner: dependencies.banner)
        .trialReminders(access: dependencies.access, banner: dependencies.banner, navigation: navigation)
        .environment(\.presentServerUpload, PresentServerUploadAction { presentServerUpload($0, $1) })
        .environment(navigation)
        .task { presentUnlockDemo() }
            .markupDemo()
        .task {
            if libraryModel == nil {
                libraryModel = LibraryModel(dependencies: dependencies)
            }
            if albumsModel == nil {
                albumsModel = AlbumsModel(dependencies: dependencies)
            }
            preheatAlbumCoverIfNeeded()
            drainPendingOnThisDayOpen()
            // Let the Library publish its first interactive frame before the
            // full PhotoKit/index reconciliation starts competing for I/O.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            hasPassedInitialIndexDelay = true
            // Kept downloads left unfinished pick up again (Keep on This iPhone).
            dependencies.keepRunner.start()
            if scenePhase == .active {
                autoIndex()
                refreshOnThisDayNotifications()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // A widget tap while the app was in the background asks before the
            // scene is active, and nothing else would ask again.
            drainPendingIntent(IntentRouter.shared.pending, phase: phase)
            guard phase == .active, hasPassedInitialIndexDelay else { return }
            autoIndex()
            refreshOnThisDayNotifications()
        }
        // A folder or drive read added or changed photos (FS-19.01 §4).
        .onChange(of: dependencies.sources.readCount) { _, _ in
            Task {
                // Its sidecars may have brought turns in.
                await dependencies.photoLibrary.turns.reload(dependencies.database)
                await dependencies.photoLibrary.fileThumbnails.reloadInBackground(dependencies.database)
                libraryModel?.reload()
            }
        }
        .onChange(of: dependencies.sources.fileThumbnailsVersion) { _, _ in
            libraryModel?.reload()
        }
        .onChange(of: navigation.pendingLibraryFilter) { _, pending in
            guard let pending else { return }
            libraryModel?.criteria = pending
            navigation.pendingLibraryFilter = nil
        }
        .onChange(of: navigation.pendingSearchQuery) { _, pending in
            guard let pending else { return }
            libraryModel?.applySearch(pending, using: dependencies.searchService)
            navigation.pendingSearchQuery = nil
        }
        .onChange(of: IntentRouter.shared.pending) { _, request in
            drainPendingIntent(request, phase: scenePhase)
        }
        .task(id: IntentRouter.shared.pending) {
            // Also drain on appear: an intent that launched the app set its
            // request before this view existed, so no change would ever fire.
            drainPendingIntent(IntentRouter.shared.pending, phase: scenePhase)
        }
        // Same as the legacy path: keep the On This Day widget in step with
        // the library.
        .onChange(of: photoLibrary.assetChangeToken) {
            Task { await dependencies.refreshWidgetSnapshot() }
        }
        .onChange(of: dependencies.onThisDayNotifications.pendingOpenDate) {
            drainPendingOnThisDayOpen()
        }
        .onChange(of: navigation.onThisDayToken) {
            handleOnThisDayPush()
        }
    }

    private var legacyTabView: some View {
        // Pre-26 has no native tab bar. The custom floating tab bar stays a bottom
        // overlay, hidden during selection; the selection chrome is then the same
        // full-screen `SelectionOverlay` used on iOS 26, layered above everything.
        tabContent
            // Same as the iOS 26 path: presented before the overlays, not after.
            .settingsSheet(isPresented: $navigation.isSettingsSheetPresented, libraryModel: libraryModel)
            .overlay(alignment: .bottom) {
                // `hidesTabBar` too: a screen with its own selection bar (the
                // server browser's Download) needs the slot without publishing
                // a `selectionBar`.
                if navigation.selectionBar == nil, !navigation.hidesTabBar {
                    LiquidGlassTabBar(
                        selection: legacyTabSelection,
                        onReselect: { tab in
                            if tab == .library {
                                navigation.resetLibraryToRoot()
                            }
                        },
                        onSearchTap: {
                            navigation.selectedTab = .library
                            isSearchPresented = true
                        }
                    )
                    .padding(.bottom, 8)
                    .transition(.opacity)
                }
            }
            .overlay {
                if let model = navigation.selectionBar {
                    SelectionOverlay(model: model)
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.25), value: navigation.selectionBar != nil)
            .keepScreenAwakeWhileIndexing(libraryModel: libraryModel)
            .assetActionHost(assetActions ?? dependencies.assetActions)
            .appBannerHost(dependencies.banner, bottomInset: 120)
            .externalDisplayDisconnectToast(top: 64)
            .formSheet(item: $uploadRequest) { ServerUploadHost(request: $0) }
            .cullPresenter($navigation.cullRequest)
            .keepOnIPhonePresenter($navigation.keepRequest)
            .captionKeywordsPresenter($navigation.captionKeywordsRequest)
            .fileExportPresenter($navigation.fileExportRequest)
            .markupPresenter($navigation.markupRequest)
            .unlockSheet(item: $navigation.unlockRequest)
            .refundNotice(access: dependencies.access, banner: dependencies.banner)
            .trialReminders(access: dependencies.access, banner: dependencies.banner, navigation: navigation)
            .environment(\.presentServerUpload, PresentServerUploadAction { presentServerUpload($0, $1) })
            .environment(navigation)
            .task { presentUnlockDemo() }
            .markupDemo()
            .task {
                if libraryModel == nil {
                    libraryModel = LibraryModel(dependencies: dependencies)
                }
                if albumsModel == nil {
                    albumsModel = AlbumsModel(dependencies: dependencies)
                }
                preheatAlbumCoverIfNeeded()
                drainPendingOnThisDayOpen()
                // Let the Library publish its first interactive frame before
                // the full PhotoKit/index reconciliation starts competing.
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                hasPassedInitialIndexDelay = true
                dependencies.keepRunner.start()
                if scenePhase == .active {
                    autoIndex()
                    refreshOnThisDayNotifications()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                // A widget tap while the app was in the background asks before the
                // scene is active, and nothing else would ask again.
                drainPendingIntent(IntentRouter.shared.pending, phase: phase)
                guard phase == .active, hasPassedInitialIndexDelay else { return }
                autoIndex()
                refreshOnThisDayNotifications()
            }
            .onChange(of: navigation.pendingLibraryFilter) { _, pending in
                guard let pending else { return }
                libraryModel?.criteria = pending
                navigation.pendingLibraryFilter = nil
            }
            // A photo imported, deleted or edited changes what the On This
            // Day widget should show. The writer's own fingerprint check makes
            // this cheap when nothing that matters moved.
            .onChange(of: photoLibrary.assetChangeToken) {
                Task { await dependencies.refreshWidgetSnapshot() }
            }
            .onChange(of: dependencies.onThisDayNotifications.pendingOpenDate) {
                drainPendingOnThisDayOpen()
            }
            .onChange(of: navigation.onThisDayToken) {
                handleOnThisDayPush()
            }
            .onChange(of: navigation.selectedTab) { _, tab in
                guard tab != .search else { return }
                mountedLegacyTabs.insert(tab)
            }
            .sheet(isPresented: $isSearchPresented) {
                if let libraryModel {
                    SearchSheet(
                        model: libraryModel,
                        dependencies: dependencies
                    ) {
                        isSearchPresented = false
                        navigation.openAdvancedSearch()
                    }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
            }
    }

    private var tabContent: some View {
        ZStack {
            if mountedLegacyTabs.contains(.library) {
                tabStack(.library) { LibraryScreen(model: libraryModel) }
            }
            if mountedLegacyTabs.contains(.albums) {
                tabStack(.albums, path: $albumsPath) { IndexingReader(library: libraryModel) { AlbumsScreen(model: albumsModel, isLibraryIndexing: $0) } }
            }
            if mountedLegacyTabs.contains(.utilities) {
                tabStack(.utilities, path: $utilitiesPath) { IndexingReader(library: libraryModel) { UtilitiesScreen(model: albumsModel, isLibraryIndexing: $0) } }
            }
        }
    }

    /// `path` is supplied only for tabs that are pushed programmatically. Which
    /// branch a call site takes is static, so view identity stays stable.
    @ViewBuilder
    private func tabStack<Content: View>(
        _ tab: AppTab,
        path: Binding<NavigationPath>? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Group {
            if let path {
                NavigationStack(path: path) { content() }
            } else {
                NavigationStack { content() }
            }
        }
        .opacity(navigation.selectedTab == tab ? 1 : 0)
        .allowsHitTesting(navigation.selectedTab == tab)
        .accessibilityHidden(navigation.selectedTab != tab)
    }
}

/// Keeps the screen awake while indexing runs, gated on the
/// `index.keepScreenAwakeMode` setting: off, while working (indexing or
/// the on-server check), or the whole time ShotDex is open.
private struct KeepScreenAwakeModifier: ViewModifier {
    let libraryModel: LibraryModel?

    @AppStorage(SettingsKeys.keepScreenAwakeMode) private var modeRaw = KeepScreenAwake.stored.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppDependencies.self) private var dependencies
    @State private var model = ScreenAwakeCoordinator.shared

    private var mode: KeepScreenAwake { KeepScreenAwake(rawValue: modeRaw) ?? .off }
    /// The on-server check is reading or downloading (FS-19.07).
    private var isChecking: Bool { dependencies.onServerCheck.isRunning }

    private var isIndexing: Bool {
        libraryModel?.isIndexing == true
    }
    private var isLowPowerMode: Bool {
        libraryModel?.isLowPowerMode == true
    }
    private var isManualRun: Bool {
        libraryModel?.isManualIndexRun == true
    }
    /// In Low Power Mode only a manually started run keeps the screen awake;
    /// automatic runs let the display sleep normally.
    private var isActive: Bool {
        switch mode {
        case .off: false
        case .always: true
        case .whileWorking: (isIndexing && (!isLowPowerMode || isManualRun)) || (isChecking && !isLowPowerMode)
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: modeRaw) { sync() }
            .onChange(of: isIndexing) { sync() }
            .onChange(of: isChecking) { sync() }
            .onAppear { sync() }
            .onChange(of: isLowPowerMode) { sync() }
            .onChange(of: isManualRun) { sync() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    sync()
                } else {
                    model.handleBackground()
                }
            }
    }

    private func sync() {
        model.update(enabled: isActive, indexing: isActive)
    }
}

extension View {
    /// Keep the display awake while `libraryModel` is indexing, honoring the
    /// user's Keep Screen Awake setting.
    func keepScreenAwakeWhileIndexing(libraryModel: LibraryModel?) -> some View {
        modifier(KeepScreenAwakeModifier(libraryModel: libraryModel))
    }
}


/// Focuses the search field where the API exists (iOS 18+). Before that,
/// presenting the field is what raises the keyboard and there is nothing to add.
private struct SearchFieldFocus: ViewModifier {
    var isFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.searchFocused(isFocused)
        } else {
            content
        }
    }
}

/// iOS 26 search tab content: the `.search`-role tab anchors the search
/// field to the bottom edge (Music-app style). Results show here, under the
/// suggestions, as the user types (FS-01.03c §4); *Open in Library* jumps to
/// the Library tab with the search applied.
@available(iOS 26.0, *)
struct SearchTab: View {
    @Environment(AppNavigation.self) private var navigation

    let model: LibraryModel
    var onApply: () -> Void
    /// Opens the advanced-search sheet. Presented by the root tab view (not here):
    /// a `.sheet` attached inside a `.search`-role tab's searchable scope is
    /// swallowed and never appears.
    var onAdvanced: () -> Void

    @State private var session: SearchSession
    /// Presents the field. Without it the tab opens with the field idle and the
    /// first tap does nothing but focus it — the search screen appears not to work.
    @State private var isFieldActive = false
    /// Raises the keyboard. Presentation alone leaves a field with a caret and no
    /// keyboard, which is the same complaint from the user's side.
    @FocusState private var isFieldFocused: Bool

    init(model: LibraryModel, dependencies: AppDependencies, onApply: @escaping () -> Void, onAdvanced: @escaping () -> Void) {
        self.model = model
        self.onApply = onApply
        self.onAdvanced = onAdvanced
        _session = State(initialValue: SearchSession(
            index: dependencies.searchIndex,
            indexer: dependencies.searchIndexer,
            library: dependencies.libraryQueries,
            service: dependencies.searchService
        ))
    }

    var body: some View {
        @Bindable var session = session
        SearchSuggestionsScreen(
            session: session,
            model: model,
            onApplied: onApply,
            // Advanced Search sits inside the search field, so the title row does not
            // repeat it. On this tier that costs a ghost copy of the icon in the
            // status-bar strip — a deliberate trade, see SearchFieldTrailingButton.
            onAdvanced: nil
        )
        .searchFieldTrailingButton(
            systemImage: "slider.horizontal.3",
            accessibilityLabel: "Advanced Search",
            action: onAdvanced
        )
        // Attached beside `.searchable`, not inside the content: the keyboard's
        // Search key is delivered to the view that owns the search field, and a
        // submit that reaches nothing is how a search box comes to feel broken.
        // Tokens: a chosen suggestion sits in the field (FS-01.03c §3).
        .searchable(
            text: $session.text,
            tokens: $session.tokens,
            isPresented: $isFieldActive,
            prompt: SearchSuggestionsScreen.prompt
        ) { token in
            Label(token.name, systemImage: token.symbol)
        }
        .searchFocused($isFieldFocused)
        // The Search key keeps the results on screen and puts the keyboard away;
        // it no longer leaves the tab (FS-01.03c §4).
        .onSubmit(of: .search) {
            isFieldFocused = false
            Task { await session.submit() }
        }
        // No toolbar item for Advanced Search here, and no `navigationTitle`: the
        // `.search`-role tab owns the whole bottom row — the slot left of the field
        // is the system's return-to-previous-tab button, a plain `.bottomBar` item
        // lands *behind* the field, and moving the field into the bottom bar with
        // `DefaultToolbarItem` breaks its layout (the typed text draws outside the
        // pill). iOS 26 also hides the navigation title while the field is active.
        // So the screen draws its own title row and puts Advanced Search on it.
        .onAppear { isFieldActive = true }
        // The tab is not rebuilt when it is selected again and the field stays
        // presented, so `onAppear` alone leaves the second visit with a field that
        // looks active but has no keyboard — the "I have to tap the field again"
        // complaint. Presenting raises the keyboard by itself; only a field that is
        // already presented needs focus put back on it.
        .onChange(of: navigation.selectedTab) { _, tab in
            guard tab == .search else { return }
            // Leaving the tab empties the field on screen without writing the
            // binding, so the old search would still be what the screen shows.
            session.reset()
            if isFieldActive {
                isFieldFocused = true
            } else {
                isFieldActive = true
            }
        }
    }
}

/// Search sheet (before iOS 26): the same search screen as the tab, in a
/// sheet. *Open in Library* dismisses it with the search applied.
struct SearchSheet: View {
    @Environment(\.dismiss) private var dismiss

    let model: LibraryModel
    /// Dismisses this sheet and opens advanced search on the Library tab.
    var onAdvanced: () -> Void
    @State private var session: SearchSession
    /// Opens the field — and the keyboard — as the sheet appears.
    @State private var isFieldActive = false
    @FocusState private var isFieldFocused: Bool

    init(model: LibraryModel, dependencies: AppDependencies, onAdvanced: @escaping () -> Void) {
        self.model = model
        self.onAdvanced = onAdvanced
        _session = State(initialValue: SearchSession(
            index: dependencies.searchIndex,
            indexer: dependencies.searchIndexer,
            library: dependencies.libraryQueries,
            service: dependencies.searchService
        ))
    }

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            SearchSuggestionsScreen(
                session: session,
                model: model,
                onApplied: { dismiss() },
                onAdvanced: nil
            )
            .searchFieldTrailingButton(
                systemImage: "slider.horizontal.3",
                accessibilityLabel: "Advanced Search",
                action: onAdvanced
            )
            .searchable(
                text: $session.text,
                tokens: $session.tokens,
                isPresented: $isFieldActive,
                prompt: SearchSuggestionsScreen.prompt
            ) { token in
                Label(token.name, systemImage: token.symbol)
            }
            .modifier(SearchFieldFocus(isFocused: $isFieldFocused))
            .onSubmit(of: .search) {
                SearchSuggestionsScreen.dismissKeyboard()
                Task { await session.submit() }
            }
            // No title, and no Advanced Search item: an active search field takes
            // over this whole bar on this tier, so anything put here is gone exactly
            // when the user is searching. The screen draws its own title row with
            // Advanced Search on it; Cancel comes from the field itself. The bar
            // stays (hiding it would hide the field with it) and holds Done for when
            // the field is not active.
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                isFieldActive = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(50))
                    isFieldFocused = true
                }
            }
        }
    }
}

#Preview {
    RootTabView()
        .environment(AppDependencies.preview())
        .environment(AppDependencies.preview().photoLibrary)
}


/// Reads `LibraryModel.isIndexing` in its own body, so the flag — which
/// flips several times per index run — re-renders the tab that shows it and
/// not the whole root, with its TabView and every modifier chain.
private struct IndexingReader<Content: View>: View {
    let library: LibraryModel?
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(library?.isIndexing ?? false)
    }
}
