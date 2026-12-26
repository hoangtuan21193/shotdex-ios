#if os(iOS)
import Photos
import SwiftUI

/// What a screen inside the iPad frame needs to draw its toolbar the frame's
/// way (FS-21.01 §3): its title is the sidebar row's name, the Settings gear
/// lives in the sidebar, and the index progress moves to the subtitle only
/// while the sidebar is hidden. Nil on the phone layout — every screen keeps
/// its phone toolbar there.
struct ShellContext {
    var layout: ShellLayout
    /// The sidebar row's name: "All Photos", "2026 Japan", "Statistics".
    var title: String
    /// The sidebar is on screen (pinned, or laid over the content).
    var isSidebarVisible: Bool
    /// Brings the sidebar back: the content's Show Sidebar button.
    var showSidebar: () -> Void
    /// The photo viewer pushed in the content column (FS-21.02 §3, K4).
    var viewer: ShellViewerPresence
}

/// Opens a Utilities or Collections page item as its sidebar row
/// (`AppNavigation.openPageItem`, row 22c4). A reference the frame keeps and
/// refreshes, so the pages' tiles do not re-render with every new
/// `ShellContext` (its closures are new on each render).
@MainActor
final class ShellPageOpener {
    var open: (_ value: any Hashable, _ row: SidebarItem) -> Void = { _, _ in }
}

/// A link on the Utilities or Collections page. Inside the iPad frame an item
/// that is also a sidebar row opens exactly as that row (FS-21.01 §2, AC-61,
/// row 22c4): selected in the sidebar, a root with no Back, Show Sidebar in
/// its usual place. Everywhere else — the phone layout, the Duo, and any item
/// with no row — it pushes as before.
struct PageItemLink<Value: Hashable, Label: View>: View {
    @Environment(\.shellPageOpener) private var opener
    let value: Value
    let row: SidebarItem?
    @ViewBuilder let label: () -> Label

    init(value: Value, row: SidebarItem?, @ViewBuilder label: @escaping () -> Label) {
        self.value = value
        self.row = row
        self.label = label
    }

    /// The row is read from the destination itself (`SidebarItem(pageDestination:)`).
    init(value: Value, @ViewBuilder label: @escaping () -> Label) {
        self.init(value: value, row: SidebarItem(pageDestination: value), label: label)
    }

    var body: some View {
        if let opener, let row {
            Button { opener.open(value, row) } label: { label() }
        } else {
            NavigationLink(value: value) { label() }
        }
    }
}

/// The Utilities and Collections pages inside the frame (row 22c8, boards
/// `IP_Utilities`/`IP_Collections`): the row's name — over a count line when
/// the page has one — on the left of the toolbar, bare as the boards draw it,
/// and no centred title. While the sidebar is hidden the system's
/// Show Sidebar leads the bar, before the title. The bar stays inline: with
/// the phone's large title (or none) Show Sidebar never came to it (row
/// 22c4, measured). The row's name stays the navigation title, which a
/// pushed screen's Back reads; only the centred copy is taken off the bar.
struct ShellPageTitle: ViewModifier {
    var subtitle: String = ""
    @Environment(\.shellContext) private var shell

    func body(content: Content) -> some View {
        if let shell {
            content
                .navigationTitle(Text(verbatim: shell.title))
                .navigationBarTitleDisplayMode(.inline)
                .modifier(LeadingPageTitle(title: shell.title, subtitle: subtitle))
        } else {
            content
        }
    }
}

/// The leading title in place of the bar's centred one (iOS 18+, where the
/// centred title can be removed and the navigation title kept for Back). On
/// 17 the page keeps the system's centred title alone rather than show the
/// name twice.
private struct LeadingPageTitle: ViewModifier {
    let title: String
    let subtitle: String

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .toolbar(removing: .title)
                .toolbar {
                    // Bare, as the boards draw it (no glass capsule, unlike
                    // the Library's title over its grid).
                    ToolbarItem(placement: .topBarLeading) { label }
                        .sharedBackgroundVisibility(.hidden)
                }
        } else if #available(iOS 18.0, *) {
            content
                .toolbar(removing: .title)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { label }
                }
        } else {
            content
        }
    }

    private var label: some View {
        ShellToolbarTitle(title: title, subtitle: subtitle)
            // The bar starts a leading item 8pt inside the content's edge
            // (title at x 354 against cards at 346, measured row 22c8); the
            // board starts the title on that edge.
            .padding(.leading, -AppTheme.Spacing.sm)
            // A label, not a control: taps near its edge stay Show Sidebar's.
            .allowsHitTesting(false)
    }
}

extension AlbumItem {
    /// An album the user made in Photos: a row under the sidebar's Albums ›.
    var isSidebarRow: Bool { group == .user && !isSmart && assetCollection != nil }

    /// Its sidebar row, for a page tile (`PageItemLink`); nil for a system,
    /// smart or shared album, which pushes.
    var sidebarRow: SidebarItem? { isSidebarRow ? .album(id) : nil }
}

extension SidebarItem {
    /// The sidebar row a page destination stands for, when there is one: the
    /// Utilities page's seven tools that are also rows, and the Collections
    /// page's On This Day, smart albums and ShotDex albums. A Photos album's
    /// id is a plain `String` that also names system albums (Media Types,
    /// Recents), so its row is passed by the page, which knows the album.
    init?(pageDestination value: any Hashable) {
        switch value {
        case is StatisticsDestination: self = .statistics
        case is OnThisIPhoneDestination: self = .onThisDevice
        case is DuplicatesDestination: self = .duplicates
        case is EventAlbumsDestination: self = .eventAlbums
        case is OnServerDestination: self = .onServer
        case let creations as CreationsDestination:
            self = creations.kind == .collage ? .collages : .videoProjects
        // A reminder's day is a route, not the row (`openOnThisDay`).
        case let day as OnThisDayDestination where day.date == nil: self = .onThisDay
        case let smart as SmartAlbumDestination: self = .smartAlbum(smart.id)
        case let album as ShotDexAlbumDestination: self = .album(album.id)
        default: return nil
        }
    }
}

extension EnvironmentValues {
    @Entry var shellContext: ShellContext? = nil
    /// The frame's viewer slot, for the pushed viewer itself — its own entry
    /// so the viewer does not re-render with every new `ShellContext`.
    @Entry var shellViewer: ShellViewerPresence? = nil
    /// The frame's page-item opener (`PageItemLink`); nil on the phone layout.
    @Entry var shellPageOpener: ShellPageOpener? = nil
    /// Inside the iPad frame — the content column of `ShellSplitView`, pushed
    /// pages included. The frame is chosen by window width (≥ 700pt), not by
    /// size class: a regular-width window under 700pt (Split View) gets the
    /// phone's tab root, so a grid there keeps the floating bar (22i10 R1).
    /// First-level pages pushed from the Utilities and Collections pages get
    /// it by hand (`CollectionsDestinations.framed`): the stack's environment
    /// did not reach them (row 22c5). Their own pushes do not.
    @Entry var isInShellFrame = false
}

/// The photo viewer pushed in the frame's content column (FS-21.02 §3, K4),
/// kept by the frame and not by the screen that pushed it: the sidebar steps
/// away while it is open and comes back as it was when it closes — also when
/// the screen under it goes (another row, a reset stack, a rotation that
/// rebuilds the columns), which the screen itself would never hear about
/// (22f R1). While it is open the menu bar answers for its photo: ⌘[ closes
/// it, Image's rows act on the photo on screen rather than the grid's
/// selection behind it.
@MainActor
@Observable
final class ShellViewerPresence {
    /// The open viewer's lease; nil while none is open.
    private(set) var lease: UUID?
    /// The menu-bar rows the viewer answers now (`CommandCatalog.viewerMenuBar`).
    private(set) var enabledCommands: Set<AppCommand> = []
    /// The viewer's chrome is hidden (one tap): the status bar goes with it,
    /// which only the window's root can hide (22f1 R1, measured).
    var hidesStatusBar = false
    /// The viewer's inspector is open (row 22f2): View › Show / Hide
    /// Inspector reads it while the viewer is up.
    var isInspectorShown = false
    @ObservationIgnored private var closeViewer: (() -> Void)?
    @ObservationIgnored private(set) var perform: (AppCommand) -> Void = { _ in }
    @ObservationIgnored private(set) var rate: (Int) -> Void = { _ in }

    var isOpen: Bool { lease != nil }

