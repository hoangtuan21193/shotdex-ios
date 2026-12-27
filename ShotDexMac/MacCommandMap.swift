import Foundation

/// The menu bar's map as data (FS-18.01b §1–2, board `MAC_MenuBar`): every
/// command with a key, and every command a toolbar shows, with its menu, its
/// words and its key. The menus and the toolbars of Library, Viewer, Editor
/// and the culling pass take their words and keys from here, so a toolbar
/// button cannot exist without its menu row (AC-17) and no key can land on two
/// commands of one window (AC-18) — `MacCommandMapTests` iterates this list.
///
/// The Video Studio window's own keys are `VideoShortcut` (its Clip menu), the
/// editor's are `EditorShortcut` (shared with the iPad); both feed the test.
enum MacCommand: String, CaseIterable, Identifiable, Sendable {
    // ShotDex (the system's rows)
    case settings, hideApp, hideOthers, quit
    // File
    case addFolder, importFromCard, connectToServer, newSmartAlbum, findCommonPhotos
    case newVideoProject, showInFinder, uploadToServer, share, saveAndExport, close
    // Edit
    case undo, redo, cut, copy, paste, selectAll, deselectAll, copyEdits, pasteEdits
    case revertToOriginal, search, advancedSearch, syncEdits
    // View
    case asGrid, asList, asLoupe, filterAndSort, toggleSidebar, toggleInspector, showOriginal
    case cullShow, zoomToFit, actualSize, gridZoomIn, gridZoomOut, playSlideshow, enterFullScreen
    // Image
    case edit, quickLook, getInfo, rotateCounterclockwise, rotateClockwise, favorite, rating
    case pick, reject, clearFlag, startCullingPass, hidePhotos, moveToTrash
    case markup
    case editorAdjust, editorCrop, editorMask, editorHeal, editorMarkup, editorDone
    // Go
    case back, forward, goAllPhotos, goFavorites, goVideos, goRAW, goRecentlyAdded, goStatistics
    case goBackup, chooseDate
    // Window
    case minimize, videoStudio, activity

    var id: String { rawValue }

    typealias Key = VideoShortcut.Key

    /// Where the row is. `nil`: a key with no row (a sheet's or a strip's button).
    var menu: Menu? {
        switch self {
        case .settings, .hideApp, .hideOthers, .quit: .app
        case .addFolder, .importFromCard, .connectToServer, .newSmartAlbum, .findCommonPhotos,
             .newVideoProject, .showInFinder, .uploadToServer, .share, .saveAndExport, .close: .file
        case .undo, .redo, .cut, .copy, .paste, .selectAll, .deselectAll, .copyEdits, .pasteEdits,
             .revertToOriginal, .search, .advancedSearch: .edit
        case .syncEdits: nil
        case .asGrid, .asList, .asLoupe, .filterAndSort, .toggleSidebar, .toggleInspector, .showOriginal,
             .cullShow, .zoomToFit, .actualSize, .gridZoomIn, .gridZoomOut, .playSlideshow, .enterFullScreen: .view
        case .edit, .quickLook, .getInfo, .rotateCounterclockwise, .rotateClockwise, .favorite, .rating,
             .pick, .reject, .clearFlag, .startCullingPass, .hidePhotos, .moveToTrash, .markup,
             .editorAdjust, .editorCrop, .editorMask, .editorHeal, .editorMarkup, .editorDone: .image
        case .back, .forward, .goAllPhotos, .goFavorites, .goVideos, .goRAW, .goRecentlyAdded, .goStatistics,
             .goBackup, .chooseDate: .go
        case .minimize, .videoStudio, .activity: .window
        }
    }

    enum Menu: String, CaseIterable, Sendable {
        case app, file, edit, view, image, go, window, help
    }

    /// Which main window the key answers in. `.app`: the menu bar's own rows,
    /// there whichever window is in front.
    var window: Window {
        switch self {
        case .settings, .hideApp, .hideOthers, .quit, .close, .undo, .redo, .cut, .copy, .paste, .selectAll,
             .toggleSidebar, .toggleInspector, .enterFullScreen, .minimize, .videoStudio, .activity:
            .app
        default:
            .library
        }
    }

    enum Window: Sendable, CaseIterable {
        case app, library, videoStudio
    }

