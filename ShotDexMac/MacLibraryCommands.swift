import AppKit
import SwiftUI

/// What the menu bar can do in the key library window (board `MAC_MenuBar`,
/// FS-18.01b §2): the window publishes it as a focused scene value, so with
/// two library windows each menu command acts on the front one.
struct MacLibraryTarget {
    /// The one photo Save and Export… is of: the viewer's, else the only one selected.
    static func exportedPhoto(viewer: String?, selection: [String]) -> String? {
        viewer ?? (selection.count == 1 ? selection[0] : nil)
    }

    var hasSelection: Bool
    /// On Duplicates: ⌘⌫ deletes its marked photos (nil elsewhere, or with none marked).
    var deleteMarkedDuplicates: (() -> Void)? = nil
    /// A photo is open in the viewer: Resize acts on it.
    var viewerOpen = false
    var showsInspector: Bool
    var sort: SortOption
    var quickLook: () -> Void
    var showInFinder: () -> Void
    var toggleFavorite: () -> Void
    var rate: (Int) -> Void
    var flag: (PhotoFlag?) -> Void
    var moveToTrash: () -> Void
    var hide: () -> Void
    var advancedSearch: () -> Void
    var toggleInspector: () -> Void
    var setSort: (SortOption) -> Void
    /// Image › Start Culling Pass ⌥⌘P (FS-18.02 §7).
    var startCull: () -> Void
    /// Image › Rotate Counterclockwise ⌘R / Rotate Clockwise ⌥⌘R (FS-18.01b §2, AC-20):
    /// the photo in the viewer, else the selection.
    var rotate: (PhotoRotationDirection) -> Void = { _ in }
    /// Image › Resize… (FS-18.04 §4a) — no key: ⌥⌘R is Rotate Clockwise (board `MAC_MenuBar`).
    var resize: () -> Void
    /// Image › Compress Videos… (FS-24, board `MAC_VideoCompress`).
    var compressVideos: () -> Void
    /// Image › Choose Frames… (FS-02.05, board `MAC_BurstFrames`).
    var chooseFrames: () -> Void
    /// Image › Create › Collage… (FS-18.04 §4c).
    var collage: () -> Void
    /// Image › Create › Markup and the viewer's Markup (FS-05.05 §2): the
    /// viewer's photo, else the one photo selected; nil with none, several or a video.
    var markup: (() -> Void)? = nil
    /// Image › Combine Photos › Panorama… (FS-18.04 §4b).
    var panorama: () -> Void
    /// File › Upload to Server… ⇧⌘U (FS-15.02).
    var upload: () -> Void
    /// File › Keep on This Mac… (board `MAC_KeepOnMac`).
    var keep: () -> Void = {}
    /// Go › Back ⌘[ (the toolbar's ◀): the viewer closes, an album goes back to
    /// where it was opened. Nil: nowhere to go back to.
    var back: (() -> Void)? = nil
    /// Edit › Revert to Original…: asks first, for the photo open in the viewer;
    /// nil without a viewer, or when that photo has no edit.
    var revert: (() -> Void)? = nil
    /// File › Save and Export… ⇧⌘E: the viewer's photo, else the one photo
    /// selected; nil with none or several.
    var export: (() -> Void)? = nil
    /// File › Share ▸ (the toolbar's Share): the viewer's photo, else the selection; nil with neither.
    var share: ((NSSharingService) -> Void)? = nil
    /// View › Show Sidebar / Hide Sidebar ⌃⌘S (the toolbar's sidebar button).
    var showsSidebar = true
    /// Nil while a page (viewer, tool, pass) owns the window and hides the sidebar itself.
    var toggleSidebar: (() -> Void)? = nil
    /// View › Zoom In / Zoom Out on the grid (AC-30): nil where no grid shows
    /// or the tiles are already at their biggest / smallest.
    var zoomGridIn: (() -> Void)? = nil
    var zoomGridOut: (() -> Void)? = nil
}

/// Go's way into the front window, whatever it shows (Backup, a server).
struct MacGoTarget {
    var go: (MacSidebarItem) -> Void
    /// On This Day's Choose Date…, nil on any other place.
    var chooseDate: (() -> Void)?
}

extension FocusedValues {
    @Entry var macLibrary: MacLibraryTarget?
    @Entry var macGo: MacGoTarget?
    /// The viewer's zoom while a photo is open (View › Zoom to Fit / Actual Size).
    @Entry var macViewerZoom: Binding<MacViewerZoom>?
}

extension View {
    /// The command's key from the map (`MacCommand.key`). A key with no
    /// modifier is the grid's or the pass's own, never a menu row's: it would
    /// take letters typed in a field.
    @ViewBuilder
    func macKey(_ command: MacCommand) -> some View {
        if let key = command.key, !key.isBare { keyboardShortcut(key) } else { self }
    }

