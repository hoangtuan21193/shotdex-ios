import Foundation

/// The menu bar's map as data (FS-18.01b §1–2, board `MAC_MenuBar`): every
/// command with a key, and every command a toolbar shows, with its menu, its
/// words and its key. The menus and the toolbars of Library, Viewer and the
/// culling pass take their words and keys from here, so a toolbar
/// button cannot exist without its menu row (AC-17) and no key can land on two
/// commands of one window (AC-18) — `MacCommandMapTests` iterates this list.
enum MacCommand: String, CaseIterable, Identifiable, Sendable {
    // ShotDex (the system's rows)
    case settings, hideApp, hideOthers, quit
    // File
    case addFolder, importFromCard, connectToServer, newSmartAlbum, findCommonPhotos
    case showInFinder, uploadToServer, share, saveAndExport, close
    // Edit
    case undo, redo, cut, copy, paste, selectAll, deselectAll
    case revertToOriginal, search, advancedSearch
    // View
    case asGrid, asList, asLoupe, filterAndSort, toggleSidebar, toggleInspector
    case cullShow, zoomToFit, actualSize, gridZoomIn, gridZoomOut, playSlideshow, enterFullScreen
    // Image
    case quickLook, getInfo, rotateCounterclockwise, rotateClockwise, favorite, rating
    case pick, reject, clearFlag, startCullingPass, hidePhotos, moveToTrash
    case markup
    // Go
    case back, forward, goAllPhotos, goFavorites, goVideos, goRAW, goRecentlyAdded, goStatistics
    case goBackup, chooseDate
    // Window
    case minimize, activity

    var id: String { rawValue }

    typealias Key = VideoShortcut.Key

    /// Where the row is.
    var menu: Menu {
        switch self {
        case .settings, .hideApp, .hideOthers, .quit: .app
        case .addFolder, .importFromCard, .connectToServer, .newSmartAlbum, .findCommonPhotos,
             .showInFinder, .uploadToServer, .share, .saveAndExport, .close: .file
        case .undo, .redo, .cut, .copy, .paste, .selectAll, .deselectAll,
             .revertToOriginal, .search, .advancedSearch: .edit
        case .asGrid, .asList, .asLoupe, .filterAndSort, .toggleSidebar, .toggleInspector,
             .cullShow, .zoomToFit, .actualSize, .gridZoomIn, .gridZoomOut, .playSlideshow, .enterFullScreen: .view
        case .quickLook, .getInfo, .rotateCounterclockwise, .rotateClockwise, .favorite, .rating,
             .pick, .reject, .clearFlag, .startCullingPass, .hidePhotos, .moveToTrash, .markup: .image
        case .back, .forward, .goAllPhotos, .goFavorites, .goVideos, .goRAW, .goRecentlyAdded, .goStatistics,
             .goBackup, .chooseDate: .go
        case .minimize, .activity: .window
        }
    }

    enum Menu: String, CaseIterable, Sendable {
        case app, file, edit, view, image, go, window, help
    }

    /// The toolbars that show it (boards `MAC_Library`, `MAC_Viewer`, `MAC_Cull`).
    var toolbars: Set<Toolbar> {
        switch self {
        case .toggleSidebar: [.library]
        case .back: [.library, .viewer, .cull]
        case .forward, .filterAndSort, .asList, .playSlideshow, .chooseDate: [.library]
        case .asGrid: [.library, .cull]
        case .asLoupe, .cullShow, .rating, .pick, .reject: [.cull]
        case .share: [.library, .viewer]
        case .toggleInspector: [.library, .viewer]
        case .zoomToFit, .actualSize, .favorite, .markup: [.viewer]
        case .undo, .moveToTrash: [.cull]
        default: []
        }
    }

    enum Toolbar: String, CaseIterable, Sendable {
        case library, viewer, cull
    }

