import Photos
import SwiftUI

/// Collections tab: On This Day hero, then one row of cover tiles per
/// collection group, then the Media Types and Utilities lists.
struct AlbumsScreen: View {
    @Environment(\.theme) private var theme
    /// Inside the iPad frame the gear is the sidebar's (`SettingsButton`).
    @Environment(\.isInShellFrame) private var isInShellFrame
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// One-line card height for the Media Types and Utilities bands, scaled
    /// with the text inside so a row never crops the card.
    @ScaledMetric(relativeTo: .body) private var rowHeight = CollectionListRowMetrics.height
    /// Height of the hero, scaled here rather than inside the card.
    @ScaledMetric(relativeTo: .headline) private var heroScale = 1.0
    private var heroHeight: CGFloat {
        min(
            CollectionsHeroMetrics.height(isRegularWidth: horizontalSizeClass == .regular) * heroScale,
            CollectionsHeroMetrics.maximumHeight(visibleHeight: visibleHeight)
        )
    }
    /// Height of the scroll view, for the hero's cap.
    @State private var visibleHeight: CGFloat = 0

    /// Gap between tiles. Wider where the tiles are, so a row of 168pt covers
    /// does not read as one striped block.
    private var tileSpacing: CGFloat {
        horizontalSizeClass == .regular ? AppTheme.Spacing.md : AppTheme.Spacing.sm
    }
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppDependencies.self) private var dependencies

    /// Owned by `RootTabView` so the snapshot is preloaded in the background
    /// after Library first paint. Falls back to a local model for previews.
    private let injectedModel: AlbumsModel?
    /// Network tile being renamed (FS-17.04 §4).
    @State private var renamingShortcut: ServerShortcut?
    @State private var shortcutName = ""
    @State private var fallbackModel = AlbumsModel()
    private var model: AlbumsModel { injectedModel ?? fallbackModel }

    private var couldNotChangeSmartAlbum: String {
        String(localized: "Couldn’t Change Smart Album", comment: "Alert title: rename or duplicate failed")
    }

    /// The library index is still running — handed on to Statistics, whose
    /// Insights card says it describes only what has been read so far.
    private let isLibraryIndexing: Bool

    init(model: AlbumsModel? = nil, isLibraryIndexing: Bool = false) {
        self.isLibraryIndexing = isLibraryIndexing
        self.injectedModel = model
    }

    /// The iPad frame's Sort By (board `IP_Collections`): My Albums' order.
    /// The phone has no such control and keeps Photos' order.
    @AppStorage("albumsPageSort") private var pageSort = AlbumsPageSort.custom
    /// The iPad frame's Search Albums field: filters the page's albums by
    /// name. Never set on the phone, whose field is the Search tab's.
    @State private var albumSearch = ""
    @State private var isCreatingSmartAlbum = false
    @State private var isCustomizePresented = false
    @State private var editingSmartAlbum: SmartAlbum?
    /// Rename… from the smart album tile's menu (FS-06.08 §3c D5).
    @State private var renamingSmartAlbum: SmartAlbum?
    @State private var smartAlbumName = ""
    @State private var smartAlbumActionError: String?
    /// The alert's title for `smartAlbumActionError`; nil = *Couldn’t Change Smart Album*.
    @State private var smartAlbumActionErrorTitle: String?
    /// A rename refused for its name: OK reopens Rename on this album with
    /// the text as typed (`smartAlbumName` is left alone).
    @State private var smartAlbumToRenameAgain: SmartAlbum?
    /// A smart album shown in Photos, waiting for the delete to be confirmed
    /// (FS-06.12 AC-9). Others delete at once, as before.
    @State private var deletingKeptSmartAlbum: SmartAlbum?
    @State private var namingRequest: NamingRequest?
    @State private var enteredName = ""
    @State private var deletionRequest: DeletionRequest?
    /// ShotDex's own albums (FS-19.05 §6): photos from any source, first in
    /// My Albums.
    @State private var shotDexAlbums: [ShotDexAlbumStore.Album] = []
    /// Whether `shotDexAlbums` has been read once — until then an empty
    /// list says nothing, and the No Albums state must not flash.
    @State private var hasReadShotDexAlbums = false

    /// A pending "type a name" alert — creating an album or renaming one.
    /// One piece of state for both, because they differ only in the title and
    /// what happens on confirm.
    struct NamingRequest: Identifiable {
        enum Kind {
            case newAlbum
            case renameAlbum(AlbumItem)
            case renameShotDexAlbum(ShotDexAlbumStore.Album)
        }

        let id = UUID()
        let kind: Kind

        var title: String {
            switch kind {
            case .newAlbum: String(localized: "New Album")
            case .renameAlbum, .renameShotDexAlbum: String(localized: "Rename Album")
            }
        }

        var confirmTitle: String {
            switch kind {
            case .newAlbum: String(localized: "Create")
            case .renameAlbum, .renameShotDexAlbum: String(localized: "Rename")
            }
        }

        var currentName: String {
            switch kind {
            case .newAlbum: ""
            case .renameAlbum(let album): album.title
            case .renameShotDexAlbum(let album): album.name
            }
        }
    }

    /// A pending delete, confirmed before it happens. Deleting an album never
    /// deletes photos — the message says so, because that is the one thing a
    /// user needs to be sure of here.
    struct DeletionRequest: Identifiable {
        enum Target {
            case album(AlbumItem)
            case shotDexAlbum(ShotDexAlbumStore.Album)
        }

        let id = UUID()
        let target: Target

        var title: String {
            switch target {
            case .album(let album): String(localized: "Delete “\(album.title)”?")
            case .shotDexAlbum(let album): String(localized: "Delete “\(album.name)”?")
            }
        }

        var message: String {
            switch target {
            case .album, .shotDexAlbum:
                String(localized: "The photos stay in your library.")
            }
        }
    }

    var body: some View {
        pageContent
        // The asset token and the collection token, not `libraryChangeToken`.
        // `libraryChangeToken` also fires on content-only notifications —
        // PhotoKit caching a rendition, a favorite toggled — about once a
        // second while iCloud streams during an index run, and rebuilding
        // this whole snapshot that often is what made the tab flicker. The
        // two narrow tokens cover what this tab actually draws: the asset one
        // for covers and membership, the collection one for an album being
        // created, renamed or deleted, which moves no asset and so used to
        // leave a just-made album invisible until the next launch.
        .task(id: photoLibrary.collectionsTabTokens) {
            guard photoLibrary.authorizationState.canReadLibrary else { return }
            if model.dependencies == nil { model.dependencies = dependencies }
            model.load(forChangeTokens: photoLibrary.collectionsTabTokens)
        }
        .collectionsDestinations(model: model, isLibraryIndexing: isLibraryIndexing)
        // A smart album created, edited, renamed, duplicated or deleted from
        // any screen — its tile follows (FS-06.08 §3c A1). Only the table of
        // albums: tile counts move with the asset token above.
        // SwiftUI ends this task while a pushed screen covers Collections, so
        // a delete or rename made on the album's own screen is never
        // signalled here: each return reads the rows first, and a deleted
        // album's tile is gone before Back finishes, not after the next
        // full reload (row 7c, 2026-11-23).
        .task { await followSmartAlbumRows() }
        .task { await followShotDexAlbums() }
        .alert(
            String(localized: "Rename Smart Album", comment: "Alert title"),
            isPresented: Binding(get: { renamingSmartAlbum != nil }, set: { if !$0 { renamingSmartAlbum = nil } }),
            presenting: renamingSmartAlbum
        ) { album in
            TextField(String(localized: "Name", comment: "Rename smart album field"), text: $smartAlbumName)
            Button("Cancel", role: .cancel) {}
            Button(String(localized: "Rename", comment: "Rename smart album: confirm")) {
                do {
                    try dependencies.smartAlbumStore.rename(id: album.id, to: smartAlbumName)
                    dependencies.photosAlbumSync.setNeedsSync()
                } catch {
                    let alert = SmartAlbumStore.failureAlert(for: error, fallbackTitle: couldNotChangeSmartAlbum)
                    smartAlbumActionErrorTitle = alert.title
                    smartAlbumActionError = alert.message
                    if error is SmartAlbumStore.NameError { smartAlbumToRenameAgain = album }
                }
            }
            .disabled(smartAlbumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert(
            smartAlbumActionErrorTitle ?? couldNotChangeSmartAlbum,
            isPresented: Binding(get: { smartAlbumActionError != nil },
                                 set: { if !$0 { smartAlbumActionError = nil; smartAlbumActionErrorTitle = nil } })
        ) {
            Button("OK", role: .cancel) {
                if let album = smartAlbumToRenameAgain {
                    smartAlbumToRenameAgain = nil
                    renamingSmartAlbum = album
                }
            }
        } message: {
            Text(smartAlbumActionError ?? "")
        }
        .task {
            dependencies.fileServerCatalog.reload()
            dependencies.serverShortcuts.reload()
            dependencies.sources.refresh()
        }
        .alert("Rename", isPresented: Binding(get: { renamingShortcut != nil }, set: { if !$0 { renamingShortcut = nil } }), presenting: renamingShortcut) { shortcut in
            TextField("Name", text: $shortcutName)
            Button("Rename") { dependencies.serverShortcuts.rename(shortcut.id, to: shortcutName) }
                .disabled(shortcutName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only the name in Collections changes. The folder on the server keeps its name.", comment: "Rename a Network tile")
        }
        .sheet(isPresented: $isCustomizePresented) {
            CustomizeCollectionsSheet(store: dependencies.collectionsLayout)
        }
        .formSheet(isPresented: $isCreatingSmartAlbum) {
            SmartAlbumEditorSheet(existing: nil, dependencies: dependencies) {
                model.load()
            }
        }
        .alert(
            namingRequest?.title ?? "",
            isPresented: Binding(
                get: { namingRequest != nil },
                set: { if !$0 { namingRequest = nil } }
            ),
            presenting: namingRequest
        ) { request in
            TextField("Name", text: $enteredName)
            Button("Cancel", role: .cancel) { namingRequest = nil }
            Button(request.confirmTitle) { apply(request) }
        }
        .onChange(of: namingRequest?.id) { _, _ in
            enteredName = namingRequest?.currentName ?? ""
        }
        .alert(
            deletionRequest?.title ?? "",
            isPresented: Binding(
                get: { deletionRequest != nil },
                set: { if !$0 { deletionRequest = nil } }
            ),
            presenting: deletionRequest
        ) { request in
            Button("Cancel", role: .cancel) { deletionRequest = nil }
            Button("Delete", role: .destructive) { confirmDelete(request) }
        } message: { request in
            Text(request.message)
        }
        .alert(
            deletingKeptSmartAlbum.map { "Delete “\($0.name)”?" } ?? "",
            isPresented: Binding(
                get: { deletingKeptSmartAlbum != nil },
                set: { if !$0 { deletingKeptSmartAlbum = nil } }
            ),
            presenting: deletingKeptSmartAlbum
        ) { album in
            Button("Cancel", role: .cancel) { deletingKeptSmartAlbum = nil }
            Button("Delete", role: .destructive) { model.deleteSmartAlbum(id: album.id) }
        } message: { album in
            Text("This deletes the smart album. The album “\(album.name)” stays in the Photos app, but it no longer updates.")
        }
        .formSheet(item: $editingSmartAlbum) { album in
            SmartAlbumEditorSheet(existing: album, dependencies: dependencies) {
                model.load()
            }
        }
    }

    /// Keeps the smart album tiles on the `smart_albums` table (see the
    /// `.task` that calls this).
    private func followSmartAlbumRows() async {
        if model.dependencies == nil { model.dependencies = dependencies }
        // Before the first load lands there is nothing to line up, and the
        // token task has already started that load.
        if model.hasLoadedOnce, await model.syncSmartAlbumRows() { model.load() }
        for await _ in DatabaseChangeSignal.changes(in: dependencies.database, tables: ["smart_albums"]) {
            guard !Task.isCancelled else { return }
            await model.syncSmartAlbumRows()
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            model.load()
        }
    }

    /// Keeps the ShotDex album tiles on their tables: an album made or
    /// filled from Add to Collection on any screen shows here.
    private func followShotDexAlbums() async {
        let store = ShotDexAlbumStore(database: dependencies.database)
        do {
            shotDexAlbums = try store.albums()
            // Only a read that worked says the list is really empty.
            hasReadShotDexAlbums = true
        } catch {
            shotDexAlbums = []
        }
        for await _ in DatabaseChangeSignal.changes(in: dependencies.database,
                                                    tables: ["shotdex_albums", "shotdex_album_members", "photo_copies"]) {
            guard !Task.isCancelled else { return }
            shotDexAlbums = (try? store.albums()) ?? []
        }
    }

    /// One section of the tab, drawn only when it has something in it.
    ///
    /// An empty section is worse than a missing one: it takes a screenful of
    /// scrolling to pass and says nothing. The exception is Utilities, which is
    /// the tools and is always there.
    @ViewBuilder
    private func sectionView(_ section: CollectionsSection) -> some View {
        switch section {
        case .pinned:
            if !pinnedAlbums.isEmpty || !pinnedSmartAlbums.isEmpty
                || !pinnedUtilities.isEmpty {
                pinnedSection()
            }
        case .subjects:
            if !isSearching, !subjectTokens.isEmpty { subjectsSection() }
        case .smartAlbums:
            let query = shown(model.smartQueryAlbums, title: \.album.name)
            let system = shown(model.smartAlbums, title: \.title)
            if !(query.isEmpty && system.isEmpty) {
                smartAlbumsSection(query: query, system: system)
            }
        case .mediaTypes:
            let mediaTypes = shown(model.mediaTypeAlbums, title: \.title)
            if !mediaTypes.isEmpty { mediaTypesSection(mediaTypes) }
        case .myAlbums:
            let albums = myAlbums, own = myShotDexAlbums
            if !albums.isEmpty || !own.isEmpty {
                albumTokenSection(title: "My Albums", albums: albums, shotDexAlbums: own)
            }
        case .sharedAlbums:
            let shared = shown(model.sharedAlbums, title: \.title)
            if !shared.isEmpty {
                albumTokenSection(title: "Shared Albums", albums: shared)
            }
        case .network:
            // Server folders are not albums: out of the way of a search.
            if !isSearching, !dependencies.serverShortcuts.shortcuts.isEmpty { networkSection() }
        }
    }

    /// Network (FS-17.04): folders on a server kept as tiles. They look like
    /// albums so they sit in the same row, with a server glyph so they are
    /// not mistaken for one; opening one is the server browser, whose menu
    /// is the Files one — never album Edit or Compress on server files.
    private func networkSection() -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            SectionHeader(Text("Network"), count: dependencies.serverShortcuts.shortcuts.count)
                .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: tileSpacing) {
                    ForEach(dependencies.serverShortcuts.shortcuts) { shortcut in
                        NavigationLink(value: ServerShortcutRoute(id: shortcut.id)) {
                            NetworkShortcutTile(
                                shortcut: shortcut,
                                connectionName: dependencies.fileServerCatalog.servers.first { $0.id == shortcut.serverId }?.name ?? ""
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                renamingShortcut = shortcut
                                shortcutName = shortcut.name
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button {
                                dependencies.serverShortcuts.remove(shortcut.id)
                            } label: {
                                Label("Remove from Collections", systemImage: "folder.badge.minus")
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
            .scrollClipDisabled()
        }
    }

    /// The top row: On This Day, full width, and nothing beside it.
    ///
    /// With nothing from previous years it is one line, and not a link
    /// (DUO_LOOP 8b): a 180–260pt grey card that opened an empty page was
    /// the first thing on the tab. Before the first load the count is also
    /// zero, so the card keeps its place until the snapshot arrives.
    @ViewBuilder
    private var heroRow: some View {
        if model.onThisDayCount == 0, model.hasLoadedOnThisDay {
            OnThisDayEmptyRow()
                .padding(.horizontal)
        } else {
            // In the iPad frame it opens as the On This Day row (22c4).
            PageItemLink(value: OnThisDayDestination()) {
                OnThisDayCard(
                    count: model.onThisDayCount,
                    photos: model.onThisDayPhotos,
                    seed: model.onThisDaySeed
                )
            }
            .buttonStyle(.plain)
            .frame(height: heroHeight)
            .padding(.horizontal)
        }
    }

    private var albumGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xxl) {
                if photoLibrary.authorizationState == .limited {
                    LimitedAccessBanner {
                        photoLibrary.presentLimitedLibraryPicker()
                    }
                    .padding(.top, 4)
                }

                if !isSearching { heroRow }

                ForEach(dependencies.collectionsLayout.visibleOrder) { section in
                    sectionView(section)
                }

                if isSearching, !hasSearchResults {
                    ContentUnavailableView.search(text: trimmedSearch)
                        .padding(.top, AppTheme.Spacing.xxl)
                } else if !isSearching, isPageEmpty {
                    // A library with no albums left the page blank under
                    // On This Day, with nothing saying what goes here or
                    // where to start.
                    ThemeEmptyState {
                        Label(String(localized: "No Albums", comment: "Collections: empty state title when the library has no albums"),
                              systemImage: "rectangle.stack")
                    } description: {
                        Text(String(localized: "Albums and smart albums you make appear here. Tap + to make one.",
                                    comment: "Collections: empty state description; + is the New button in the bar"))
                    }
                    .padding(.top, AppTheme.Spacing.xxl)
                }

                // Last, under Utilities: where the photos live is set up
                // once and checked now and then, not browsed every visit.
                // Only once there is more than the Photos library: a
                // Photos-only library reads as it always has.
                if !isSearching, dependencies.sources.rows.count > 1 {
                    SourcesGroup()
                }

                if #unavailable(iOS 26.0) {
                    Color.clear.frame(height: 90)
                }
            }
            // The last section is Sources (or Utilities), and the scroll view's bottom
            // inset stops exactly at the floating tab bar — so its tokens sat
            // right against it. Two section gaps of air below the last row;
            // one was still read as touching.
            .padding(.bottom, AppTheme.Spacing.xxl * 2)
        }
        .background(theme.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
    }

    /// Every pinned album still present in the library, in pin order. Pins
    /// that no longer resolve are dropped rather than shown as errors — an
    /// album can be deleted from Photos while a pin still names it.
    private var pinnedAlbums: [AlbumItem] {
        let all = model.albums
        return shown(dependencies.collectionPins.pinned.compactMap { target in
            guard case .album(let id) = target else { return nil }
            return all.first { $0.id == id }
        }, title: \.title)
    }

    private var pinnedSmartAlbums: [SmartAlbumTokenItem] {
        shown(dependencies.collectionPins.pinned.compactMap { target in
            guard case .smartAlbum(let id) = target else { return nil }
            return model.smartQueryAlbums.first { $0.album.id == id }
        }, title: \.album.name)
    }

    private var pinnedUtilities: [CollectionPinStore.Target] {
        // A pinned tool is not an album: out of the way of a search.
        guard !isSearching else { return [] }
        return dependencies.collectionPins.pinned.filter { target in
            switch target {
            case .duplicates: true
            default: false
            }
        }
    }

    // MARK: iPad frame header (row 22c8, board `IP_Collections`)

    /// The page and its bar; the rest of `body` is tasks and alerts.
    private var pageContent: some View {
        Group {
            if photoLibrary.authorizationState.canReadLibrary
                || dependencies.sources.rows.contains(where: { $0.text.kind != .photos }) {
                albumGrid
            } else {
                ThemeEmptyState {
                    Label("No Access to Photos", systemImage: "photo.badge.exclamationmark")
                } description: {
                    Text("Allow photo access in the Library tab to browse albums.")
                }
            }
        }
        // The same large title as Utilities and Search. Without it the tab
        // was the only one with an empty bar, and on the Duo's inner display
        // its first card started at y 24, inside the ~66pt corner curve.
        .navigationTitle(String(localized: "Collections", comment: "Title of the Collections tab"))
        .modifier(ShellPageTitle(subtitle: frameCountLine))
        .toolbar { pageToolbar }
    }


    @ToolbarContentBuilder
    private var pageToolbar: some ToolbarContent {
        // Not in the iPad frame: the gear is the sidebar's, and an empty
        // leading item took the place of Show Sidebar (row 22c4).
        if !isInShellFrame {
            ToolbarItem(placement: .topBarLeading) {
                SettingsButton()
            }
        }
        if isInShellFrame {
            // Board `IP_Collections` (row 22c8): Sort By, Search Albums,
            // then `+ ▾` as the page's one accent action.
            ToolbarItem(placement: .topBarTrailing) {
                frameSortMenu
            }
            // A field of the page's own, not `.searchable`: the system puts
            // its field last, after `+ ▾`, and widens it on focus, pushing
            // Sort By and `+ ▾` along (row 22c8 R1, measured).
            ToolbarItem(placement: .topBarTrailing) {
                AlbumsSearchField(text: $albumSearch)
            }
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .topBarTrailing) {
                    newMenu
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    newMenu
                }
            }
        } else {
            // Separate item so the "+" gets its own Liquid Glass circle on
            // iOS 26 instead of sharing the settings button's capsule.
            ToolbarItem(placement: .topBarTrailing) {
                newMenu
            }
        }
    }


    /// The words in Search Albums, trimmed; empty on the phone.
    private var trimmedSearch: String {
        isInShellFrame ? albumSearch.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    private var isSearching: Bool { !trimmedSearch.isEmpty }

    /// The items whose name holds every word of the search; all of them
    /// otherwise.
    private func shown<Item>(_ items: [Item], title: (Item) -> String) -> [Item] {
        guard isSearching else { return items }
        let query = trimmedSearch
        return items.filter { AlbumsPageSearch.matches(title($0), query: query) }
    }

    /// My Albums' Photos albums: searched, and in the frame in Sort By's order.
    private var myAlbums: [AlbumItem] {
        let albums = shown(model.userAlbums, title: \.title)
        return isInShellFrame ? pageSort.sorted(albums, name: \.title, count: \.count) : albums
    }

    /// My Albums' ShotDex albums, which lead the row, the same way.
    private var myShotDexAlbums: [ShotDexAlbumStore.Album] {
        let albums = shown(shotDexAlbums, title: \.name)
        return isInShellFrame ? pageSort.sorted(albums, name: \.name, count: \.count) : albums
    }

    /// Nothing at all under On This Day: no album of any kind, no pinned
    /// tool, no People or Pets, no network shortcut, no Sources group, no
    /// hidden section — and every one of those has been read at least once.
    private var isPageEmpty: Bool {
        model.hasLoadedOnce && hasReadShotDexAlbums
            && !hasSearchResults && pinnedUtilities.isEmpty
            && subjectTokens.isEmpty
            && dependencies.serverShortcuts.shortcuts.isEmpty
            // Rows are empty until the first read; Photos alone is one row.
            && dependencies.sources.rows.count == 1
            // A section the user hid may hold albums: "No Albums" would
            // then be false. The page stays as they arranged it.
            && dependencies.collectionsLayout.hidden.isEmpty
    }

    /// Whether a search left anything on the page.
    private var hasSearchResults: Bool {
        !pinnedAlbums.isEmpty || !pinnedSmartAlbums.isEmpty
            || !myAlbums.isEmpty || !myShotDexAlbums.isEmpty
            || !shown(model.smartQueryAlbums, title: \.album.name).isEmpty
            || !shown(model.smartAlbums, title: \.title).isEmpty
            || !shown(model.sharedAlbums, title: \.title).isEmpty
            || !shown(model.mediaTypeAlbums, title: \.title).isEmpty
    }

    /// `38 albums · 7 smart albums` under the title: the tiles My Albums and
    /// Smart Albums hold. Nothing until the first load lands, so the line
    /// does not count up from zero.
    private var frameCountLine: String {
        guard isInShellFrame, model.hasLoadedOnce else { return "" }
        return AlbumsPageCountLine.text(
            // The rows under the sidebar's Albums ›, which counts the same.
            albums: model.albums.filter(\.isSidebarRow).count + shotDexAlbums.count,
            smartAlbums: model.smartQueryAlbums.count + model.smartAlbums.count
        )
    }

    private var sortMyAlbums: String {
        String(localized: "Sort My Albums", comment: "iPad Collections: Sort By menu heading and pointer help — it orders My Albums only")
    }

    /// Sort By: the current order's name in a capsule, the three orders inside.
    private var frameSortMenu: some View {
        Menu {
            Picker(selection: $pageSort) {
                ForEach(AlbumsPageSort.allCases) { order in
                    Text(order.title).tag(order)
                }
            } label: {
                // It orders My Albums only, which the menu says (R1).
                Text(sortMyAlbums)
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: AppTheme.Spacing.sm) {
                Image(systemName: "line.3.horizontal.decrease")
                Text(pageSort.title)
                MenuChevron()
            }
            // 185 wide with Custom Order, as the board draws it.
            .padding(.horizontal, AppTheme.Spacing.xs)
        }
        .tint(.primary)
        .accessibilityLabel(Text("Sort By"))
        .accessibilityValue(Text(pageSort.title))
        // The other sections keep their own order, as on the Mac.
        .help(sortMyAlbums)
    }

    /// New Album, New Smart Album, Customize. A plain `+` on the phone; in the
    /// frame the page's one accent action, `+ ▾` (board `IP_Collections`).
    @ViewBuilder
    private var newMenu: some View {
        let menu = Menu {
            Button {
                namingRequest = NamingRequest(kind: .newAlbum)
            } label: {
                Label("New Album", systemImage: "plus.rectangle.on.rectangle")
            }
            Button {
                isCreatingSmartAlbum = true
            } label: {
                Label("New Smart Album", systemImage: "line.3.horizontal.decrease.circle")
            }
            Divider()
            Button {
                isCustomizePresented = true
            } label: {
                Label("Customize", systemImage: "slider.horizontal.3")
            }
        } label: {
            if isInShellFrame {
                HStack(spacing: AppTheme.Spacing.xs) {
                    Image(systemName: "plus")
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                }
                .fontWeight(.semibold)
                .foregroundStyle(theme.onAccentFill)
                // The board's 64×44 accent pill, drawn here: a prominent
                // glass style left a menu's label blank (white on white,
                // row 22c8 measured), so the bar's own glass is turned off
                // for this item (`pageToolbar`).
                .frame(width: 64, height: AppTheme.Size.minTouch)
                .background(theme.accentFill, in: Capsule())
                .contentShape(Capsule())
                .contentShape(.hoverEffect, Capsule())
                .hoverEffect(.highlight)
            } else {
                Image(systemName: "plus")
            }
        }
        // No tabs in the frame: its label does not say "this tab".
        .accessibilityLabel(isInShellFrame
            ? String(localized: "New album, new smart album, or customize", comment: "iPad Collections: VoiceOver label of the + ▾ menu (New Album, New Smart Album, Customize)")
            : String(localized: "New album or smart album, or customize this tab"))
        if isInShellFrame {
            menu.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        } else {
            menu.tint(.primary)
        }
    }

    /// The recent-activity collections that actually have something in them.
    /// An empty "Recently Viewed" is worse than none: it invites a tap that
    /// leads nowhere.

    /// People and Pets, shown only once the opt-in scan has found some. An
    /// empty People row would read as "you have no photos of anyone" when it
    /// really means "nothing has looked yet", so the invitation to scan lives
    /// in Settings instead.
    private var subjectTokens: [(title: String, subtitle: String, symbol: String, ids: [String])] {
        var result: [(String, String, String, [String])] = []
        let people = model.peopleAssetIds
        if !people.isEmpty {
            result.append((
                String(localized: "People"),
                Self.photoCountLabel(people.count),
                "person.crop.square",
                people
            ))
        }
        let pets = model.petAssetIds
        if !pets.isEmpty {
            result.append((
                String(localized: "Pets"),
                Self.photoCountLabel(pets.count),
                "pawprint",
                pets
            ))
        }
        return result
    }

    private static func photoCountLabel(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 photo")
            : String(localized: "\(count) photos")
    }

    @ViewBuilder
    private func pinButton(_ target: CollectionPinStore.Target) -> some View {
        let isPinned = dependencies.collectionPins.isPinned(target)
        Button {
            dependencies.collectionPins.toggle(target)
        } label: {
            Label(
                isPinned ? "Unpin" : "Pin to Top",
                systemImage: isPinned ? "pin.slash" : "pin"
            )
        }
    }

    private func apply(_ request: NamingRequest) {
        let name = enteredName.trimmingCharacters(in: .whitespacesAndNewlines)
        namingRequest = nil
        guard !name.isEmpty else { return }
        switch request.kind {
        case .newAlbum:
            // A library with a source besides Photos gets a ShotDex album,
            // which can hold every photo; Photos only keeps Photos albums.
            let store = ShotDexAlbumStore(database: dependencies.database)
            if (try? store.newAlbumKind()) == .shotDex {
                do { try store.create(name: name) } catch { showShotDexAlbumError(error) }
            } else {
                model.createAlbum(named: name)
            }
        case .renameAlbum(let album): model.rename(album, to: name)
        case .renameShotDexAlbum(let album):
            do { try ShotDexAlbumStore(database: dependencies.database).rename(album.id, to: name) } catch { showShotDexAlbumError(error) }
        }
    }

    private func confirmDelete(_ request: DeletionRequest) {
        deletionRequest = nil
        switch request.target {
        case .album(let album): model.delete(album)
        case .shotDexAlbum(let album):
            do { try ShotDexAlbumStore(database: dependencies.database).delete(album.id) } catch { showShotDexAlbumError(error) }
        }
    }

    /// A ShotDex album write failed: said in the screen's error alert, not
    /// dropped (row 24e review).
    private func showShotDexAlbumError(_ error: Error) {
        smartAlbumActionErrorTitle = String(localized: "Couldn't Change Album", comment: "ShotDex album: a rename, delete or remove failed")
        smartAlbumActionError = error.localizedDescription
    }

    /// Optional header + horizontal-scrolling grid of uniform album tokens
    /// (cover thumbnail + name + count). Fills up to 3 rows column-major
    /// before scrolling right, like the iOS Photos pinned-collections grid.
    /// Used for smart albums (no header), "My Albums", and "Shared Albums".
    private func albumTokenSection(title: String?, albums: [AlbumItem],
                                   shotDexAlbums: [ShotDexAlbumStore.Album] = []) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            if let title {
                SectionHeader(Text(title), count: albums.count + shotDexAlbums.count)
                    .padding(.horizontal)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: tileSpacing) {
                    // ShotDex albums first (FS-19.05 §6): the ones that can
                    // take a photo from any source.
                    ForEach(shotDexAlbums) { album in
                        PageItemLink(value: ShotDexAlbumDestination(id: album.id)) {
                            ShotDexAlbumToken(album: album)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                namingRequest = NamingRequest(kind: .renameShotDexAlbum(album))
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                deletionRequest = DeletionRequest(target: .shotDexAlbum(album))
                            } label: {
                                Label("Delete Album", systemImage: "trash")
                            }
                        }
                    }
                    ForEach(albums) { album in
                        PageItemLink(value: album.id, row: album.sidebarRow) {
                            AlbumToken(album: album)
                        }
                        .buttonStyle(.plain)
                        .albumDropTarget(
                            collection: album.assetCollection,
                            photoLibrary: photoLibrary,
                            onAdded: { model.load() }
                        )
                        .contextMenu {
                            // System albums (Recents, Videos, …) reject both,
                            // so the menu is only offered on the user's own.
                            pinButton(.album(album.id))
                            if album.group == .user {
                                Button {
                                    namingRequest = NamingRequest(kind: .renameAlbum(album))
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    deletionRequest = DeletionRequest(target: .album(album))
                                } label: {
                                    Label("Delete Album", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
            .scrollClipDisabled()
        }
    }

    /// "Smart Albums" section: user-created smart albums (saved filters) first,
    /// then the Apple system smart albums, in one token grid under a shared
    /// header. User tokens push a `SmartAlbumDetailScreen` (staying in this tab)
    /// and offer Edit / Delete via context menu; system tokens push the normal
    /// `AlbumDetailScreen`.
    private func smartAlbumsSection(query: [SmartAlbumTokenItem], system: [AlbumItem]) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            SectionHeader(Text("Smart Albums"), count: query.count + system.count)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: tileSpacing) {
                    ForEach(query) { item in
                        PageItemLink(value: SmartAlbumDestination(id: item.album.id)) {
                            SmartAlbumToken(item: item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            pinButton(.smartAlbum(item.album.id))
                            Button {
                                editingSmartAlbum = item.album
                            } label: {
                                Label("Edit", systemImage: "slider.horizontal.3")
                            }
                            Button {
                                smartAlbumName = item.album.name
                                renamingSmartAlbum = item.album
                            } label: {
                                Label(String(localized: "Rename…", comment: "Smart album tile menu"), systemImage: "pencil")
                            }
                            Button {
                                do {
                                    try dependencies.smartAlbumStore.duplicate(id: item.album.id)
                                    dependencies.photosAlbumSync.setNeedsSync()
                                } catch {
                                    smartAlbumActionError = error.localizedDescription
                                }
                            } label: {
                                Label(String(localized: "Duplicate", comment: "Smart album tile menu"), systemImage: "plus.square.on.square")
                            }
                            Button(role: .destructive) {
                                let album = item.album
                                let links = SmartAlbumPhotosAlbumStore(database: dependencies.database)
                                Task {
                                    let link = await Task.detached { try? links.link(album.id) }.value
                                    // Any album ShotDex made in Photos, kept or not: say it stays.
                                    if link?.collectionLocalId != nil {
                                        deletingKeptSmartAlbum = album
                                    } else {
                                        model.deleteSmartAlbum(id: album.id)
                                    }
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }

                    ForEach(system) { album in
                        NavigationLink(value: album.id) {
                            AlbumToken(album: album)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .scrollClipDisabled()
        }
    }
}

/// The two list sections: Media Types and Utilities.
///
/// Both are **cards one line of text tall**, packed up to three rows deep and
/// scrolled sideways — the same shape the album sections use, minus the cover
/// well. Media Types sits directly above Utilities.
///
/// One line rather than the old two-line 60pt token because these entries
/// have nothing to show but their name and their count, and no cover worth
/// recognising: "Panoramas" is a word, not a picture. Three rows rather than
/// one because a word-sized card is small, and stacking them is how Photos
/// fills a heading's band without making the band tall.
extension AlbumsScreen {
    /// Capture formats — Videos, Selfies, Live Photos, Portrait, RAW and the
    /// rest. Above Utilities because these are still *photos*; Utilities is
    /// the tools.
    fileprivate func mediaTypesSection(_ albums: [AlbumItem]) -> some View {
        listSection("Media Types", entryCount: albums.count) {
            ForEach(albums) { album in
                NavigationLink(value: album.id) {
                    CollectionListRow(
                        title: album.title,
                        systemImage: album.symbolName ?? "photo.on.rectangle",
                        spokenDetail: String(
                            localized: "\(album.count) photos",
                            comment: "VoiceOver detail on a Media Types row: how many photos it holds"
                        )
                    )
                }
                .buttonStyle(.plain)
                .contextMenu { pinButton(.album(album.id)) }
            }
        }
    }

    /// Title, then the rows. One shape for both sections so they cannot drift
    /// apart.
    ///
    /// Up to three rows of cards, then sideways — the same band the album
    /// sections use. Not a full-width stack: a card the full width of a 13"
    /// iPad puts the count 800pt from the name it belongs to, and a list that
    /// long pushes everything under it off the screen.
    private func listSection(
        _ title: LocalizedStringKey,
        entryCount: Int,
        @ViewBuilder rows: () -> some View
    ) -> some View {
        let rowCount = listRowCount(entryCount)
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            SectionHeader(Text(title), count: entryCount)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(
                    rows: Array(
                        repeating: GridItem(.fixed(rowHeight), spacing: AppTheme.Spacing.sm),
                        count: rowCount
                    ),
                    spacing: AppTheme.Spacing.sm
                ) {
                    rows()
                }
                .padding(.horizontal)
            }
            .scrollClipDisabled()
        }
    }

    /// How many rows the band stacks before it starts scrolling sideways.
    ///
    /// Driven by how many cards are actually *visible* — about two at 190pt
    /// on a phone, about four at 240pt on a 13" iPad — so the band fills the
    /// rows it has before hiding anything. Measured the other way round
    /// first: five utilities packed three-per-row put Videos off the right
    /// edge with no peek to say it was there, on the very build that added
    /// it. Capped at three, because a fourth row of word-sized cards is
    /// taller than the section it belongs to.
    private func listRowCount(_ count: Int) -> Int {
        let visibleColumns = horizontalSizeClass == .regular ? 4 : 2
        return max(1, min(3, (count + visibleColumns - 1) / visibleColumns))
    }

}

/// One full-width row in Media Types or Utilities: a small leading glyph, the
/// name, what there is of it, and a chevron.
///
/// Deliberately not `AlbumToken`'s 44pt cover well — at one row per line the
/// glyph is an identifier, not a picture, and a 44pt tinted square beside a
/// single line of text reads as a thumbnail that failed to load.
struct CollectionListRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let systemImage: String
    /// Said out loud but never drawn. Counts left this tab: a number beside
    /// every name is noise on a screen whose job is "which one is this", and
    /// the destination states it anyway. VoiceOver keeps it, because there
    /// the count costs nothing and answers "is this worth opening".
    var spokenDetail: String?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    // Scaled against `.subheadline`, the card's own title style — not
    // `.body`. `.body` keeps growing into the accessibility sizes after
    // `.subheadline` and `.caption` have capped, so a `.body` box around
    // `.subheadline` text ends up mostly empty at AX sizes.
    @ScaledMetric(relativeTo: .subheadline) private var glyphWidth: CGFloat = 24
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight = CollectionListRowMetrics.height
    @ScaledMetric(relativeTo: .subheadline) private var typeScale = 1.0

    private var width: CGFloat {
        CollectionListRowMetrics.width(isRegularWidth: horizontalSizeClass == .regular) * typeScale
    }

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Image(systemName: systemImage)
                .font(.body)
                // Not accent: `DESIGN.md` §10.6 keeps accent for active and
                // selected state, and a row's identifying glyph is neither.
                .foregroundStyle(.secondary)
                .frame(width: glyphWidth)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                // A width chosen from the longest *English* name cannot hold
                // every translation of it — German's "Bildschirmaufnahmen"
                // is half again as long. Shrink before truncating: a name
                // one point smaller still reads, half a name does not.
                .minimumScaleFactor(0.85)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(width: width, height: rowHeight, alignment: .leading)
        .panelBox()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenDetail.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(.isButton)
    }
}

enum CollectionListRowMetrics {
    /// One line of text with room to breathe, and past the 44pt minimum
    /// target on its own.
    static let height: CGFloat = 52
    /// Card width, set from the longest name the band can actually carry.
    ///
    /// The card spends 64pt on chrome — 12pt of padding each side, a 24pt
    /// glyph, and the `HStack`'s 8pt on both sides of the name — so the name
    /// gets `width - 64`. Measured at `.subheadline` semibold, the longest
    /// names this tab draws are "Screen Recordings" at **135pt** and
    /// "Unable to Upload" at 123; at 190 the name had 126 and the first of
    /// those lost its last letters. 215 gives it 151 — the measured worst
    /// case plus room for a longer translation of a shorter word.
    ///
    /// Wider again on a regular-width window for the same reason the cover
    /// tiles are bigger there: the band is horizontal, so width is what a
    /// wide screen has to give.
    static let compactWidth: CGFloat = 215
    static let regularWidth: CGFloat = 270

    static func width(isRegularWidth: Bool) -> CGFloat {
        isRegularWidth ? regularWidth : compactWidth
    }
}

extension AlbumsScreen {

    fileprivate func subjectsSection() -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            SectionHeader(Text("People and Pets"), count: subjectTokens.count)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: tileSpacing) {
                    ForEach(subjectTokens, id: \.title) { token in
                        NavigationLink {
                            PhotoListScreen(
                                title: token.title,
                                subtitle: token.subtitle,
                                assetIds: token.ids
                            )
                        } label: {
                            UtilityToken(
                                title: token.title,
                                subtitle: token.subtitle,
                                systemImage: token.symbol
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .scrollClipDisabled()
        }
    }

    /// Whatever the user pinned, in the order they pinned it, above everything
    /// the app decided to show.
    fileprivate func pinnedSection() -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            SectionHeader(
                Text("Pinned"),
                count: pinnedAlbums.count + pinnedSmartAlbums.count + pinnedUtilities.count
            )
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: tileSpacing) {
                    ForEach(pinnedAlbums) { album in
                        PageItemLink(value: album.id, row: album.sidebarRow) {
                            AlbumToken(album: album)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { pinButton(.album(album.id)) }
                    }
                    ForEach(pinnedSmartAlbums) { item in
                        PageItemLink(value: SmartAlbumDestination(id: item.album.id)) {
                            SmartAlbumToken(item: item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { pinButton(.smartAlbum(item.album.id)) }
                    }
                    ForEach(pinnedUtilities, id: \.self) { target in
                        pinnedUtilityLink(target)
                    }
                }
                .padding(.horizontal)
            }
            .scrollClipDisabled()
        }
    }

    @ViewBuilder
    fileprivate func pinnedUtilityLink(_ target: CollectionPinStore.Target) -> some View {
        switch target {
        case .duplicates:
            PageItemLink(value: DuplicatesDestination()) {
                DuplicatesToken()
            }
            .buttonStyle(.plain)
            .contextMenu { pinButton(.duplicates) }
        default:
            EmptyView()
        }
    }

}

/// Navigation value for a user-created smart album's detail screen. Distinct
/// type from `AlbumItem.ID` (also `String`) so it routes to
/// `SmartAlbumDetailScreen` rather than the existing `AlbumItem.ID` destination.
struct SmartAlbumDestination: Hashable {
    let id: String
}

/// One album as a cover tile: the album's first photo, its name and its count.
struct AlbumToken: View {
    @Environment(PhotoLibraryService.self) private var photoLibrary

    let album: AlbumItem

    @State private var cover: UIImage?
    @State private var needsScrim = false
    /// Assets warmed for this album's detail grid, so caching is cancelled
    /// again when the token scrolls away.
    @State private var prewarmedAssets: [PHAsset] = []
    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var coverSide: CGFloat {
        AlbumTileMetrics.side(isRegularWidth: horizontalSizeClass == .regular)
    }

    var body: some View {
        AlbumCoverTile(
            title: album.title,
            accessibilityLabel: String(
                localized: "\(album.title), \(album.count) photos",
                comment: "VoiceOver label for an album tile: its name and how many photos it holds"
            ),
            needsScrim: needsScrim
        ) {
            AlbumCoverWell(image: cover, systemImage: album.symbolName ?? "photo.on.rectangle")
        }
        .onAppear {
            loadCover()
            prewarmDetailGrid()
        }
        .onDisappear(perform: stopPrewarmingDetailGrid)
    }

    /// Warms the first screenful of this album's detail grid while its token is
    /// on screen. Opening an album costs 16ms of data and then 120 thumbnail
    /// renditions from cold — the renditions are the wait, and they can be paid
    /// for before the tap.
    private func prewarmDetailGrid() {
        guard prewarmedAssets.isEmpty else { return }
        let targetSize = GridThumbnailTarget.fullWidthThumbnailSize(columns: storedColumns)
        let count = GridThumbnailTarget.prewarmCount(columns: storedColumns)
        let album = album
        Task {
            let assets = await Task.detached(priority: .utility) {
                AlbumsModel.firstAssets(of: album, limit: count)
            }.value
            guard !Task.isCancelled, !assets.isEmpty else { return }
            prewarmedAssets = assets
            photoLibrary.startCachingThumbnails(for: assets, targetSize: targetSize)
        }
    }

    private func stopPrewarmingDetailGrid() {
        guard !prewarmedAssets.isEmpty else { return }
        photoLibrary.stopCachingThumbnails(
            for: prewarmedAssets,
            targetSize: GridThumbnailTarget.fullWidthThumbnailSize(columns: storedColumns)
        )
        prewarmedAssets = []
    }

    private func loadCover() {
        guard cover == nil, let asset = album.coverAsset else { return }
        // A 168pt tile at 3x wants 504px; the old 44pt thumbnail request
        // scaled up to this size is the blur a bigger cover would otherwise
        // buy us.
        let side = coverSide * ActiveDisplay.scale
        _ = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: side, height: side),
            allowNetwork: false
        ) { image in
            if let image {
                cover = image
                needsScrim = CoverTitleScrim.isNeeded(for: image)
            }
        }
    }
}

/// One ShotDex album as a cover tile (FS-19.05 §6, boards `PH_Collections`
/// …): the newest-added photo it shows, from Photos or from a file's cached
/// thumbnail, and the two-squares badge that tells it from a Photos album.
struct ShotDexAlbumToken: View {
    @Environment(\.theme) private var theme
    @Environment(PhotoLibraryService.self) private var photoLibrary

    let album: ShotDexAlbumStore.Album

    @State private var cover: UIImage?
    @State private var needsScrim = false

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var coverSide: CGFloat {
        AlbumTileMetrics.side(isRegularWidth: horizontalSizeClass == .regular)
    }

    var body: some View {
        AlbumCoverTile(
            title: album.name,
            accessibilityLabel: String(
                localized: "\(album.name), ShotDex album, \(album.count) photos",
                comment: "VoiceOver label for a ShotDex album tile: its name, its kind and how many photos it holds"
            ),
            needsScrim: needsScrim
        ) {
            AlbumCoverWell(image: cover, systemImage: AddToCollectionSheet.shotDexAlbumSymbol)
                .overlay(alignment: .topLeading) {
                    IconDisc(AddToCollectionSheet.shotDexAlbumSymbol, side: Self.badgeSide,
                             font: .caption.weight(.semibold), fill: theme.overlayPill)
                        .padding(AppTheme.Spacing.sm)
                }
        }
        .task(id: album.coverPhotoId) { await loadCover() }
    }

    /// The badge circle, as drawn on the boards.
    static let badgeSide: CGFloat = 24

    private func loadCover() async {
        guard let id = album.coverPhotoId else {
            cover = nil
            return
        }
        var asset = PhotoLibraryService.fetchAssets(ids: [id]).first
        let isPhotosCopy = asset == nil
        // In a folder and in Photos: the Photos copy, which has the edit.
        if isPhotosCopy { asset = await photoLibrary.photosCopyForTile(of: id) }
        guard !Task.isCancelled else { return }
        if let asset {
            let side = coverSide * ActiveDisplay.scale
            _ = photoLibrary.requestThumbnail(
                for: asset,
                targetSize: CGSize(width: side, height: side),
                allowNetwork: false
            ) { image in
                if let image = isPhotosCopy ? image.map({ photoLibrary.turned($0, of: id) }) : image {
                    cover = image
                    needsScrim = CoverTitleScrim.isNeeded(for: image)
                }
            }
            return
        }
        // A file or server photo: its cached thumbnail, read off the main actor.
        let index = photoLibrary.fileThumbnails
        let image = await Task.detached(priority: .utility) { index.image(for: id) }.value
        guard !Task.isCancelled, let image = image.map({ photoLibrary.turned($0, of: id) }) else { return }
        cover = image
        needsScrim = CoverTitleScrim.isNeeded(for: image)
    }
}

/// One user-created smart album as a cover tile: the first photo that matches
/// it, its name and its live match count.
struct SmartAlbumToken: View {
    @Environment(PhotoLibraryService.self) private var photoLibrary

    let item: SmartAlbumTokenItem

    @State private var cover: UIImage?
    @State private var needsScrim = false

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var coverSide: CGFloat {
        AlbumTileMetrics.side(isRegularWidth: horizontalSizeClass == .regular)
    }

    var body: some View {
        AlbumCoverTile(
            title: item.album.name,
            accessibilityLabel: String(
                localized: "\(item.album.name), \(item.count) photos",
                comment: "VoiceOver label for a smart album tile: its name and how many photos match it"
            ),
            needsScrim: needsScrim
        ) {
            AlbumCoverWell(image: cover, systemImage: "line.3.horizontal.decrease.circle")
        }
        .onAppear(perform: loadCover)
    }

    private func loadCover() {
        guard cover == nil, let asset = item.coverAsset else { return }
        let side = coverSide * ActiveDisplay.scale
        _ = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: side, height: side),
            allowNetwork: false
        ) { image in
            if let image {
                cover = image
                needsScrim = CoverTitleScrim.isNeeded(for: image)
            }
        }
    }
}

