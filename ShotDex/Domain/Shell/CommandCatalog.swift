import Foundation

/// Every command the app's lists can show — the iPad menu bar, a selection's
/// ⋯, a tile's long-press menu and the viewer's ⋯ — as **one** vocabulary
/// (FS-21 K5, AC-38; FS-21.01b §5: the phone has every iPad command).
///
/// The lists are built from `CommandCatalog`, never by a layout: there is no
/// "iPad-only" row. The few-windows rule (user 2026-11-23) took away the two
/// exceptions FS-21 once allowed — Open in New Window / New Window (⌥⌘O) and
/// the Activity window — so no command here exists only where there is a
/// menu bar. A menu-bar row's way on the iPhone is `phonePath`.
///
/// Keys follow the iPad board `IP_MenuBar` and the Mac's `MacCommand` (same
/// key, same command); the editor's keys are `EditorShortcut`'s, shared with
/// the Mac. A key with no modifier (`.`, `P`, `X`, `U`, `0`–`5`, `\`) stays on
/// the screen's own hidden buttons (K7): in the menu bar it would take the
/// letters typed into a field, so a row shows none.
enum AppCommand: String, CaseIterable, Identifiable, Sendable {
    // ShotDex
    case about, settings
    // File
    case newAlbum, newAlbumWithSelection, newSmartAlbum, newVideoProject, newChart
    case connectToServer, open, exportMenu, uploadToServer, shareMenu, closeWindow, print
    // File › Export
    case exportPhotos, exportUnmodifiedOriginals, exportEXIF, saveToPhotos
    // Edit
    case undo, redo, cut, copy, paste, selectAll, deselectAll
    case copyEdits, pasteEdits, syncEdits, revertToOriginal, search, advancedSearch
    // View
    case asGrid, asList, sortBy, filter, filterAndSort, showFilterBar
    case zoomIn, zoomOut, showInfoOnThumbnails, showFileTypeBadges, groupByDay
    case showOriginal, toggleSidebar, toggleInspector, playSlideshow
    // Image
    case edit, compare, quickLook, getInfo, rotateCounterclockwise, rotateClockwise
    case favorite, rating, pick, reject, clearFlag, startCullingPass, captionKeywords
    case adjustDate, adjustLocation, create, combine, resize
    case deleteRejected, duplicate, hide, delete
    // Image › Create
    case createCollage, createVideo, markup
    // Go
    case back, forward, goAllPhotos, goFavorites, goVideos, goRAW, goRecentlyAdded
    case goOnThisDay, goAlbums, goStatistics, goDuplicates, goCollages, goVideoProjects, goOnServer, goToDate
    // Window
    case videoStudio
    // Help
    case help, searchSyntax, keyboardShortcuts, support

    // Rows only the touch lists carry (no menu-bar row of their own).
    /// Rating ▸ and Flag ▸ drawn together (`PhotoMarkMenus`).
    case marks
    case share, compressVideos, addToCollection, lightroomEdits, keepOnDevice
    case removeFromAlbum, showInLibrary, cullFromHere, liveText, saveAsVideo, trim
    case showOnMap, showInAllPhotos, viewPanorama, chooseFrames, slideshow

    var id: String { rawValue }

    typealias Key = VideoShortcut.Key

    /// The menu-bar menus, left to right (board `IP_MenuBar`, FS-21.01 §7).
    enum Menu: String, CaseIterable, Sendable {
        case app, file, edit, view, image, go, window, help
    }

    /// Who draws the row.
    enum Origin: Equatable, Sendable {
        /// The system's own row (About, Undo, Cut, Close Window): iPadOS puts
        /// it in the menu bar for every app.
        case system
        /// Drawn and run by ShotDex.
        case app
        /// On the board, not built yet: the plan task that brings it.
        case pending(task: Int)
    }

    /// Where a command lives on the iPhone (FS-21.01b §5). The menu bar is a
    /// shortcut to these, never the only way.
    enum PhonePath: Equatable, Sendable {
        /// A row of one of the touch lists below.
        case list(CommandCatalog.Surface)
        /// A tab, the Library's toolbar or ⋯, a screen's own control.
        case screen(String)
        /// The system's (Undo, Copy, About): every app has it.
        case system
        /// Window chrome that has no meaning on a phone — the sidebar and
        /// the inspector are tabs and sheets there.
        case frameChrome
    }