    /// A viewer was pushed; `close` pops it.
    func open(_ lease: UUID, close: @escaping () -> Void) {
        self.lease = lease
        closeViewer = close
    }

    /// That viewer closed, or the screen that pushed it is gone. A later
    /// viewer's lease is left alone.
    func ended(_ lease: UUID) {
        guard self.lease == lease else { return }
        // Only the lease: rows a newer viewer already answered stay
        // (they are read only while a viewer is open).
        self.lease = nil
        closeViewer = nil
        if hidesStatusBar { hidesStatusBar = false }
        if isInspectorShown { isInspectorShown = false }
    }

    /// Back, ⌘[, a row chosen, ⌘F: pops the open viewer.
    func close() {
        closeViewer?()
    }

    /// Forgets the viewer without asking it: its screen is gone with it.
    func reset() {
        lease = nil
        closeViewer = nil
        if hidesStatusBar { hidesStatusBar = false }
        if isInspectorShown { isInspectorShown = false }
        perform = { _ in }
        rate = { _ in }
        if !enabledCommands.isEmpty { enabledCommands = [] }
    }

    /// The viewer's menu-bar rows, refreshed as its photo changes. Kept
    /// even before its lease arrives — the pushed page can render before the
    /// screen under it hears that it opened — and read only while open.
    func answer(enabled: Set<AppCommand>, perform: @escaping (AppCommand) -> Void, rate: @escaping (Int) -> Void) {
        if enabledCommands != enabled { enabledCommands = enabled }
        self.perform = perform
        self.rate = rate
    }
}

/// The iPad frame (FS-21.01, board `Main`): sidebar 320 · content, inside the
/// system's `NavigationSplitView` so iPadOS 26 draws the floating glass
/// sidebar and the toolbar capsules, and iPadOS 17/18 its own opaque sidebar
/// and plain bar (FS-21.01b §3 — the app adds no glass of its own).
///
/// The content is one `NavigationStack` whose root is the chosen row's
/// screen. Choosing a row replaces the root and empties the stack — no Back
/// (AC-2); a screen opened from the Utilities page pushes and has Back.
struct ShellSplitView: View {
    let layout: ShellLayout
    let libraryModel: LibraryModel?
    let albumsModel: AlbumsModel?

    @Environment(AppNavigation.self) private var navigation
    @Environment(AppDependencies.self) private var dependencies

    @State private var columnVisibility: NavigationSplitViewVisibility
    @State private var detailPath = NavigationPath()
    /// Stands in for the Collections model until the root has built it.
    @State private var fallbackAlbums = AlbumsModel()
    /// The menu bar's way in (`ShellCommands`); its closures are refreshed
    /// on every render.
    @State private var commandTarget = ShellCommandTarget()
    @State private var pageOpener = ShellPageOpener()
    @State private var isAddingSource = false
    /// Image › Hide on photos that can be hidden two ways.
    @State private var hideChoice: HideChoice?

    private struct HideChoice: Identifiable {
        let id = UUID()
        let ids: [String]
        let commands: [HideCommand]
    }
    @State private var isCreatingSmartAlbum = false
    /// Collections › `+` › New Album… (FS-21.01 §2): the Albums screen's
    /// naming alert, on the frame.
    @State private var isNamingNewAlbum = false
    @State private var newAlbumName = ""
    /// ShotDex's own albums (a library with sources beside Photos,
    /// FS-19.05 §6): rows under Albums › beside the Photos albums.
    @State private var shotDexAlbums = ShotDexAlbumList()
    /// The viewer pushed in the content column, and the sidebar's state
    /// from before it opened (FS-21.02 §3).
    @State private var viewer = ShellViewerPresence()
    @State private var sidebarBeforeViewer: Bool?
    /// The row the content keeps showing for one more turn while the viewer
    /// pushed on it closes: replacing the root in the same update as the pop
    /// left the old photo up over the new row (22f1 R1, measured).
    @State private var heldItem: SidebarItem?

    init(layout: ShellLayout, libraryModel: LibraryModel?, albumsModel: AlbumsModel?) {
        self.layout = layout
        self.libraryModel = libraryModel
        self.albumsModel = albumsModel
        _columnVisibility = State(initialValue: layout.showsSidebarAtFirst ? .all : .detailOnly)
        _isSidebarVisible = State(initialValue: layout.showsSidebarAtFirst)
    }

    private var item: SidebarItem { navigation.sidebarItem }

    private var hidesSidebarToggle: Bool { isSidebarVisible || viewer.isOpen }

    /// The row the content shows: the chosen one, or for one turn the one
    /// under a closing viewer (`heldItem`).
    private var shownItem: SidebarItem { heldItem ?? item }

    /// Whether the sidebar is on screen, kept by the frame itself: the
    /// split view rewrites `columnVisibility` on its own (to `.automatic`
    /// after a hide), so reading it back said "shown" while the sidebar was
    /// gone and Show Sidebar never appeared (measured row 22a).
    @State private var isSidebarVisible: Bool

