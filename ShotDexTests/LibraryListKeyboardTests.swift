import Testing
@testable import ShotDex

/// FS-21.02 §1 (row 22f4): the Library list's keys in the iPad frame, and
/// the header's select-all tick.
struct LibraryListKeyboardTests {
    private func act(_ key: LibraryListKey, cursor: Int?, rows: Int = 10, selecting: Bool = false, top: Int? = 4) -> LibraryListKeyAction {
        LibraryListKeyboard.action(for: key, cursor: cursor, rowCount: rows, isSelecting: selecting, firstVisibleRow: top)
    }

    /// The first ↑ or ↓ lands on the row at the top of the screen; then each
    /// moves one row, stopping at the ends.
    @Test func arrowsStartOnScreenThenStepAndStopAtTheEnds() {
        #expect(act(.down, cursor: nil) == .moveCursor(to: 4))
        #expect(act(.up, cursor: nil) == .moveCursor(to: 4))
        #expect(act(.down, cursor: 4) == .moveCursor(to: 5))
        #expect(act(.up, cursor: 4) == .moveCursor(to: 3))
        #expect(act(.up, cursor: 0) == .moveCursor(to: 0))
        #expect(act(.down, cursor: 9) == .moveCursor(to: 9))
        // A top row past the end (rows went away) clamps.
        #expect(act(.down, cursor: nil, rows: 3, top: 8) == .moveCursor(to: 2))
    }

    /// Return opens the cursor row and Space picks it, selecting or not;
    /// with no cursor neither does anything.
    @Test func returnOpensAndSpaceTogglesTheCursorRow() {
        for selecting in [false, true] {
            #expect(act(.open, cursor: 6, selecting: selecting) == .open(row: 6))
            #expect(act(.toggle, cursor: 6, selecting: selecting) == .toggle(row: 6))
            #expect(act(.open, cursor: nil, selecting: selecting) == .none)
            #expect(act(.toggle, cursor: nil, selecting: selecting) == .none)
        }
        // A cursor left past the end by a smaller list is no cursor.
        #expect(act(.open, cursor: 12) == .none)
    }

    /// ⌘A picks every row (and starts selecting); ⇧⌘A only while selecting;
    /// Esc ends the selection first, then puts the cursor away.
    @Test func selectAllDeselectAllAndEscape() {
        #expect(act(.selectAll, cursor: nil) == .selectAll)
        #expect(act(.selectAll, cursor: nil, rows: 0) == .none)
        #expect(act(.deselectAll, cursor: nil) == .none)
        #expect(act(.deselectAll, cursor: nil, selecting: true) == .deselectAll)
        #expect(act(.escape, cursor: 3, selecting: true) == .endSelection)
        #expect(act(.escape, cursor: 3) == .clearCursor)
        #expect(act(.escape, cursor: nil) == .none)
    }

    /// ⌘A and ⇧⌘A are the catalog's commands, with its keys.
    @Test func selectAllKeysComeFromTheCatalog() {
        #expect(LibraryListKey.selectAll.command == .selectAll)
        #expect(LibraryListKey.deselectAll.command == .deselectAll)
        #expect(AppCommand.selectAll.key == .init(input: .character("a"), modifiers: [.command]))
        #expect(AppCommand.deselectAll.key == .init(input: .character("a"), modifiers: [.shift, .command]))
        #expect(LibraryListKey.allCases.filter { $0.command != nil }.count == 2)
    }

    /// The header tick: empty, dash, filled; a tap picks all unless all are.
    @Test func headerTickFollowsTheSelection() {
        #expect(LibraryListHeaderTick(selected: 0, total: 8) == .none)
        #expect(LibraryListHeaderTick(selected: 3, total: 8) == .some)
        #expect(LibraryListHeaderTick(selected: 8, total: 8) == .all)
        #expect(LibraryListHeaderTick(selected: 0, total: 0) == .none)
        #expect(LibraryListHeaderTick.none.tapSelectsAll)
        #expect(LibraryListHeaderTick.some.tapSelectsAll)
        #expect(!LibraryListHeaderTick.all.tapSelectsAll)
    }
}