    var origin: Origin {
        switch self {
        case .about, .undo, .redo, .cut, .copy, .paste, .closeWindow: .system
        case .settings, .newSmartAlbum, .newVideoProject, .connectToServer, .exportMenu, .exportPhotos, .exportEXIF,
             .search, .advancedSearch, .toggleSidebar, .toggleInspector, .getInfo,
             .edit, .compare, .favorite, .rating, .pick, .reject, .clearFlag, .startCullingPass, .captionKeywords,
             .adjustDate, .adjustLocation, .create, .createCollage, .createVideo, .markup, .combine, .resize,
             .duplicate, .hide, .delete,
             // The phone's ⋯ rows (FS-21.01b §5, row 22e, tasks 40–41).
             .rotateCounterclockwise, .rotateClockwise, .print, .goToDate,
             // Grid / List (row 22e2, task 39).
             .asGrid, .asList,
             .back, .goAllPhotos, .goFavorites, .goVideos, .goRAW, .goRecentlyAdded,
             .goOnThisDay, .goAlbums, .goStatistics, .goDuplicates, .goCollages, .goVideoProjects, .goOnServer,
             // The editor's rows, answered by the editor while it is up
             // (`CommandCatalog.editorMenuBar`, row 23b, task 48).
             .copyEdits, .pasteEdits, .syncEdits, .revertToOriginal, .showOriginal:
            .app
        // The touch lists' own rows are all built.
        case .marks, .share, .compressVideos, .addToCollection, .lightroomEdits, .keepOnDevice,
             .removeFromAlbum, .showInLibrary, .cullFromHere, .liveText, .saveAsVideo, .trim,
             .showOnMap, .showInAllPhotos, .viewPanorama, .chooseFrames, .slideshow:
            .app
        // Albums in the sidebar's + (row 22d, task 32).
        case .newAlbum, .newAlbumWithSelection: .pending(task: 32)
        case .newChart, .open, .uploadToServer, .shareMenu, .exportUnmodifiedOriginals, .saveToPhotos: .pending(task: 32)
        // ⌘A / ⇧⌘A would take the system's Select All from every text field;
        // they come with the selection on the toolbar (⌘/⇧-tap, task 35).
        case .selectAll, .deselectAll: .pending(task: 35)
        case .sortBy, .filter, .filterAndSort, .showFilterBar, .showInfoOnThumbnails, .showFileTypeBadges, .groupByDay:
            .pending(task: 38)
        case .zoomIn, .zoomOut: .pending(task: 30)
        case .playSlideshow, .quickLook: .pending(task: 43)
        case .deleteRejected: .pending(task: 32)
        case .forward: .pending(task: 43)
        case .videoStudio: .pending(task: 71)
        case .help, .searchSyntax, .keyboardShortcuts, .support: .pending(task: 62)
        }
    }

    /// Drawn in the menu bar by ShotDex today.
    var isBuilt: Bool { origin == .app }

    var menu: Menu? {
        switch self {
        case .about, .settings: .app
        case .newAlbum, .newAlbumWithSelection, .newSmartAlbum, .newVideoProject, .newChart, .connectToServer, .open,
             .exportMenu, .uploadToServer, .shareMenu, .closeWindow, .print,
             .exportPhotos, .exportUnmodifiedOriginals, .exportEXIF, .saveToPhotos:
            .file
        case .undo, .redo, .cut, .copy, .paste, .selectAll, .deselectAll, .copyEdits, .pasteEdits, .syncEdits,
             .revertToOriginal, .search, .advancedSearch:
            .edit
        case .asGrid, .asList, .sortBy, .filter, .filterAndSort, .showFilterBar, .zoomIn, .zoomOut,
             .showInfoOnThumbnails, .showFileTypeBadges, .groupByDay, .showOriginal, .toggleSidebar,
             .toggleInspector, .playSlideshow:
            .view
        case .edit, .compare, .quickLook, .getInfo, .rotateCounterclockwise, .rotateClockwise, .favorite, .rating,
             .pick, .reject, .clearFlag, .startCullingPass, .captionKeywords, .adjustDate, .adjustLocation,
             .create, .createCollage, .createVideo, .markup, .combine, .resize, .deleteRejected, .duplicate, .hide, .delete:
            .image
        case .back, .forward, .goAllPhotos, .goFavorites, .goVideos, .goRAW, .goRecentlyAdded, .goOnThisDay,
             .goAlbums, .goStatistics, .goDuplicates, .goCollages, .goVideoProjects, .goOnServer, .goToDate:
            .go
        case .videoStudio: .window
        case .help, .searchSyntax, .keyboardShortcuts, .support: .help
        case .marks, .share, .compressVideos, .addToCollection, .lightroomEdits, .keepOnDevice,
             .removeFromAlbum, .showInLibrary, .cullFromHere, .liveText, .saveAsVideo, .trim,
             .showOnMap, .showInAllPhotos, .viewPanorama, .chooseFrames, .slideshow:
            nil
        }
    }