    var body: some View {
        @Bindable var navigation = navigation
        let _ = refreshCommandTarget()
        NavigationSplitView(columnVisibility: $columnVisibility) {
            ShellSidebar(
                selection: Binding(get: { navigation.sidebarItem }, set: { choose($0) }),
                libraryModel: libraryModel,
                albumsModel: albumsModel,
                shotDexAlbums: shotDexAlbums,
                hideSidebar: { setSidebarVisible(false) },
                addSource: { isAddingSource = true },
                newAlbum: { newAlbumName = ""; isNamingNewAlbum = true },
                newSmartAlbum: { isCreatingSmartAlbum = true }
            )
            .navigationSplitViewColumnWidth(ShellLayout.sidebarWidth)
            // While the sidebar shows, the system's toggle would sit beside
            // the gear; the board puts Hide Sidebar left of it, drawn by the
            // sidebar. Once it is away, the system's own Show Sidebar leads the
            // content's toolbar — on the root and on every pushed screen, where
            // a button of the frame's never reached the bar (row 22a, measured
            // overlay and pinned).
            // Nor beside the viewer's Back: the viewer has the window to
            // itself, and Back is the way out (22f R1).
            .toolbar(removing: hidesSidebarToggle ? .sidebarToggle : nil)
        } detail: {
            NavigationStack(path: $detailPath) {
                detailRoot
                    // Show Sidebar on a screen that was already up when the
                    // sidebar went (⌃⌘S, the sidebar's Hide Sidebar, a
                    // swipe; the viewer opening or closing flips it too):
                    // see `NavigationBarRelayout`.
                    .background { NavigationBarRelayout(trigger: hidesSidebarToggle) }
                    .id(shownItem)
            }
            // A floating selection bar would sit over the content column,
            // clear of the sidebar — but every grid in the frame puts its
            // commands on the toolbar (FS-21.01 §5, rows 22d, 22i10); its
            // `navigation.selectionBar` still feeds the menu bar.
            .overlay { ShellSelectionOverlay() }
            .environment(\.isInShellFrame, true)
            .environment(\.shellContext, ShellContext(
                layout: layout,
                title: ShellSidebar.title(of: item, albums: albumsModel, shotDexAlbums: shotDexAlbums.albums, sources: dependencies.sources.rows),
                isSidebarVisible: isSidebarVisible,
                showSidebar: { setSidebarVisible(true) },
                viewer: viewer
            ))
            .environment(\.shellPageOpener, pageOpener)
        }
        // Pinned (≥ 1100): the sidebar takes its 320 beside the content.
        // Laid over (700–1099): the content keeps the whole width and Show
        // Sidebar slides the sidebar over it. The automatic style set the
        // sidebar beside the content in a 1032pt portrait window too, so the
        // style follows the layout. Crossing 1100pt swaps it and rebuilds the
        // columns — a rotation on a 13" iPad; keeping the grid's selection
        // through it is plan task 34 (row 22d), which moves that state into
        // the model.
        .navigationSplitViewStyle(Self.splitStyle(for: layout))
        // The viewer's chrome hidden: the photo alone, no status bar.
        .statusBarHidden(viewer.isOpen && viewer.hidesStatusBar)
        .persistentSystemOverlays(viewer.isOpen && viewer.hidesStatusBar ? .hidden : .automatic)
        .onChange(of: layout) { _, newLayout in layoutChanged(to: newLayout) }
        .onChange(of: viewer.isOpen) { _, isOpen in viewerOpenChanged(isOpen) }
        // The system's own changes: a swipe or a tap outside closes a
        // laid-over sidebar, a swipe from the edge opens it.
        .onChange(of: columnVisibility) { _, visibility in
            switch visibility {
            case .detailOnly: isSidebarVisible = false
            case .all, .doubleColumn: isSidebarVisible = true
            default: break
            }
        }
        // Whoever moved the row — a tap, a restored scene, a Shortcut, a tab
        // chosen on the phone layout before the window widened — the grid
        // shows the row's place and the old row's pushed screens go.
        .onChange(of: navigation.sidebarItem) { oldItem, _ in
            // The old row's screens go, and the viewer one of them pushed —
            // whoever changed the row (a Go row, Show in All Photos, a
            // removed source, a Shortcut): the old root stays one more turn
            // so the pop runs before it is replaced.
            if viewer.isOpen {
                heldItem = oldItem
                if !layout.showsSidebarAtFirst { sidebarBeforeViewer = nil }
                closeViewer()
                DispatchQueue.main.async { heldItem = nil }
            }
            detailPath = NavigationPath()
            // Each row is its own grid: a selection made in All Photos must
            // not come along to Favorites and act on photos it does not show.
            libraryModel?.endSelection()
        }
        // A widget's "Tap to Allow": Utilities is the row by now, the list
        // goes on top of it.
        .task(id: navigation.widgetLibraryToken) {
            guard navigation.wantsWidgetLibraryInFrame else { return }
            navigation.wantsWidgetLibraryInFrame = false
            if viewer.isOpen { closeViewer() }
            // One turn later: the row change above empties the stack first.
            try? await Task.sleep(for: .milliseconds(50))
            detailPath = NavigationPath([WidgetLibraryDestination()])
        }
        // The target's closures hold this view's state, which holds the
        // target: let go when the window's frame goes, and take them again
        // when it is back (a cover over the frame also counts as gone).
        .onAppear { refreshCommandTarget() }
        .onDisappear {
            commandTarget.perform = { _ in }
            commandTarget.rate = { _ in }
            commandTarget.combine = { _ in }
        }
        .task(id: PlaceKey(item: item, hasModel: libraryModel != nil)) {
            applyPlace(item)
        }
        // The menu bar (FS-21.01 §7): ⌃⌘S, ⌥⌘I, ⌘F, Image and Go answer
        // through this window's target — one key, one row (`ShellCommands`).
        .background {
            ShellCommandPublisher(
                target: commandTarget, isSidebarShown: isSidebarVisible, canGoBack: !detailPath.isEmpty,
                showsInspectorScreen: item.showsLibraryGrid && detailPath.isEmpty && !viewer.isOpen,
                isSheetOpen: isAddingSource || isCreatingSmartAlbum,
                viewer: viewer
            )
        }
        // On the frame, not in the sidebar: File › Connect to Server… and
        // New Smart Album… open them while the sidebar is away too.
        .sheet(isPresented: $isAddingSource) {
            AddSourceSheet()
        }
        .confirmationDialog(
            AppCommand.hide.title,
            isPresented: Binding(get: { hideChoice != nil }, set: { if !$0 { hideChoice = nil } }),
            presenting: hideChoice
        ) { choice in
            ForEach(choice.commands, id: \.title) { command in
                Button(command.title) {
                    navigation.selectionBar?.assetActions?.hide(command, ids: choice.ids)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Some of these photos are in Photos and in another source.", comment: "iPad menu bar: Image › Hide on photos that can be hidden in Photos or in ShotDex only")
        }
        .alert(String(localized: "New Album"), isPresented: $isNamingNewAlbum) {
            TextField(String(localized: "Album Name", comment: "iPad sidebar: New Album alert field"), text: $newAlbumName)
            Button("Cancel", role: .cancel) {}
            Button(String(localized: "Create")) { createAlbum() }
        }
        .formSheet(isPresented: $isCreatingSmartAlbum) {
            SmartAlbumEditorSheet(existing: nil, dependencies: dependencies) {
                albumsModel?.load()
            }
        }
        // A source removed (or a restored row whose source is gone): back to
        // All Photos rather than a grid narrowed to nothing.
        .onChange(of: dependencies.sources.rows.map(\.id), initial: true) { _, ids in
            guard case .source = item, !ids.isEmpty,
                  !item.isAvailable(sourceIds: ids, smartAlbumIds: []) else { return }
            navigation.sidebarItem = .allPhotos
        }
        // An album deleted (here or in Photos) while it is the chosen row:
        // back to Albums.
        .onChange(of: AlbumIdsKey(photos: albumsModel?.albums.map(\.id), shotDex: shotDexAlbums.isLoaded ? shotDexAlbums.albums.map(\.id) : nil),
                  initial: true) { _, key in
            // Each kind judged by its own list once that list is known: a
            // Photos album (`localIdentifier`, "…/L0/001") by Photos' — empty
            // until it loads, so never judged empty — a ShotDex album (a
            // UUID) by ShotDex's once read (R2 review: a restored Photos
            // album was dropped before Photos' list arrived).
            guard case .album(let id) = item else { return }
            let isGone: Bool
            if id.contains("/") {
                guard let photos = key.photos, !photos.isEmpty else { return }
                isGone = !photos.contains(id)
            } else {
                guard let shotDex = key.shotDex else { return }
                isGone = !shotDex.contains(id) && !(key.photos ?? []).contains(id)
            }
            if isGone { navigation.sidebarItem = .albums }
        }
        .task { await shotDexAlbums.follow(dependencies.database) }
    }

    /// The Albums screen's rule: a library with a source besides Photos gets
    /// a ShotDex album, which can hold every photo; otherwise a Photos album.
    private func createAlbum() {
        let name = newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let store = ShotDexAlbumStore(database: dependencies.database)
        if (try? store.newAlbumKind()) == .shotDex {
            do { try store.create(name: name) } catch {
                dependencies.banner.show(error.localizedDescription, readingTime: AddToCollectionSheet.toastReadingTime)
            }
        } else {
            (albumsModel ?? fallbackAlbums).createAlbum(named: name)
        }
    }

    /// The menu bar's rows, run on this window.
    private func refreshCommandTarget() {
        pageOpener.open = { value, row in openPageItem(value, row: row) }
        commandTarget.perform = { perform($0) }
        commandTarget.rate = { stars in
            // Over the viewer, its photo — not the grid's selection behind it.
            if viewer.isOpen { viewer.rate(stars); return }
            guard let ids = navigation.selectionBar?.selectedIds, !ids.isEmpty else { return }
            Task { await dependencies.photoMarks.apply(.rate(stars), to: ids) }
        }
        commandTarget.combine = { purpose in navigation.selectionBar?.onCombine?(purpose) }
    }

    private func perform(_ command: AppCommand) {
        // The viewer answers its own rows (`CommandCatalog.viewerMenuBar`);
        // anything that leaves the content (Go, ⌘F, Go to Date…) closes it
        // first and runs on the next turn — a pushed viewer outlives a root
        // replaced under it, so the row must not change in the same update
        // (measured: the old photo stayed up over Statistics and T7, 22f1 R1).
        if viewer.isOpen {
            if CommandCatalog.viewerMenuBar.contains(command) {
                if command == .back { viewer.close() } else { viewer.perform(command) }
                return
            }
            if command.sidebarItem != nil || [.search, .advancedSearch, .goToDate].contains(command) {
                if !layout.showsSidebarAtFirst { sidebarBeforeViewer = nil }
                closeViewer()
                DispatchQueue.main.async { perform(command) }
                return
            }
        }
        if let row = command.sidebarItem {
            choose(row)
            return
        }
        switch command {
        case .settings: navigation.isSettingsSheetPresented = true
        case .newSmartAlbum: isCreatingSmartAlbum = true
        case .connectToServer: isAddingSource = true
        case .search:
            // The field is on the Library grid's root: from another row the
            // window goes to All Photos, and its pushed screens go with it.
            if !item.showsLibraryGrid { detailPath = NavigationPath() }
            navigation.focusFrameSearch()
        case .advancedSearch: navigation.openAdvancedSearch()
        case .goToDate:
            if !item.showsLibraryGrid { detailPath = NavigationPath() }
            navigation.openGoToDate()
        case .toggleSidebar: setSidebarVisible(!isSidebarVisible)
        case .toggleInspector: navigation.toggleFrameInspector()
        // ⌘I on the grid: the Library's inspector is where its facts are.
        case .getInfo: if navigation.frameInspectorShown == false { navigation.toggleFrameInspector() }
        // ⌘1 / ⌘2: the Library's own stored choice, which its toolbar shows.
        case .asGrid: UserDefaults.standard.set(LibraryViewMode.grid.rawValue, forKey: LibraryViewMode.defaultsKey)
        case .asList: UserDefaults.standard.set(LibraryViewMode.list.rawValue, forKey: LibraryViewMode.defaultsKey)
        case .back: if !detailPath.isEmpty { detailPath.removeLast() }
        default: performOnSelection(command)
        }
    }

    /// Image's rows (and File's New Video Project, Export): the grid's
    /// selection, through the same closures its ⋯ runs.
    /// FS-27 §3.2 (row 29f): a quarter turn writes an edit — the Unlock
    /// sheet after the free week (the root presents it), then the turn.
    private func rotateGated(_ ids: [String], _ direction: PhotoRotationDirection) {
        let access = dependencies.access, rotator = dependencies.photoRotator, navigation = navigation
        Task { await access.runPaid(.viewerRotate, present: { navigation.unlockRequest = $0 }) { rotator.rotate(ids, direction) } }
    }

    private func performOnSelection(_ command: AppCommand) {
        guard let bar = navigation.selectionBar, !bar.selectedIds.isEmpty else { return }
        let ids = bar.selectedIds
        let marks = dependencies.photoMarks
        switch command {
        case .edit: bar.onEdit?()
        case .compare: bar.onCompare?()
        case .createCollage: bar.onCollage?()
        case .createVideo, .newVideoProject: bar.onVideo?()
        case .markup: bar.onMarkup?()
        case .resize: bar.onCompress?()
        case .duplicate: bar.onDuplicate?()
        case .exportEXIF: bar.onExportEXIF?()
        case .delete: bar.onDelete()
        case .exportPhotos: navigation.fileExportRequest = FileExportRequest(model: .make(assetIds: ids, dependencies: dependencies))
        case .startCullingPass: navigation.cullRequest = CullRequest(assetIds: ids)
        case .captionKeywords: navigation.captionKeywordsRequest = CaptionKeywordsRequest(assetIds: ids)
        case .favorite: bar.assetActions?.toggleFavorite(ids: ids)
        case .adjustDate: bar.assetActions?.presentAdjustDate(ids: ids)
        case .adjustLocation: bar.assetActions?.presentAdjustLocation(ids: ids)
        case .rotateCounterclockwise: rotateGated(ids, .counterclockwise)
        case .rotateClockwise: rotateGated(ids, .clockwise)
        case .print: PhotoPrinter.print(ids, photoLibrary: dependencies.photoLibrary, banner: dependencies.banner)
        case .pick: Task { await marks.apply(.flag(.pick), to: ids) }
        case .reject: Task { await marks.apply(.flag(.reject), to: ids) }
        case .clearFlag: Task { await marks.apply(.flag(nil), to: ids) }
        case .hide:
            guard let actions = bar.assetActions else { return }
            // Hidden already: Unhide, as the ⋯ offers. Two ways to hide (in
            // Photos, in ShotDex only): ask which, as the ⋯ lists both.
            if bar.isSelectionAllHidden {
                actions.toggleHidden(ids: ids)
                return
            }
            let commands = actions.hideCommands(ids: ids)
            if commands.count == 1, let only = commands.first {
                actions.hide(only, ids: ids)
            } else {
                hideChoice = HideChoice(ids: ids, commands: commands)
            }
        default: break
        }
    }

    /// Under an open viewer the sidebar stays away; it comes back as the new
    /// width would have it when the viewer closes.
    private func layoutChanged(to newLayout: ShellLayout) {
        if viewer.isOpen {
            sidebarBeforeViewer = newLayout.showsSidebarAtFirst
            setSidebarVisible(false)
        } else {
            setSidebarVisible(newLayout.showsSidebarAtFirst)
        }
    }

    /// The viewer opened: the sidebar steps away. Closed — by Back, a swipe
    /// down, Esc, ⌘[, or its screen going — back as it was; shown by hand
    /// while the viewer was open, left shown.
    private func viewerOpenChanged(_ isOpen: Bool) {
        if isOpen {
            sidebarBeforeViewer = sidebarBeforeViewer ?? isSidebarVisible
            if isSidebarVisible { setSidebarVisible(false) }
        } else {
            guard sidebarBeforeViewer == true else {
                sidebarBeforeViewer = nil
                return
            }
            // After the zoom has put the photo back in its tile: the sidebar
            // sliding in narrows the grid, and doing both at once left the
            // grid laid out at the old width under the returning sidebar
            // (measured frame, 22f1 R1).
            Task { @MainActor in
                try? await Task.sleep(for: AppTheme.Motion.sidebarAfterViewerDelay)
                guard !viewer.isOpen, sidebarBeforeViewer == true else { return }
                sidebarBeforeViewer = nil
                if !isSidebarVisible { setSidebarVisible(true) }
            }
        }
    }

    /// Pops the viewer and gives the sidebar back now, not when the pop's
    /// animation ends.
    private func closeViewer() {
        guard viewer.isOpen else { return }
        viewer.close()
        viewer.reset()
    }

    private func setSidebarVisible(_ visible: Bool) {
        isSidebarVisible = visible
        withAnimation { columnVisibility = visible ? .all : .detailOnly }
    }

    private struct AlbumIdsKey: Equatable {
        let photos: [String]?
        let shotDex: [String]?
    }

    private struct PlaceKey: Hashable {
        let item: SidebarItem
        let hasModel: Bool
    }

    private static func splitStyle(for layout: ShellLayout) -> AnyNavigationSplitViewStyle {
        layout == .pinnedSidebar ? AnyNavigationSplitViewStyle(.balanced) : AnyNavigationSplitViewStyle(.prominentDetail)
    }

    /// A row tapped: new content, an empty stack. Over the content, the
    /// sidebar gets out of the way of what was just chosen.
    private func choose(_ newItem: SidebarItem?) {
        guard let newItem else { return }
        // A row tapped in a sidebar shown over the viewer: out of the viewer
        // first, then the row (see `perform`).
        if viewer.isOpen, newItem != navigation.sidebarItem {
            // Laid over, the sidebar goes away after a choice: not back.
            if !layout.showsSidebarAtFirst { sidebarBeforeViewer = nil }
            closeViewer()
            DispatchQueue.main.async { choose(newItem) }
            return
        }
        if newItem == navigation.sidebarItem {
            // Choosing the row the window is already on goes back to its root,
            // the way a re-tapped tab does — out of the viewer too.
            closeViewer()
            detailPath = NavigationPath()
            if newItem.showsLibraryGrid { navigation.resetLibraryToRoot() }
        } else {
            navigation.sidebarItem = newItem
        }
        if !layout.showsSidebarAtFirst { setSidebarVisible(false) }
    }

    /// A Utilities or Collections page item that is also a sidebar row: the
    /// row is chosen, as a tap on it would (row 22c4); the row change empties
    /// the stack. The page is a root, so no viewer is open over it.
    private func openPageItem(_ value: any Hashable, row: SidebarItem) {
        navigation.openPageItem(value, row: row, path: &detailPath)
        // Laid over, the sidebar steps away after a choice, as for a row tap.
        if !layout.showsSidebarAtFirst, isSidebarVisible { setSidebarVisible(false) }
    }

    /// Library and Sources rows show the one Library grid on a place; the
    /// grid's own filter, sort and selection stay on top of it.
    private func applyPlace(_ item: SidebarItem) {
        guard item.showsLibraryGrid, let libraryModel else { return }
        let place = Self.place(for: item)
        if libraryModel.place != place { libraryModel.place = place }
    }

    static func place(for item: SidebarItem) -> LibraryPlace? {
        switch item {
        case .favorites: .favorites
        case .videos: .videos
        case .raw: .raw
        case .recentlyAdded: .recentlyAdded
        case .source(let id): .source(id)
        default: nil
        }
    }

    private var isIndexing: Bool { libraryModel?.isIndexing ?? false }

    @ViewBuilder
    private var detailRoot: some View {
        // `shownItem`, not `item`: the old row's screen keeps the closing
        // viewer's push alive for its last turn (R2).
        switch shownItem {
        case .allPhotos, .favorites, .videos, .raw, .recentlyAdded, .source:
            LibraryScreen(model: libraryModel)
        case .albums:
            // Collections and Utilities register the pushed screens themselves.
            AlbumsScreen(model: albumsModel, isLibraryIndexing: isIndexing)
        case .utilities:
            UtilitiesScreen(model: albumsModel, isLibraryIndexing: isIndexing)
        default:
            rowScreen
                .collectionsDestinations(model: albumsModel ?? fallbackAlbums, isLibraryIndexing: isIndexing)
        }
    }

    @ViewBuilder
    private var rowScreen: some View {
        switch shownItem {
        case .onThisDay:
            // A tapped reminder's day, or today.
            OnThisDayScreen(initialDate: navigation.sidebarOnThisDayDate ?? .now)
                .id(navigation.sidebarOnThisDayDate)
        case .album(let id):
            if let album = albumsModel?.albums.first(where: { $0.id == id }) {
                AlbumDetailScreen(album: album)
            } else if shotDexAlbums.albums.contains(where: { $0.id == id }) {
                ShotDexAlbumScreen(albumId: id)
            } else {
                ThemeEmptyState(
                    String(localized: "Album Not Found", comment: "iPad sidebar: the chosen album was deleted"),
                    systemImage: "rectangle.stack.badge.minus"
                )
            }
        case .smartAlbum(let id):
            if let album = albumsModel?.smartQueryAlbums.first(where: { $0.album.id == id })?.album {
                SmartAlbumDetailScreen(album: album)
            } else {
                ThemeEmptyState(
                    String(localized: "Smart Album Not Found", comment: "iPad sidebar: the chosen smart album was deleted"),
                    systemImage: "rectangle.stack.badge.minus"
                )
            }
        case .onThisDevice:
            OnThisIPhoneScreen()
        case .statistics:
            StatisticsScreen(isIndexing: isIndexing)
        case .duplicates:
            DuplicatesScreen()
        case .eventAlbums:
            EventAlbumsScreen()
        case .collages:
            CreationsScreen(kind: .collage)
        case .videoProjects:
            CreationsScreen(kind: .video)
        case .onServer:
            OnServerScreen()
        default:
            EmptyView()
        }
    }
}

/// The floating selection bar over the frame's content column, for a
/// selecting screen whose commands do not ride the toolbar. Every grid in the
/// frame now puts them there (`FrameSelectionToolbar`, row 22i10); this stays
/// for anything that does not.
///
/// Its own view, reading `AppNavigation` itself: the split view calls its
/// `detail:` closure on its own schedule, and the bar must follow
/// `navigation.selectionBar` wherever that closure was built (22i6 measured
/// no bar for a selection on a pushed page).
struct ShellSelectionOverlay: View {
    @Environment(AppNavigation.self) private var navigation

    private var model: SelectionBarModel? {
        guard let model = navigation.selectionBar, !model.isOnToolbar else { return nil }
        return model
    }

    var body: some View {
        ZStack {
            if let model {
                SelectionOverlay(model: model)
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.25), value: model != nil)
    }
}

/// Keeps the sidebar's chosen row on screen when it was chosen elsewhere.
private struct SidebarScrollsToSelection: ViewModifier {
    let selection: SidebarItem?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: selection, initial: true) { _, item in
                guard let item else { return }
                // After Albums › has opened for a nested album (its 0.2 s
                // animation), so the row exists to scroll to.
                Task { @MainActor in
                    if item.isNested { try? await Task.sleep(for: .milliseconds(250)) }
                    proxy.scrollTo(item)
                }
            }
        }
    }
}

