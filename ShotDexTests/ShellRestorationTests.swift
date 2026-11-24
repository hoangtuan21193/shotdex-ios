import Testing
@testable import ShotDex

/// FS-21 plan tasks 32–34, 36: the Library inspector through a selection and
/// a change of window shape (AC-8, AC-9, AC-23, AC-24).
struct ShellRestorationTests {
    /// AC-8 + AC-9: the first selected photo opens the column; Done puts it
    /// back the way it was — closed here.
    @Test func selectionOpensTheColumnAndDoneRestoresIt() {
        var state = ShellInspectorState(isColumnOpen: false)
        state.selectionChanged(count: 0, layout: .pinnedSidebar)
        #expect(!state.isColumnOpen)
        state.selectionChanged(count: 1, layout: .pinnedSidebar)
        #expect(state.isColumnOpen)
        // Closing it by hand mid-selection is respected: more picks don't reopen it.
        state.isColumnOpen = false
        state.selectionChanged(count: 5, layout: .pinnedSidebar)
        #expect(!state.isColumnOpen)
        state.selectionEnded()
        #expect(!state.isColumnOpen)
        #expect(state.columnBeforeSelection == nil)
    }

    /// An inspector already open before Select stays open after Done.
    @Test func doneKeepsAnInspectorThatWasOpen() {
        var state = ShellInspectorState(isColumnOpen: true)
        state.selectionChanged(count: 2, layout: .pinnedSidebar)
        state.selectionEnded()
        #expect(state.isColumnOpen)
    }

    /// Portrait (700–1099): a selection never pops the sheet over the grid.
    @Test func selectionNeverOpensTheSheet() {
        var state = ShellInspectorState(isColumnOpen: false)
        state.selectionChanged(count: 3, layout: .overlaySidebar)
        #expect(!state.isSheetOpen)
        #expect(!state.isColumnOpen)
    }

    /// AC-23 + AC-24: landscape → portrait mid-selection with the column open
    /// shows the sheet; back to landscape the sheet goes and the column is there.
    @Test func rotationCarriesTheInspector() {
        var state = ShellInspectorState(isColumnOpen: false)
        state.selectionChanged(count: 5, layout: .pinnedSidebar)
        state.layoutChanged(from: .pinnedSidebar, to: .overlaySidebar, isSelecting: true, selectionCount: 5)
        #expect(state.isSheetOpen)
        state.layoutChanged(from: .overlaySidebar, to: .pinnedSidebar, isSelecting: true, selectionCount: 5)
        #expect(!state.isSheetOpen)
        #expect(state.isColumnOpen)
        // Done afterwards still restores the state before Select.
        state.selectionEnded()
        #expect(!state.isColumnOpen)
    }

    /// A selection made in portrait opens the column once the window widens.
    @Test func wideningMidSelectionOpensTheColumn() {
        var state = ShellInspectorState(isColumnOpen: false)
        state.selectionChanged(count: 3, layout: .overlaySidebar)
        state.layoutChanged(from: .overlaySidebar, to: .pinnedSidebar, isSelecting: true, selectionCount: 3)
        #expect(state.isColumnOpen)
        state.selectionEnded()
        #expect(!state.isColumnOpen)
    }

    /// No selection, a closed column, or the phone layout: nothing pops up.
    @Test func rotationWithoutASelectionOpensNothing() {
        var state = ShellInspectorState(isColumnOpen: true)
        state.layoutChanged(from: .pinnedSidebar, to: .overlaySidebar, isSelecting: false, selectionCount: 0)
        #expect(!state.isSheetOpen)
        var closed = ShellInspectorState(isColumnOpen: false)
        closed.layoutChanged(from: .pinnedSidebar, to: .overlaySidebar, isSelecting: true, selectionCount: 4)
        #expect(!closed.isSheetOpen)
        var phone = ShellInspectorState(isColumnOpen: true, isSheetOpen: true)
        phone.layoutChanged(from: .overlaySidebar, to: .phone, isSelecting: true, selectionCount: 4)
        #expect(!phone.isSheetOpen)
        // A screen built again in the same shape changes nothing.
        var same = ShellInspectorState(isColumnOpen: true, isSheetOpen: true)
        same.layoutChanged(from: .overlaySidebar, to: .overlaySidebar, isSelecting: true, selectionCount: 4)
        #expect(same.isSheetOpen)
    }
}
