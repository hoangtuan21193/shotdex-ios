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

/// The photo viewer's inspector in the iPad frame (FS-21.02 §3, row 22f2):
/// a 360pt column in the pinned layout, the 576pt sheet with Done between
/// 700 and 1099pt (board `IPP16_InfoKeywords`). Three keys, two jobs
/// (FS-21.01 §7): I and ⌥⌘I toggle it, ⌘I opens it at Get Info — the
/// few-windows rule (2026-11-23) put Get Info inside the inspector, as on
/// the Mac. The inspector goes with the rest of the chrome on a tap and
/// comes back as it was (FS-02 §8 in the frame, AC-62); a key that opens it
/// while the chrome is hidden brings the chrome back with it.
struct ViewerInspectorState: Equatable, Sendable {
    /// The column, remembered per window (FS-21.01 §4: per screen).
    var isColumnOpen: Bool
    /// The sheet a 700–1099pt window shows instead; never restored.
    var isSheetOpen = false
    /// Bumped by each ⌘I: the inspector scrolls to Get Info.
    private(set) var getInfoRequest = 0

    init(isColumnOpen: Bool, isSheetOpen: Bool = false) {
        self.isColumnOpen = isColumnOpen
        self.isSheetOpen = isSheetOpen
    }

    enum Request: Equatable, Sendable {
        /// I, ⌥⌘I, the toolbar's Show / Hide Inspector or Info.
        case toggle
        /// ⌘I.
        case getInfo
    }

    /// The column is on screen: open, and the chrome is up.
    func showsColumn(layout: ShellLayout?, isChromeHidden: Bool) -> Bool {
        layout?.inspectorIsColumn == true && isColumnOpen && !isChromeHidden
    }

    /// Open in the window's current shape (the column, or the sheet).
    func isOpen(layout: ShellLayout?) -> Bool {
        layout?.inspectorIsColumn == true ? isColumnOpen : isSheetOpen
    }

    /// Runs a key or a button. Returns true when the chrome must come back
    /// first: the inspector never opens on a bare photo (FS-02 §8).
    @discardableResult
    mutating func handle(_ request: Request, layout: ShellLayout?, isChromeHidden: Bool) -> Bool {
        guard let layout, layout != .phone else { return false }
        let open: Bool
        switch request {
        case .toggle:
            // Hidden with the chrome, it reads as closed: the key opens it.
            open = isChromeHidden || !isOpen(layout: layout)
        case .getInfo:
            open = true
            getInfoRequest &+= 1
        }
        if layout.inspectorIsColumn { isColumnOpen = open } else { isSheetOpen = open }
        return isChromeHidden && open
    }

    /// The window crossed 1100pt (AC-26): an open column becomes the sheet
    /// over the same photo, an open sheet becomes the column. The phone
    /// layout has neither. Never a sheet over a bare photo (R1): with the
    /// chrome hidden the column's state is kept for later and no sheet pops.
    mutating func layoutChanged(from old: ShellLayout?, to new: ShellLayout?, isChromeHidden: Bool = false) {
        guard old != new, let new else { return }
        if new.inspectorIsColumn {
            if isSheetOpen { isColumnOpen = true }
            isSheetOpen = false
        } else if new == .phone {
            isSheetOpen = false
        } else if old?.inspectorIsColumn == true {
            isSheetOpen = isColumnOpen && !isChromeHidden
        }
    }
}