/// Type-erases the split style so the frame can pick `.balanced` or
/// `.prominentDetail` by its layout.

struct AnyNavigationSplitViewStyle: NavigationSplitViewStyle {
    private let make: (NavigationSplitViewStyleConfiguration) -> AnyView

    init<S: NavigationSplitViewStyle>(_ style: S) {
        make = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        make(configuration)
    }
}

/// The frame toolbar's leading title (FS-21.01 §3): the place's name at 20
/// semibold over a 13pt line — its count, the selection, or the index's
/// progress while the sidebar is hidden.
struct ShellToolbarTitle: View {
    let title: String
    let subtitle: String
    /// The viewer's file format beside the name (`RAW`, `HEIC`; board
    /// `IP_Viewer`).
    var badge: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: AppTheme.Spacing.sm) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                if let badge {
                    // A file type: the grid tile's tag, so the two read as one.
                    PhotoOverlayPill(badge, size: .tag)
                }
            }
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        // Its own words wide (a flexible width let the toolbar fold the title
        // into a ⋯ capsule), capped so a long album or source name truncates
        // rather than pushing the toolbar's buttons.
        .frame(maxWidth: ShellLayout.sidebarWidth, alignment: .leading)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Sidebar

/// The sidebar's four groups (FS-21.01 §2, board `Main`): rows 44 with a
/// 17pt label, an accent glyph and a secondary count; Settings at the top,
/// the index's state at the foot.
struct ShellSidebar: View {
    @Environment(\.theme) private var theme
    @Binding var selection: SidebarItem?
    let libraryModel: LibraryModel?
    let albumsModel: AlbumsModel?
    let shotDexAlbums: ShotDexAlbumList
    let hideSidebar: () -> Void
    let addSource: () -> Void
    let newAlbum: () -> Void
    let newSmartAlbum: () -> Void

    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var counts: [SidebarItem: Int] = [:]
    /// Albums › open in place (FS-21.01 §2), remembered per window.
    @SceneStorage("sidebar.isAlbumsExpanded") private var isAlbumsExpanded = false
    /// The album row a drag is over: lit, as the Mac sidebar does (AC-17).
    @State private var dropTarget: SidebarItem?

