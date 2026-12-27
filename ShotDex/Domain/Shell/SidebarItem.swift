import Foundation

/// One row of the iPad sidebar (FS-21.01 §2, board `Main`), and what the
/// content area shows when it is chosen. Tapping a row replaces the content —
/// no push, no Back — so the selection is the place the window is in.
///
/// Four groups: Library (five fixed rows), Sources (one row per source),
/// Collections (On This Day, Albums, the smart albums) and Utilities (six
/// fixed rows; the group's title opens the Utilities page). Platform-neutral:
/// titles, glyphs and screens are the view layer's.
enum SidebarItem: Hashable, Sendable {
    case allPhotos, favorites, videos, raw, recentlyAdded
    /// A photo source by its id (FS-19): Photos Library, a folder, a drive, a server.
    case source(String)
    case onThisDay, albums
    /// A user album under Albums ›, shown when Albums is expanded in place
    /// (FS-21.01 §2: "Albums › mở ra danh sách phẳng"): a Photos album by its
    /// `localIdentifier`, or a ShotDex album (FS-19.05 §6) by its id — both
    /// take dropped photos; the view knows which list the id is in.
    case album(String)
    /// A ShotDex smart album by its id.
    case smartAlbum(String)
    /// The Utilities page: the group title, not a row (`IP_Utilities`).
    case utilities
    case onThisDevice, statistics, duplicates, eventAlbums, collages, onServer

    /// The groups, top to bottom.
    enum Group: CaseIterable, Sendable {
        case library, sources, collections, utilities
    }

    /// Library's rows, in the board's order.
    static let libraryRows: [SidebarItem] = [.allPhotos, .favorites, .videos, .raw, .recentlyAdded]
    /// Collections' fixed rows; the smart albums follow them.
    static let collectionRows: [SidebarItem] = [.onThisDay, .albums]
    /// Utilities' six rows, in the board's order (FS-21.01 §2, AC-1).
    static let utilityRows: [SidebarItem] = [.onThisDevice, .statistics, .duplicates, .eventAlbums, .collages, .onServer]

    /// The rows of `group`, given the sources and smart albums that exist.
    static func rows(in group: Group, sourceIds: [String], smartAlbumIds: [String]) -> [SidebarItem] {
        switch group {
        case .library: libraryRows
        case .sources: sourceIds.map(SidebarItem.source)
        case .collections: collectionRows + smartAlbumIds.map(SidebarItem.smartAlbum)
        case .utilities: utilityRows
        }
    }

    /// Collections' rows with Albums expanded or not: the albums sit right
    /// under the Albums row, one level in (two levels at most, FS-21.01 §2).
    static func collectionRows(smartAlbumIds: [String], albumIds: [String], isAlbumsExpanded: Bool) -> [SidebarItem] {
        [.onThisDay, .albums] + (isAlbumsExpanded ? albumIds.map(SidebarItem.album) : []) + smartAlbumIds.map(SidebarItem.smartAlbum)
    }

    /// The row is one level in, under Albums.
    var isNested: Bool {
        if case .album = self { true } else { false }
    }

    /// Photos dragged over the row light it and dropping adds them (FS-21.01
    /// §2, AC-17–19, plan Q3): a plain album only. A smart album, a Library
    /// row, Utilities and Statistics never light up — they cannot take a
    /// photo, so lighting up and then refusing would be a lie.
    var acceptsPhotoDrop: Bool {
        if case .album = self { true } else { false }
    }

    var group: Group {
        switch self {
        case .allPhotos, .favorites, .videos, .raw, .recentlyAdded: .library
        case .source: .sources
        case .onThisDay, .albums, .album, .smartAlbum: .collections
        case .utilities, .onThisDevice, .statistics, .duplicates, .eventAlbums, .collages, .onServer: .utilities
        }
    }

    /// The row shows the Library grid narrowed to a place (the screen keeps
    /// its own filter, sort and selection on top).
    var showsLibraryGrid: Bool {
        switch group {
        case .library, .sources: true
        case .collections, .utilities: false
        }
    }

    /// The phone's tab for this place, so a window narrowed under 700pt lands
    /// on the matching tab and widening it again lands on a matching row
    /// (FS-21.01b §1: changing layout keeps the state).
    enum Tab: Sendable {
        case library, collections, utilities
    }

    var tab: Tab {
        switch group {
        case .library, .sources: .library
        case .collections: .collections
        case .utilities: .utilities
        }
    }

    /// The row a tab lands on when the window widens past 700pt: the tab's
    /// first place, unless the row last chosen already belongs to it.
    static func item(for tab: Tab, keeping current: SidebarItem?) -> SidebarItem {
        if let current, current.tab == tab { return current }
        switch tab {
        case .library: return .allPhotos
        case .collections: return .albums
        case .utilities: return .utilities
        }
    }

    // MARK: Restoration

    /// A string for `@SceneStorage` (FS-01.07: the window reopens on its row).
    var storageKey: String {
        switch self {
        case .source(let id): "source:" + id
        case .album(let id): "album:" + id
        case .smartAlbum(let id): "smartAlbum:" + id
        default: String(describing: self)
        }
    }

    /// Nil for a row this version no longer has (a window saved on Video
    /// Projects): the window then opens on its tab's first place.
    init?(storageKey: String) {
        if storageKey.hasPrefix("source:") {
            let id = String(storageKey.dropFirst("source:".count))
            guard !id.isEmpty else { return nil }
            self = .source(id)
            return
        }
        if storageKey.hasPrefix("album:") {
            let id = String(storageKey.dropFirst("album:".count))
            guard !id.isEmpty else { return nil }
            self = .album(id)
            return
        }
        if storageKey.hasPrefix("smartAlbum:") {
            let id = String(storageKey.dropFirst("smartAlbum:".count))
            guard !id.isEmpty else { return nil }
            self = .smartAlbum(id)
            return
        }
        let fixed: [SidebarItem] = Self.libraryRows + Self.collectionRows + [.utilities] + Self.utilityRows
        guard let match = fixed.first(where: { $0.storageKey == storageKey }) else { return nil }
        self = match
    }

    /// A restored row whose source or smart album is gone falls back to All
    /// Photos rather than an empty content area.
    /// `albumIds` nil: the albums are not read yet, so an album row stays.
    func isAvailable(sourceIds: [String], smartAlbumIds: [String], albumIds: [String]? = nil) -> Bool {
        switch self {
        case .source(let id): sourceIds.contains(id)
        case .album(let id): albumIds?.contains(id) ?? true
        case .smartAlbum(let id): smartAlbumIds.contains(id)
        default: true
        }
    }
}
