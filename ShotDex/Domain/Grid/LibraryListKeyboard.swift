import Foundation

/// The Library list's keys in the iPad frame (FS-21.02 §1, row 22f4): ↑ ↓
/// move a cursor row, Return opens it, Space picks it, ⌘A / ⇧⌘A pick every
/// row or none, Esc ends the selection (or puts the cursor away). The list
/// reads them as the first responder, as the grid reads ⌘ and ⇧ — never
/// through UIKit focus, whose walk over the visible cells took the main
/// thread (`allowsFocus = false`, trace 2026-11-14). Pure.
enum LibraryListKey: CaseIterable, Sendable {
    case up, down, open, toggle, selectAll, deselectAll, escape

    /// The key, where the menu bar knows it: ⌘A and ⇧⌘A are the catalog's
    /// Select All and Deselect All (`AppCommand`), so the list and the
    /// menu bar can never disagree. The others are the list's own bare keys.
    var command: AppCommand? {
        switch self {
        case .selectAll: .selectAll
        case .deselectAll: .deselectAll
        default: nil
        }
    }
}

/// What a key does to the list.
enum LibraryListKeyAction: Equatable, Sendable {
    /// The cursor lands on this row (and the list scrolls to keep it in view).
    case moveCursor(to: Int)
    case open(row: Int)
    /// Pick or unpick the row; starts a selection when none is running.
    case toggle(row: Int)
    case selectAll
    case deselectAll
    case endSelection
    case clearCursor
    case none
}

enum LibraryListKeyboard {
    /// - Parameters:
    ///   - cursor: the cursor row, nil before the first arrow.
    ///   - firstVisibleRow: where a first ↑ or ↓ lands — the row at the top
    ///     of the screen, not row 0 a thousand rows away.
    static func action(
        for key: LibraryListKey, cursor: Int?, rowCount: Int, isSelecting: Bool, firstVisibleRow: Int?
    ) -> LibraryListKeyAction {
        let cursor = cursor.flatMap { (0..<rowCount).contains($0) ? $0 : nil }
        switch key {
        case .escape:
            if isSelecting { return .endSelection }
            return cursor == nil ? .none : .clearCursor
        case .deselectAll:
            return isSelecting ? .deselectAll : .none
        default:
            break
        }
        guard rowCount > 0 else { return .none }
        let start = min(max(firstVisibleRow ?? 0, 0), rowCount - 1)
        switch key {
        case .up:
            guard let cursor else { return .moveCursor(to: start) }
            return .moveCursor(to: max(cursor - 1, 0))
        case .down:
            guard let cursor else { return .moveCursor(to: start) }
            return .moveCursor(to: min(cursor + 1, rowCount - 1))
        case .open:
            return cursor.map { .open(row: $0) } ?? .none
        case .toggle:
            return cursor.map { .toggle(row: $0) } ?? .none
        case .selectAll:
            return .selectAll
        case .deselectAll, .escape:
            return .none
        }
    }
}

/// The tick in the list header while selecting (board `IP_LibraryList`):
/// empty with nothing picked, a dash with some, filled with every row. A tap
/// picks every row, or — when every row is already picked — none.
enum LibraryListHeaderTick: Equatable, Sendable {
    case none, some, all

    init(selected: Int, total: Int) {
        if total > 0, selected >= total {
            self = .all
        } else {
            self = selected > 0 ? .some : .none
        }
    }

    /// What a tap does.
    var tapSelectsAll: Bool { self != .all }
}
