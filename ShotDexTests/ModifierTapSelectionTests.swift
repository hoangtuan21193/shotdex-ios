import Testing
@testable import ShotDex

/// FS-21.01 §5, AC-44/45: ⌘- and ⇧-tap on the iPad grid.
struct ModifierTapSelectionTests {
    private let order = (1...20).map { "p\($0)" }

    /// AC-44: with nothing selected, ⌘-tap and ⇧-tap each start a selection
    /// of exactly the tapped tile.
    @Test func eitherModifierStartsASelectionOfOne() {
        for modifier in [ModifierTapSelection.Modifier.command, .shift] {
            var selection = ModifierTapSelection()
            selection.tap("p3", modifier: modifier, isSelecting: false, order: order)
            #expect(selection.ids == ["p3"])
            #expect(selection.anchor == "p3")
        }
    }

    /// AC-45: tile 3 selected, ⇧-tap 10 → 3…10 (8 tiles); ⌘-tap 5 → 7 tiles.
    @Test func shiftPicksTheRunThenCommandTogglesOne() {
        var selection = ModifierTapSelection(ids: ["p3"], anchor: "p3")
        selection.tap("p10", modifier: .shift, isSelecting: true, order: order)
        #expect(selection.ids == (3...10).map { "p\($0)" })
        selection.tap("p5", modifier: .command, isSelecting: true, order: order)
        #expect(selection.ids.count == 7)
        #expect(!selection.ids.contains("p5"))
        #expect(selection.anchor == "p5")
    }

    /// A run upward works the same, and a pick made elsewhere stays: the run
    /// is added, in grid order, after what was picked.
    @Test func runBackwardsKeepsEarlierPicks() {
        var selection = ModifierTapSelection(ids: ["p18", "p9"], anchor: "p9")
        selection.tap("p6", modifier: .shift, isSelecting: true, order: order)
        #expect(selection.ids == ["p18", "p9", "p6", "p7", "p8"])
    }

    /// No anchor yet, or one that left the grid (a filter): ⇧ acts like ⌘.
    @Test func shiftWithoutAnAnchorTogglesOne() {
        var selection = ModifierTapSelection(ids: ["p2"], anchor: "gone")
        selection.tap("p7", modifier: .shift, isSelecting: true, order: order)
        #expect(selection.ids == ["p2", "p7"])
        #expect(selection.anchor == "p7")
    }

    /// A plain tap moves the anchor (the screen sets it), so the next ⇧ runs from it.
    @Test func shiftRunsFromTheLastTappedTile() {
        var selection = ModifierTapSelection(ids: ["p1", "p4"], anchor: "p4")
        selection.tap("p6", modifier: .shift, isSelecting: true, order: order)
        #expect(selection.ids == ["p1", "p4", "p5", "p6"])
    }

    /// ⇧ on the anchor itself changes nothing, as in Files.
    @Test func shiftOnTheAnchorKeepsIt() {
        var selection = ModifierTapSelection(ids: ["p3", "p4"], anchor: "p4")
        selection.tap("p4", modifier: .shift, isSelecting: true, order: order)
        #expect(selection.ids == ["p3", "p4"])
    }
}