    /// The key, as the board writes it. Bare keys are listed so nothing else
    /// takes them; the menu bar draws a row's key only when it has ⌘ or ⌃.
    var key: Key? {
        switch self {
        case .settings: Key(input: .character(","), modifiers: [.command])
        case .newAlbum: Key(input: .character("n"), modifiers: [.command])
        case .newAlbumWithSelection: Key(input: .character("n"), modifiers: [.shift, .command])
        case .newSmartAlbum: Key(input: .character("n"), modifiers: [.option, .command])
        case .connectToServer: Key(input: .character("k"), modifiers: [.command])
        case .open: Key(input: .character("o"), modifiers: [.command])
        case .uploadToServer: Key(input: .character("u"), modifiers: [.shift, .command])
        case .closeWindow: Key(input: .character("w"), modifiers: [.command])
        case .print: Key(input: .character("p"), modifiers: [.command])
        case .exportPhotos: Key(input: .character("e"), modifiers: [.shift, .command])
        case .exportUnmodifiedOriginals: Key(input: .character("e"), modifiers: [.option, .shift, .command])
        case .undo: EditorShortcut.undo.key
        case .redo: EditorShortcut.redo.key
        case .cut: Key(input: .character("x"), modifiers: [.command])
        case .copy: Key(input: .character("c"), modifiers: [.command])
        case .paste: Key(input: .character("v"), modifiers: [.command])
        case .selectAll: Key(input: .character("a"), modifiers: [.command])
        case .deselectAll: Key(input: .character("a"), modifiers: [.shift, .command])
        case .copyEdits: EditorShortcut.copyEdits.key
        case .pasteEdits: EditorShortcut.pasteEdits.key
        case .search: Key(input: .character("f"), modifiers: [.command])
        case .asGrid: Key(input: .character("1"), modifiers: [.command])
        case .asList: Key(input: .character("2"), modifiers: [.command])
        case .filterAndSort: Key(input: .character("l"), modifiers: [.shift, .command])
        case .zoomIn: Key(input: .character("="), modifiers: [.command])
        case .zoomOut: Key(input: .character("-"), modifiers: [.command])
        case .showInfoOnThumbnails: Key(input: .character("m"), modifiers: [.shift, .command])
        case .showOriginal: EditorShortcut.showOriginal.key
        case .toggleSidebar: EditorShortcut.toggleSidebar.key
        case .toggleInspector: Key(input: .character("i"), modifiers: [.option, .command])
        case .playSlideshow: Key(input: .character("s"), modifiers: [.option, .command])
        case .edit: Key(input: .character("e"), modifiers: [.command])
        case .compare: Key(input: .character("c"), modifiers: [.option, .command])
        case .quickLook: Key(input: .space)
        case .getInfo: Key(input: .character("i"), modifiers: [.command])
        case .rotateCounterclockwise: Key(input: .character("r"), modifiers: [.command])
        case .rotateClockwise: Key(input: .character("r"), modifiers: [.option, .command])
        case .favorite: Key(input: .character("."))
        case .pick: Key(input: .character("p"))
        case .reject: Key(input: .character("x"))
        case .clearFlag: Key(input: .character("u"))
        case .startCullingPass: Key(input: .character("p"), modifiers: [.option, .command])
        case .captionKeywords: Key(input: .character("k"), modifiers: [.shift, .command])
        case .duplicate: Key(input: .character("d"), modifiers: [.command])
        case .hide: Key(input: .character("l"), modifiers: [.command])
        case .delete: Key(input: .delete, modifiers: [.command])
        case .back: Key(input: .character("["), modifiers: [.command])
        case .forward: Key(input: .character("]"), modifiers: [.command])
        case .goAllPhotos: Key(input: .character("1"), modifiers: [.option, .command])
        case .goFavorites: Key(input: .character("2"), modifiers: [.option, .command])
        case .goVideos: Key(input: .character("3"), modifiers: [.option, .command])
        case .goRAW: Key(input: .character("4"), modifiers: [.option, .command])
        case .goRecentlyAdded: Key(input: .character("5"), modifiers: [.option, .command])
        case .goStatistics: Key(input: .character("6"), modifiers: [.option, .command])
        case .videoStudio: Key(input: .character("v"), modifiers: [.option, .command])
        case .keyboardShortcuts: Key(input: .character("/"), modifiers: [.command])
        default: nil
        }
    }

    /// The key a menu-bar row binds: only one with ⌘ or ⌃ (see the type's note).
    var menuKey: Key? {
        guard let key, key.modifiers.contains(.command) || key.modifiers.contains(.control) else { return nil }
        return key
    }

