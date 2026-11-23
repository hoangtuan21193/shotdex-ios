import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

struct EditorHistoryAndSummaryTests {
    @MainActor private func controller() -> PhotoEditorController {
        PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
    }

    /// FS-03.13 AC-8. Heal entered with 0 spots, three added, ✕: back to 0
    /// spots and the history depth of the entry. Entered and left at once:
    /// nothing to ask.
    @MainActor @Test func cancelRestoresTheEntryRecipeAndDepth() {
        let c = controller()
        c.setAdjustment(.exposure, value: 0.2)
        let depth = c.historyTimeline.count
        c.beginStageSession()
        #expect(!c.stageHasChanges, "entered and left at once: no question")
        for x in [0.2, 0.5, 0.8] { c.addHealingSpot(at: NormalizedPoint(x: x, y: 0.5)) }
        #expect(c.stageHasChanges)
        c.restoreStageEntry()
        #expect(c.recipe.healing.isEmpty)
        #expect(c.historyTimeline.count == depth)
        #expect(c.recipe.adjustments.exposure == 0.2)
    }

    /// FS-03.13 AC-19. Edit Curve, two points tapped onto the line, ✕: the
    /// line is straight again, the saved recipe has no curve block, and the
    /// two steps are out of History.
    @MainActor @Test func curveCancelLeavesNoCurveBlock() throws {
        let c = controller()
        c.setAdjustment(.exposure, value: 0.2)
        let depth = c.historyTimeline.count
        c.beginCurveSession()
        #expect(!c.curveHasChanges)
        for x in [0.3, 0.7] {
            c.beginContinuousChange()
            c.setCurve(EditorCurveGraph.inserting(at: x, into: c.editedCurve[.rgb]), for: .rgb)
            c.endContinuousChange()
        }
        #expect(c.editedCurve.rgb.count == 4)
        #expect(c.curveHasChanges)
        c.cancelCurveSession()
        #expect(c.recipe.curve.isIdentity)
        #expect(c.historyTimeline.count == depth)
        #expect(c.recipe.adjustments.exposure == 0.2)
        let json = try #require(String(data: JSONEncoder().encode(c.recipe), encoding: .utf8))
        #expect(!json.contains("\"curve\""))
    }

    /// A tap drops the point on the line: the shape does not move until the
    /// point is dragged.
    @Test func tappedPointSitsOnTheLine() {
        let points = EditorCurveGraph.inserting(at: 0.4, into: ToneCurveAdjustments.linear)
        #expect(points.count == 3)
        #expect(points[1].x == 0.4)
        #expect(abs(points[1].y - 0.4) < 0.01)
    }

    /// The Curve tool inside a Mask: its ✕ takes back the curve only, the
    /// Mask's work stays for the Mask's own ✕, and Undo stops at the curve's
    /// entry.
    @MainActor @Test func curveCancelInsideAToolKeepsTheToolsWork() {
        let c = controller()
        c.beginStageSession()
        c.addHealingSpot(at: NormalizedPoint(x: 0.5, y: 0.5))
        c.beginCurveSession()
        #expect(!c.canUndo, "undo stops where the curve opened")
        c.beginContinuousChange()
        c.setCurve(EditorCurveGraph.inserting(at: 0.5, into: c.editedCurve[.rgb]), for: .rgb)
        c.endContinuousChange()
        c.cancelCurveSession()
        #expect(c.recipe.curve.isIdentity)
        #expect(c.recipe.healing.count == 1)
        #expect(c.stageHasChanges)
    }

    /// FS-03.13 AC-21. Transform on an uncropped photo at 0°: 1:1, one
    /// Rotate, ✕ confirmed — the whole frame again, no turn, 0°, and the two
    /// steps out of History.
    @MainActor @Test func transformCancelRestoresTheFrame() {
        let c = controller()
        let depth = c.historyTimeline.count
        c.beginStageSession()
        c.chooseCropAspect(.square, imageAspect: nil)
        c.rotate()
        #expect(c.recipe.crop.aspect == .square)
        #expect(c.recipe.crop.quarterTurns == 1)
        #expect(c.stageHasChanges, "✕ asks first")
        c.restoreStageEntry()
        c.cancelCropSession()
        #expect(c.recipe.crop == .identity)
        #expect(c.recipe.crop.quarterTurns == 0)
        #expect(c.recipe.crop.straightenDegrees == 0)
        #expect(c.historyTimeline.count == depth)
    }