    @AppStorage(SettingsKeys.eventAlbumsWaitingCount) private var eventAlbumsWaiting = 0
    @AppStorage(SettingsKeys.duplicateGroupCount) private var duplicateGroups = 0

    /// Board `Main`: the row glyph is 22pt in a slot as wide as the largest
    /// of them, so every label starts on one line.
    private static let iconSize: CGFloat = 22
    private static let iconSlot: CGFloat = 28

    private var sourceRows: [SourcesModel.Row] { dependencies.sources.rows }
    private var smartAlbums: [SmartAlbumTokenItem] { albumsModel?.smartQueryAlbums ?? [] }
    /// The albums the user made, in the Albums screen's order: the rows
    /// under Albums ›.
    private var userAlbums: [AlbumItem] {
        (albumsModel?.albums ?? []).filter(\.isSidebarRow)
    }
    /// Every row under Albums ›: ShotDex's own first, then the Photos
    /// albums (DESIGN §9: My Albums' order).
    private var nestedAlbumIds: [String] { shotDexAlbums.albums.map(\.id) + userAlbums.map(\.id) }

    var body: some View {
        // No `List(selection:)`: the system sidebar paints the chosen row in
        // the tint, and the board draws it grey with the label left black
        // (FS-21.01 §2: "nền xám, không accent"). Rows are buttons with
        // their own background and the selected trait.
        List {
            Section {
                ForEach(SidebarItem.libraryRows, id: \.self) { row($0) }
            }
            Section {
                ForEach(sourceRows) { source in
                    row(.source(source.id))
                }
            } header: {
                groupHeader(String(localized: "Sources", comment: "iPad sidebar group: photo sources")) {
                    Button(action: addSource) { addGlyph }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Add Source", comment: "iPad sidebar: add a folder, drive or server"))
                }
            }
            Section {
                ForEach(SidebarItem.collectionRows(
                    smartAlbumIds: smartAlbums.map(\.id), albumIds: nestedAlbumIds, isAlbumsExpanded: isAlbumsExpanded
                ), id: \.self) { item in
                    if item.acceptsPhotoDrop {
                        row(item).modifier(SidebarAlbumDrop(
                            item: item, album: album(of: item), shotDexAlbum: shotDexAlbum(of: item),
                            albumsModel: albumsModel, dropTarget: $dropTarget
                        ))
                    } else {
                        row(item)
                    }
                }
            } header: {
                groupHeader(String(localized: "Collections", comment: "iPad sidebar group")) {
                    Menu {
                        Button(String(localized: "New Album…", comment: "iPad sidebar: Collections + menu"), action: newAlbum)
                        Button(String(localized: "New Smart Album…", comment: "iPad sidebar: Collections + menu"), action: newSmartAlbum)
                    } label: { addGlyph }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "New Collection", comment: "iPad sidebar: the Collections + menu"))
                }
            }
            Section {
                ForEach(SidebarItem.utilityRows, id: \.self) { row($0) }
            } header: {
                // The title is a button: it opens the Utilities page (`IP_Utilities`).
                Button {
                    selection = .utilities
                } label: {
                    // The chevron says it opens something: Focus Stack,
                    // Panorama, HDR and Stack Exposures live only on that
                    // page, and a bare caps title gave no hint it was a door.
                    HStack(spacing: AppTheme.Spacing.xs) {
                        Text(String(localized: "Utilities", comment: "iPad sidebar group; tapping it opens the Utilities page"))
                            .themeCaps()
                            .foregroundStyle(selection == .utilities ? theme.textPrimary : theme.textSecondary)
                        DisclosureChevron()
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityAddTraits(selection == .utilities ? [.isHeader, .isSelected] : .isHeader)
                .accessibilityHint(String(localized: "Opens the Utilities page", comment: "VoiceOver hint on the iPad sidebar's Utilities title"))
            }
        }
        .listStyle(.sidebar)
        // Board `Main`: rows on a 44pt pitch, groups close under each other.
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, AppTheme.Size.minTouch)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: hideSidebar) { Image(systemName: "sidebar.left") }
                    .tint(.primary)
                    .hoverEffect(.highlight)
                    .accessibilityLabel(String(localized: "Hide Sidebar", comment: "iPad sidebar: put the sidebar away (⌃⌘S)"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                SettingsButton()
            }
        }
        .modifier(SidebarFootBar(foot: ShellSidebarFoot(libraryModel: libraryModel)))
        // The toolbar's search field raises the keyboard: the sidebar does not
        // make room for it — its foot rode up into the rows (row 22c shot).
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .task(id: countsKey) { await reloadCounts() }
        // An album opened from the Collections page (row 22c4) or restored
        // with Albums closed: its row opens in place, so the selection shows.
        .onChange(of: selection, initial: true) { _, item in
            if item?.isNested == true, !isAlbumsExpanded {
                withAnimation(.snappy(duration: 0.2)) { isAlbumsExpanded = true }
            }
        }
        // A row chosen from outside the sidebar — a Utilities or Collections
        // page item (row 22c4), a route, a restored scene — is scrolled into
        // view, so the selection shows when the sidebar comes back. A row
        // already on screen does not move. Outermost, so the list's own
        // modifiers stay on the list.
        .modifier(SidebarScrollsToSelection(selection: selection))
    }

    /// Drawn at the counts' trailing edge; the 44pt square it answers in
    /// reaches past the header's own height (FS-21.01b §4, AC-6).
    private var addGlyph: some View {
        Image(systemName: "plus")
            .font(.body.weight(.medium))
            .foregroundStyle(theme.textSecondary)
            .padding(AppTheme.Spacing.sm)
            .contentShape(Rectangle().inset(by: -AppTheme.Spacing.sm))
            .hoverEffect(.highlight)
    }

    private func groupHeader(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 0) {
            // A concrete colour, not `.secondary`: inside a sidebar header the
            // hierarchical style is dimmed again and read as disabled beside
            // the Utilities title (row 22a UI review).
            // Darkroom (DESIGN.md §2a): the group names in small mono caps.
            Text(title)
                .themeCaps()
                .foregroundStyle(theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: AppTheme.Spacing.sm)
            trailing()
        }
    }

    private func album(of item: SidebarItem) -> AlbumItem? {
        guard case .album(let id) = item else { return nil }
        return userAlbums.first { $0.id == id }
    }

    private func shotDexAlbum(of item: SidebarItem) -> ShotDexAlbumStore.Album? {
        guard case .album(let id) = item else { return nil }
        return shotDexAlbums.albums.first { $0.id == id }
    }

    private func row(_ item: SidebarItem) -> some View {
        rowContent(item)
            // `SidebarScrollsToSelection` scrolls to this.
            .id(item)
    }

    private func rowContent(_ item: SidebarItem) -> some View {
        let count = count(of: item)
        let title = Self.title(of: item, albums: albumsModel, shotDexAlbums: shotDexAlbums.albums, sources: sourceRows)
        let isSelected = selection == item
        let isDropTarget = dropTarget == item
        return HStack(spacing: 0) {
            Button {
                selection = item
            } label: {
                rowLabel(item, title: title, count: count)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            // "All Photos, 55,231": the name, then the count (FS-21.01b §4).
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityValue(shotDexAlbum(of: item) != nil
                ? String(localized: "ShotDex album", comment: "VoiceOver value of an iPad sidebar row that is an album ShotDex keeps (not in Photos)")
                : Self.spokenStatus(of: item, sources: sourceRows, holdsSync: dependencies.access.holdsPaidWork) ?? "")
            if item == .albums, !nestedAlbumIds.isEmpty {
                albumsDisclosure
            }
        }
        .listRowInsets(EdgeInsets(
            top: 0,
            leading: AppTheme.Spacing.lg + (item.isNested ? Self.iconSlot : 0),
            bottom: 0,
            trailing: item == .albums && !nestedAlbumIds.isEmpty ? AppTheme.Spacing.xs : AppTheme.Spacing.lg
        ))
        .listRowBackground(
            RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
                // The Mac board's `accentSoft` (14 % accent): a drop lights the
                // row in the accent, unlike the grey of the chosen row.
                .fill(isDropTarget ? theme.accent.opacity(0.14) : isSelected ? Color(.systemFill) : .clear)
                .padding(.horizontal, AppTheme.Spacing.sm)
        )
    }

    /// Albums › opens the albums in place, under the row (FS-21.01 §2);
    /// VoiceOver reads it collapsed or expanded (FS-21.01b §4). Its own 44pt
    /// target, so the row's name still opens the Albums screen.
    private var albumsDisclosure: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { isAlbumsExpanded.toggle() }
        } label: {
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.textSecondary)
                .rotationEffect(.degrees(isAlbumsExpanded ? 90 : 0))
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(isAlbumsExpanded
            ? String(localized: "Hide Albums", comment: "iPad sidebar: collapse the albums under Albums")
            : String(localized: "Show Albums", comment: "iPad sidebar: expand the albums under Albums"))
        .accessibilityValue(isAlbumsExpanded
            ? String(localized: "Expanded", comment: "VoiceOver: the albums under the iPad sidebar's Albums row show")
            : String(localized: "Collapsed", comment: "VoiceOver: the albums under the iPad sidebar's Albums row are hidden"))
    }

    private func rowLabel(_ item: SidebarItem, title: String, count: String?) -> some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: shotDexAlbum(of: item) != nil ? "square.on.square" : Self.symbol(of: item, sources: sourceRows))
                .font(.system(size: Self.iconSize))
                // Darkroom: accent only on the row that is open, not on
                // every glyph of the list.
                .foregroundStyle(selection == item ? AnyShapeStyle(theme.accent) : AnyShapeStyle(theme.textSecondary))
                .frame(width: Self.iconSlot)
                .accessibilityHidden(true)
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
                // One line on the 44pt pitch — an album name like "2009-03-03
                // Dublin 012" wrapped beside its count; the accessibility
                // sizes still wrap rather than cut (FS-21.01b §4).
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.middle)
            Spacer(minLength: AppTheme.Spacing.sm)
            if let count {
                Text(count)
                    .font(theme.label(.subheadline))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// The count drawn at the row's end, already formatted; nil draws none.
    private func count(of item: SidebarItem) -> String? {
        switch item {
        case .eventAlbums:
            return eventAlbumsWaiting > 0 ? String(localized: "\(eventAlbumsWaiting) New", comment: "Utilities row: how many new items wait for review") : nil
        case .duplicates:
            return duplicateGroups > 0 ? duplicateGroups.formatted() : nil
        case .smartAlbum(let id):
            return smartAlbums.first { $0.id == id }.map { $0.count.formatted() }
        case .source(let id):
            if let counted = counts[item] { return counted.formatted() }
            return sourceRows.first { $0.id == id }.map { $0.text.count.formatted() }
        case .albums:
            // The rows under Albums ›, as the Collections page's count line
            // counts them (row 22c8): not Media Types or system albums.
            let albums = nestedAlbumIds.count
            return albums > 0 ? albums.formatted() : nil
        case .album(let id):
            return userAlbums.first { $0.id == id }.map { $0.count.formatted() }
                ?? shotDexAlbums.albums.first { $0.id == id }.map { $0.count.formatted() }
        default:
            return counts[item].map { $0.formatted() }
        }
    }

    /// Changes whenever a count could: the index moved, a source was read,
    /// a photo changed.
    private var countsKey: String {
        "\(photoLibrary.assetChangeToken)|\(dependencies.sources.readCount)|\(libraryModel != nil)|\(libraryModel?.isIndexing == true)|\(sourceRows.count)"
    }

    /// All Photos, Favorites, Videos, RAW and each local source, counted on
    /// GRDB's pool (the Mac sidebar's way). Waits a beat: an index run
    /// changes the key often, and only the last change needs counting.
    private func reloadCounts() async {
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, let libraryModel else { return }
        let queries = dependencies.libraryQueries
        var next: [SidebarItem: Int] = [:]
        if let all = await libraryModel.wholeLibraryCount() { next[.allPhotos] = all }
        var places: [(SidebarItem, LibraryPlace)] = [(.favorites, .favorites), (.videos, .videos), (.raw, .raw)]
        places += sourceRows.filter { if case .server = $0.text.kind { false } else { true } }
            .map { (.source($0.id), .source($0.id)) }
        for (item, place) in places {
            guard !Task.isCancelled else { return }
            if let filters = try? await place.filters(), let count = try? await queries.count(matchingAll: filters) {
                next[item] = count
            }
        }
        let creations = CreationStore(database: dependencies.database)
        if let collages = await Task.detached(priority: .utility, operation: {
            try? creations.fetchOrdered(kind: .collage).filter { $0.collageRecipe != nil }.count
        }).value, collages > 0 {
            next[.collages] = collages
        }
        if let projects = await Task.detached(priority: .utility, operation: { try? creations.count(kind: .video) }).value, projects > 0 {
            next[.videoProjects] = projects
        }
        guard !Task.isCancelled else { return }
        counts = next
    }

    // MARK: Names and glyphs

    static func title(of item: SidebarItem, albums: AlbumsModel?, shotDexAlbums: [ShotDexAlbumStore.Album] = [],
                      sources: [SourcesModel.Row]) -> String {
        switch item {
        case .allPhotos: String(localized: "All Photos", comment: "iPad sidebar")
        case .favorites: String(localized: "Favorites", comment: "iPad sidebar")
        case .videos: String(localized: "Videos", comment: "iPad sidebar")
        case .raw: String(localized: "RAW", comment: "iPad sidebar")
        case .recentlyAdded: String(localized: "Recently Added", comment: "iPad sidebar")
        case .source(let id): sources.first { $0.id == id }?.name ?? String(localized: "Source", comment: "iPad sidebar: a photo source whose name is not known yet")
        case .onThisDay: String(localized: "On This Day", comment: "iPad sidebar")
        case .albums: String(localized: "Albums", comment: "iPad sidebar")
        case .album(let id): albums?.albums.first { $0.id == id }?.title ?? shotDexAlbums.first { $0.id == id }?.name
            ?? String(localized: "Album", comment: "iPad sidebar: an album whose name is not known yet")
        case .smartAlbum(let id): albums?.smartQueryAlbums.first { $0.id == id }?.album.name ?? String(localized: "Smart Album", comment: "iPad sidebar: a smart album")
        case .utilities: String(localized: "Utilities", comment: "Title of the Utilities tab")
        case .onThisDevice: String(localized: "On This \(KeepDevice.name)", comment: "Utilities row: photos and videos kept on the device for offline use")
        case .statistics: String(localized: "Statistics", comment: "iPad sidebar")
        case .duplicates: String(localized: "Duplicates")
        case .eventAlbums: String(localized: "Event Albums", comment: "Utilities row: sort trips and events into albums in Photos (FS-25)")
        case .collages: String(localized: "Collages")
        case .videoProjects: String(localized: "Video Projects", comment: "Utilities row: videos made in the Video Studio")
        case .onServer: String(localized: "On Server", comment: "iPad sidebar: photos uploaded to a server (FS-15.02c)")
        }
    }

    static func symbol(of item: SidebarItem, sources: [SourcesModel.Row]) -> String {
        switch item {
        case .allPhotos: "photo.on.rectangle"
        case .favorites: "heart"
        case .videos: "video"
        case .raw: "camera.aperture"
        case .recentlyAdded: "clock"
        case .source(let id):
            switch sources.first(where: { $0.id == id })?.text.kind {
            case .photos: "photo.stack"
            case .drive: "externaldrive"
            case .server: "server.rack"
            default: "folder"
            }
        case .onThisDay: "calendar"
        case .albums: "rectangle.stack"
        case .album: "rectangle.stack"
        case .smartAlbum: "gearshape.2"
        case .utilities: "square.grid.2x2"
        case .onThisDevice: "arrow.down.circle"
        case .statistics: "chart.bar"
        case .duplicates: "square.on.square"
        case .eventAlbums: "mappin.and.ellipse"
        case .collages: "square.grid.2x2"
        case .videoProjects: "film"
        case .onServer: "server.rack"
        }
    }

    /// What VoiceOver adds after the count: a source's kind and whether it is
    /// there ("Server, offline") — FS-21.01b §4, AC-30.
    /// After the free week a source that is there adds "Not syncing" (FS-27 §5).
    static func spokenStatus(of item: SidebarItem, sources: [SourcesModel.Row], holdsSync: Bool = false) -> String? {
        guard case .source(let id) = item, let row = sources.first(where: { $0.id == id }) else { return nil }
        return row.text.holdingSync(holdsSync).spokenStatus
    }
}

