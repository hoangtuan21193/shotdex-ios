import Foundation
@testable import ShotDex
import Testing

/// The photo editor's keys, `EditorShortcut`. Nothing opens the editor any
/// more (intent library-focus); the list goes with its sources.
struct EditorShortcutTests {
    @Test func theBoardsTable() {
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