    /// A page's own key (`MacPageKey`): ⌘↩ commits, ⌘S saves. Every page key
    /// has a modifier (`MacCommandMapTests.pageKeysAreTheBoards`), so no typing gate.
    func macKey(_ page: MacPageKey) -> some View {
        keyboardShortcut(page.key)
    }
}

/// The menu bar's library commands: Image (marks, Quick Look, Show in
/// Finder, Move to Trash), Edit (Deselect All, Advanced Search…), View
/// (Sort By, Show Inspector; Filter and Sort… is `MacFilterCommands`) and
/// Go's places. A command with nothing to act on is off, never silent.
/// Words and keys are `MacCommand`'s.
struct MacLibraryCommands: Commands {
    @FocusedValue(\.macLibrary) private var library
    @FocusedValue(\.macViewerZoom) private var viewerZoom
    @FocusedValue(\.macCull) private var cull

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            // Select All ⌘A is the grid's or list's own; this is its pair.
            Button(MacCommand.deselectAll.title) {
                NSApp.sendAction(#selector(NSTableView.deselectAll(_:)), to: nil, from: nil)
            }
            .macKey(.deselectAll)
            .disabled(library?.hasSelection != true)
            Divider()
            // The viewer's photo, as its inspector's Revert to Original (FS-18.01b §2).
            Button(MacCommand.revertToOriginal.title) { library?.revert?() }
                .disabled(library?.revert == nil)
            Divider()
            Button(MacCommand.advancedSearch.title) { library?.advancedSearch() }
                .disabled(library == nil)
        }
        // View › as Grid ⌘1 · as List ⌘2 (FS-18.02 §3); in a culling pass the
        // pass's own: as Loupe · as Grid (board `MAC_Cull`), as List off.
        CommandGroup(before: .toolbar) {
            if let cull {
                Button(MacCommand.asLoupe.title) { cull.isGrid.wrappedValue = false }
                Button(MacCommand.asGrid.title) { cull.isGrid.wrappedValue = true }
                    .macKey(.asGrid)
                Button(MacCommand.asList.title) {}
                    .macKey(.asList)
                    .disabled(true)
            } else {
                Button(MacCommand.asGrid.title) { NotificationCenter.default.post(name: .macViewMode, object: "grid") }
                    .macKey(.asGrid)
                Button(MacCommand.asList.title) { NotificationCenter.default.post(name: .macViewMode, object: "list") }
                    .macKey(.asList)
            }
            Divider()
        }
        CommandGroup(after: .toolbar) {
            Picker(String(localized: "Sort By", comment: "Mac menu: View › Sort By"), selection: Binding(
                get: { library?.sort ?? .dateTakenNewest },
                set: { library?.setSort($0) }
            )) {
                ForEach(SortOption.menuOrders) { option in
                    Text(option.displayName).tag(option)
                }
            }
            .disabled(library == nil)
            if let cull {
                Picker(MacCommand.cullShow.title, selection: cull.show) {
                    ForEach(MacCullShow.allCases) { Text($0.title).tag($0) }
                }
            }
            Divider()
            Button(MacCommand.toggleSidebar.title(shown: library?.showsSidebar ?? true)) { library?.toggleSidebar?() }
                .macKey(.toggleSidebar)
                .disabled(library?.toggleSidebar == nil)
            Button(MacCommand.toggleInspector.title(shown: library?.showsInspector == true)) { library?.toggleInspector() }
                .macKey(.toggleInspector)
                .disabled(library == nil)
            Divider()
            // The culling pass's key legend: hidden with its Hide, brought back here (FS-18.02 §7).
            Button(cull?.showsShortcuts.wrappedValue == false ? String(localized: "Show Shortcut Strip", comment: "Mac menu: View › Show Shortcut Strip (culling)")
                                                               : String(localized: "Hide Shortcut Strip", comment: "Mac menu: View › Hide Shortcut Strip (culling)")) {
                cull?.showsShortcuts.wrappedValue.toggle()
            }
            .disabled(cull == nil)
            Divider()
            // The viewer's zoom, as Photos: ⌘0 fits, ⌘9 is one pixel per pixel; off while the grid shows.
            Button(MacCommand.zoomToFit.title) { viewerZoom?.wrappedValue = .fit }
                .macKey(.zoomToFit)
                .disabled(viewerZoom == nil)
            Button(MacCommand.actualSize.title) { viewerZoom?.wrappedValue = .actual }
                .macKey(.actualSize)
                .disabled(viewerZoom == nil)
            // The grid's tiles (FS-18.02 §1): one column fewer or more; off over the viewer, the list and a page.
            Button(MacCommand.gridZoomIn.title) { library?.zoomGridIn?() }
                .macKey(.gridZoomIn)
                .disabled(library?.zoomGridIn == nil)
            Button(MacCommand.gridZoomOut.title) { library?.zoomGridOut?() }
                .macKey(.gridZoomOut)
                .disabled(library?.zoomGridOut == nil)
            Divider()
            // The toolbar's Play Slideshow (On This Day) comes with the slideshow: off until then.
            Button(MacCommand.playSlideshow.title) {}
                .macKey(.playSlideshow)
                .disabled(true)
        }
        CommandGroup(after: .newItem) {
            Button(MacCommand.showInFinder.title) { library?.showInFinder() }
                .macKey(.showInFinder)
                .disabled(library?.hasSelection != true)
            // The toolbar's Share: the viewer's photo, else the selection.
            Menu(MacCommand.share.title) {
                ForEach(MacPhotoMenu.shareServices, id: \.title) { service in
                    Button(service.menuItemTitle) { library?.share?(service) }
                }
            }
            .disabled(library?.share == nil)
            Button(MacCommand.uploadToServer.title) { library?.upload() }
                .macKey(.uploadToServer)
                .disabled(library?.hasSelection != true)
            // Board `MAC_MenuBar`: copies of drive and server photos kept on this Mac (intent keep-offline Q7).
            Button(MacKeepRequest.menuTitle) { library?.keep() }
                .disabled(library?.hasSelection != true)
            Divider()
            // The viewer's photo or the one selected (board `MAC_Export`).
            Button(MacCommand.saveAndExport.title) { library?.export?() }
                .macKey(.saveAndExport)
                .disabled(library?.export == nil)
        }
    }
}