    /// The menu-bar row's words, as the board writes them. A row that flips
    /// (Show ⇄ Hide) gives the "Show" form; `title(shown:)` the other.
    var title: String {
        switch self {
        case .about: String(localized: "About ShotDex", comment: "iPad menu bar: ShotDex › About ShotDex")
        case .settings: String(localized: "Settings…", comment: "Mac menu: ShotDex › Settings…")
        case .newAlbum: String(localized: "New Album", comment: "iPad menu bar: File › New Album")
        case .newAlbumWithSelection: String(localized: "New Album with Selection", comment: "iPad menu bar: File › New Album with Selection")
        case .newSmartAlbum: String(localized: "New Smart Album…", comment: "Mac menu: File › New Smart Album…")
        case .newVideoProject: String(localized: "New Video Project", comment: "Mac menu: File › New Video Project (from the selected photos and videos)")
        case .newChart: String(localized: "New Chart…", comment: "iPad menu bar: File › New Chart… (Statistics)")
        case .connectToServer: String(localized: "Connect to Server…", comment: "Mac menu: File › Connect to Server…")
        case .open: String(localized: "Open", comment: "iPad menu bar: File › Open (the selected photo)")
        case .exportMenu: String(localized: "Export", table: ExportCopy.table, comment: "Export sheet title")
        case .uploadToServer: String(localized: "Upload to Server…", comment: "Mac menu: File › Upload to Server…")
        case .shareMenu, .share: String(localized: "Share", comment: "Photo command")
        case .closeWindow: String(localized: "Close Window", comment: "iPad menu bar: File › Close Window (the system's)")
        case .print: String(localized: "Print…", comment: "iPad menu bar: File › Print…")
        case .exportPhotos: ExportCopy.command
        case .exportUnmodifiedOriginals: String(localized: "Export Unmodified Originals…", comment: "iPad menu bar: File › Export › Export Unmodified Originals…")
        case .exportEXIF: String(localized: "Export EXIF (CSV)", comment: "Photo command")
        case .saveToPhotos: String(localized: "Save to Photos", comment: "Photo command: copy server originals into the Photos library")
        case .undo: EditorShortcut.undo.title
        case .redo: EditorShortcut.redo.title
        case .cut: String(localized: "Cut", comment: "Mac menu: Edit › Cut")
        case .copy: String(localized: "Copy", comment: "Photo command")
        case .paste: String(localized: "Paste", comment: "Mac menu: Edit › Paste")
        case .selectAll: String(localized: "Select All", comment: "Mac menu: Edit › Select All")
        case .deselectAll: String(localized: "Deselect All", comment: "Mac menu: Edit › Deselect All")
        case .copyEdits: EditorShortcut.copyEdits.title
        case .pasteEdits: EditorShortcut.pasteEdits.title
        case .syncEdits: String(localized: "Sync Edits", comment: "Mac editor filmstrip: Sync N… (⇧⌘S)")
        case .revertToOriginal: String(localized: "Revert to Original…", comment: "Viewer menu and Mac editor toolbar: drop every edit of this photo or video")
        case .search: String(localized: "Search", comment: "Mac menu: Edit › Search")
        case .advancedSearch: String(localized: "Advanced Search…", comment: "Mac menu: Edit › Advanced Search…")
        case .asGrid: String(localized: "as Grid", comment: "Mac menu: View › as Grid")
        case .asList: String(localized: "as List", comment: "Mac menu: View › as List")
        case .sortBy: String(localized: "Sort By", comment: "iPad menu bar: View › Sort By")
        case .filter: String(localized: "Filter", comment: "iPad menu bar: View › Filter")
        case .filterAndSort: String(localized: "Filter and Sort…", comment: "Mac menu: View › Filter and Sort…")
        case .showFilterBar: String(localized: "Show Filter Bar", comment: "iPad menu bar: View › Show Filter Bar")
        case .zoomIn: String(localized: "Zoom In", comment: "Mac menu: View › Zoom In (the grid: bigger tiles, fewer columns)")
        case .zoomOut: String(localized: "Zoom Out", comment: "Mac menu: View › Zoom Out (the grid: smaller tiles, more columns)")
        case .showInfoOnThumbnails: String(localized: "Show Info on Thumbnails", comment: "iPad menu bar: View › Show Info on Thumbnails")
        case .showFileTypeBadges: String(localized: "Show File Type Badges", comment: "iPad menu bar: View › Show File Type Badges")
        case .groupByDay: String(localized: "Group by Day", comment: "iPad menu bar: View › Group by Day")
        case .showOriginal: EditorShortcut.showOriginal.title
        case .toggleSidebar: String(localized: "Show Sidebar", comment: "iPad menu bar: View › Show Sidebar")
        case .toggleInspector: String(localized: "Show Inspector", comment: "iPad Library toolbar")
        case .playSlideshow: String(localized: "Play Slideshow", comment: "Mac toolbar")
        case .edit: String(localized: "Edit", comment: "Photo command")
        case .compare: String(localized: "Compare", comment: "iPad menu bar: Image › Compare (the A/B screen)")
        case .quickLook: String(localized: "Quick Look", comment: "Mac menu: Image › Quick Look")
        case .getInfo: String(localized: "Get Info", comment: "Mac menu: Image › Get Info")
        case .rotateCounterclockwise: String(localized: "Rotate Counterclockwise", comment: "Mac menu: Image › Rotate Counterclockwise (a quarter turn left)")
        case .rotateClockwise: String(localized: "Rotate Clockwise", comment: "Mac menu: Image › Rotate Clockwise (a quarter turn right)")
        case .favorite: String(localized: "Favorite", comment: "Mac menu: Image › Favorite")
        case .rating: MarkCopy.rating
        case .pick: MarkCopy.pick
        case .reject: MarkCopy.reject
        case .clearFlag: MarkCopy.clearFlag
        case .startCullingPass: String(localized: "Start Culling Pass", comment: "Mac menu: Image › Start Culling Pass")
        case .captionKeywords: String(localized: "Caption & Keywords…", table: KeywordCopy.table, comment: "Photo command: edit Photos caption and keywords of the selection (iOS 27)")
        case .adjustDate: String(localized: "Adjust Date & Time…", comment: "Photo command: opens the Adjust Date & Time sheet")
        case .adjustLocation: String(localized: "Adjust Location…", comment: "Photo command: opens the Adjust Location sheet")
        case .create: String(localized: "Create", comment: "iPad menu bar: Image › Create (Collage, Video, Markup)")
        case .createCollage: String(localized: "Create Collage", comment: "Photo command")
        case .createVideo: String(localized: "Create Video", comment: "Photo command")
        case .markup: String(localized: "Markup", comment: "Photo command: put text, shapes and drawings on one photo")
        case .combine: String(localized: "Combine Photos", comment: "Photo command")
        // The menu bar's row opens the Resize screen: an ellipsis (HIG), as
        // the board writes it; the touch lists say "Resize".
        case .resize: String(localized: "Resize…", comment: "iPad menu bar: Image › Resize… (opens the Resize screen)")
        case .deleteRejected: String(localized: "Delete Rejected…", comment: "iPad menu bar: Image › Delete Rejected…")
        case .duplicate: String(localized: "Duplicate", comment: "Photo command")
        case .hide: String(localized: "Hide", comment: "iPad menu bar: Image › Hide")
        case .delete: String(localized: "Delete", comment: "iPad menu bar: Image › Delete")
        case .back: String(localized: "Back", comment: "Mac toolbar")
        case .forward: String(localized: "Forward", comment: "Mac toolbar")
        case .goAllPhotos: String(localized: "All Photos", comment: "iPad sidebar")
        case .goFavorites: String(localized: "Favorites", comment: "iPad sidebar")
        case .goVideos: String(localized: "Videos", comment: "iPad sidebar")
        case .goRAW: String(localized: "RAW", comment: "iPad sidebar")
        case .goRecentlyAdded: String(localized: "Recently Added", comment: "iPad sidebar")
        case .goOnThisDay: String(localized: "On This Day", comment: "iPad sidebar")
        case .goAlbums: String(localized: "Albums", comment: "iPad sidebar")
        case .goStatistics: String(localized: "Statistics", comment: "iPad sidebar")
        case .goDuplicates: String(localized: "Duplicates")
        case .goCollages: String(localized: "Collages")
        case .goVideoProjects: String(localized: "Video Projects", comment: "Utilities row: videos made in the Video Studio")
        case .goOnServer: String(localized: "On Server", comment: "iPad sidebar: photos uploaded to a server (FS-15.02c)")
        case .goToDate: String(localized: "Go to Date…", comment: "iPad menu bar: Go › Go to Date…")
        case .videoStudio: String(localized: "Video Studio", comment: "Mac menu: Window › Video Studio")
        case .help: String(localized: "ShotDex Help", comment: "iPad menu bar: Help › ShotDex Help")
        case .searchSyntax: String(localized: "Search Syntax", comment: "iPad menu bar: Help › Search Syntax")
        case .keyboardShortcuts: String(localized: "Keyboard Shortcuts", comment: "iPad menu bar: Help › Keyboard Shortcuts")
        case .support: String(localized: "ShotDex Support…", comment: "iPad menu bar: Help › ShotDex Support…")
        case .marks: MarkCopy.rating
        case .compressVideos: VideoCompressionCopy.command
        case .addToCollection: String(localized: "Add to Collection", comment: "Photo command")
        case .lightroomEdits: String(localized: "Import Lightroom Edits", comment: "Selection ⋯: turn the Lightroom settings in the photos' .xmp sidecars into ShotDex edits")
        // The row's words name the device (`KeepRequest.menuTitle`, app
        // target); the catalog only orders it.
        case .keepOnDevice: rawValue
        case .removeFromAlbum: String(localized: "Remove from Album")
        case .showInLibrary: String(localized: "Show in Library")
        case .cullFromHere: MarkCopy.cullFromHere
        case .liveText: String(localized: "Select Text or Subject")
        case .saveAsVideo: String(localized: "Save as Video")
        case .trim: String(localized: "Trim")
        case .showOnMap: String(localized: "Show on Map")
        case .showInAllPhotos: String(localized: "Show in All Photos")
        case .viewPanorama: String(localized: "View Panorama")
        case .chooseFrames: String(localized: "Choose Frames…", comment: "Viewer menu: open the frame picker on this burst")
        case .slideshow: String(localized: "Slideshow")
        }
    }