/// A tile for something that has no cover photo of its own — Duplicates,
/// Recently Viewed. Same tile, a glyph in the cover well.
struct UtilityToken: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        // The subtitle is no longer drawn, so it survives only where it
        // still helps: out loud.
        AlbumCoverTile(
            title: title,
            accessibilityLabel: "\(title), \(subtitle)"
        ) {
            AlbumCoverWell(image: nil, systemImage: systemImage)
        }
    }
}

/// The Duplicates tile, whose second line is what the last scan could free
/// (FS-06.06 §7.1) — or the group count when nothing is to free.
struct DuplicatesToken: View {
    @AppStorage(SettingsKeys.duplicateGroupCount) private var groupCount: Int?
    @AppStorage(SettingsKeys.duplicateFreeBytes) private var freeBytes: Int?

    var body: some View {
        UtilityToken(title: String(localized: "Duplicates"), subtitle: subtitle, systemImage: "square.on.square")
    }

    private var subtitle: String {
        guard let groupCount else {
            return String(
                localized: "Scan library",
                comment: "Duplicates tile subtitle before the first scan"
            )
        }
        if let freeBytes, freeBytes > 0 {
            let size = ByteCountFormatter.string(fromByteCount: Int64(freeBytes), countStyle: .file)
            return String(localized: "~\(size) to free",
                          comment: "Detail on the Duplicates row in Collections: space keeping one per group would free")
        }
        return String(
            localized: "\(groupCount) groups",
            comment: "Detail on the Duplicates row in Collections: how many duplicate groups the last scan found"
        )
    }
}

