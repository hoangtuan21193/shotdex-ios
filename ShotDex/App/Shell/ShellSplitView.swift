#if os(iOS)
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
}

extension EnvironmentValues {
    @Entry var shellContext: ShellContext? = nil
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
    @State private var isAddingSource = false
    /// Image › Hide on photos that can be hidden two ways.
    @State private var hideChoice: HideChoice?

    private struct HideChoice: Identifiable {
        let id = UUID()
        let ids: [String]
        let commands: [HideCommand]
    }
    @State private var isCreatingSmartAlbum = false

    init(layout: ShellLayout, libraryModel: LibraryModel?, albumsModel: AlbumsModel?) {
        self.layout = layout
        self.libraryModel = libraryModel
        self.albumsModel = albumsModel
        _columnVisibility = State(initialValue: layout.showsSidebarAtFirst ? .all : .detailOnly)
        _isSidebarVisible = State(initialValue: layout.showsSidebarAtFirst)
    }

    private var item: SidebarItem { navigation.sidebarItem }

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
                hideSidebar: { setSidebarVisible(false) },
                addSource: { isAddingSource = true },
                newSmartAlbum: { isCreatingSmartAlbum = true }
            )
            .navigationSplitViewColumnWidth(ShellLayout.sidebarWidth)
            // While the sidebar shows, the system's toggle would sit beside
            // the gear; the board puts Hide Sidebar left of it, drawn by the
            // sidebar. Once it is away, the system's own Show Sidebar leads the
            // content's toolbar — on the root and on every pushed screen, where
            // a button of the frame's never reached the bar (row 22a, measured
            // overlay and pinned).
            .toolbar(removing: isSidebarVisible ? .sidebarToggle : nil)
        } detail: {
            NavigationStack(path: $detailPath) {
                detailRoot
                    .id(item)
            }
            // The selection bar floats over the content column, clear of the
            // sidebar; until the selection moves to the toolbar (row 22d) it
            // still spans an open inspector.
            .overlay {
                if let model = navigation.selectionBar {
                    SelectionOverlay(model: model)
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.25), value: navigation.selectionBar != nil)
            .environment(\.shellContext, ShellContext(
                layout: layout,
                title: ShellSidebar.title(of: item, albums: albumsModel, sources: dependencies.sources.rows),
                isSidebarVisible: isSidebarVisible,
                showSidebar: { setSidebarVisible(true) }
            ))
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
        .onChange(of: layout) { _, newLayout in
            setSidebarVisible(newLayout.showsSidebarAtFirst)
        }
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
        .onChange(of: navigation.sidebarItem) { _, _ in
            detailPath = NavigationPath()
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
                showsInspectorScreen: item.showsLibraryGrid && detailPath.isEmpty,
                isSheetOpen: isAddingSource || isCreatingSmartAlbum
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
    }

    /// The menu bar's rows, run on this window.
    private func refreshCommandTarget() {
        commandTarget.perform = { perform($0) }
        commandTarget.rate = { stars in
            guard let ids = navigation.selectionBar?.selectedIds, !ids.isEmpty else { return }
            Task { await dependencies.photoMarks.apply(.rate(stars), to: ids) }
        }
        commandTarget.combine = { purpose in navigation.selectionBar?.onCombine?(purpose) }
    }

    private func perform(_ command: AppCommand) {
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
        case .toggleSidebar: setSidebarVisible(!isSidebarVisible)
        case .toggleInspector: navigation.toggleFrameInspector()
        case .back: if !detailPath.isEmpty { detailPath.removeLast() }
        default: performOnSelection(command)
        }
    }

    /// Image's rows (and File's New Video Project, Export): the grid's
    /// selection, through the same closures its ⋯ runs.
    private func performOnSelection(_ command: AppCommand) {
        guard let bar = navigation.selectionBar, !bar.selectedIds.isEmpty else { return }
        let ids = bar.selectedIds
        let marks = dependencies.photoMarks
        switch command {
        case .edit: bar.onEdit?()
        case .compare: bar.onCompare?()
        case .createCollage: bar.onCollage?()
        case .createVideo, .newVideoProject: bar.onVideo?()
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

    private func setSidebarVisible(_ visible: Bool) {
        isSidebarVisible = visible
        withAnimation { columnVisibility = visible ? .all : .detailOnly }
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
        if newItem == navigation.sidebarItem {
            // Choosing the row the window is already on goes back to its root,
            // the way a re-tapped tab does.
            detailPath = NavigationPath()
            if newItem.showsLibraryGrid { navigation.resetLibraryToRoot() }
        } else {
            navigation.sidebarItem = newItem
        }
        if !layout.showsSidebarAtFirst { setSidebarVisible(false) }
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
        switch item {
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
        switch item {
        case .onThisDay:
            // A tapped reminder's day, or today.
            OnThisDayScreen(initialDate: navigation.sidebarOnThisDayDate ?? .now)
                .id(navigation.sidebarOnThisDayDate)
        case .smartAlbum(let id):
            if let album = albumsModel?.smartQueryAlbums.first(where: { $0.album.id == id })?.album {
                SmartAlbumDetailScreen(album: album)
            } else {
                ContentUnavailableView(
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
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
    @Binding var selection: SidebarItem?
    let libraryModel: LibraryModel?
    let albumsModel: AlbumsModel?
    let hideSidebar: () -> Void
    let addSource: () -> Void
    let newSmartAlbum: () -> Void

    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary

    @State private var counts: [SidebarItem: Int] = [:]

    @AppStorage(SettingsKeys.eventAlbumsWaitingCount) private var eventAlbumsWaiting = 0
    @AppStorage(SettingsKeys.duplicateGroupCount) private var duplicateGroups = 0

    /// Board `Main`: the row glyph is 22pt in a slot as wide as the largest
    /// of them, so every label starts on one line.
    private static let iconSize: CGFloat = 22
    private static let iconSlot: CGFloat = 28

    private var sourceRows: [SourcesModel.Row] { dependencies.sources.rows }
    private var smartAlbums: [SmartAlbumTokenItem] { albumsModel?.smartQueryAlbums ?? [] }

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
                ForEach(SidebarItem.rows(in: .collections, sourceIds: [], smartAlbumIds: smartAlbums.map(\.id)), id: \.self) { row($0) }
            } header: {
                groupHeader(String(localized: "Collections", comment: "iPad sidebar group")) {
                    Menu {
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
                    Text(String(localized: "Utilities", comment: "iPad sidebar group; tapping it opens the Utilities page"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selection == .utilities ? Color(.label) : Color(.secondaryLabel))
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
    }

    /// Drawn at the counts' trailing edge; the 44pt square it answers in
    /// reaches past the header's own height (FS-21.01b §4, AC-6).
    private var addGlyph: some View {
        Image(systemName: "plus")
            .font(.body.weight(.medium))
            .foregroundStyle(Color(.secondaryLabel))
            .padding(AppTheme.Spacing.sm)
            .contentShape(Rectangle().inset(by: -AppTheme.Spacing.sm))
            .hoverEffect(.highlight)
    }

    private func groupHeader(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 0) {
            // A concrete colour, not `.secondary`: inside a sidebar header the
            // hierarchical style is dimmed again and read as disabled beside
            // the Utilities title (row 22a UI review).
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(.secondaryLabel))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: AppTheme.Spacing.sm)
            trailing()
        }
    }

    private func row(_ item: SidebarItem) -> some View {
        let count = count(of: item)
        let title = Self.title(of: item, albums: albumsModel, sources: sourceRows)
        let isSelected = selection == item
        return Button {
            selection = item
        } label: {
            rowLabel(item, title: title, count: count)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.lg, bottom: 0, trailing: AppTheme.Spacing.lg))
        .listRowBackground(
            RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
                .fill(isSelected ? Color(.systemFill) : .clear)
                .padding(.horizontal, AppTheme.Spacing.sm)
        )
        // "All Photos, 55,231": the name, then the count (FS-21.01b §4).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(Self.spokenStatus(of: item, sources: sourceRows) ?? "")
    }

    private func rowLabel(_ item: SidebarItem, title: String, count: String?) -> some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: Self.symbol(of: item, sources: sourceRows))
                .font(.system(size: Self.iconSize))
                .foregroundStyle(AppAccent.color)
                .frame(width: Self.iconSlot)
                .accessibilityHidden(true)
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
            Spacer(minLength: AppTheme.Spacing.sm)
            if let count {
                Text(count)
                    .font(.subheadline.monospacedDigit())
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
            let albums = albumsModel?.albums.count ?? 0
            return albums > 0 ? albums.formatted() : nil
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

    static func title(of item: SidebarItem, albums: AlbumsModel?, sources: [SourcesModel.Row]) -> String {
        switch item {
        case .allPhotos: String(localized: "All Photos", comment: "iPad sidebar")
        case .favorites: String(localized: "Favorites", comment: "iPad sidebar")
        case .videos: String(localized: "Videos", comment: "iPad sidebar")
        case .raw: String(localized: "RAW", comment: "iPad sidebar")
        case .recentlyAdded: String(localized: "Recently Added", comment: "iPad sidebar")
        case .source(let id): sources.first { $0.id == id }?.name ?? String(localized: "Source", comment: "iPad sidebar: a photo source whose name is not known yet")
        case .onThisDay: String(localized: "On This Day", comment: "iPad sidebar")
        case .albums: String(localized: "Albums", comment: "iPad sidebar")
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
    static func spokenStatus(of item: SidebarItem, sources: [SourcesModel.Row]) -> String? {
        guard case .source(let id) = item, let row = sources.first(where: { $0.id == id }) else { return nil }
        switch row.text.status {
        case .offline:
            return String(localized: "\(row.text.badge), offline", comment: "VoiceOver value of an iPad sidebar source row that is not connected; the argument is its kind")
        default:
            return row.text.badge
        }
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
                ProgressView(value: libraryModel.indexProgress?.fraction ?? 0)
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
            content.safeAreaBar(edge: .bottom, spacing: 0) { foot }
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
#endif