    /// The key. A key with no modifier (`.` `P` `X` `U`) is the grid's or
    /// the pass's own — a menu key without ⌘ would take the
    /// letters typed in a field — so its row shows none; it is listed here all
    /// the same, so no other command can take it.
    var key: Key? {
        switch self {
        case .settings: Key(input: .character(","), modifiers: [.command])
        case .hideApp: Key(input: .character("h"), modifiers: [.command])
        case .hideOthers: Key(input: .character("h"), modifiers: [.option, .command])
        case .quit: Key(input: .character("q"), modifiers: [.command])
        case .addFolder: Key(input: .character("o"), modifiers: [.shift, .command])
        case .importFromCard: Key(input: .character("i"), modifiers: [.shift, .command])
        case .connectToServer: Key(input: .character("k"), modifiers: [.command])
        case .newSmartAlbum: Key(input: .character("n"), modifiers: [.option, .command])
        case .findCommonPhotos: Key(input: .character("f"), modifiers: [.shift, .command])
        case .showInFinder: Key(input: .character("r"), modifiers: [.shift, .command])
        case .uploadToServer: Key(input: .character("u"), modifiers: [.shift, .command])
        case .saveAndExport: Key(input: .character("e"), modifiers: [.shift, .command])
        case .close: Key(input: .character("w"), modifiers: [.command])
        case .undo: Key(input: .character("z"), modifiers: [.command])
        case .redo: Key(input: .character("z"), modifiers: [.shift, .command])
        case .cut: Key(input: .character("x"), modifiers: [.command])
        case .copy: Key(input: .character("c"), modifiers: [.command])
        case .paste: Key(input: .character("v"), modifiers: [.command])
        case .selectAll: Key(input: .character("a"), modifiers: [.command])
        case .deselectAll: Key(input: .character("a"), modifiers: [.shift, .command])
        case .search: Key(input: .character("f"), modifiers: [.command])
        case .asGrid: Key(input: .character("1"), modifiers: [.command])
        case .asList: Key(input: .character("2"), modifiers: [.command])
        case .filterAndSort: Key(input: .character("l"), modifiers: [.shift, .command])
        case .toggleSidebar: Key(input: .character("s"), modifiers: [.control, .command])
        case .toggleInspector: Key(input: .character("i"), modifiers: [.option, .command])
        case .zoomToFit: Key(input: .character("0"), modifiers: [.command])
        case .actualSize: Key(input: .character("9"), modifiers: [.command])
        // ⌘+ is ⌘= on the key (the label reads "+").
        case .gridZoomIn: Key(input: .character("="), modifiers: [.command])
        case .gridZoomOut: Key(input: .character("-"), modifiers: [.command])
        case .playSlideshow: Key(input: .character("s"), modifiers: [.option, .command])
        case .enterFullScreen: Key(input: .character("f"), modifiers: [.control, .command])
        case .quickLook: Key(input: .character("y"), modifiers: [.command])
        case .getInfo: Key(input: .character("i"), modifiers: [.command])
        case .rotateCounterclockwise: Key(input: .character("r"), modifiers: [.command])
        case .rotateClockwise: Key(input: .character("r"), modifiers: [.option, .command])
        case .favorite: Key(input: .character("."))
        case .pick: Key(input: .character("p"))
        case .reject: Key(input: .character("x"))
        case .clearFlag: Key(input: .character("u"))
        case .startCullingPass: Key(input: .character("p"), modifiers: [.option, .command])
        case .hidePhotos: Key(input: .character("l"), modifiers: [.command])
        case .moveToTrash: Key(input: .delete, modifiers: [.command])
        case .back: Key(input: .character("["), modifiers: [.command])
        case .forward: Key(input: .character("]"), modifiers: [.command])
        case .goAllPhotos: Key(input: .character("1"), modifiers: [.option, .command])
        case .goFavorites: Key(input: .character("2"), modifiers: [.option, .command])
        case .goVideos: Key(input: .character("3"), modifiers: [.option, .command])
        case .goRAW: Key(input: .character("4"), modifiers: [.option, .command])
        case .goRecentlyAdded: Key(input: .character("5"), modifiers: [.option, .command])
        case .goStatistics: Key(input: .character("6"), modifiers: [.option, .command])
        case .goBackup: Key(input: .character("b"), modifiers: [.option, .command])
        case .minimize: Key(input: .character("m"), modifiers: [.command])
        case .activity: Key(input: .character("0"), modifiers: [.option, .command])
        // No key (board): Rating's are its rows' 0–5.
        case .share, .revertToOriginal, .advancedSearch, .asLoupe, .cullShow, .rating, .markup, .chooseDate:
            nil
        }
    }