/// Photos dropped on an album row of the sidebar (FS-21.01 §2, AC-17/18):
/// the row lights while a drag that it can take is over it, and the drop
/// adds — never moves — the photos, as the Mac sidebar does
/// (`AlbumDropPlan`): the ones already there are left alone, and the window
/// says what did not go in. A shared album, which cannot take photos, never
/// lights.
private struct SidebarAlbumDrop: ViewModifier {
    let item: SidebarItem
    let album: AlbumItem?
    /// A ShotDex album takes every photo, from any source.
    let shotDexAlbum: ShotDexAlbumStore.Album?
    let albumsModel: AlbumsModel?
    @Binding var dropTarget: SidebarItem?

    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary

    private var collection: PHAssetCollection? {
        guard let collection = album?.assetCollection, collection.canPerform(.addContent) else { return nil }
        return collection
    }

    func body(content: Content) -> some View {
        // An album that cannot take photos (a shared one) offers no drop at
        // all, rather than a copy cursor that snaps back.
        if collection == nil, shotDexAlbum == nil {
            content
        } else {
            dropping(content)
        }
    }

    private func dropping(_ content: Content) -> some View {
        content
            .dropDestination(for: PhotoDropPayload.self) { payloads, _ in
                dropTarget = nil
                return accept(payloads.map(\.assetIdentifier))
            } isTargeted: { targeted in
                if targeted, collection != nil || shotDexAlbum != nil {
                    dropTarget = item
                } else if dropTarget == item {
                    dropTarget = nil
                }
            }
    }