    /// A Show ⇄ Hide row's words while its panel is `shown`.
    func title(shown: Bool) -> String {
        guard shown else { return title }
        switch self {
        case .toggleSidebar: return String(localized: "Hide Sidebar", comment: "iPad sidebar: put the sidebar away (⌃⌘S)")
        case .toggleInspector: return String(localized: "Hide Inspector", comment: "iPad Library toolbar")
        default: return title
        }
    }

    /// Go's places, each with the sidebar row it lands on.
    var sidebarItem: SidebarItem? {
        switch self {
        case .goAllPhotos: .allPhotos
        case .goFavorites: .favorites
        case .goVideos: .videos
        case .goRAW: .raw
        case .goRecentlyAdded: .recentlyAdded
        case .goOnThisDay: .onThisDay
        case .goAlbums: .albums
        case .goStatistics: .statistics
        case .goDuplicates: .duplicates
        case .goCollages: .collages
        case .goVideoProjects: .videoProjects
        case .goOnServer: .onServer
        default: nil
        }
    }

    /// Acts on the photos chosen in the grid (enabled only while some are).
    var needsSelection: Bool {
        switch menu {
        case .image: true
        default: self == .newVideoProject || self == .exportMenu || self == .exportPhotos || self == .exportEXIF || self == .print
        }
    }

