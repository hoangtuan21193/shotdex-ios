import AppKit
import SwiftUI

/// The sidebar (board `Main`): Library, Sources, Collections, Utilities;
/// counts in secondary on the right, an index status line at the foot.
struct MacSidebar: View {
    @Binding var selection: MacSidebarItem?
    let library: LibraryModel?
    /// Counts on the Library rows and the sources (FS-18.01 §2); Recently
    /// Added has none.
    var counts: [MacSidebarItem: Int] = [:]
    let sources: [SourceStore.Source]
    /// The Backup row's count, or a warning dot when a job needs the user
    /// (FS-22.06 §5.1).
    var backup: (jobs: Int, needsAttention: Bool) = (0, false)
    var smartAlbums: [SmartAlbum] = []
    /// Photos ShotDex hid: the Hidden row shows while there is one (or it is open).
    var hiddenCount = 0
    /// Photos' albums, listed under Albums when it is open (board `MAC_AlbumDetail`).
    var albums: [AlbumSummary] = []
    /// ShotDex's own albums (FS-19.05 §6, AC-61), listed before Photos'.
    var shotDexAlbums: [ShotDexAlbumStore.Album] = []
    @AppStorage("macSidebarShowsAlbums") private var showsAlbums = true
    @Environment(MacDependencies.self) private var dependencies
    /// The sidebar's height, for `SidebarFootStack.maximumFrames`.
    @State private var sidebarHeight: Double = 648
    var newSmartAlbum: () -> Void = {}
    /// The Sources header's + (board `Main`): the Add a Source sheet
    /// (`MAC_AddSource`) — Photos, a folder or drive, or a server.
    var addSource: () -> Void = {}
    /// Folders, drives or cards dropped on the sidebar (FS-18.01 §7).
    var addFolders: ([URL]) -> Void = { _ in }
    /// Photos dragged from the grid onto an album row (FS-18.01b §5, AC-26).
    var dropOnAlbum: ([String], String) -> Void = { _, _ in }
    /// Photos dragged onto a ShotDex album row: any photo goes in.
    var dropOnShotDexAlbum: ([String], String) -> Void = { _, _ in }
    /// Rename… and Delete Album… on a ShotDex album row: the window asks.
    var renameShotDexAlbum: (ShotDexAlbumStore.Album) -> Void = { _ in }
    var deleteShotDexAlbum: (ShotDexAlbumStore.Album) -> Void = { _ in }
    /// The album row a photo drag hovers: amber, with the photo count.
    @State private var albumDropTarget: MacAlbumDropTarget?
    /// When the index last finished a pass, for the foot's "indexed 2 min ago".
    var lastIndexedAt: Date? = nil
    /// Sources' states and the read in progress (FS-19.01 §4, 01b §1): read
    /// inside the small views below, so a read's progress does not redraw
    /// the whole sidebar ten times a second.
    var sourcesModel: SourcesModel? = nil
    /// A click on the read's foot line: its banner comes back.
    var showReadBanner: () -> Void = {}
    /// A common-photos run's frame at the foot, stacked under the others.
    var busyFooter: AnyView? = nil

    var body: some View {
        list
            // The On Server foot's counts: again on each batch of the check (off main).
            .task(id: dependencies.onServerCheck.generation) {
                await dependencies.onServerStatus.refresh(check: dependencies.onServerCheck, database: dependencies.database)
            }
    }

