/// The Library inspector's open state in the iPad frame, and how a selection
/// and a change of window shape move it (FS-21.01 §4–§5, FS-21.01b §1–§2).
/// Pure, in the manner of `SettingsLayout`: the screen keeps the values, the
/// rules say what they become (plan tasks 32–34, 36; AC-8, AC-9, AC-23, AC-24).
struct ShellInspectorState: Equatable, Sendable {
    /// The 360pt column (pinned layout), remembered per window.
    var isColumnOpen: Bool
    /// The sheet a 700–1099pt window shows instead.
    var isSheetOpen: Bool
    /// The column's state before a selection opened it; nil while no
    /// selection has. Done puts it back.
    var columnBeforeSelection: Bool?

    init(isColumnOpen: Bool, isSheetOpen: Bool = false, columnBeforeSelection: Bool? = nil) {
        self.isColumnOpen = isColumnOpen
        self.isSheetOpen = isSheetOpen
        self.columnBeforeSelection = columnBeforeSelection
    }

    /// The selection now holds `count` photos (AC-8): the inspector opens
    /// itself at the first one where it is a column. A sheet is never
    /// opened this way — over a 1032pt window it would cover the grid being
    /// picked from.
    mutating func selectionChanged(count: Int, layout: ShellLayout) {
        guard layout.inspectorIsColumn, count > 0, columnBeforeSelection == nil else { return }
        columnBeforeSelection = isColumnOpen
        isColumnOpen = true
    }

    /// Done (AC-9): the inspector goes back to how it was before Select.
    mutating func selectionEnded() {
        guard let before = columnBeforeSelection else { return }
        isColumnOpen = before
        isSheetOpen = false
        columnBeforeSelection = nil
    }

    /// The window changed shape. Narrowing past 1100pt mid-selection with the
    /// column open shows the sheet with the same selection (AC-23); widening
    /// again closes it, and the column — never closed — is back (AC-24).
    mutating func layoutChanged(from old: ShellLayout?, to new: ShellLayout, isSelecting: Bool, selectionCount: Int) {
        guard old != new else { return }
        if new.inspectorIsColumn {
            isSheetOpen = false
            // A selection made in the narrower window opens the column now,
            // as it would have had it been made here (AC-8).
            if old != nil, isSelecting { selectionChanged(count: selectionCount, layout: new) }
        } else if new == .phone {
            isSheetOpen = false
        } else if old?.inspectorIsColumn == true, isSelecting, selectionCount > 0, isColumnOpen {
            isSheetOpen = true
        }
    }
}