    /// The menu row's words. A row that flips (Show ⇄ Hide) gives the "Show"
    /// form; `title(shown:)` gives the other.
    var title: String {
        switch self {
        case .settings: String(localized: "Settings…", comment: "Mac menu: ShotDex › Settings…")
        case .hideApp: String(localized: "Hide ShotDex", comment: "Mac menu: ShotDex › Hide ShotDex")
        case .hideOthers: String(localized: "Hide Others", comment: "Mac menu: ShotDex › Hide Others")
        case .quit: String(localized: "Quit ShotDex", comment: "Mac menu: ShotDex › Quit ShotDex")
        case .addFolder: String(localized: "Add Folder…", comment: "Mac menu: File › Add Folder…")
        case .importFromCard: String(localized: "Import from Card…", comment: "Mac menu: File › Import from Card… (pick a memory card)")
        case .connectToServer: String(localized: "Connect to Server…", comment: "Mac menu: File › Connect to Server…")
        case .newSmartAlbum: String(localized: "New Smart Album…", comment: "Mac menu: File › New Smart Album…")
        case .findCommonPhotos: String(localized: "Find Common Photos…", comment: "Mac: compare folders for the same photos (FS-19.08)")
        case .showInFinder: String(localized: "Show in Finder", comment: "Mac menu: File › Show in Finder")
        case .uploadToServer: String(localized: "Upload to Server…", comment: "Mac menu: File › Upload to Server…")
        case .share: String(localized: "Share", comment: "Mac toolbar")
        case .saveAndExport: String(localized: "Save and Export…", comment: "Mac menu: File › Save and Export… (one photo: a copy, or a file in a folder)")
        case .close: String(localized: "Close", comment: "Mac menu: File › Close")
        case .undo: String(localized: "Undo", comment: "Mac toolbar and Edit menu")
        case .redo: String(localized: "Redo", comment: "Mac toolbar and Edit menu")
        case .cut: String(localized: "Cut", comment: "Mac menu: Edit › Cut")
        case .copy: String(localized: "Copy", comment: "Mac menu: Edit › Copy")
        case .paste: String(localized: "Paste", comment: "Mac menu: Edit › Paste")
        case .selectAll: String(localized: "Select All", comment: "Mac menu: Edit › Select All")
        case .deselectAll: String(localized: "Deselect All", comment: "Mac menu: Edit › Deselect All")
        case .revertToOriginal: String(localized: "Revert to Original…", comment: "Mac: Edit menu, drop every edit of this photo")
        case .search: String(localized: "Search", comment: "Mac menu: Edit › Search")
        case .advancedSearch: String(localized: "Advanced Search…", comment: "Mac menu: Edit › Advanced Search…")
        case .asGrid: String(localized: "as Grid", comment: "Mac menu: View › as Grid")
        case .asList: String(localized: "as List", comment: "Mac menu: View › as List")
        case .asLoupe: String(localized: "as Loupe", comment: "Mac menu: View › as Loupe (the culling pass, one photo large)")
        case .filterAndSort: String(localized: "Filter and Sort…", comment: "Mac menu: View › Filter and Sort…")
        case .toggleSidebar: String(localized: "Show Sidebar", comment: "Mac menu: View › Show Sidebar")
        case .toggleInspector: String(localized: "Show Inspector", comment: "Mac menu: View › Show Inspector")
        case .cullShow: String(localized: "Show", comment: "Mac culling: which photos the pass visits")
        case .zoomToFit: String(localized: "Zoom to Fit", comment: "Mac menu: View › Zoom to Fit (viewer)")
        case .actualSize: String(localized: "Actual Size", comment: "Mac menu: View › Actual Size (viewer)")
        case .gridZoomIn: String(localized: "Zoom In", comment: "Mac menu: View › Zoom In (the grid: bigger tiles, fewer columns)")
        case .gridZoomOut: String(localized: "Zoom Out", comment: "Mac menu: View › Zoom Out (the grid: smaller tiles, more columns)")
        case .playSlideshow: String(localized: "Play Slideshow", comment: "Mac toolbar")
        case .enterFullScreen: String(localized: "Enter Full Screen", comment: "Mac menu: View › Enter Full Screen")
        case .markup: String(localized: "Markup", comment: "Mac menu: Image › Create › Markup, and the viewer's button: text, shapes, pictures and magnifiers on one photo")
        case .quickLook: String(localized: "Quick Look", comment: "Mac menu: Image › Quick Look")
        case .getInfo: String(localized: "Get Info", comment: "Mac menu: Image › Get Info")
        case .rotateCounterclockwise: String(localized: "Rotate Counterclockwise", comment: "Mac menu: Image › Rotate Counterclockwise (a quarter turn left)")
        case .rotateClockwise: String(localized: "Rotate Clockwise", comment: "Mac menu: Image › Rotate Clockwise (a quarter turn right)")
        case .favorite: String(localized: "Favorite", comment: "Mac menu: Image › Favorite")
        case .rating: String(localized: "Rating", comment: "Mac menu: Image › Rating")
        case .pick: MarkCopy.pick
        case .reject: MarkCopy.reject
        case .clearFlag: MarkCopy.clearFlag
        case .startCullingPass: String(localized: "Start Culling Pass", comment: "Mac menu: Image › Start Culling Pass")
        case .hidePhotos: String(localized: "Hide…", comment: "Mac menu: Image › Hide… (asks how)")
        case .moveToTrash: String(localized: "Move to Trash", comment: "Mac menu: Image › Move to Trash")
        case .back: String(localized: "Back", comment: "Mac toolbar")
        case .forward: String(localized: "Forward", comment: "Mac toolbar")
        case .goAllPhotos: MacSidebarItem.allPhotos.title
        case .goFavorites: MacSidebarItem.favorites.title
        case .goVideos: MacSidebarItem.videos.title
        case .goRAW: MacSidebarItem.raw.title
        case .goRecentlyAdded: MacSidebarItem.recentlyAdded.title
        case .goStatistics: MacSidebarItem.statistics.title
        case .goBackup: String(localized: "Backup", comment: "Mac menu: Go › Backup")
        case .chooseDate: String(localized: "Choose Date…", comment: "Mac menu: Go › Choose Date… (On This Day)")
        case .minimize: String(localized: "Minimize", comment: "Mac menu: Window › Minimize")
        case .activity: String(localized: "Activity", comment: "Mac menu: Window › Activity")
        }
    }