/// Image's marks and actions on the selection (FS-18.01b §2). The single
/// keys (. Favorite, 0–5, P, X, U) are the grid's and list's own
/// (`MacPhotoMenu.markKey`): a menu key equivalent without ⌘ would not
/// reach the menu from the grid, and would take letters typed in search.
struct MacImageCommands: Commands {
    @FocusedValue(\.macLibrary) private var library
    @FocusedValue(\.macHidden) private var hidden
    /// Utilities › On This Mac in front: ⌘⌫ removes kept copies, never the photos.
    @FocusedValue(\.macOnThisMac) private var onThisMac
    /// A culling pass on screen: the marks and ⌘⌫ act on it (board `MAC_Cull`).
    @FocusedValue(\.macCull) private var cull

    /// The marks act on the selection, or in a pass on the photo on screen.
    private var canMark: Bool { cull != nil || library?.hasSelection == true }

    private func mark(_ action: MarkKeyAction) {
        if let cull { cull.mark(action); return }
        switch action {
        case .rate(let stars): library?.rate(stars)
        case .flag(let flag): library?.flag(flag)
        }
    }

    var body: some Commands {
        CommandMenu(String(localized: "Image", comment: "Mac menu bar: Image menu")) {
            Button(MacCommand.quickLook.title) { library?.quickLook() }
                .macKey(.quickLook)
                .disabled(library?.hasSelection != true)
            Button(MacCommand.getInfo.title) {
                NotificationCenter.default.post(name: .macGetInfo, object: nil)
            }
            .macKey(.getInfo)
            Button(MacCommand.rotateCounterclockwise.title) {
                library?.rotate(.counterclockwise)
            }
            .macKey(.rotateCounterclockwise)
            .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Button(MacCommand.rotateClockwise.title) {
                library?.rotate(.clockwise)
            }
            .macKey(.rotateClockwise)
            .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Divider()
            Button(MacCommand.favorite.title) { library?.toggleFavorite() }
                .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Menu(MacCommand.rating.title) {
                ForEach(0...5, id: \.self) { stars in
                    Button(PhotoMarkMenuTitles.rating(stars)) { mark(.rate(stars)) }
                }
            }
            .disabled(!canMark)
            Button(MacCommand.pick.title) { mark(.flag(.pick)) }
                .disabled(!canMark)
            Button(MacCommand.reject.title) { mark(.flag(.reject)) }
                .disabled(!canMark)
            Button(MacCommand.clearFlag.title) { mark(.flag(nil)) }
                .disabled(!canMark)
            Divider()
            Button(MacCommand.startCullingPass.title) { library?.startCull() }
                .macKey(.startCullingPass)
                .disabled(library == nil)
            Button(String(localized: "Resize…", comment: "Mac menu: Image › Resize… (the selected photos, smaller)")) { library?.resize() }
                .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Button(String(localized: "Compress Videos…", comment: "Mac menu: Image › Compress Videos… (the selected videos to HEVC)")) { library?.compressVideos() }
                .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Button(String(localized: "Choose Frames…", comment: "Mac menu: Image › Choose Frames… (a burst's frames)")) { library?.chooseFrames() }
                .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Menu(String(localized: "Create", comment: "Mac menu: Image › Create (submenu)")) {
                Button(String(localized: "Collage…", comment: "Mac menu: Image › Create › Collage…")) { library?.collage() }
                    .disabled(library?.hasSelection != true)
                Button(MacCommand.markup.title) { library?.markup?() }
                    .disabled(library?.markup == nil)
            }
            .disabled(library == nil)
            Menu(String(localized: "Combine Photos", comment: "Mac menu: Image › Combine Photos (submenu)")) {
                Button(String(localized: "Panorama…", comment: "Mac menu: Image › Combine Photos › Panorama…")) { library?.panorama() }
                    .disabled(library?.hasSelection != true)
            }
            .disabled(library == nil)
            Divider()
            // ⌘L hides; in Collections › Hidden it unhides (board `MAC_Hidden`).
            if let hidden {
                Button(hidden.count == 0 ? String(localized: "Unhide", comment: "Mac Hidden: the Unhide button with nothing selected")
                       : hidden.count == 1 ? String(localized: "Unhide 1 Photo", comment: "Mac Hidden: unhide the selected photo")
                                         : String(localized: "Unhide \(hidden.count) Photos", comment: "Mac Hidden: unhide the selected photos (0 or more than 1)"),
                       action: hidden.unhide)
                    .macKey(.hidePhotos)
                    .disabled(hidden.count == 0)
            } else {
                Button(MacCommand.hidePhotos.title) { library?.hide() }
                    .macKey(.hidePhotos)
                    .disabled(library?.hasSelection != true)
            }
            // In a pass the row reads as the pass's button: `Move 120 Rejected…` (01b §1).
            Button(onThisMac != nil ? MacOnThisMacScreen.removeTitle : cull?.rejectedTitle ?? MacCommand.moveToTrash.title) {
                // ⌘⌫ in a text field is its own: delete to the line's start.
                if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
                    text.deleteToBeginningOfLine(nil)
                } else if let onThisMac {
                    // On This Mac: the kept copies go, the photos stay (board `MAC_OnThisMac`).
                    if onThisMac.count > 0 { onThisMac.remove() } else { NSSound.beep() }
                } else if let cull {
                    // In a pass, ⌘⌫ is Move N Rejected… (board).
                    cull.moveRejected()
                } else if let deleteMarked = library?.deleteMarkedDuplicates {
                    // On Duplicates, ⌘⌫ is its Delete N — never the grid's selection behind it.
                    deleteMarked()
                } else if library?.hasSelection == true {
                    library?.moveToTrash()
                } else {
                    NSSound.beep()
                }
            }
                .macKey(.moveToTrash)
                // Never off: a disabled item still claims ⌘⌫ from a text field.
        }
    }
}