/// Full-width hero card for the "On This Day" smart album: a collage of the
/// day's photos from earlier years (FS-06.07 §2b) with a gradient scrim,
/// today's date and the match count over the lead tile.
struct OnThisDayCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.appAccent) private var accent
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let count: Int
    /// Lead first; the layout takes as many as the width holds.
    let photos: [PHAsset]
    let seed: UInt64

    var body: some View {
        // Height comes from the row. Dark while the tiles load: the caption
        // over them is always white.
        GeometryReader { proxy in
            let tiles = OnThisDayCollage.tiles(
                in: proxy.size,
                photoCount: photos.count,
                seed: seed,
                gap: PhotoGridLayout.spacing
            )
            ZStack(alignment: .topLeading) {
                theme.surface
                // Keyed by photo as well as slot: a reshuffle gives each slot a
                // fresh tile instead of one still showing the old photo.
                ForEach(Array(zip(tiles.indices, tiles)), id: \.0) { index, frame in
                    OnThisDayCollageTile(asset: photos[index], size: frame.size)
                        .id(photos[index].localIdentifier)
                        .offset(x: frame.minX, y: frame.minY)
                }
                // Darker and from higher up than a plain cover: the caption is
                // three lines, and the date is set large.
                LinearGradient(
                    colors: [.clear, .black.opacity(photos.isEmpty ? 0.25 : 0.7)],
                    startPoint: UnitPoint(x: 0.5, y: 0.3),
                    endPoint: .bottom
                )
                caption
                    // Inside the lead tile, so a wrapped count line never
                    // runs across a gap onto the next photo — except at the
                    // accessibility sizes, where the date needs the width
                    // more than the photos need the gap kept clear.
                    .frame(width: max(captionWidth(tiles: tiles, card: proxy.size) - 2 * AppTheme.Spacing.lg, 0),
                           alignment: .leading)
                    .padding(AppTheme.Spacing.lg)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
        .accessibilityElement(children: .ignore)
        // The same sentence a sighted user reads, rather than a second
        // one written by hand that leaves the date out.
        .accessibilityLabel("On This Day, \(subtitle)")
    }

    private func captionWidth(tiles: [CGRect], card: CGSize) -> CGFloat {
        guard !dynamicTypeSize.isAccessibilitySize, let lead = tiles.first else { return card.width }
        return lead.width
    }

    /// Darkroom (DESIGN.md §2a): the kicker in accent capitals, the date
    /// large, the count as a readout.
    private var caption: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            Text("On This Day")
                .themeCaps()
                .foregroundStyle(accent)
            Text(Date.now, format: .dateTime.month(.wide).day())
                .font(.title.bold())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            // Not before the first load lands: "0 photos" would say
            // something the row below it will contradict.
            if count > 0 {
                Text("^[\(count) photo](inflect: true) from previous years",
                     comment: "On This Day card: how many photos from earlier years match today's date, under the date")
                    .themeCaps(tight: true)
                    .foregroundStyle(.white.opacity(0.75))
                    // Two lines before shrinking: mono capitals are wide.
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// "September 20 · 3 photos from previous years".
    ///
    /// Localized and inflected: this was a plain interpolation, so it read
    /// "1 photos" on any day with a single match and stayed English in every
    /// language.
    private var subtitle: String {
        let date = Date.now.formatted(.dateTime.month(.wide).day())
        guard count > 0 else {
            return String(
                localized: "\(date) · No photos in previous years",
                comment: "On This Day card subtitle when nothing matches today's date"
            )
        }
        return String(
            localized: "\(date) · \(count) photo from previous years",
            comment: "On This Day card subtitle: the date and how many photos it found"
        )
    }
}

/// One photo of the On This Day collage, fetched at its own tile's pixel
/// size and kept in the album-cover cache so a tab switch does not reload it.
private struct OnThisDayCollageTile: View {
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.displayScale) private var displayScale

    let asset: PHAsset
    let size: CGSize

    @State private var image: UIImage?
    /// The request the tile is waiting for. Read from the completion, it is
    /// the live value — a late answer for an earlier key is dropped.
    @State private var wantedKey: TileKey?
    @State private var requestID: PHImageRequestID?

    var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            // A new photo or a new size (rotation, Dynamic Type) asks again;
            // the same pair is answered from the cache.
            .task(id: key) {
                load(key)
            }
            .onDisappear(perform: cancel)
    }

    private struct TileKey: Hashable {
        let id: String
        let width: Int
        let height: Int
    }

    private var key: TileKey {
        TileKey(id: asset.localIdentifier, width: Int(size.width), height: Int(size.height))
    }

    private func load(_ key: TileKey) {
        guard size.width >= 1, size.height >= 1 else { return }
        cancel()
        wantedKey = key
        let target = CGSize(width: (size.width * displayScale).rounded(.up),
                            height: (size.height * displayScale).rounded(.up))
        // The image of the old size stays up until the new one lands.
        requestID = photoLibrary.requestAlbumCover(for: asset, targetSize: target, allowNetwork: true) { result in
            guard wantedKey == key, let result else { return }
            image = result
        }
    }

    private func cancel() {
        if let requestID, requestID != PHInvalidImageRequestID {
            photoLibrary.cancelThumbnailRequest(requestID)
        }
        requestID = nil
    }
}