    /// The command's way on the iPhone (FS-21.01b §5).
    var phonePath: PhonePath {
        if let surface = CommandCatalog.Surface.allCases.first(where: { CommandCatalog.commands(on: $0).contains(self) }) {
            return .list(surface)
        }
        switch self {
        case .about, .undo, .redo, .cut, .copy, .paste, .closeWindow: return .system
        case .toggleSidebar, .toggleInspector: return .frameChrome
        case .settings: return .screen("Settings gear")
        case .newAlbum, .newSmartAlbum, .newAlbumWithSelection: return .screen("Collections tab +")
        case .newChart: return .screen("Statistics +")
        case .connectToServer: return .screen("Settings › Sources › Add Source")
        case .open: return .screen("tap a tile")
        case .exportMenu, .exportPhotos, .exportUnmodifiedOriginals: return .list(.selectionMenu)
        case .uploadToServer: return .list(.selectionMenu)
        case .shareMenu, .newVideoProject: return .list(.selectionMenu)
        case .saveToPhotos: return .screen("server selection ⋯")
        case .selectAll, .deselectAll: return .list(.selectionMenu)
        case .copyEdits, .pasteEdits, .syncEdits, .showOriginal: return .screen("editor")
        case .search, .advancedSearch: return .screen("Search tab")
        case .asGrid, .asList: return .screen("Library filter menu")
        case .goToDate: return .screen("Library filter menu")
        case .sortBy, .filter, .filterAndSort, .showFilterBar, .showInfoOnThumbnails, .showFileTypeBadges, .groupByDay:
            return .screen("Library filter menu")
        case .zoomIn, .zoomOut: return .screen("pinch on the grid")
        case .playSlideshow: return .list(.viewerMenu)
        case .quickLook: return .screen("tap a tile")
        case .getInfo: return .screen("viewer Info")
        case .compare, .edit: return .screen("selection toolbar")
        case .favorite, .rating, .pick, .reject, .clearFlag: return .list(.selectionMenu)
        case .startCullingPass: return .list(.selectionMenu)
        case .create, .createCollage, .createVideo, .markup, .combine, .resize, .duplicate, .hide: return .list(.selectionMenu)
        case .delete: return .screen("selection bar Delete")
        case .deleteRejected: return .screen("culling summary")
        case .back: return .screen("navigation bar Back")
        case .forward: return .frameChrome
        case .goAllPhotos, .goFavorites, .goVideos, .goRAW, .goRecentlyAdded: return .screen("Library tab")
        case .goOnThisDay, .goAlbums: return .screen("Collections tab")
        case .goStatistics, .goDuplicates, .goCollages, .goVideoProjects, .goOnServer: return .screen("Utilities tab")
        case .videoStudio: return .screen("Utilities › Video Projects")
        case .help, .searchSyntax, .keyboardShortcuts, .support: return .screen("Settings › Help")
        default: return .system
        }
    }
}