    /// FS-03.13 AC-23 (E3). Straighten's Auto writes Level's angle into the
    /// crop, one step; Geometry Rotate and Upright stay as they were. With no
    /// line found nothing changes.
    @MainActor @Test func straightenAutoWritesTheCropAngle() {
        let c = controller()
        let level = UprightSuggestion(rotate: 0.2)
        #expect(c.applyStraightenAuto(level))
        #expect(abs(c.recipe.crop.straightenDegrees - 0.2 * 0.35 * 180 / .pi) < 0.0001)
        #expect(c.recipe.adjustments.geoRotate == 0)
        #expect(c.recipe.upright.solved == .identity)
        let depth = c.historyTimeline.count
        c.setStraighten(1)
        let before = c.recipe
        #expect(!c.applyStraightenAuto(nil))
        #expect(c.recipe == before)
        #expect(c.historyTimeline.count == depth + 1)
        // Flipped, the same tilt in the file is the mirror on screen.
        c.flip()
        #expect(c.applyStraightenAuto(level))
        #expect(abs(c.recipe.crop.straightenDegrees + 0.2 * 0.35 * 180 / .pi) < 0.0001)
    }

    /// FS-03.13 AC-10. Inside a tool Undo stops where it opened: the spot
    /// goes, then Undo is dim and the edit from before the tool stays.
    @MainActor @Test func undoInsideAToolStopsAtEntry() {
        let c = controller()
        c.setAdjustment(.exposure, value: 0.2)
        c.beginStageSession()
        c.addHealingSpot(at: NormalizedPoint(x: 0.5, y: 0.5))
        #expect(c.canUndo)
        c.undo()
        #expect(c.recipe.healing.isEmpty)
        #expect(!c.canUndo)
        c.undo()
        #expect(c.recipe.adjustments.exposure == 0.2, "no undo past the tool's entry")
    }

    /// FS-03.13 AC-9. Three strokes, ✓, one Undo: two are left, and the
    /// undo is back to ordinary Edit history.
    @MainActor @Test func undoAfterApplyStepsBackOneStroke() {
        let c = controller()
        c.beginStageSession()
        for x in [0.2, 0.5, 0.8] { c.addHealingSpot(at: NormalizedPoint(x: x, y: 0.5)) }
        c.clearStageEntry()
        c.undo()
        #expect(c.recipe.healing.count == 2)
        #expect(!c.isInStageSession)
    }

    /// FS-03.13 AC-43. A memory warning inside a tool lets caches go and
    /// keeps the tool open, its work and its undo.
    @MainActor @Test func memoryWarningKeepsTheToolSession() {
        let c = controller()
        c.beginStageSession()
        c.addHealingSpot(at: NormalizedPoint(x: 0.5, y: 0.5))
        c.handleMemoryWarning()
        #expect(c.isInStageSession && c.stageHasChanges)
        #expect(c.recipe.healing.count == 1 && c.canUndo)
    }

    /// FS-03.15a AC-14. Calibration at its defaults; Red Hue dragged 0 → +40
    /// and let go, then one Undo: one history step, the recipe back to its
    /// defaults with no Calibration key written.
    @MainActor @Test func calibrationDragIsOneStep() throws {
        let controller = PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
        controller.beginContinuousChange()
        for step in 1...20 {
            controller.setCalibrationValue(Double(step) * 0.02, for: .redHue)
        }
        controller.endContinuousChange()
        #expect(abs(controller.recipe.color.calibration.redHue - 0.4) < 1e-9)
        #expect(controller.historyTimeline.count == 2, "the drag is one step")

        controller.undo()
        #expect(controller.recipe.color.calibration == .identity)
        let json = String(decoding: try JSONEncoder().encode(controller.recipe), as: UTF8.self)
        #expect(!json.contains("calibration"), "\(json)")

        var edited = PhotoEditRecipe.identity
        edited.color.calibration.redHue = 0.4
        edited.adjustments.exposure = 0.1
        var before = PhotoEditRecipe.identity
        before.adjustments.exposure = 0.1
        #expect(EditorAdjustmentSummary.describeChange(from: before, to: edited) == "Calibration · Red Hue +40")
    }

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