    /// The toolbars that show it (boards `MAC_Library`, `MAC_Viewer`, `MAC_Edit`, `MAC_Cull`).
    var toolbars: Set<Toolbar> {
        switch self {
        case .toggleSidebar: [.library, .editor]
        case .back: [.library, .viewer, .editor, .cull]
        case .forward, .filterAndSort, .asList, .playSlideshow, .chooseDate: [.library]
        case .asGrid: [.library, .cull]
        case .asLoupe, .cullShow, .rating, .pick, .reject: [.cull]
        case .share: [.library, .viewer]
        case .toggleInspector: [.library, .viewer, .editor]
        case .zoomToFit: [.viewer, .editor]
        case .actualSize, .favorite, .edit, .markup: [.viewer]
        case .undo: [.editor, .cull]
        case .moveToTrash: [.cull]
        case .redo, .showOriginal, .saveAndExport, .revertToOriginal, .editorAdjust, .editorCrop, .editorMask,
             .editorHeal, .editorMarkup, .editorDone: [.editor]
        default: []
        }
    }

    enum Toolbar: String, CaseIterable, Sendable {
        case library, viewer, editor, cull
    }

    /// The key. A key with no modifier (`.` `P` `X` `U` `\`) is the grid's,
    /// the pass's or the editor's own — a menu key without ⌘ would take the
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
        case .syncEdits: Key(input: .character("s"), modifiers: [.shift, .command])
        case .asGrid: Key(input: .character("1"), modifiers: [.command])
        case .asList: Key(input: .character("2"), modifiers: [.command])
        case .filterAndSort: Key(input: .character("l"), modifiers: [.shift, .command])
        case .toggleSidebar: EditorShortcut.toggleSidebar.key
        case .toggleInspector: Key(input: .character("i"), modifiers: [.option, .command])
        case .showOriginal: EditorShortcut.showOriginal.key
        case .zoomToFit: Key(input: .character("0"), modifiers: [.command])
        case .actualSize: Key(input: .character("9"), modifiers: [.command])
        // ⌘+ is ⌘= on the key (the label reads "+"), as the Video Studio's timeline zoom.
        case .gridZoomIn: Key(input: .character("="), modifiers: [.command])
        case .gridZoomOut: Key(input: .character("-"), modifiers: [.command])
        case .playSlideshow: Key(input: .character("s"), modifiers: [.option, .command])
        case .enterFullScreen: Key(input: .character("f"), modifiers: [.control, .command])
        case .edit: Key(input: .character("e"), modifiers: [.command])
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
        case .editorDone: EditorShortcut.done.key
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
        case .videoStudio: Key(input: .character("v"), modifiers: [.option, .command])
        case .activity: Key(input: .character("0"), modifiers: [.option, .command])
        // No key (board): Rating's are its rows' 0–5; the editor's tool letters come with Image › Editor's keys.
        case .newVideoProject, .share, .revertToOriginal, .advancedSearch, .asLoupe, .cullShow, .rating, .markup,
             .editorAdjust, .editorCrop, .editorMask, .editorHeal, .editorMarkup, .chooseDate:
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
        case .newVideoProject: String(localized: "New Video Project", comment: "Mac menu: File › New Video Project (from the selected photos and videos)")
        case .showInFinder: String(localized: "Show in Finder", comment: "Mac menu: File › Show in Finder")
        case .uploadToServer: String(localized: "Upload to Server…", comment: "Mac menu: File › Upload to Server…")
        case .share: String(localized: "Share", comment: "Mac toolbar")
        case .saveAndExport: String(localized: "Save and Export…", comment: "Mac menu: File › Save and Export… (one photo: a copy, or a file in a folder)")
        case .close: String(localized: "Close", comment: "Mac menu: File › Close")
        case .undo: String(localized: "Undo", comment: "Mac editor toolbar")
        case .redo: String(localized: "Redo", comment: "Mac editor toolbar")
        case .cut: String(localized: "Cut", comment: "Mac menu: Edit › Cut")
        case .copy: String(localized: "Copy", comment: "Mac menu: Edit › Copy")
        case .paste: String(localized: "Paste", comment: "Mac menu: Edit › Paste")
        case .selectAll: String(localized: "Select All", comment: "Mac menu: Edit › Select All")
        case .deselectAll: String(localized: "Deselect All", comment: "Mac menu: Edit › Deselect All")
        case .copyEdits: EditorShortcut.copyEdits.title
        case .pasteEdits: EditorShortcut.pasteEdits.title
        case .revertToOriginal: String(localized: "Revert to Original…", comment: "Mac editor toolbar: drop every edit of this photo")
        case .search: String(localized: "Search", comment: "Mac menu: Edit › Search")
        case .advancedSearch: String(localized: "Advanced Search…", comment: "Mac menu: Edit › Advanced Search…")
        case .syncEdits: String(localized: "Sync Edits", comment: "Mac editor filmstrip: Sync N… (⇧⌘S)")
        case .asGrid: String(localized: "as Grid", comment: "Mac menu: View › as Grid")
        case .asList: String(localized: "as List", comment: "Mac menu: View › as List")
        case .asLoupe: String(localized: "as Loupe", comment: "Mac menu: View › as Loupe (the culling pass, one photo large)")
        case .filterAndSort: String(localized: "Filter and Sort…", comment: "Mac menu: View › Filter and Sort…")
        case .toggleSidebar: String(localized: "Show Sidebar", comment: "Mac menu: View › Show Sidebar (the editor: Presets and History)")
        case .toggleInspector: String(localized: "Show Inspector", comment: "Mac menu: View › Show Inspector")
        case .showOriginal: EditorShortcut.showOriginal.title
        case .cullShow: String(localized: "Show", comment: "Mac culling: which photos the pass visits")
        case .zoomToFit: String(localized: "Zoom to Fit", comment: "Mac menu: View › Zoom to Fit (viewer)")
        case .actualSize: String(localized: "Actual Size", comment: "Mac menu: View › Actual Size (viewer)")
        case .gridZoomIn: String(localized: "Zoom In", comment: "Mac menu: View › Zoom In (the grid: bigger tiles, fewer columns)")
        case .gridZoomOut: String(localized: "Zoom Out", comment: "Mac menu: View › Zoom Out (the grid: smaller tiles, more columns)")
        case .playSlideshow: String(localized: "Play Slideshow", comment: "Mac toolbar")
        case .enterFullScreen: String(localized: "Enter Full Screen", comment: "Mac menu: View › Enter Full Screen")
        case .markup: String(localized: "Markup", comment: "Mac menu: Image › Create › Markup, and the viewer's button: text, shapes, pictures and magnifiers on one photo")
        case .edit: String(localized: "Edit", comment: "Mac viewer toolbar: open the editor")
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
        case .editorAdjust: String(localized: "Adjust", comment: "Mac editor tool")
        case .editorCrop: String(localized: "Crop", comment: "Mac editor tool")
        case .editorMask: String(localized: "Mask", comment: "Mac editor tool")
        case .editorHeal: String(localized: "Heal", comment: "Mac editor tool")
        case .editorMarkup: String(localized: "Markup", comment: "Mac editor tool")
        case .editorDone: EditorShortcut.done.title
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
        case .videoStudio: String(localized: "Video Studio", comment: "Mac menu: Window › Video Studio")
        case .activity: String(localized: "Activity", comment: "Mac menu: Window › Activity")
        }
    }

    /// A Show ⇄ Hide row's words while its panel is `shown`.
    func title(shown: Bool) -> String {
        guard shown else { return title }
        switch self {
        case .toggleSidebar: return String(localized: "Hide Sidebar", comment: "Mac menu: View › Hide Sidebar (the editor: Presets and History)")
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
        case .saveAndExport: String(localized: "Save and Export", comment: "Mac editor toolbar: open the Save and Export sheet")
        case .chooseDate: String(localized: "Choose Date", comment: "Mac On This Day toolbar")
        default: title
        }
    }

    /// The toolbar's words in a window under 1100pt (FS-18.01 §4), where the
    /// whole title would push a control into »: the row's first word and its
    /// ellipsis. The whole title stays the tooltip and what VoiceOver reads.
    var narrowToolbarTitle: String {
        switch self {
        case .revertToOriginal: String(localized: "Revert…", comment: "Mac editor toolbar: Revert to Original… in a narrow window")
        default: toolbarTitle
        }
    }

    /// The key as a menu draws it (`⌘[`, `⇧⌘E`, `.`), for a tooltip that adds
    /// words of its own; empty for a command with no key.
    var keyLabel: String { key.map(VideoShortcut.label) ?? "" }

    /// `Show Original (\)`, `Save and Export (⇧⌘E)`: a tooltip that says the key.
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

    /// The editor's tools in toolbar order, each with its Image › Editor row.
    static let editorTools: [(command: MacCommand, tool: MacEditorModel.Tool)] = [
        (.editorAdjust, .adjust), (.editorCrop, .crop), (.editorMask, .mask), (.editorHeal, .heal), (.editorMarkup, .markup),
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

    /// The one menu command that may share the key: the editor's Done is
    /// ⌘↩ too, and the editor and a page never have the window together.
    var sharesKeyWith: MacCommand? {
        switch self {
        case .commit: .editorDone
        case .save: nil
        }
    }
}