/// The lists, in order, built from `AppCommand` (FS-21 K5, AC-38). No list
/// takes a layout: the iPad frame and the phone draw the same rows; a row a
/// screen does not offer (Remove from Album outside an album) is the
/// screen's to leave out, on every device alike.
enum CommandCatalog {
    /// The touch lists, and the menu bar.
    enum Surface: String, CaseIterable, Sendable {
        /// A selection's ⋯ (FS-01.06 §3, FS-01.09 §2).
        case selectionMenu
        /// A tile's long-press / right-click menu (FS-21.01b §6).
        case tileMenu
        /// The viewer's ⋯ (FS-02.04).
        case viewerMenu
    }

    /// Commands that exist on one device class only. Empty: the few-windows
    /// rule (2026-11-23) removed New Window and Activity, the last two.
    static let platformExceptions: [AppCommand] = []

    /// A list's rows, grouped as the menu draws its dividers.
    static func sections(of surface: Surface) -> [[AppCommand]] {
        switch surface {
        case .selectionMenu:
            [
                [.pasteEdits, .combine, .startCullingPass, .createCollage, .createVideo, .markup, .resize, .compressVideos, .exportPhotos,
                 .addToCollection, .captionKeywords, .exportEXIF, .lightroomEdits, .uploadToServer, .print, .duplicate, .keepOnDevice],
                [.selectAll, .favorite, .marks, .adjustDate, .adjustLocation, .copy],
                [.hide, .removeFromAlbum],
            ]
        case .tileMenu:
            [
                [.favorite, .marks, .edit, .share, .copy],
                [.addToCollection, .duplicate, .adjustDate, .adjustLocation],
                [.showInLibrary, .hide, .removeFromAlbum, .delete],
            ]
        case .viewerMenu:
            [
                [.marks, .cullFromHere],
                // Board `PH_ViewerMore`: the turns after Copy, Print… above Slideshow.
                [.addToCollection, .captionKeywords, .duplicate, .copy, .rotateCounterclockwise, .rotateClockwise, .revertToOriginal,
                 .liveText, .saveAsVideo],
                [.trim, .resize, .exportPhotos, .adjustDate, .adjustLocation, .keepOnDevice, .showOnMap],
                [.showInAllPhotos, .viewPanorama, .chooseFrames, .print, .slideshow],
                [.hide],
            ]
        }
    }

    static func commands(on surface: Surface) -> [AppCommand] {
        sections(of: surface).flatMap { $0 }
    }

    /// The viewer's toolbar in the iPad frame (FS-21.02 §3, board
    /// `IP_Viewer`): the capsule between the Zoom popup and the ⋯, in the
    /// board's order. Info, the ⋯ (`viewerMenu`) and Edit stand apart.
    static let viewerToolbar: [AppCommand] = [.favorite, .rotateCounterclockwise, .markup, .share, .delete]

    /// The menu-bar rows a viewer pushed in the frame answers for the photo
    /// on screen (FS-21.01 §7): Go › Back closes it, Image's rows act on that
    /// photo and never on the grid's selection behind it. Every other Image
    /// row is off while it is open.
    static let viewerMenuBar: Set<AppCommand> = [
        .back, .toggleInspector, .getInfo, .edit,
        .rotateCounterclockwise, .rotateClockwise, .revertToOriginal,
        .favorite, .rating, .pick, .reject, .clearFlag,
        .markup, .adjustDate, .adjustLocation, .duplicate, .print, .delete,
    ]

    /// The menu-bar rows the photo editor answers while it is up (FS-21.02
    /// §4, row 23b): the shell's rows step aside behind it, these act on the
    /// photo on the canvas. Their keys are `EditorShortcut`'s — ⇧⌘C / ⇧⌘V
    /// bind here; Show Original's bare `\\` stays on the editor's own layer.
    static let editorMenuBar: [AppCommand] = [.copyEdits, .pasteEdits, .syncEdits, .revertToOriginal, .showOriginal]

