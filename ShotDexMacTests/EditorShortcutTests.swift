import Foundation
@testable import ShotDex
import Testing

/// AC-23 (FS-18.01b §3): the photo editor's keys are one list,
/// `EditorShortcut`, for the Mac and for the iPad with a keyboard — the Mac
/// menu bar's editor rows take their keys from it, and so does the iPad's
/// `editorKeyboardShortcuts` layer (`PhotoEditorScreen`).
struct EditorShortcutTests {
    @Test func macAndIPadShareOneMap() {
        // The Mac's rows for the editor: each is the shared list's key, not one of its own.
        let macRows: [(MacCommand, EditorShortcut)] = [
            (.undo, .undo), (.redo, .redo), (.copyEdits, .copyEdits), (.pasteEdits, .pasteEdits),
            (.showOriginal, .showOriginal), (.toggleSidebar, .toggleSidebar), (.editorDone, .done),
        ]
        for (command, shortcut) in macRows {
            #expect(command.key == shortcut.key, "\(command) on the Mac is not \(shortcut)'s key")
        }
        // The board's table, key for key.
        let table = Dictionary(uniqueKeysWithValues: EditorShortcut.allCases.map { ($0, $0.keyLabel) })
        #expect(table == [
            .undo: "⌘Z", .redo: "⇧⌘Z", .copyEdits: "⇧⌘C", .pasteEdits: "⇧⌘V", .showOriginal: "\\",
            .toggleSidebar: "⌃⌘S", .zoomFitActual: "Z", .done: "⌘↩", .cancel: "Esc",
        ])
    }

    /// ⌘C, ⌘V and ⌘0 are the system's (text, Photos' actual size); ⌘S and ⌘\
    /// were the iPad's old Save and tools keys (DESIGN.md §10.3 before 2026-11-24).
    @Test func noSystemKeyForTheEdit() {
        let labels = Set(EditorShortcut.allCases.map(\.keyLabel))
        for taken in ["⌘C", "⌘V", "⌘0", "⌘S", "⌘\\", "B"] {
            #expect(!labels.contains(taken), "\(taken) is in the editor's list")
        }
    }

    /// Nine keys: a new one is a change to both editors — this count makes it a reviewed one.
    @Test func nineKeys() {
        #expect(EditorShortcut.allCases.count == 9)
    }

    @Test func noKeyTwice() {
        let keys = EditorShortcut.allCases.map(\.key)
        #expect(Set(keys).count == keys.count)
    }

    /// Z is zoom on every viewing surface; Space never is (01b §3).
    @Test func zoomIsZNeverSpace() {
        #expect(EditorShortcut.zoomFitActual.key == VideoShortcut.Key(input: .character("z")))
        #expect(!EditorShortcut.allCases.contains { $0.key.input == .space })
    }
}