    @Test func maskSummaryListsSetSlidersAndCountsTheRest() {
        var adjustments = PhotoAdjustments.zero
        #expect(EditorAdjustmentSummary.text(for: adjustments) == nil)

        adjustments.exposure = 0.8
        adjustments.shadows = 0.12
        #expect(
            EditorAdjustmentSummary.text(for: adjustments) == "Exposure +0.80 · Shadows +12"
        )

        adjustments.highlights = -0.24
        adjustments.vignette = 0.5
        #expect(
            EditorAdjustmentSummary.text(for: adjustments, limit: 2)
                == "Exposure +0.80 · Highlights \u{2212}24 +2"
        )
    }

    @Test func historyLabelsDescribeWhatTheStepChanged() {
        let base = PhotoEditRecipe.identity

        var slider = base
        slider.adjustments.exposure = 0.8
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: slider)
                == "Exposure +0.80"
        )

        var filtered = base
        filtered.filter = .vivid
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: filtered)
                == "Filter Vivid"
        )

        var cropped = base
        cropped.crop.aspect = .fourThree
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: cropped) == "Crop 4:3"
        )

        var straightened = base
        straightened.crop.straightenDegrees = 2.5
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: straightened)
                == "Straighten +2.5°"
        )

        var withMask = base
        withMask.masks = [
            PhotoMask(name: "Subject 1", component: PhotoMaskComponent(kind: .subject))
        ]
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: withMask)
                == "Added Subject 1"
        )

        var maskAdjusted = withMask
        maskAdjusted.masks[0].adjustments.exposure = 0.8
        #expect(
            EditorAdjustmentSummary.describeChange(from: withMask, to: maskAdjusted)
                == "Subject 1 · Exposure +0.80"
        )

        #expect(
            EditorAdjustmentSummary.describeChange(from: maskAdjusted, to: base) == "Reset"
        )
    }

    /// Underline (FS-03.17 §5 D13) is its own history step, not "Font".
    @Test func underlineToggleIsItsOwnHistoryStep() {
        var layer = PhotoOverlay.text()
        layer.text = "Harbour"
        var before = PhotoEditRecipe.identity
        before.overlays = [layer]
        var after = before
        after.overlays[0].isUnderlined = true
        let label = EditorAdjustmentSummary.describeChange(from: before, to: after)
        #expect(label.hasSuffix("· Underline"))

        var boldToo = after
        boldToo.overlays[0].isBold = true
        #expect(EditorAdjustmentSummary.describeChange(from: before, to: boldToo).hasSuffix("· Font"))
    }

    @Test func histogramReportsClippingSeparatelyFromBins() {
        var histogram = PhotoHistogram(red: [], green: [], blue: [])
        #expect(!histogram.hasClippedHighlights)
        histogram.clippedHighlightFraction = 0.02
        #expect(histogram.hasClippedHighlights)
        #expect(!histogram.hasClippedShadows)
    }

    @Test func historyLabelsDescribeColorChanges() {
        let base = PhotoEditRecipe.identity

        var mixed = base
        mixed.color.mixer.red.hue = 0.2
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: mixed)
                == "Mixer · Red Hue +20"
        )

        var pointed = base
        pointed.color.points = [
            PointColorAdjustment(referenceHue: 210, referenceSaturation: 0.7, referenceValue: 0.5)
        ]
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: pointed)
                == "Added Point Color"
        )
        // Back to a recipe that still has *something* in it — dropping the last
        // adjustment of all is a "Reset", which is a different label on purpose.
        var keptSomething = base
        keptSomething.adjustments.exposure = 0.3
        var pointedOnTop = keptSomething
        pointedOnTop.color.points = pointed.color.points
        #expect(
            EditorAdjustmentSummary.describeChange(from: pointedOnTop, to: keptSomething)
                == "Removed Point Color"
        )

        var graded = base
        graded.color.grading.shadows.hue = 220
        graded.color.grading.shadows.saturation = 0.4
        #expect(
            EditorAdjustmentSummary.describeChange(from: base, to: graded)
                == "Grading · Shadows"
        )

        var blended = graded
        blended.color.grading.blending = 0.65
        #expect(
            EditorAdjustmentSummary.describeChange(from: graded, to: blended)
                == "Grading · Blending 65"
        )

        #expect(EditorAdjustmentSummary.describeChange(from: mixed, to: base) == "Reset")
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

    private func bins(populated: Range<Int>, count: Int) -> [Double] {
        (0..<count).map { populated.contains($0) ? 0.8 : 0 }
    }
}
