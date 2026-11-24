import Foundation

/// ⌘-tap and ⇧-tap on the iPad grid (FS-21.01 §5, AC-44/45), as Files does
/// it: with nothing selected either one starts a selection holding exactly
/// that tile; while selecting, ⌘ toggles one tile and ⇧ picks the run from
/// the anchor — the last tile tapped without ⇧ — to the tile. A plain tap is
/// not this type's: it opens the photo, or toggles it while selecting.
///
/// The Library keeps its selection in pick order (Compare panes follow it),
/// so the run is appended in grid order after what was already picked —
/// ⇧ adds the run and never drops a pick made elsewhere in the grid. Pure.
struct ModifierTapSelection: Equatable, Sendable {
    enum Modifier: Sendable {
        /// ⌘ (or ⌘⇧ with no anchor): toggle one tile.
        case command
        /// ⇧: the run from the anchor.
        case shift
    }

    /// The selection in pick order.
    var ids: [String]
    /// Where the next ⇧-tap's run starts; nil before the first tap.
    var anchor: String?

    init(ids: [String] = [], anchor: String? = nil) {
        self.ids = ids
        self.anchor = anchor
    }

    /// A modified tap on `id`. `isSelecting` false starts a selection of that
    /// one tile whatever the modifier. `order` is every tile in grid order;
    /// an anchor no longer in it makes a ⇧-tap a ⌘-tap.
    mutating func tap(_ id: String, modifier: Modifier, isSelecting: Bool, order: [String]) {
        guard isSelecting else {
            ids = [id]
            anchor = id
            return
        }
        // ⇧ on the anchor itself leaves the selection as it is (Files, Finder).
        if modifier == .shift, anchor == id, ids.contains(id) { return }
        if modifier == .shift, let anchor, anchor != id,
           let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) {
            let present = Set(ids)
            ids += order[min(from, to)...max(from, to)].filter { !present.contains($0) }
            return
        }
        if let existing = ids.firstIndex(of: id) {
            ids.remove(at: existing)
        } else {
            ids.append(id)
        }
        anchor = id
    }
}