    /// What the editor on screen can do now, as plain facts.
    struct EditorFacts: Equatable, Sendable {
        /// The photo carries an edit worth copying.
        var hasEdit: Bool
        /// A copied edit is waiting.
        var hasCopiedEdit: Bool
        /// More than one photo is open together.
        var isMultiPhoto: Bool
        var canRevertToOriginal: Bool
        /// A text layer is being typed into: bare keys and edits wait.
        var isTyping: Bool
        /// Opening, saving: nothing acts.
        var isBusy: Bool
    }

    /// The editor's rows that can act now.
    static func editorEnabled(_ facts: EditorFacts) -> Set<AppCommand> {
        guard !facts.isBusy, !facts.isTyping else { return [] }
        var enabled: Set<AppCommand> = [.showOriginal]
        if facts.hasEdit { enabled.insert(.copyEdits) }
        if facts.hasCopiedEdit { enabled.insert(.pasteEdits) }
        if facts.isMultiPhoto { enabled.insert(.syncEdits) }
        if facts.canRevertToOriginal { enabled.insert(.revertToOriginal) }
        return enabled
    }

    /// A menu-bar row: a command, or a submenu of commands.
    struct MenuRow: Equatable, Sendable {
        let command: AppCommand
        var children: [AppCommand] = []
    }

    /// The menu bar, menu by menu, in groups (board `IP_MenuBar`; the system
    /// rows included so the board can be checked whole). Open in New Window,
    /// New Window and Activity are gone (few-windows rule, 2026-11-23).
    static func menuBar(_ menu: AppCommand.Menu) -> [[MenuRow]] {
        func rows(_ commands: AppCommand...) -> [MenuRow] { commands.map { MenuRow(command: $0) } }
        switch menu {
        case .app:
            return [rows(.about), rows(.settings)]
        case .file:
            return [
                rows(.newAlbum, .newAlbumWithSelection, .newSmartAlbum, .newVideoProject, .newChart),
                rows(.connectToServer),
                rows(.open),
                [MenuRow(command: .exportMenu, children: [.exportPhotos, .exportUnmodifiedOriginals, .exportEXIF, .saveToPhotos]),
                 MenuRow(command: .uploadToServer), MenuRow(command: .shareMenu)],
                rows(.closeWindow, .print),
            ]
        case .edit:
            return [
                rows(.undo, .redo),
                rows(.cut, .copy, .paste, .selectAll, .deselectAll),
                rows(.copyEdits, .pasteEdits, .syncEdits, .revertToOriginal),
                rows(.search, .advancedSearch),
            ]
        case .view:
            return [
                rows(.asGrid, .asList),
                rows(.sortBy, .filter, .filterAndSort, .showFilterBar),
                rows(.zoomIn, .zoomOut, .showInfoOnThumbnails, .showFileTypeBadges, .groupByDay),
                rows(.showOriginal),
                rows(.toggleSidebar, .toggleInspector),
                rows(.playSlideshow),
            ]
        case .image:
            return [
                rows(.edit, .compare, .quickLook, .getInfo),
                rows(.rotateCounterclockwise, .rotateClockwise),
                rows(.favorite, .rating, .pick, .reject, .clearFlag, .startCullingPass, .captionKeywords),
                rows(.adjustDate, .adjustLocation),
                [MenuRow(command: .create, children: [.createCollage, .createVideo, .markup]), MenuRow(command: .combine), MenuRow(command: .resize)],
                rows(.deleteRejected, .duplicate, .hide, .delete),
            ]
        case .go:
            return [
                rows(.back, .forward),
                rows(.goAllPhotos, .goFavorites, .goVideos, .goRAW, .goRecentlyAdded),
                rows(.goOnThisDay, .goAlbums),
                rows(.goStatistics, .goDuplicates, .goCollages, .goVideoProjects, .goOnServer),
                rows(.goToDate),
            ]
        case .window:
            return [rows(.videoStudio)]
        case .help:
            return [rows(.help, .searchSyntax, .keyboardShortcuts), rows(.support)]
        }
    }

    /// What ShotDex draws today: the built rows, empty groups dropped.
    static func builtMenuBar(_ menu: AppCommand.Menu) -> [[MenuRow]] {
        menuBar(menu).compactMap { group in
            let kept = group.compactMap { row -> MenuRow? in
                guard row.command.isBuilt else { return nil }
                guard !row.children.isEmpty else { return row }
                let children = row.children.filter(\.isBuilt)
                return children.isEmpty ? nil : MenuRow(command: row.command, children: children)
            }
            return kept.isEmpty ? nil : kept
        }
    }
}
