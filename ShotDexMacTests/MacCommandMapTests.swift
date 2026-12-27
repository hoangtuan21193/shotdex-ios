import Foundation
@testable import ShotDex
import SwiftUI
import Testing

/// The menu bar's map (FS-18.01b §1–2) over `MacCommand`, the list the menus
/// and the toolbars of Library, Viewer, Editor and the culling pass take their
/// words and keys from — iterated, never a hand-written list (AC-17, AC-18).
@MainActor
struct MacCommandMapTests {
    /// AC-17: every toolbar command has its menu-bar row, under the same words.
    @Test func everyToolbarCommandIsInTheMenuBar() {
        let onToolbars = MacCommand.allCases.filter { !$0.toolbars.isEmpty }
        // Each toolbar of the four has commands: an empty one would mean the list lost it.
        for toolbar in MacCommand.Toolbar.allCases {
            #expect(onToolbars.contains { $0.toolbars.contains(toolbar) }, "no command listed for the \(toolbar) toolbar")
        }
        for command in onToolbars {
            #expect(command.menu != nil, "\(command) is on the \(command.toolbars.map(\.rawValue).sorted()) toolbar with no menu row")
            // The toolbar's words are the row's, or a shorter part of them ("Grid" of "as Grid",
            // "Save and Export" of "Save and Export…").
            // The row's last words: "Grid" of "as Grid", "Fit" of "Zoom to Fit" — never a fragment like "Save".
            let row = command.title.replacingOccurrences(of: "…", with: "")
            let button = command.toolbarTitle.replacingOccurrences(of: "…", with: "")
            #expect(row == button || row.hasSuffix(" " + button),
                    "\(command): toolbar says “\(command.toolbarTitle)”, menu says “\(command.title)”")
        }
    }

    /// The toolbar commands this pass put on the menu bar, by name — the list
    /// must not shrink back (board `MAC_MenuBar`).
    @Test func theToolbarsCommandsAreListed() {
        let expected: [(MacCommand, MacCommand.Toolbar)] = [
            (.back, .library), (.forward, .library), (.toggleSidebar, .library), (.asGrid, .library),
            (.asList, .library), (.filterAndSort, .library), (.share, .library), (.toggleInspector, .library),
            (.back, .viewer), (.zoomToFit, .viewer), (.favorite, .viewer), (.share, .viewer), (.edit, .viewer), (.markup, .viewer),
            (.toggleSidebar, .editor), (.undo, .editor), (.redo, .editor), (.showOriginal, .editor),
            (.saveAndExport, .editor), (.revertToOriginal, .editor), (.editorDone, .editor), (.editorCrop, .editor),
            (.back, .cull), (.asLoupe, .cull), (.asGrid, .cull), (.rating, .cull), (.pick, .cull), (.reject, .cull),
            (.cullShow, .cull), (.undo, .cull), (.moveToTrash, .cull),
        ]
        for (command, toolbar) in expected {
            #expect(command.toolbars.contains(toolbar), "\(command) left the \(toolbar) toolbar's list")
        }
    }

    /// AC-18: within one main window no key runs two commands. The Library
    /// window has the menu bar's rows (`.app`), its own and the editor's; the
    /// Video Studio window the menu bar's and its Clip keys (`VideoShortcut`).
    @Test func noKeyBoundTwicePerWindow() {
        for window in [MacCommand.Window.library, .videoStudio] {
            var names: [String: Set<String>] = [:]
            for (key, name) in Self.bindings(in: window) {
                names[VideoShortcut.label(key), default: []].insert(name)
            }
            for (key, bound) in names where bound.count > 1 {
                Issue.record("\(key) runs \(bound.sorted()) in the \(window) window")
            }
        }
    }

    /// AC-18 for the pages (Combine, Resize, Compress, a burst's frames):
    /// their own keys take none of the menu bar's — only the editor's Done
    /// shares ⌘↩, the same verb, and the editor never has the window with a page.
    @Test func pageKeysTakeNoMenuKey() {
        for page in MacPageKey.allCases {
            let clashes = MacCommand.allCases.filter { $0.key == page.key && $0 != page.sharesKeyWith }
            #expect(clashes.isEmpty, "\(page) (\(VideoShortcut.label(page.key))) is also \(clashes)")
            #expect(!EditorShortcut.allCases.contains { $0.key == page.key && $0 != .done },
                    "\(page) takes an editor key")
            if let shared = page.sharesKeyWith { #expect(shared.key == page.key, "\(page) no longer shares \(shared)'s key") }
        }
        let keys = MacPageKey.allCases.map(\.key)
        #expect(Set(keys).count == keys.count)
        // Pages live in the Library window; the Video Studio's keys never meet them, but none clash either.
        for page in MacPageKey.allCases {
            #expect(!Self.bindings(in: .videoStudio).contains { $0.key == page.key }, "\(page) is a Video Studio key too")
        }
    }

    /// A tooltip that adds words of its own (`Back to Library (⌘[ or Esc)`)
    /// takes the key from `keyLabel`; every command those tooltips use has one.
    @Test func keyLabelIsTheMenusKey() {
        for command in MacCommand.allCases {
            #expect(command.keyLabel == (command.key.map(VideoShortcut.label) ?? ""), "\(command)")
            if !command.keyLabel.isEmpty { #expect(command.help.hasSuffix("(\(command.keyLabel))"), "\(command)") }
        }
        #expect(MacCommand.toggleSidebar.keyLabel == "⌃⌘S")
        #expect(MacCommand.favorite.help == "\(MacCommand.favorite.title) (.)")
        for used in [MacCommand.back, .edit, .editorDone, .undo, .moveToTrash] {
            #expect(!used.keyLabel.isEmpty, "\(used)'s tooltip would read “( or Esc)”")
        }
    }

    /// The shared conversion to SwiftUI's key keeps the key and every modifier.
    @Test func keyboardShortcutKeepsKeyAndModifiers() {
        let all = VideoShortcut.Key(input: .character("s"), modifiers: [.command, .option, .control, .shift])
        #expect(all.keyboardShortcut.key == KeyEquivalent("s"))
        #expect(all.keyboardShortcut.modifiers == [.command, .option, .control, .shift])
        #expect(MacPageKey.commit.key.keyboardShortcut.key == .return)
        #expect(MacPageKey.commit.key.keyboardShortcut.modifiers == .command)
        #expect(EditorShortcut.showOriginal.key.keyboardShortcut.modifiers.isEmpty)
    }

    /// The page keys the map took over from the pages (row 24i4): ⌘↩ and ⌘S.
    @Test func pageKeysAreTheBoards() {
        #expect(MacPageKey.allCases.map { VideoShortcut.label($0.key) } == ["⌘↩", "⌘S"])
        #expect(MacPageKey.commit.sharesKeyWith == .editorDone)
        #expect(MacPageKey.save.sharesKeyWith == nil)
    }

    /// AC-18's one exception: ⌘E is Image › Edit in the Library window and
    /// File › Export… while Video Studio is the main window (01b §1).
    @Test func commandEIsEditHereAndExportInTheStudio() {
        let commandE = VideoShortcut.Key(input: .character("e"), modifiers: [.command])
        let library = Self.bindings(in: .library).filter { $0.key == commandE }.map(\.name)
        let studio = Self.bindings(in: .videoStudio).filter { $0.key == commandE }.map(\.name)
        #expect(library == [MacCommand.edit.title])
        #expect(studio == [VideoStudioCopy.shortcutName(.export)])
    }

    /// Save and Export… is of one photo: the viewer's, else the one selected.
    /// With none or several it is dimmed (01b §1).
    @Test func saveAndExportIsOfOnePhoto() {
        #expect(MacCommand.saveAndExport.menu == .file && MacCommand.saveAndExport.keyLabel == "⇧⌘E")
        #expect(MacLibraryTarget.exportedPhoto(viewer: "v", selection: ["a", "b"]) == "v")
        #expect(MacLibraryTarget.exportedPhoto(viewer: nil, selection: ["a"]) == "a")
        #expect(MacLibraryTarget.exportedPhoto(viewer: nil, selection: []) == nil)
        #expect(MacLibraryTarget.exportedPhoto(viewer: nil, selection: ["a", "b"]) == nil)
    }

    /// The menu-bar rows the 01b map gives a key keep it: a key moved by hand
    /// in one place and not in the map would fail here.
    @Test func theStandardMapsKeys() {
        let expected: [(MacCommand, String)] = [
            (.addFolder, "⇧⌘O"), (.connectToServer, "⌘K"), (.newSmartAlbum, "⌥⌘N"), (.findCommonPhotos, "⇧⌘F"),
            (.showInFinder, "⇧⌘R"), (.uploadToServer, "⇧⌘U"), (.saveAndExport, "⇧⌘E"), (.deselectAll, "⇧⌘A"),
            (.copyEdits, "⇧⌘C"), (.pasteEdits, "⇧⌘V"), (.search, "⌘F"), (.asGrid, "⌘1"), (.asList, "⌘2"),
            (.filterAndSort, "⇧⌘L"), (.toggleSidebar, "⌃⌘S"), (.toggleInspector, "⌥⌘I"), (.playSlideshow, "⌥⌘S"),
            (.edit, "⌘E"), (.getInfo, "⌘I"), (.rotateCounterclockwise, "⌘R"), (.rotateClockwise, "⌥⌘R"),
            (.favorite, "."), (.pick, "P"), (.reject, "X"), (.clearFlag, "U"), (.startCullingPass, "⌥⌘P"),
            (.hidePhotos, "⌘L"), (.moveToTrash, "⌘⌫"), (.editorDone, "⌘↩"), (.back, "⌘["), (.forward, "⌘]"),
            (.goAllPhotos, "⌥⌘1"), (.goStatistics, "⌥⌘6"), (.goBackup, "⌥⌘B"), (.videoStudio, "⌥⌘V"), (.activity, "⌥⌘0"),
        ]
        for (command, label) in expected {
            #expect(command.key.map(VideoShortcut.label) == label, "\(command)")
        }
    }

    /// 01b §1: ShotDex's own keys never use ⌃ — only the system's (⌃⌘F, ⌃⌘S) do.
    @Test func noControlKeyOfOurOwn() {
        let systems: Set<MacCommand> = [.enterFullScreen, .toggleSidebar]
        for command in MacCommand.allCases where !systems.contains(command) {
            #expect(command.key?.modifiers.contains(.control) != true, "\(command) uses ⌃")
        }
    }

    /// Go's first six places are the sidebar's, in its order, on ⌥⌘1…⌥⌘6.
    @Test func goPlacesFollowTheSidebar() {
        #expect(MacCommand.goPlaces.map(\.item) == MacSidebarItem.library + [.statistics])
        for (index, entry) in MacCommand.goPlaces.enumerated() {
            #expect(entry.command.title == entry.item.title)
            #expect(entry.command.key == VideoShortcut.Key(input: .character(Character("\(index + 1)")), modifiers: [.option, .command]))
        }
    }

    /// The Show ⇄ Hide rows flip their words, and their tooltips say the key.
    @Test func flippedRowsSayHideWhenShown() throws {
        for command in [MacCommand.toggleSidebar, .toggleInspector] {
            let key = try #require(command.key)
            #expect(command.title(shown: false) == command.title)
            #expect(command.title(shown: true).hasPrefix("Hide"))
            #expect(command.help(shown: true).hasSuffix("(\(VideoShortcut.label(key)))"))
        }
    }

    /// Every tooltip of a command with a key names it: `Save and Export (⇧⌘E)`.
    @Test func helpNamesTheKey() {
        for command in MacCommand.allCases {
            guard let key = command.key else { continue }
            #expect(command.help.hasSuffix("(\(VideoShortcut.label(key)))"), "\(command)")
        }
    }

    /// Only Sync (the filmstrip's ⇧⌘S) is a key without a row.
    @Test func onlySyncHasNoRow() {
        #expect(MacCommand.allCases.filter { $0.menu == nil } == [.syncEdits])
    }

    /// Image › Editor ▸ lists every tool of the editor's toolbar, once.
    @Test func editorToolsAreTheEditorsTools() {
        #expect(MacCommand.editorTools.map(\.tool) == MacEditorModel.Tool.allCases)
        for entry in MacCommand.editorTools {
            #expect(entry.command.toolbars == [.editor])
            #expect(entry.command.menu == .image)
        }
    }

    /// The synonyms below join real rows only: each maps to a title the map has.
    @Test func synonymsNameRealRows() {
        let titles = Set(MacCommand.allCases.map(\.title))
        for title in Self.synonyms.values { #expect(titles.contains(title), "\(title)") }
    }

    /// Every key bound in `window`, with the name of what it runs. A command
    /// listed twice under one name (Undo in Edit and in the studio's list) is one.
    static func bindings(in window: MacCommand.Window) -> [(key: VideoShortcut.Key, name: String)] {
        var out: [(key: VideoShortcut.Key, name: String)] = MacCommand.allCases
            .filter { $0.window == .app || $0.window == window }
            .compactMap { command in command.key.map { (key: $0, name: Self.name(command.title)) } }
        switch window {
        case .library:
            // The editor's own keys are in the Library window too.
            out += EditorShortcut.allCases.map { (key: $0.key, name: Self.name($0.title)) }
                .filter { entry in !out.contains { $0.key == entry.key && $0.name == entry.name } }
        case .videoStudio:
            out += VideoShortcut.allCases.filter(MacVideoClipMenu.isInMenu)
                .compactMap { shortcut in shortcut.key.map { (key: $0, name: Self.name(VideoStudioCopy.shortcutName(shortcut))) } }
            // Undo and Redo are Edit's rows there too (`MacVideoClipMenu.isInMenu`).
        case .app:
            break
        }
        return out
    }

    /// One command, two words: Show Original is the photo editor's name for
    /// what the studio calls Before and After; Done and Cancel are the editor's own.
    static let synonyms: [String: String] = [
        EditorShortcut.showOriginal.title: MacCommand.showOriginal.title,
        EditorShortcut.toggleSidebar.title: MacCommand.toggleSidebar.title,
        EditorShortcut.done.title: MacCommand.editorDone.title,
    ]

    private static func name(_ title: String) -> String { synonyms[title] ?? title }
}