/// On This Day when no photo matches today's date in an earlier year: one
/// line in place of the hero, with nothing to open.
struct OnThisDayEmptyRow: View {
    @ScaledMetric(relativeTo: .body) private var height = CollectionsHeroMetrics.emptyRowHeight

    var body: some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: "calendar.badge.clock")
                .font(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("On This Day")
                .themeCaps()
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: AppTheme.Spacing.md)
            Text(Self.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(maxWidth: .infinity, minHeight: height)
        .panelBox()
        .accessibilityElement(children: .combine)
    }

    private static var detail: String {
        String(
            localized: "No photos from previous years",
            comment: "On This Day row when nothing matches today's date in an earlier year"
        )
    }
}

/// Geometry for the Collections tab's top row.
enum CollectionsHeroMetrics {
    /// The one-line row that replaces the hero when it would be empty.
    static let emptyRowHeight: CGFloat = 56

    /// The hero's height. Taller on a wide window for the same reason the
    /// cover tiles are bigger there: the card is full width, so at 1032pt a
    /// 150pt hero is a letterbox strip rather than a picture. Scaled with
    /// Dynamic Type by the screen, not by the card.
    static func height(isRegularWidth: Bool) -> CGFloat {
        isRegularWidth ? 260 : 180
    }

    /// The most of the visible height the hero may take, Dynamic Type
    /// included. Regular width is not the same as tall: the Duo's inner
    /// display is regular but 669pt, where 260 was 42% of the first screen.
    /// Above 930pt (iPad, a tall iPhone) the cap never binds.
    static let maximumShareOfHeight: CGFloat = 0.28

