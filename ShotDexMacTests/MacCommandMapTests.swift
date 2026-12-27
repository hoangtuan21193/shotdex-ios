import Foundation
@testable import ShotDex
import SwiftUI
import Testing

/// The menu bar's map (FS-18.01b §1–2) over `MacCommand`, the list the menus
/// and the toolbars of Library, Viewer and the culling pass take their
/// words and keys from — iterated, never a hand-written list (AC-17, AC-18).
@MainActor
struct MacCommandMapTests {
    /// AC-17: every toolbar command has its menu-bar row, under the same words.
    @Test func everyToolbarCommandIsInTheMenuBar() {
        let onToolbars = MacCommand.allCases.filter { !$0.toolbars.isEmpty }
        // Each toolbar has commands: an empty one would mean the list lost it.
        for toolbar in MacCommand.Toolbar.allCases {
            #expect(onToolbars.contains { $0.toolbars.contains(toolbar) }, "no command listed for the \(toolbar) toolbar")
        }
        for command in onToolbars {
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
            (.back, .viewer), (.zoomToFit, .viewer), (.favorite, .viewer), (.share, .viewer), (.markup, .viewer),
            (.toggleInspector, .viewer),
            (.back, .cull), (.asLoupe, .cull), (.asGrid, .cull), (.rating, .cull), (.pick, .cull), (.reject, .cull),
            (.cullShow, .cull), (.undo, .cull), (.moveToTrash, .cull),
        ]
        for (command, toolbar) in expected {
            #expect(command.toolbars.contains(toolbar), "\(command) left the \(toolbar) toolbar's list")
        }
    }

    /// AC-18: no key runs two commands.
    @Test func noKeyBoundTwice() {
        let bound = Dictionary(grouping: MacCommand.allCases.filter { $0.key != nil }, by: { VideoShortcut.label($0.key!) })
        for (key, commands) in bound where commands.count > 1 {
            Issue.record("\(key) runs \(commands)")
        }
    }

    /// AC-18 for the pages (Combine, Resize, Compress, a burst's frames):
    /// their own keys take none of the menu bar's.
    @Test func pageKeysTakeNoMenuKey() {
        for page in MacPageKey.allCases {
            let clashes = MacCommand.allCases.filter { $0.key == page.key }
            #expect(clashes.isEmpty, "\(page) (\(VideoShortcut.label(page.key))) is also \(clashes)")
        }
        let keys = MacPageKey.allCases.map(\.key)
        #expect(Set(keys).count == keys.count)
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
        for used in [MacCommand.back, .undo, .moveToTrash] {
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
    }

    /// The photo editor and the Video Studio left the menu bar (intent
    /// library-focus): no row, and their keys run nothing.
    @Test func noEditorOrStudioRow() {
        let titles = MacCommand.allCases.map(\.title)
        for gone in ["Edit", "Copy Edits", "Paste Edits", "Show Original", "New Video Project", "Video Studio", "Done"] {
            #expect(!titles.contains(gone), "\(gone)")
        }
        let keys = Set(MacCommand.allCases.compactMap { $0.key.map(VideoShortcut.label) })
        for gone in ["⌘E", "⇧⌘C", "⇧⌘V", "⇧⌘S", "⌥⌘V", "⌘↩", "\\"] { #expect(!keys.contains(gone), "\(gone)") }
        #expect(MacCommand.revertToOriginal.menu == .edit)
        #expect(!MacSidebarItem.utilities.map(\.title).contains("Video Projects"))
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
            (.undo, "⌘Z"), (.redo, "⇧⌘Z"), (.search, "⌘F"), (.asGrid, "⌘1"), (.asList, "⌘2"),
            (.filterAndSort, "⇧⌘L"), (.toggleSidebar, "⌃⌘S"), (.toggleInspector, "⌥⌘I"), (.playSlideshow, "⌥⌘S"),
            (.getInfo, "⌘I"), (.rotateCounterclockwise, "⌘R"), (.rotateClockwise, "⌥⌘R"),
            (.favorite, "."), (.pick, "P"), (.reject, "X"), (.clearFlag, "U"), (.startCullingPass, "⌥⌘P"),
            (.hidePhotos, "⌘L"), (.moveToTrash, "⌘⌫"), (.back, "⌘["), (.forward, "⌘]"),
            (.goAllPhotos, "⌥⌘1"), (.goStatistics, "⌥⌘6"), (.goBackup, "⌥⌘B"), (.activity, "⌥⌘0"),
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
}