    private func accept(_ ids: [String]) -> Bool {
        if let shotDexAlbum { return acceptIntoShotDexAlbum(shotDexAlbum, ids) }
        guard let collection, !ids.isEmpty else { return false }
        let title = album?.title
        Task {
            let assets = PhotoLibraryService.fetchAssets(ids: ids)
            let members = Self.members(of: collection, among: ids)
            let plan = AlbumDropPlan.plan(dragged: ids, albumMembers: members, addable: Set(assets.map(\.localIdentifier)))
            let toAdd = Set(plan.toAdd)
            do {
                try await photoLibrary.addAssets(assets.filter { toAdd.contains($0.localIdentifier) }, to: collection)
            } catch {
                dependencies.banner.show(error.localizedDescription, readingTime: AddToCollectionSheet.toastReadingTime)
                return
            }
            albumsModel?.load()
            dependencies.banner.show(
                plan.outcomeLine ?? AddToCollectionSheet.addedBanner(count: plan.toAdd.count, album: title),
                readingTime: AddToCollectionSheet.toastReadingTime
            )
        }
        return true
    }

    /// A ShotDex album (FS-19.05 §6) holds photos from every source: the
    /// plan has no "not addable" — only the ones already there.
    private func acceptIntoShotDexAlbum(_ album: ShotDexAlbumStore.Album, _ ids: [String]) -> Bool {
        guard !ids.isEmpty else { return false }
        let store = ShotDexAlbumStore(database: dependencies.database)
        Task {
            do {
                var (plan, added) = try await Task.detached(priority: .userInitiated) {
                    let members = Set(try store.photoIds(in: album.id))
                    let plan = AlbumDropPlan.plan(dragged: ids, albumMembers: members)
                    return (plan, try store.addNew(photoIds: plan.toAdd, to: album.id))
                }.value
                // `addNew` resolves aliases and sees hidden members: what it
                // skipped was already in the album (R1 review).
                plan.alreadyInAlbum += plan.toAdd.count - added.count
                plan.toAdd = added
                dependencies.banner.show(
                    plan.outcomeLine ?? AddToCollectionSheet.addedBanner(count: added.count, album: album.name),
                    readingTime: AddToCollectionSheet.toastReadingTime
                )
            } catch {
                dependencies.banner.show(error.localizedDescription, readingTime: AddToCollectionSheet.toastReadingTime)
            }
        }
        return true
    }