    static func maximumHeight(visibleHeight: CGFloat) -> CGFloat {
        visibleHeight > 0 ? (visibleHeight * maximumShareOfHeight).rounded() : .infinity
    }
}



/// My Albums' order on the iPad frame's Collections page (Sort By, board
/// `IP_Collections`, row 22c8) — the Mac's three orders (FS-18.04 §1).
/// PhotoKit keeps no date an album was made, so there is no Date order.
enum AlbumsPageSort: String, CaseIterable, Identifiable {
    /// As arranged in Photos (ShotDex albums: in their own order).
    case custom
    case name
    /// Biggest album first.
    case size

    var id: String { rawValue }

    var title: String {
        switch self {
        case .custom: String(localized: "Custom Order", comment: "iPad Collections Sort By: albums in the order arranged in Photos")
        case .name: String(localized: "Name", comment: "iPad Collections Sort By: albums by name")
        case .size: String(localized: "Most Photos", comment: "iPad Collections Sort By: biggest album first")
        }
    }

    /// `items` in this order; equal names or counts keep their custom order.
    func sorted<Item>(_ items: [Item], name: (Item) -> String, count: (Item) -> Int) -> [Item] {
        switch self {
        case .custom:
            return items
        case .name:
            return items.enumerated().sorted { lhs, rhs in
                switch name(lhs.element).localizedStandardCompare(name(rhs.element)) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: lhs.offset < rhs.offset
                }
            }.map(\.element)
        case .size:
            return items.enumerated().sorted { lhs, rhs in
                let left = count(lhs.element), right = count(rhs.element)
                return left != right ? left > right : lhs.offset < rhs.offset
            }.map(\.element)
        }
    }
}