    /// A Show ⇄ Hide row's words while its panel is `shown`.
    func title(shown: Bool) -> String {
        guard shown else { return title }
        switch self {
        case .toggleSidebar: return String(localized: "Hide Sidebar", comment: "Mac menu: View › Hide Sidebar")
        case .toggleInspector: return String(localized: "Hide Inspector", comment: "Mac menu: View › Hide Inspector")
        default: return title
        }
    }

    /// A toolbar control's words where they are shorter than the row's: a
    /// picker's choice ("Grid" for View › as Grid, "Fit" for Zoom to Fit) or
    /// a button with no ellipsis (HIG: the toolbar opens what the row opens).
    /// Always words of the row's — `MacCommandMapTests` checks.
    var toolbarTitle: String {
        switch self {
        case .asGrid: String(localized: "Grid", comment: "Mac toolbar view mode")
        case .asList: String(localized: "List", comment: "Mac toolbar view mode")
        case .asLoupe: String(localized: "Loupe", comment: "Mac culling view: one photo large")
        case .zoomToFit: MacViewerZoom.fit.title
        case .actualSize: MacViewerZoom.actual.title
        case .filterAndSort: String(localized: "Filter and Sort", comment: "Mac toolbar")
        case .saveAndExport: String(localized: "Save and Export", comment: "Mac: open the Save and Export sheet")
        case .chooseDate: String(localized: "Choose Date", comment: "Mac On This Day toolbar")
        default: title
        }
    }

    /// The key as a menu draws it (`⌘[`, `⇧⌘E`, `.`), for a tooltip that adds
    /// words of its own; empty for a command with no key.
    var keyLabel: String { key.map(VideoShortcut.label) ?? "" }

    /// `Favorite (.)`, `Save and Export (⇧⌘E)`: a tooltip that says the key.
    var help: String {
        guard let key else { return toolbarTitle }
        return "\(toolbarTitle) (\(VideoShortcut.label(key)))"
    }

    /// A Show ⇄ Hide button's tooltip: `Hide Inspector (⌥⌘I)`.
    func help(shown: Bool) -> String {
        guard let key else { return title(shown: shown) }
        return "\(title(shown: shown)) (\(VideoShortcut.label(key)))"
    }

    /// Go's first six places, in the sidebar's order.
    static let goPlaces: [(command: MacCommand, item: MacSidebarItem)] = [
        (.goAllPhotos, .allPhotos), (.goFavorites, .favorites), (.goVideos, .videos),
        (.goRAW, .raw), (.goRecentlyAdded, .recentlyAdded), (.goStatistics, .statistics),
    ]
}

/// Keys a page's own toolbar binds while the page has the window — Combine,
/// Resize, Compress Videos, a burst's frames, Support. No menu row: the page
/// owns the window while it is up, and the Library's rows that would act on
/// it are off. Their Back (⌘[) and inspector (⌥⌘I) are `MacCommand.back` and
/// `.toggleInspector` (`macKey`); these are the keys only a page has.
/// Listed so `MacCommandMapTests` holds them against the menu bar's keys
/// (AC-18) and `Tools/mac-keymap-check` can tell a mapped key from one typed in.
enum MacPageKey: String, CaseIterable, Sendable {
    /// ⌘↩: the page's committing button — Done, Resize N Photos, Compress, Send.
    case commit
    /// ⌘S: Combine's Save (the panorama is written only then).
    case save

    var key: VideoShortcut.Key {
        switch self {
        case .commit: VideoShortcut.Key(input: .returnKey, modifiers: [.command])
        case .save: VideoShortcut.Key(input: .character("s"), modifiers: [.command])
        }
    }
}