/// Go: Back and Forward (the toolbars' ◀ ▶), every sidebar place, ⌥⌘1…⌥⌘6
/// on the first six (FS-18.01b §2).
struct MacGoCommands: Commands {
    @FocusedValue(\.macGo) private var target
    @FocusedValue(\.macLibrary) private var library
    @FocusedValue(\.macCull) private var cull

    private static let more: [MacSidebarItem] = [.onThisDay, .albums, .duplicates, .collages, .onServer, .onThisMac]

    /// The page in front goes back first: a pass to its place, the viewer to
    /// the grid, an album to where it was opened.
    private var back: (() -> Void)? { cull?.back ?? library?.back }

    var body: some Commands {
        CommandMenu(String(localized: "Go", comment: "Mac menu bar: Go menu")) {
            Button(MacCommand.back.title) { back?() }
                .macKey(.back)
                .disabled(back == nil)
            // A history comes later: off, as the toolbar's ▶.
            Button(MacCommand.forward.title) {}
                .macKey(.forward)
                .disabled(true)
            Divider()
            ForEach(MacCommand.goPlaces.indices, id: \.self) { index in
                let entry = MacCommand.goPlaces[index]
                Button(entry.command.title) { target?.go(entry.item) }
                    .macKey(entry.command)
                    .disabled(target == nil)
            }
            Divider()
            Button(MacCommand.goBackup.title) {
                NotificationCenter.default.post(name: .macShowBackup, object: nil)
            }
            .macKey(.goBackup)
            ForEach(Self.more, id: \.id) { item in
                Button(item.title) { target?.go(item) }
                    .disabled(target == nil)
            }
            Divider()
            // The keyboard's way to another day (no shortcut: ⌥⌘D is the Dock's).
            Button(MacCommand.chooseDate.title) { target?.chooseDate?() }
                .disabled(target?.chooseDate == nil)
        }
    }
}
