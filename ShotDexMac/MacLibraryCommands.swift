import AppKit
import SwiftUI

/// What the menu bar can do in the key library window (board `MAC_MenuBar`,
/// FS-18.01b §2): the window publishes it as a focused scene value, so with
/// two library windows each menu command acts on the front one.
struct MacLibraryTarget {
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
    /// File › New Video Project and Image › Create › Video Project…
    /// (FS-18.04 §5a): the selection, in grid order.
    var videoProject: () -> Void
    /// Image › Combine Photos › Panorama… (FS-18.04 §4b).
    var panorama: () -> Void
    /// File › Upload to Server… ⇧⌘U (FS-15.02).
    var upload: () -> Void
    /// File › Keep on This Mac… (board `MAC_KeepOnMac`).
    var keep: () -> Void = {}
    /// File › Import Lightroom Edits (FS-19.02 §4, AC-53).
    var importLightroomEdits: () -> Void = {}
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

/// The menu bar's library commands: Image (marks, Quick Look, Show in
/// Finder, Move to Trash), Edit (Deselect All, Advanced Search…), View
/// (Sort By, Show Inspector; Filter and Sort… is `MacFilterCommands`) and
/// Go's places. A command with nothing to act on is off, never silent.
struct MacLibraryCommands: Commands {
    @FocusedValue(\.macLibrary) private var library
    @FocusedValue(\.macViewerZoom) private var viewerZoom
    @FocusedValue(\.macCull) private var cull

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            // Select All ⌘A is the grid's or list's own; this is its pair.
            Button(String(localized: "Deselect All", comment: "Mac menu: Edit › Deselect All")) {
                NSApp.sendAction(Selector(("deselectAll:")), to: nil, from: nil)
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(library?.hasSelection != true)
            Button(String(localized: "Advanced Search…", comment: "Mac menu: Edit › Advanced Search…")) { library?.advancedSearch() }
                .disabled(library == nil)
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
            Divider()
            Button(library?.showsInspector == true ? String(localized: "Hide Inspector", comment: "Mac menu: View › Hide Inspector")
                                                   : String(localized: "Show Inspector", comment: "Mac menu: View › Show Inspector")) {
                library?.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(library == nil)
            Divider()
            // The viewer's zoom, as Photos: ⌘0 fits, ⌘9 is one pixel per pixel; off while the grid shows.
            // The culling pass's key legend: hidden with its Hide, brought back here (FS-18.02 §7).
            Button(cull?.showsShortcuts.wrappedValue == false ? String(localized: "Show Shortcut Strip", comment: "Mac menu: View › Show Shortcut Strip (culling)")
                                                               : String(localized: "Hide Shortcut Strip", comment: "Mac menu: View › Hide Shortcut Strip (culling)")) {
                cull?.showsShortcuts.wrappedValue.toggle()
            }
            .disabled(cull == nil)
            Divider()
            Button(String(localized: "Zoom to Fit", comment: "Mac menu: View › Zoom to Fit (viewer)")) { viewerZoom?.wrappedValue = .fit }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(viewerZoom == nil)
            Button(String(localized: "Actual Size", comment: "Mac menu: View › Actual Size (viewer)")) { viewerZoom?.wrappedValue = .actual }
                .keyboardShortcut("9", modifiers: .command)
                .disabled(viewerZoom == nil)
        }
        CommandGroup(after: .newItem) {
            Button(String(localized: "New Video Project", comment: "Mac menu: File › New Video Project (from the selected photos and videos)")) {
                library?.videoProject()
            }
            .disabled(library == nil)
            Divider()
            Button(String(localized: "Show in Finder", comment: "Mac menu: File › Show in Finder")) { library?.showInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(library?.hasSelection != true)
            Button(String(localized: "Upload to Server…", comment: "Mac menu: File › Upload to Server…")) { library?.upload() }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(library?.hasSelection != true)
            // Board `MAC_MenuBar`: copies of drive and server photos kept on this Mac (intent keep-offline Q7).
            Button(MacKeepRequest.menuTitle) { library?.keep() }
                .disabled(library?.hasSelection != true)
            // Lightroom's develop settings in the sidecars become edits — on command only (FS-19.02 §4).
            Button(String(localized: "Import Lightroom Edits", comment: "Mac menu: File › Import Lightroom Edits (the selected photos' .xmp sidecars become ShotDex edits)")) {
                library?.importLightroomEdits()
            }
            .disabled(library?.hasSelection != true)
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

    /// The Video Studio while it is the key window: this menu is Clip then.
    @FocusedValue(\.macVideoStudio) private var videoStudio

    var body: some Commands {
        CommandMenu(videoStudio == nil ? String(localized: "Image", comment: "Mac menu bar: Image menu")
                                       : String(localized: "Clip", comment: "Mac menu bar: the Clip menu, in Image's place while Video Studio is in front")) {
          if let videoStudio {
            MacVideoClipMenu(model: videoStudio)
          } else {
            Button(String(localized: "Quick Look", comment: "Mac menu: Image › Quick Look")) { library?.quickLook() }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(library?.hasSelection != true)
            Button(String(localized: "Get Info", comment: "Mac menu: Image › Get Info")) {
                NotificationCenter.default.post(name: .macGetInfo, object: nil)
            }
            .keyboardShortcut("i", modifiers: .command)
            Button(String(localized: "Rotate Counterclockwise", comment: "Mac menu: Image › Rotate Counterclockwise (a quarter turn left)")) {
                library?.rotate(.counterclockwise)
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Button(String(localized: "Rotate Clockwise", comment: "Mac menu: Image › Rotate Clockwise (a quarter turn right)")) {
                library?.rotate(.clockwise)
            }
            .keyboardShortcut("r", modifiers: [.option, .command])
            .disabled(library?.hasSelection != true && library?.viewerOpen != true)
            Divider()
            Button(String(localized: "Favorite", comment: "Mac menu: Image › Favorite")) { library?.toggleFavorite() }
                .disabled(library?.hasSelection != true)
            Menu(String(localized: "Rating", comment: "Mac menu: Image › Rating")) {
                ForEach(0...5, id: \.self) { stars in
                    Button(PhotoMarkMenuTitles.rating(stars)) { mark(.rate(stars)) }
                }
            }
            .disabled(!canMark)
            Button(MarkCopy.pick) { mark(.flag(.pick)) }
                .disabled(!canMark)
            Button(MarkCopy.reject) { mark(.flag(.reject)) }
                .disabled(!canMark)
            Button(MarkCopy.clearFlag) { mark(.flag(nil)) }
                .disabled(!canMark)
            Divider()
            Button(String(localized: "Start Culling Pass", comment: "Mac menu: Image › Start Culling Pass")) { library?.startCull() }
                .keyboardShortcut("p", modifiers: [.option, .command])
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
                // With nothing selected it says what to select (FS-18.04 §5a).
                Button(String(localized: "Video Project…", comment: "Mac menu: Image › Create › Video Project…")) { library?.videoProject() }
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
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(hidden.count == 0)
            } else {
                Button(String(localized: "Hide…", comment: "Mac menu: Image › Hide… (asks how)")) { library?.hide() }
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(library?.hasSelection != true)
            }
            Button(onThisMac == nil ? String(localized: "Move to Trash", comment: "Mac menu: Image › Move to Trash")
                                    : MacOnThisMacScreen.removeTitle) {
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
                .keyboardShortcut(.delete, modifiers: .command)
                // Never off: a disabled item still claims ⌘⌫ from a text field.
          }
        }
    }
}

/// Go: every sidebar place, ⌥⌘1…⌥⌘6 on the first six (FS-18.01b §2).
struct MacGoCommands: Commands {
    @FocusedValue(\.macGo) private var target

    private static let places: [MacSidebarItem] = MacSidebarItem.library + [.statistics]
    private static let more: [MacSidebarItem] = [.onThisDay, .albums, .duplicates, .collages, .videoProjects, .onServer, .onThisMac]

    var body: some Commands {
        CommandMenu(String(localized: "Go", comment: "Mac menu bar: Go menu")) {
            ForEach(Array(Self.places.enumerated()), id: \.offset) { index, item in
                Button(item.title) { target?.go(item) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.option, .command])
                    .disabled(target == nil)
            }
            Divider()
            Button(String(localized: "Backup", comment: "Mac menu: Go › Backup")) {
                NotificationCenter.default.post(name: .macShowBackup, object: nil)
            }
            .keyboardShortcut("b", modifiers: [.option, .command])
            ForEach(Self.more, id: \.id) { item in
                Button(item.title) { target?.go(item) }
                    .disabled(target == nil)
            }
            Divider()
            // The keyboard's way to another day (no shortcut: ⌥⌘D is the Dock's).
            Button(String(localized: "Choose Date…", comment: "Mac menu: Go › Choose Date… (On This Day)")) { target?.chooseDate?() }
                .disabled(target?.chooseDate == nil)
        }
    }
}