    /// Which of `ids` the album already holds — one fetch, not one per photo.
    private static func members(of collection: PHAssetCollection, among ids: [String]) -> Set<String> {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localIdentifier IN %@", ids)
        let fetched = PHAsset.fetchAssets(in: collection, options: options)
        var members = Set<String>()
        fetched.enumerateObjects { asset, _, _ in members.insert(asset.localIdentifier) }
        return members
    }
}

/// The sidebar's foot: "Up to date · indexed 2 min ago" while the index
/// rests, its progress while it runs (FS-21.01 §2, BD-03.04).
private struct ShellSidebarFoot: View {
    let libraryModel: LibraryModel?

    @Environment(AppDependencies.self) private var dependencies
    @State private var lastIndexedAt: Date?
    @State private var runsEnded = 0

    /// A short bar beside the words, as the Mac foot draws it.
    private static let barWidth: CGFloat = 44

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            if let libraryModel, libraryModel.isIndexing {
                ProgressView(value: libraryModel.indexProgress?.fraction ?? 0).progressTint()
                    .frame(width: Self.barWidth)
                Text(ToolbarSubtitle.progressLine(libraryModel.indexProgress))
            } else if let libraryModel, libraryModel.isIndexStreamingPaused {
                Image(systemName: "pause.circle")
                    .accessibilityHidden(true)
                Text("Indexing paused — waiting for Wi-Fi")
            } else {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
                TimelineView(.everyMinute) { context in
                    Text(ToolbarSubtitle.upToDate(lastIndexedAt: lastIndexedAt, now: context.date))
                }
            }
            Spacer(minLength: 0)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, AppTheme.Spacing.lg)
        .padding(.vertical, AppTheme.Spacing.md)
        .accessibilityElement(children: .combine)
        // Read at open and whenever a run starts or ends.
        .task(id: "\(libraryModel?.isIndexing == true)-\(runsEnded)") {
            let store = dependencies.metadataStore
            let read = await Task.detached(priority: .utility) {
                (try? store.indexState())?.lastIndexedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            }.value
            guard !Task.isCancelled else { return }
            lastIndexedAt = read
        }
        .onReceive(NotificationCenter.default.publisher(for: .indexRunEnded)) { _ in runsEnded &+= 1 }
    }
}

/// The foot stays put while the rows scroll under it: iOS 26's scroll-edge
/// bar where there is one, a plain inset on a bar background before.
private struct SidebarFootBar<Foot: View>: ViewModifier {
    let foot: Foot

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Hard edge: the soft fade left the last row's words legible
            // under the foot's (row 7.2 shot, "On Server" behind "Up to date").
            content
                .safeAreaBar(edge: .bottom, spacing: 0) { foot }
                .scrollEdgeEffectStyle(.hard, for: .bottom)
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                foot.background(.bar)
            }
        }
    }
}

// MARK: - Inspector

extension View {
    /// The frame's inspector (FS-21.01 §4, K2): a 360pt column beside the
    /// content when the sidebar is pinned, a bottom sheet with Done between
    /// 700 and 1099pt (FS-21.01b §2, board `IPP16_InfoKeywords`), nothing on
    /// the phone layout — a phone screen keeps its own sheets.
    func shellInspector<Inspector: View>(
        _ layout: ShellLayout?,
        isPresented: Binding<Bool>,
        title: String,
        @ViewBuilder content: @escaping () -> Inspector
    ) -> some View {
        modifier(ShellInspectorModifier(layout: layout, isPresented: isPresented, title: title, inspector: content))
    }
}

private struct ShellInspectorModifier<Inspector: View>: ViewModifier {
    let layout: ShellLayout?
    @Binding var isPresented: Bool
    let title: String
    let inspector: () -> Inspector

    /// Board `IPP16_InfoKeywords`: the portrait sheet's height.
    private static var sheetHeight: CGFloat { 576 }

    func body(content: Content) -> some View {
        // Both attached at every width, each switched on by the layout, so
        // crossing 1100pt changes a binding and not the view's structure —
        // a `switch` here rebuilt the screen and dropped its selection.
        content
            .inspector(isPresented: layout == .pinnedSidebar ? $isPresented : .constant(false)) {
                inspector()
                    .inspectorColumnWidth(ShellLayout.inspectorWidth)
            }
            .sheet(isPresented: layout == .overlaySidebar ? $isPresented : .constant(false)) {
                NavigationStack {
                    inspector()
                        .navigationTitle(title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                ToolbarConfirmButton("Done") { isPresented = false }
                            }
                        }
                }
                .presentationDetents([.height(Self.sheetHeight), .large])
            }
    }
}
/// ShotDex's own albums for the sidebar (FS-19.05 §6), kept on their tables
/// as the Albums screen keeps its tiles: one made or filled anywhere shows.
@MainActor
@Observable
final class ShotDexAlbumList {
    private(set) var albums: [ShotDexAlbumStore.Album] = []
    /// Read at least once: until then a chosen ShotDex album is not "gone".
    private(set) var isLoaded = false

    func follow(_ database: AppDatabase) async {
        let store = ShotDexAlbumStore(database: database)
        albums = await Self.read(store)
        isLoaded = true
        for await _ in DatabaseChangeSignal.changes(in: database, tables: ["shotdex_albums", "shotdex_album_members", "photo_copies"]) {
            guard !Task.isCancelled else { return }
            // An index pass writes `photo_copies` all along: wait a beat,
            // read once, off the main actor (R1 review).
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let read = await Self.read(store)
            if read != albums { albums = read }
        }
    }

    nonisolated private static func read(_ store: ShotDexAlbumStore) async -> [ShotDexAlbumStore.Album] {
        await Task.detached(priority: .utility) { (try? store.albums()) ?? [] }.value
    }
}

/// Lays the content column's navigation bar out again once the sidebar has
/// come or gone. The system's Show Sidebar is let back into the content's
/// bar by lifting `.toolbar(removing: .sidebarToggle)` in the same update
/// that starts the hide, and the bar on screen did not lay its items out
/// again when the column finished collapsing: a root that was up at the
/// time (the Utilities and Collections pages, an album or smart album row)
/// went 10–25 s, or for good, with no Show Sidebar, while a screen built
/// after the hide (a push, another row) had it at once (row 22c5, measured
/// on iPad 13" 26.5). The Library root escaped it only because its search
/// field changes width with the column. Never lifting the removal fixed it
/// too, but then the sidebar's toggle sits right of the gear, not left of it
/// as the board draws. The bar is the stack's, shared with every pushed
/// screen, so one probe on the root serves them all.
private struct NavigationBarRelayout: UIViewControllerRepresentable {
    let trigger: Bool

    final class Probe: UIViewController {
        var lastTrigger: Bool?
        /// The passes still to come; a newer flip replaces them.
        var pending: [DispatchWorkItem] = []
    }

    func makeUIViewController(context: Context) -> Probe {
        let probe = Probe()
        probe.view.isUserInteractionEnabled = false
        return probe
    }

    func updateUIViewController(_ probe: Probe, context: Context) {
        defer { probe.lastTrigger = trigger }
        // A new root (another row) builds fresh bar items of its own — but
        // over the content (700–1099) a row tap also puts the sidebar away
        // in the same update, so a first look with the toggle due counts.
        guard probe.lastTrigger.map({ $0 != trigger }) ?? !trigger else { return }
        // After the column's animation, and once more in case it ran long.
        probe.pending.forEach { $0.cancel() }
        probe.pending = [0.4, 1.0].map { delay in
            let pass = DispatchWorkItem { [weak probe] in
                guard let bar = probe?.navigationController?.navigationBar else { return }
                bar.setNeedsLayout()
                bar.layoutIfNeeded()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: pass)
            return pass
        }
    }
}
#endif
