import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

struct EditorHistoryAndSummaryTests {
    /// Undo and redo walk the recorded steps in order, and an edit made after
    /// an undo clears what could be redone.
    @Test func undoAndRedoWalkTheSteps() {
        var history = PhotoEditHistory()
        let first = PhotoEditRecipe.identity
        var second = first
        second.adjustments.exposure = 0.4
        var third = second
        third.adjustments.shadows = 0.2
        history.record(first)
        history.record(second)

        #expect(history.undo(current: third) == second)
        #expect(history.undo(current: second) == first)
        #expect(history.undo(current: first) == nil)
        #expect(history.redo(current: first) == second)
        history.record(second)
        #expect(!history.canRedo && history.canUndo)
    }

    @Test func undoRestoresTheColorRecipe() {
        var history = PhotoEditHistory()
        let before = PhotoEditRecipe.identity
        var after = before
        after.color.grading.midtones.hue = 120
        after.color.grading.midtones.saturation = 0.5

        history.record(before)
        #expect(history.undo(current: after) == before)
        #expect(history.redo(current: before) == after)
    }
}
