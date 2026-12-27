import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

struct EditorHistoryAndSummaryTests {
    @Test func timelineOrdersOldestFirstAroundTheCurrentStep() {
        var history = PhotoEditHistory()
        let first = PhotoEditRecipe.identity
        var second = first
        second.adjustments.exposure = 0.4
        var third = second
        third.adjustments.shadows = 0.2

        history.record(first)
        history.record(second)
        #expect(history.timeline(current: third) == [first, second, third])
        #expect(history.currentIndex == 2)

        _ = history.undo(current: third)
        #expect(history.timeline(current: second) == [first, second, third])
        #expect(history.currentIndex == 1)
    }

    @Test func jumpMovesBothStacksAndIsIdempotentOnTheCurrentStep() {
        var history = PhotoEditHistory()
        let first = PhotoEditRecipe.identity
        var second = first
        second.adjustments.exposure = 0.4
        var third = second
        third.adjustments.shadows = 0.2
        history.record(first)
        history.record(second)

        #expect(history.jump(to: 2, current: third) == nil)
        #expect(history.jump(to: 9, current: third) == nil)
        #expect(history.jump(to: 0, current: third) == first)
        #expect(history.currentIndex == 0)
        #expect(history.canUndo == false)
        #expect(history.canRedo)
        #expect(history.timeline(current: first) == [first, second, third])
        #expect(history.redo(current: first) == second)
    }

    /// A cancelled Crop session drops its own entries: undo must not step back into
    /// framing that was just thrown away.
    @Test func rewindDropsTheEntriesRecordedAfterTheGivenDepth() {
        var history = PhotoEditHistory()
        let first = PhotoEditRecipe.identity
        var second = first
        second.adjustments.exposure = 0.4
        var beforeCrop = second
        beforeCrop.adjustments.shadows = 0.2
        history.record(first)
        history.record(second)
        let depth = history.undoDepth

        // The first drag of the Crop session records the state it started from.
        history.record(beforeCrop)
        #expect(history.undoDepth == depth + 1)

        // Cancelling puts `beforeCrop` back and takes that entry with it.
        history.rewind(toUndoDepth: depth)
        #expect(history.undoDepth == depth)
        #expect(history.timeline(current: beforeCrop) == [first, second, beforeCrop])
        #expect(history.canRedo == false)

        // Out-of-range depths leave the stack alone rather than clearing it.
        history.rewind(toUndoDepth: depth)
        history.rewind(toUndoDepth: 99)
        #expect(history.undoDepth == depth)
    }

    @Test func histogramReportsClippingSeparatelyFromBins() {
        var histogram = PhotoHistogram(red: [], green: [], blue: [])
        #expect(!histogram.hasClippedHighlights)
        histogram.clippedHighlightFraction = 0.02
        #expect(histogram.hasClippedHighlights)
        #expect(!histogram.hasClippedShadows)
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

    @Test func discardingTheLastStepUndoesAGestureThatChangedNothing() {
        var history = PhotoEditHistory()
        let before = PhotoEditRecipe.identity
        var painted = before
        painted.adjustments.exposure = 0.5

        // A gesture that a second finger cancelled: recorded on touch-down, rolled
        // back on cancel. The entry goes with it, so the zoom costs no undo.
        history.record(before)
        history.discardLast(matching: before)
        #expect(!history.canUndo)

        // A step that really did change something is never swallowed, even when a
        // cancel is reported after it.
        history.record(before)
        history.discardLast(matching: painted)
        #expect(history.undo(current: painted) == before)
    }
}