/// Search Albums' match: every word of the query somewhere in the name,
/// ignoring case and diacritics ("kyoto 2024" finds "Kyoto Trip 2024").
enum AlbumsPageSearch {
    static func matches(_ name: String, query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        return words.allSatisfy { name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// The Collections page's count line in the iPad frame:
/// `38 albums · 7 smart albums` (board `IP_Collections`, row 22c8).
enum AlbumsPageCountLine {
    static func text(albums: Int, smartAlbums: Int) -> String {
        let albumsText = String(AttributedString(
            localized: "^[\(albums) album](inflect: true)",
            comment: "iPad Collections count line, first half: how many albums (My Albums)"
        ).characters)
        let smartText = String(AttributedString(
            localized: "^[\(smartAlbums) smart album](inflect: true)",
            comment: "iPad Collections count line, second half: how many smart albums"
        ).characters)
        return albumsText + " · " + smartText
    }
}

/// Search Albums in the iPad frame's toolbar (board `IP_Collections`):
/// 240 wide between Sort By and `+ ▾`. The phone keeps its Search tab.
private struct AlbumsSearchField: View {
    @Binding var text: String
    @State private var isEditing = false

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            EscapableSearchTextField(text: $text, isEditing: $isEditing,
                                     placeholder: String(localized: "Search Albums"))
            if !text.isEmpty {
                Button {
                    text = ""
                    isEditing = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                // Esc with text left in the field after it was put away;
                // while editing, the field's own key command answers.
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(width: 240)
        .frame(minHeight: AppTheme.Size.minTouch)
        .contentShape(Rectangle())
        .onTapGesture { isEditing = true }
    }
}

/// The Search Albums text, a `UITextField` so Esc empties it (row 22c9).
/// While a field is editing it is the first responder, and SwiftUI's
/// `onKeyPress` and a `.cancelAction` shortcut both lost Esc to the text
/// system; a key command on the field itself is first in the chain (the
/// pattern of row 28h's slideshow keys).
private struct EscapableSearchTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isEditing: Bool
    let placeholder: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Field {
        let field = Field()
        field.placeholder = placeholder
        field.accessibilityLabel = placeholder
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.returnKeyType = .search
        field.enablesReturnKeyAutomatically = true
        field.borderStyle = .none
        field.clearButtonMode = .never
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.onEscape = { [weak coordinator = context.coordinator] in coordinator?.escape() }
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        field.wantsFocus = isEditing
        // Out of the update pass: becoming or resigning first responder
        // calls the delegate, which writes `isEditing` back.
        DispatchQueue.main.async { field.applyFocus() }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: EscapableSearchTextField

        init(_ parent: EscapableSearchTextField) {
            self.parent = parent
        }

        @objc func changed(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        /// Esc as on the system's search field: empty it and put it away.
        func escape() {
            parent.text = ""
            parent.isEditing = false
        }

        // `wantsFocus` follows UIKit at once, so a focus pass queued by an
        // earlier update cannot undo a tap on the field.
        func textFieldDidBeginEditing(_ textField: UITextField) {
            (textField as? Field)?.wantsFocus = true
            if !parent.isEditing { parent.isEditing = true }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            (textField as? Field)?.wantsFocus = false
            if parent.isEditing { parent.isEditing = false }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.isEditing = false
            return false
        }
    }

    final class Field: UITextField {
        var onEscape: (() -> Void)?
        /// What the binding asks for; applied once the field has a window.
        var wantsFocus = false

        func applyFocus() {
            if wantsFocus, !isFirstResponder, window != nil {
                becomeFirstResponder()
            } else if !wantsFocus, isFirstResponder {
                resignFirstResponder()
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { applyFocus() }
        }

        private lazy var escapeCommand: UIKeyCommand = {
            let command = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [],
                                       action: #selector(escapePressed))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }()

        /// Not while a word is being composed (Telex, kana, pinyin): then
        /// Esc is the input method's, which cancels that word only.
        override var keyCommands: [UIKeyCommand]? {
            markedTextRange == nil ? [escapeCommand] + (super.keyCommands ?? []) : super.keyCommands
        }

        @objc private func escapePressed() {
            onEscape?()
        }

        /// The Esc presses of a set — none while a word is being composed.
        private func escapes(in presses: Set<UIPress>) -> Set<UIPress> {
            guard markedTextRange == nil else { return [] }
            return presses.filter { $0.key?.keyCode == .keyboardEscape }
        }

        /// The key command's fallback: a press the text system saw first.
        /// Only the Esc press is taken; any other in the set goes on.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let taken = escapes(in: presses)
            if !taken.isEmpty { onEscape?() }
            let others = presses.subtracting(taken)
            if !others.isEmpty { super.pressesBegan(others, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let others = presses.subtracting(escapes(in: presses))
            if !others.isEmpty { super.pressesEnded(others, with: event) }
        }
    }
}