    private var list: some View {
        List(selection: $selection) {
            Section {
                ForEach(MacSidebarItem.library) { item in
                    row(item, count: counts[item])
                }
            }
            Section {
                if sources.isEmpty {
                    Text("No sources yet", comment: "Mac sidebar: the Sources group before anything is added")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .selectionDisabled()
                }
                ForEach(sources, id: \.id) { source in
                    Label {
                        MacSourceRowTitle(source: source, count: counts[.source(source.id)], model: sourcesModel)
                    } icon: { MacSidebar.icon(MacSidebar.symbol(forSourceKind: source.kind)) }
                        .tag(MacSidebarItem.source(source.id))
                        .listRowBackground(ground(.source(source.id)))
                }
                // Memory cards ShotDex remembers, while plugged in (FS-20 §4): Import from Card.
                ForEach(dependencies.cards.connected) { card in
                    Label {
                        MacCardRowTitle(card: card)
                    } icon: { MacSidebar.icon(dependencies.cards.isCamera(card.id) ? "camera" : "sdcard") }
                        .tag(MacSidebarItem.card(card.id))
                        .listRowBackground(ground(.card(card.id)))
                }
            } header: {
                HStack {
                    Text("Sources", comment: "Mac sidebar group")
                    Spacer()
                    // Add a Source (board `MAC_AddSource`): a sheet, not a menu.
                    Button(action: addSource) { Image(systemName: "plus") }
                        .buttonStyle(.borderless)
                        .help(String(localized: "Add Source", comment: "Mac sidebar: add a folder, drive or server"))
                        .accessibilityLabel(String(localized: "Add Source", comment: "Mac sidebar: add a folder, drive or server"))
                        .accessibilityIdentifier("sidebar.addSource")
                }
                // macOS reads a List header as one element: the + is its action.
                .accessibilityAction(named: String(localized: "Add Source", comment: "Mac sidebar: add a folder, drive or server"), addSource)
            }
            Section {
                ForEach(MacSidebarItem.collections) { item in
                    if item == .albums {
                        albumsRow
                        if showsAlbums {
                            // ShotDex's own first (FS-19.05 §6), as in Albums.
                            ForEach(shotDexAlbums.prefix(MacSidebar.albumRowsShown)) { album in
                                shotDexAlbumRow(album)
                            }
                            // A long list does not bury the rest: the first 12, then Albums for all.
                            ForEach(albums.prefix(max(0, MacSidebar.albumRowsShown - shotDexAlbums.count))) { album in
                                let dropCount = albumDropTarget?.albumId == album.id ? albumDropTarget?.count : nil
                                Label {
                                    HStack {
                                        Text(album.title).lineLimit(1)
                                        Spacer(minLength: 4)
                                        // A drag hovering: how many photos it adds, not what the album holds.
                                        if let dropCount { MacAlbumDropBadge(count: dropCount) }
                                        else if album.count > 0 { MacSidebar.countText(album.count) }
                                    }
                                } icon: { MacSidebar.icon(MacSidebarItem.album(album.id).systemImage, onAccent: dropCount != nil) }
                                .foregroundStyle(dropCount != nil ? AnyShapeStyle(MacTheme.onAccentFill) : AnyShapeStyle(.primary))
                                .padding(.leading, 18)
                                .help(album.title)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(album.title)
                                .accessibilityValue(dropCount.map { String(AttributedString(localized: "Adding ^[\($0) photo](inflect: true)",
                                                                                           comment: "Mac sidebar: photos dragged over an album row, VoiceOver").characters) }
                                                    ?? String(AttributedString(localized: "^[\(album.count) photo](inflect: true)",
                                                                               comment: "Mac sidebar: an album's count, VoiceOver").characters))
                                .tag(MacSidebarItem.album(album.id))
                                .listRowBackground(dropCount != nil ? AnyView(albumDropGround) : AnyView(ground(.album(album.id))))
                                .onDrop(of: [.shotDexPhoto, .shotDexPhotos], delegate: MacAlbumRowDrop(albumId: album.id, target: $albumDropTarget) { ids in
                                    dropOnAlbum(ids, album.id)
                                })
                            }
                            if albums.count + shotDexAlbums.count > MacSidebar.albumRowsShown {
                                Label {
                                    Text("Show All Albums…", comment: "Mac sidebar: open Albums for the rest of a long list").foregroundStyle(.secondary)
                                } icon: { MacSidebar.icon("ellipsis") }
                                .padding(.leading, 18)
                                .tag(MacSidebarItem.albums)
                            }
                        }
                    } else {
                        row(item, count: nil)
                    }
                }
                ForEach(smartAlbums) { album in
                    Label { Text(album.name) } icon: { MacSidebar.icon(MacSidebarItem.smartAlbum(album.id).systemImage) }
                        .tag(MacSidebarItem.smartAlbum(album.id))
                        .listRowBackground(ground(.smartAlbum(album.id)))
                        // The header's action pop-up items (board `MAC_SmartAlbum`).
                        .contextMenu { MacSmartAlbumActions(albumId: album.id) }
                }
                if hiddenCount > 0 || selection == .hidden {
                    row(.hidden, count: hiddenCount)
                }
            } header: {
                HStack {
                    Text("Collections", comment: "Mac sidebar group")
                    Spacer()
                    Button(action: newSmartAlbum) { Image(systemName: "plus") }
                        .buttonStyle(.borderless)
                        .help(String(localized: "New Smart Album… (⌥⌘N)", comment: "Mac sidebar: add a smart album"))
                        .accessibilityLabel(String(localized: "New Smart Album", comment: "Mac sidebar: add a smart album"))
                }
                .accessibilityAction(named: String(localized: "New Smart Album", comment: "Mac sidebar: add a smart album"), newSmartAlbum)
            }
            Section(String(localized: "Utilities", comment: "Mac sidebar group")) {
                ForEach(MacSidebarItem.utilities) { item in
                    if item == .backup {
                        backupRow
                    } else if item == .onThisMac {
                        MacOnThisMacRow(ground: ground(item))
                    } else {
                        // Collages counts its exported collages (board `MAC_Creations`).
                        row(item, count: item == .collages || item == .videoProjects ? counts[item] : nil,
                            badge: item == .eventAlbums ? eventAlbumsBadge : nil)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { status }
        // Five rows stay above the foot: a short sidebar keeps two frames, not three.
        .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { sidebarHeight = $0 }
        // Anything dropped goes through: a file is refused with a reason.
        .dropDestination(for: URL.self) { urls, _ in
            // Folders are added; loose photo files ask first (AC-28); the rest is refused with a reason.
            addFolders(urls)
            return !urls.isEmpty
        }
        .background(MacSidebarHighlightOff())
        #if DEBUG
        // `-ShotDexSection albumDrop`: three photos hovering Kyoto Autumn, for the board shot (AC-26).
        .task {
            guard MacDemoLibrary.section == "albumDrop" else { return }
            try? await Task.sleep(for: .seconds(1))
            albumDropTarget = MacAlbumDropTarget(albumId: "demo-album-Kyoto Autumn", count: 3)
        }
        #endif
    }

    /// The picked row's ground: grey `rowSel` whether or not the sidebar has
    /// the focus (DESIGN.md §10b, D11) — the system draws it in the macOS
    /// accent, blue, once the list is clicked.
    @ViewBuilder
    private func ground(_ item: MacSidebarItem) -> some View {
        if selection == item || (item == .albums && selection?.isOpenedFromAlbums == true
                                 && !(showsAlbums && selection?.isListedAlbum(in: albums, shotDexAlbums: shotDexAlbums) == true)) {
            RoundedRectangle(cornerRadius: 8).fill(MacTheme.rowSelection).padding(.horizontal, 8)
        } else {
            Color.clear
        }
    }

    /// An album row under a photo drag (FS-18.01b §5): amber, as the board draws it.
    private var albumDropGround: some View {
        RoundedRectangle(cornerRadius: 8).fill(MacTheme.accentFill).padding(.horizontal, 8)
    }

    /// Albums with its count and the chevron that shows or hides the list.
    private var albumsRow: some View {
        Label {
            HStack(spacing: 6) {
                Text(MacSidebarItem.albums.title)
                Spacer(minLength: 4)
                // Beside the count, as the board draws it.
                Button { showsAlbums.toggle() } label: {
                    Image(systemName: showsAlbums ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityValue(showsAlbums ? String(localized: "expanded", comment: "Mac sidebar: the album list shows")
                                                : String(localized: "collapsed", comment: "Mac sidebar: the album list is hidden"))
                .foregroundStyle(.secondary)
                .accessibilityLabel(showsAlbums ? String(localized: "Hide Albums", comment: "Mac sidebar: collapse the album list")
                                                : String(localized: "Show Albums", comment: "Mac sidebar: expand the album list"))
                .help(showsAlbums ? String(localized: "Hide Albums", comment: "Mac sidebar: collapse the album list")
                                  : String(localized: "Show Albums", comment: "Mac sidebar: expand the album list"))
                // Photos' list is read only while it shows: a count of ShotDex's alone would read short.
                if showsAlbums || !albums.isEmpty, albums.count + shotDexAlbums.count > 0 { MacSidebar.countText(albums.count + shotDexAlbums.count) }
            }
        } icon: {
            MacSidebar.icon(MacSidebarItem.albums.systemImage)
        }
        .tag(MacSidebarItem.albums)
        .listRowBackground(ground(.albums))
    }

    /// A ShotDex album under Albums: the two-squares glyph that marks it on
    /// its Albums tile, its count, and a photo drag adds any photo to it.
    private func shotDexAlbumRow(_ album: ShotDexAlbumStore.Album) -> some View {
        let item = MacSidebarItem.shotDexAlbum(album.id)
        let dropCount = albumDropTarget?.albumId == album.id ? albumDropTarget?.count : nil
        return Label {
            HStack {
                Text(album.name).lineLimit(1)
                Spacer(minLength: 4)
                if let dropCount { MacAlbumDropBadge(count: dropCount) }
                else if album.count > 0 { MacSidebar.countText(album.count) }
            }
        } icon: { MacSidebar.icon(item.systemImage, onAccent: dropCount != nil) }
        .foregroundStyle(dropCount != nil ? AnyShapeStyle(MacTheme.onAccentFill) : AnyShapeStyle(.primary))
        .padding(.leading, 18)
        .help(album.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(album.name)
        .accessibilityValue(dropCount.map { String(AttributedString(localized: "Adding ^[\($0) photo](inflect: true)",
                                                                   comment: "Mac sidebar: photos dragged over an album row, VoiceOver").characters) }
                            ?? String(AttributedString(localized: "ShotDex album, ^[\(album.count) photo](inflect: true)",
                                                       comment: "Mac sidebar: a ShotDex album's kind and count, VoiceOver").characters))
        .tag(item)
        .listRowBackground(dropCount != nil ? AnyView(albumDropGround) : AnyView(ground(item)))
        .onDrop(of: [.shotDexPhoto, .shotDexPhotos], delegate: MacAlbumRowDrop(albumId: album.id, takesAnyPhoto: true, target: $albumDropTarget) { ids in
            dropOnShotDexAlbum(ids, album.id)
        })
        .contextMenu { MacShotDexAlbumActions(album: album, rename: renameShotDexAlbum, delete: deleteShotDexAlbum) }
    }

    private func row(_ item: MacSidebarItem, count: Int?, badge: String? = nil) -> some View {
        Label {
            HStack {
                Text(item.title)
                Spacer(minLength: 4)
                if let count {
                    MacSidebar.countText(count)
                } else if let badge {
                    Text(badge).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        } icon: {
            MacSidebar.icon(item.systemImage)
        }
        .tag(item)
        .listRowBackground(ground(item))
    }

    /// "3 New" while events found since the last Create wait (FS-25.03 §1).
    private var eventAlbumsBadge: String? {
        let count = UserDefaults.standard.integer(forKey: SettingsKeys.eventAlbumsWaitingCount)
        return count > 0 ? String(localized: "\(count) New", comment: "Utilities row: how many new items wait for review") : nil
    }

    private var backupRow: some View {
        Label {
            HStack {
                Text(MacSidebarItem.backup.title)
                Spacer(minLength: 4)
                if backup.needsAttention {
                    Circle().fill(.orange).frame(width: 8, height: 8)
                        .accessibilityLabel(String(localized: "Needs attention", comment: "Mac sidebar: a backup job has a problem"))
                } else if backup.jobs > 0 {
                    MacSidebar.countText(backup.jobs)
                }
            }
        } icon: {
            MacSidebar.icon(MacSidebarItem.backup.systemImage)
        }
        .tag(MacSidebarItem.backup)
        .listRowBackground(ground(.backup))
    }

    /// The jobs with a frame at the foot now (FS-18.04 §3, AC-71).
    private var runningJobs: Set<SidebarFootStack.Job> {
        #if DEBUG
        if let preview = MacSidebarFootPreview.jobs { return preview }
        #endif
        var jobs: Set<SidebarFootStack.Job> = []
        if library?.isIndexing == true { jobs.insert(.index) }
        if sourcesModel?.hasReadProgress == true { jobs.insert(.sourceRead) }
        if dependencies.onServerStatus.isShown(dependencies.onServerCheck) { jobs.insert(.onServer) }
        if dependencies.uploads.entries.contains(where: { $0.model.stage == .uploading }) { jobs.insert(.upload) }
        if dependencies.cards.center.running != nil { jobs.insert(.cardImport) }
        if dependencies.photosCopy.isRunning { jobs.insert(.photosCopy) }
        if busyFooter != nil { jobs.insert(.commonPhotos) }
        return jobs
    }

    /// The foot (AC-71, user 2026-11-22): one compact frame per running job,
    /// stacked in `SidebarFootStack.Job` order — the index on top, a
    /// Common Photos run at the bottom — three at most under a "+N more"
    /// line; "Up to date · indexed 2 min ago" over them while the index rests.
    private var status: some View {
        let layout = SidebarFootStack.layout(running: runningJobs, hasLibrary: library != nil,
                                             maximumFrames: SidebarFootStack.maximumFrames(sidebarHeight: sidebarHeight))
        return VStack(spacing: 8) {
            if layout.hiddenCount > 0 {
                MacFootMoreLine(count: layout.hiddenCount)
            }
            if layout.showsIdleLine {
                idleLine
                    // Alone, it sits 16pt off the bottom (board `Main`).
                    .padding(.bottom, layout.frames.isEmpty ? 8 : 0)
            }
            ForEach(layout.frames, id: \.self) { job in
                frame(for: job)
            }
        }
        .padding(8)
        // Rows scroll under the foot: the sidebar's own material behind the
        // lines and the gaps, so no row shows through between the frames.
        .background(MacSidebarMaterial())
    }

    @ViewBuilder
    private func frame(for job: SidebarFootStack.Job) -> some View {
        #if DEBUG
        if MacSidebarFootPreview.jobs != nil, job != .index {
            MacSidebarFootPreview.Frame(job: job)
        } else {
            liveFrame(for: job)
        }
        #else
        liveFrame(for: job)
        #endif
    }

    @ViewBuilder
    private func liveFrame(for job: SidebarFootStack.Job) -> some View {
        switch job {
        case .index:
            if let library { MacIndexFoot(library: library) }
        case .sourceRead:
            if let sourcesModel { MacReadFoot(model: sourcesModel, showBanner: showReadBanner) }
        case .onServer:
            // The On Server check matching photos with server files (FS-19.07 §7).
            MacOnServerFoot(status: dependencies.onServerStatus,
                            // The detail of what runs (user 2026-11-08): Activity › Background.
                            open: {
                                MacWindowRequest.showsActivity = true
                                NotificationCenter.default.post(name: .macShowActivity, object: nil)
                            })
        case .upload:
            // Board `MAC_ServerUpload`: Activity has the detail.
            MacUploadFoot(entries: dependencies.uploads.entries.filter { $0.model.stage == .uploading })
        case .cardImport:
            // A card import (board `MAC_IngestProgress`): Activity has the detail.
            if let ingest = dependencies.cards.center.running { MacIngestFoot(model: ingest) }
        case .photosCopy:
            // Copy to Photos Library (AC-28): how far, and a stop button.
            MacPhotosCopyFoot(copy: dependencies.photosCopy)
        case .commonPhotos:
            busyFooter
        }
    }

    /// "Up to date · indexed 2 min ago" (FS-18.01 §2), the age kept current
    /// once a minute.
    private var idleLine: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                Text(MacSidebar.upToDate(lastIndexedAt: lastIndexedAt, now: context.date))
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .frame(height: 28)
        .padding(.horizontal, 8)
    }

    /// Board `Main`: a 16pt line glyph in the ShotDex accent on every row,
    /// whatever the system accent and whether the window is key — the
    /// default sidebar icon is larger, filled in places and system blue.
    static func icon(_ name: String, onAccent: Bool = false) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .symbolVariant(.none)
            .fontWeight(.regular)
            // On an amber row (a drop target) the glyph takes the row's text colour.
            .foregroundStyle(onAccent ? MacTheme.onAccentFill : MacTheme.accent)
            .frame(width: 16, height: 16)
    }

    /// "Up to date · indexed 2 min ago"; "Up to date" before any pass.
    static func upToDate(lastIndexedAt: Date?, now: Date) -> String {
        guard let lastIndexedAt else { return String(localized: "Up to date", comment: "Mac sidebar foot: the index is finished") }
        // `lastIndexedAt` is the last write to the index (any batch, any run).
        // A date ahead of the clock (the clock set back) says no age at all.
        let age = now.timeIntervalSince(lastIndexedAt)
        guard age >= 0 else { return String(localized: "Up to date", comment: "Mac sidebar foot: the index is finished") }
        // Under a minute reads "just now": a whole sentence, never a fragment spliced in.
        guard age >= 60 else {
            return String(localized: "Up to date · indexed just now", comment: "Mac sidebar foot: indexed less than a minute ago")
        }
        let phrase = lastIndexedAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        return String(localized: "Up to date · indexed \(phrase)",
                      comment: "Mac sidebar foot: the index finished; the argument is a whole relative phrase such as '2 min. ago'")
    }

    /// Albums listed under the Albums row before "Show All Albums…".
    static let albumRowsShown = 12

    /// A row's count: 11, tabular, secondary (DESIGN.md §10b).
    static func countText(_ count: Int) -> some View {
        Text(count.formatted()).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
    }

    static func symbol(forSourceKind kind: String) -> String {
        switch kind {
        case "photos": "photo.stack"
        case "drive": "externaldrive"
        case "server": "server.rack"
        default: "folder"
        }
    }
}

/// The sidebar's places (board `Main`).
enum MacSidebarItem: Hashable, Identifiable {
    case allPhotos, favorites, videos, raw, recentlyAdded
    case source(String)
    case onThisDay, albums, hidden
    /// Places opened from Albums (FS-18.04 §1): one of Photos' albums, and
    /// People and Pets' two. Not rows of their own.
    case album(String)
    /// One of ShotDex's own albums (FS-19.05 §6, AC-61): photos from any
    /// source, listed first under Albums.
    case shotDexAlbum(String)
    case people, pets
    case smartAlbum(String)
    case backup, statistics, duplicates, eventAlbums, collages, videoProjects, onServer
    /// Keep on This Mac's page (board `MAC_OnThisMac`, intent keep-offline Q7).
    case onThisMac
    /// A memory card's Import from Card page (FS-20, board `MAC_Ingest`).
    case card(String)

    var id: String {
        if case .source(let id) = self { return "source-" + id }
        if case .card(let id) = self { return "card-" + id }
        if case .smartAlbum(let id) = self { return "smart-" + id }
        if case .album(let id) = self { return "album-" + id }
        if case .shotDexAlbum(let id) = self { return "shotDexAlbum-" + id }
        return title
    }

    static let library: [MacSidebarItem] = [.allPhotos, .favorites, .videos, .raw, .recentlyAdded]
    static let collections: [MacSidebarItem] = [.onThisDay, .albums]
    static let utilities: [MacSidebarItem] = [.backup, .statistics, .duplicates, .eventAlbums, .collages, .videoProjects, .onServer, .onThisMac]

    var title: String {
        switch self {
        case .allPhotos: String(localized: "All Photos", comment: "Mac sidebar")
        case .favorites: String(localized: "Favorites", comment: "Mac sidebar")
        case .videos: String(localized: "Videos", comment: "Mac sidebar")
        case .raw: String(localized: "RAW", comment: "Mac sidebar")
        case .recentlyAdded: String(localized: "Recently Added", comment: "Mac sidebar")
        case .source: String(localized: "Source", comment: "Mac sidebar: a photo source")
        case .onThisDay: String(localized: "On This Day", comment: "Mac sidebar")
        case .albums: String(localized: "Albums", comment: "Mac sidebar")
        case .hidden: String(localized: "Hidden", comment: "Mac sidebar: photos hidden in ShotDex")
        case .album: String(localized: "Album", comment: "Mac: one of Photos' albums")
        case .shotDexAlbum: String(localized: "ShotDex Album", comment: "Mac: one of ShotDex's own albums, which hold photos from any source")
        case .people: String(localized: "People", comment: "Mac Albums: photos with faces")
        case .pets: String(localized: "Pets", comment: "Mac Albums: photos with cats or dogs")
        case .smartAlbum: String(localized: "Smart Album", comment: "Mac sidebar: a smart album")
        case .backup: String(localized: "Backup", comment: "Mac sidebar")
        case .statistics: String(localized: "Statistics", comment: "Mac sidebar")
        case .duplicates: String(localized: "Duplicates", comment: "Mac sidebar")
        case .eventAlbums: String(localized: "Event Albums", comment: "Mac sidebar: sort trips and events into albums in Photos (FS-25)")
        case .collages: String(localized: "Collages", comment: "Mac sidebar")
        case .videoProjects: String(localized: "Video Projects", comment: "Mac sidebar")
        case .onServer: String(localized: "On Server", comment: "Mac sidebar")
        case .onThisMac: String(localized: "On This Mac", comment: "Mac sidebar: photos on a drive or server kept on this Mac for offline use")
        case .card: String(localized: "Memory Card", comment: "Mac sidebar: a memory card to import from")
        }
    }

    /// A place whose own screen a later pass of the Mac loop builds
    /// (docs/design/mac/MAC_LOOP.md): it must not show the whole library
    /// under its name meanwhile.
    var isPendingScreen: Bool {
        switch self {
        default: false
        }
    }

    /// One of `albums` (or of `shotDexAlbums`), so its own row in the list is the lit one.
    func isListedAlbum(in albums: [AlbumSummary], shotDexAlbums: [ShotDexAlbumStore.Album] = []) -> Bool {
        switch self {
        case .album(let id): albums.contains { $0.id == id }
        case .shotDexAlbum(let id): shotDexAlbums.contains { $0.id == id }
        default: false
        }
    }

    /// An album, People or Pets: opened from Albums, so Albums stays lit.
    var isOpenedFromAlbums: Bool {
        switch self {
        case .album, .shotDexAlbum, .people, .pets: true
        default: false
        }
    }

    var systemImage: String {
        switch self {
        case .allPhotos: "photo.on.rectangle"
        case .favorites: "heart"
        case .videos: "video"
        case .raw: "camera.aperture"
        case .recentlyAdded: "clock"
        case .source: "folder"
        case .onThisDay: "calendar"
        case .albums: "rectangle.stack"
        case .hidden: "eye.slash"
        case .album: "rectangle.stack"
        case .shotDexAlbum: MacShotDexAlbum.symbol
        case .people: "person.2"
        case .pets: "pawprint"
        case .smartAlbum: "sparkles.rectangle.stack"
        case .backup: "clock.arrow.circlepath"
        case .statistics: "chart.bar"
        case .duplicates: "square.on.square"
        case .eventAlbums: "mappin.and.ellipse"
        case .collages: "square.grid.2x2"
        case .videoProjects: "film"
        case .onServer: "externaldrive.connected.to.line.below"
        case .onThisMac: "arrow.down.circle"
        case .card: "sdcard"
        }
    }
}

/// Stands in for a place whose screen is not built yet (see
/// `MacSidebarItem.isPendingScreen`).
struct MacPendingPlace: View {
    let item: MacSidebarItem

    var body: some View {
        ContentUnavailableView(item.title, systemImage: item.systemImage,
                               description: Text("Not built on the Mac yet.", comment: "Mac: a sidebar place whose screen is still to come"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(item.title)
    }
}

/// Turns off the sidebar outline view's own selection highlight, so the
/// rows' `rowSel` ground is the only one drawn.
private struct MacSidebarHighlightOff: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }

    /// Again on every update: the List can rebuild its outline view, and a
    /// fresh one comes back with the blue highlight.
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { Self.apply(from: nsView) }
    }

    /// Applies as soon as it is in a window — before that there is no
    /// outline view next to it.
    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { MacSidebarHighlightOff.apply(from: self) }
        }
    }

    static func apply(from view: NSView) {
        // The outline view is a sibling of this background: search from the
        // nearest ancestor that holds one.
        var ancestor = view.superview
        while let current = ancestor {
            if let outline = find(in: current) {
                outline.selectionHighlightStyle = .none
                return
            }
            ancestor = current.superview
        }
    }

    private static func find(in view: NSView) -> NSOutlineView? {
        if let outline = view as? NSOutlineView { return outline }
        for child in view.subviews { if let found = find(in: child) { return found } }
        return nil
    }
}

/// A source row's name and what is beside it: the read's ring, "Offline",
/// or the count (FS-19.01 §4, 01b §1).
private struct MacSourceRowTitle: View {
    let source: SourceStore.Source
    let count: Int?
    let model: SourcesModel?

    var body: some View {
        let isOffline = model?.rows.first(where: { $0.id == source.id })?.text.status == .offline
        // Only the row being read follows the progress ticks.
        let isReading = model?.readSourceId == source.id || model?.readingSourceId == source.id
        let progress = isReading ? model?.readProgress : nil
        HStack {
            Text(source.name).foregroundStyle(isOffline ? .secondary : .primary)
            Spacer(minLength: 4)
            if isReading {
                MacProgressRing(fraction: progress?.fraction ?? 0)
                    .accessibilityElement()
                    .accessibilityLabel(String(localized: "Adding, \(progress?.percent ?? 0) percent",
                                               comment: "Mac sidebar: the source is being read, VoiceOver"))
            } else if isOffline {
                Text("Offline", comment: "Mac sidebar: the drive or server is not connected")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .frame(height: 16)
                    .background(Capsule().fill(MacTheme.fill))
            } else if let count {
                MacSidebar.countText(count)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isOffline ? String(localized: "\(source.name), offline", comment: "Mac sidebar: an offline source, VoiceOver") : source.name)
    }
}

/// "Indexing 1,240 of 3,812 · 33%" over a bar (board `MAC_SourceIndexing`),
/// "Paused · …" once paused; a click brings the banner back.
private struct MacReadFoot: View {
    let model: SourcesModel
    let showBanner: () -> Void

    var body: some View {
        if let progress = model.readProgress {
            Button(action: showBanner) {
                MacFootFrame {
                    Text(progress.footLine).foregroundStyle(.primary).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 6)
                    Text(progress.fraction, format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary)
                } bar: {
                    MacFootBar(fraction: progress.fraction)
                }
            }
            .buttonStyle(.plain)
            .help(String(localized: "Show Progress", comment: "Mac sidebar foot: bring the source read banner back"))
            .accessibilityIdentifier("sidebar.readFoot")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }
}

/// A card's sidebar row: its name, and the import's percentage while one
/// runs (FS-20 §7) — read here, so a run's progress redraws only this row.
private struct MacCardRowTitle: View {
    let card: RememberedCard
    @Environment(MacDependencies.self) private var dependencies

    var body: some View {
        HStack(spacing: 6) {
            Text(card.name).lineLimit(1)
            Spacer(minLength: 4)
            if let model = dependencies.cards.center.models[card.id], model.isRunning {
                Text(model.liveProgress.fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else if dependencies.cards.canEject(card.id) {
                // As in Finder (board `MAC_Ingest`): the card goes from its row.
                Button {
                    Task {
                        guard await !dependencies.cards.eject(card.id) else { return }
                        NotificationCenter.default.post(name: .macToast, object: String(localized: "\(card.name) couldn't be ejected. Close any app using it and try again.",
                                                                                         comment: "Mac Import from Card: Eject failed"))
                    }
                } label: {
                    Image(systemName: "eject").font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(String(localized: "Eject \(card.name)", comment: "Mac Import from Card: Eject's tooltip"))
                .accessibilityLabel(String(localized: "Eject \(card.name)", comment: "Mac Import from Card: Eject's tooltip"))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(dependencies.cards.isCamera(card.id)
            ? String(localized: "Camera", comment: "Mac sidebar: what a camera row is (a camera on the USB cable), for VoiceOver")
            : String(localized: "Memory card", comment: "Mac sidebar: what a card row is, for VoiceOver"))
    }
}
