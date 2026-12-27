import CoreGraphics
import Foundation
import Photos
import SwiftUI
import Testing
@testable import ShotDexKit
@testable import ShotDex

struct EditorPanelLayoutTests {

    @Test func onlyNearHorizontalPansBelongToASlider() {
        // Along the axis, and a shallow diagonal: the slider takes it.
        #expect(EditorLayoutMetrics.isHorizontalPan(dx: 40, dy: 0))
        #expect(EditorLayoutMetrics.isHorizontalPan(dx: -40, dy: 6))
        #expect(EditorLayoutMetrics.isHorizontalPan(dx: 40, dy: -18)) // 24°

        // 40° used to count as horizontal under the |dy| > |dx| rule, which is
        // what made a panel of sliders hard to scroll.
        #expect(!EditorLayoutMetrics.isHorizontalPan(dx: 40, dy: 34))
        #expect(!EditorLayoutMetrics.isHorizontalPan(dx: 20, dy: 30))
        #expect(!EditorLayoutMetrics.isHorizontalPan(dx: 0, dy: 30))
        #expect(!EditorLayoutMetrics.isHorizontalPan(dx: 0, dy: 0))
    }

    @Test func valuesSnapOntoTheirDetentWithinAFixedPointDistance() {
        let range = -1.0...1.0
        // 220pt track, 6pt pull → ~0.055 of the −1…1 range either side of zero.
        #expect(
            EditorLayoutMetrics.snapped(0.04, detent: 0, range: range, trackWidth: 220) == 0
        )
        #expect(
            EditorLayoutMetrics.snapped(-0.05, detent: 0, range: range, trackWidth: 220) == 0
        )
        // The detent stays narrow so values just off zero are still reachable.
        #expect(
            EditorLayoutMetrics.snapped(0.09, detent: 0, range: range, trackWidth: 220) == 0.09
        )
        #expect(
            EditorLayoutMetrics.snapped(0.4, detent: 0, range: range, trackWidth: 220) == 0.4
        )
        // A non-zero detent works the same way, and a zero-width track is a no-op.
        #expect(
            EditorLayoutMetrics.snapped(0.98, detent: 1, range: 0...1, trackWidth: 220) == 1
        )
        #expect(
            EditorLayoutMetrics.snapped(0.5, detent: 0, range: range, trackWidth: 0) == 0.5
        )
    }

    @Test func fittedRectCentresTheImageWithoutOverflowing() {
        let rect = EditorLayoutMetrics.fittedRect(
            imageSize: CGSize(width: 3_000, height: 2_000),
            in: CGSize(width: 393, height: 460)
        )
        #expect(rect.width == 393)
        #expect(abs(rect.height - 262) < 1)
        #expect(abs(rect.midY - 230) < 0.01)
        // Same layout from the ratio alone, which is what the stage uses so a
        // re-render at another resolution cannot move the photo.
        let fromRatio = EditorLayoutMetrics.fittedRect(
            aspectRatio: 1.5,
            in: CGSize(width: 393, height: 460)
        )
        #expect(abs(fromRatio.width - rect.width) < 0.0001)
        #expect(abs(fromRatio.height - rect.height) < 0.0001)
        // Height-limited case: a tall photo in a wide box.
        let tall = EditorLayoutMetrics.fittedRect(
            aspectRatio: 0.5,
            in: CGSize(width: 400, height: 400)
        )
        #expect(abs(tall.height - 400) < 0.0001)
        #expect(abs(tall.width - 200) < 0.0001)
        #expect(abs(tall.midX - 200) < 0.0001)
    }

    @Test func panningCannotPushMoreThanHalfTheStageOffScreen() {
        let stage = CGSize(width: 400, height: 600)
        // Zoomed content twice the stage: the edge may pass the stage edge by half
        // a stage, and no further — so half the picture is always on screen.
        #expect(EditorLayoutMetrics.panLimit(content: 800, viewport: 400) == 400)
        // Exactly the stage size: half a stage of travel.
        #expect(EditorLayoutMetrics.panLimit(content: 400, viewport: 400) == 200)
        // Smaller than the stage but still over half of it.
        #expect(abs(EditorLayoutMetrics.panLimit(content: 320, viewport: 400) - 160) < 0.0001)
        // A letterboxed axis under half the stage can only slide to the edge, which
        // never takes the picture away.
        #expect(abs(EditorLayoutMetrics.panLimit(content: 120, viewport: 400) - 140) < 0.0001)

        // A fling that would leave a sliver comes back to the limit.
        let clamped = EditorLayoutMetrics.clampedZoomOffset(
            CGSize(width: 5_000, height: -5_000),
            imageSize: CGSize(width: 400, height: 300),
            zoomScale: 4,
            stage: stage
        )
        #expect(clamped.width == 800)
        #expect(clamped.height == -600)

        // Unzoomed, a photo that fits has nowhere to go.
        let atRest = EditorLayoutMetrics.clampedZoomOffset(
            CGSize(width: 300, height: 300),
            imageSize: CGSize(width: 400, height: 600),
            zoomScale: 1,
            stage: stage
        )
        #expect(atRest.width == 200)
        #expect(atRest.height == 300)
    }

    @Test func pinchingKeepsThePointUnderTheFingersStill() {
        let stage = CGSize(width: 400, height: 600)
        let center = CGPoint(x: 200, y: 300)

        /// Where a stage point ends up on screen for a given zoom and offset —
        /// the transform the photo stage applies, so the assertions below read
        /// as "the anchor did not move".
        func screenPoint(
            _ point: CGPoint,
            scale: CGFloat,
            offset: CGSize
        ) -> CGPoint {
            CGPoint(
                x: center.x + (point.x - center.x) * scale + offset.width,
                y: center.y + (point.y - center.y) * scale + offset.height
            )
        }

        // Pinching open on a corner: from 1× to 3× about (60, 90).
        let anchor = CGPoint(x: 60, y: 90)
        let openOffset = EditorLayoutMetrics.anchoredZoomOffset(
            anchor: anchor,
            stage: stage,
            startScale: 1,
            startOffset: .zero,
            scale: 3
        )
        // The content that was under the fingers at 1× is the anchor itself.
        let stillOpen = screenPoint(anchor, scale: 3, offset: openOffset)
        #expect(abs(stillOpen.x - anchor.x) < 0.0001)
        #expect(abs(stillOpen.y - anchor.y) < 0.0001)

        // And pinching closed again from an offset state pins the same way: start
        // at 3× with the offset above, squeeze back to 1.5× about (330, 500).
        let secondAnchor = CGPoint(x: 330, y: 500)
        let closedOffset = EditorLayoutMetrics.anchoredZoomOffset(
            anchor: secondAnchor,
            stage: stage,
            startScale: 3,
            startOffset: openOffset,
            scale: 1.5
        )
        // Whatever content sat under the second anchor at 3× has to still be there
        // at 1.5×, so both transforms must map it to the same screen point.
        let contentUnderAnchor = CGPoint(
            x: center.x + (secondAnchor.x - center.x - openOffset.width) / 3,
            y: center.y + (secondAnchor.y - center.y - openOffset.height) / 3
        )
        let stillClosed = screenPoint(
            contentUnderAnchor,
            scale: 1.5,
            offset: closedOffset
        )
        #expect(abs(stillClosed.x - secondAnchor.x) < 0.0001)
        #expect(abs(stillClosed.y - secondAnchor.y) < 0.0001)

        // A pinch centred on the stage's own middle is the old behaviour: no offset.
        let centred = EditorLayoutMetrics.anchoredZoomOffset(
            anchor: center,
            stage: stage,
            startScale: 1,
            startOffset: .zero,
            scale: 4
        )
        #expect(abs(centred.width) < 0.0001)
        #expect(abs(centred.height) < 0.0001)
    }

    // MARK: Which windows get the sidebar

    /// Asserted on the real windows ShotDex ships to, not on round numbers —
    /// the whole point of the rule is which devices fall on which side of it.
    /// The 11" iPad in landscape, the window the 2026-09-22 panel rebuild was
    /// measured on.
    private static let iPad11Landscape = CGSize(width: 1210, height: 834)
    private static let phone = CGSize(width: 402, height: 874)
    private static let iPadLandscape = CGSize(width: 1376, height: 1032)
    private static let iPadPortrait = CGSize(width: 1032, height: 1376)
    /// The Duo's inner display, measured: 951×669 landscape.
    private static let duoInner = CGSize(width: 951, height: 669)
    private static let duoCover = CGSize(width: 466, height: 678)

    /// Every window with room for a panel gets one, portrait included: rotating
    /// an iPad must not swap five collapsible sections for a fourteen-chip
    /// wheel. What still fails the gate fails on a number — a phone is too
    /// narrow in both directions, the Duo's cover too narrow, a squat window too
    /// short.
    @Test func everyWindowWithRoomGetsTheSidebar() {
        #expect(EditorLayoutMetrics.usesSidebar(width: Self.iPadLandscape.width, height: Self.iPadLandscape.height))
        #expect(EditorLayoutMetrics.usesSidebar(width: Self.iPad11Landscape.width, height: Self.iPad11Landscape.height))
        #expect(EditorLayoutMetrics.usesSidebar(width: Self.duoInner.width, height: Self.duoInner.height))
        // The change of 2026-09-22: portrait is in.
        #expect(EditorLayoutMetrics.usesSidebar(width: Self.iPadPortrait.width, height: Self.iPadPortrait.height))
        #expect(EditorLayoutMetrics.usesSidebar(width: 834, height: 1194))

        #expect(!EditorLayoutMetrics.usesSidebar(width: Self.phone.width, height: Self.phone.height))
        #expect(!EditorLayoutMetrics.usesSidebar(width: Self.duoCover.width, height: Self.duoCover.height))
        // A phone in landscape is nowhere near wide enough; a squat window
        // clears the width and fails on height.
        #expect(!EditorLayoutMetrics.usesSidebar(width: 874, height: 402))
        #expect(!EditorLayoutMetrics.usesSidebar(width: 900, height: 560))
    }

    /// FS-21 AC-35 (task 4): the editor held upright on an iPad keeps its
    /// tool column beside the photo — 13" 1032×1376 and 11" 834×1210 — it
    /// never falls back to the phone's bottom slab or a sheet.
    @Test func portraitIPadsKeepTheColumn() {
        for size in [CGSize(width: 1032, height: 1376), CGSize(width: 834, height: 1210)] {
            #expect(EditorLayoutMetrics.usesSidebar(width: size.width, height: size.height))
        }
    }

    /// A dependent row is dead until the slider it belongs to has a value.
    @Test func dependentRowsWaitForTheirParent() {
        var adjustments = PhotoAdjustments.zero
        for kind in [PhotoAdjustmentKind.vignetteMidpoint, .vignetteFeather, .vignetteRoundness, .vignetteHighlights] {
            #expect(EditorAdjustmentCatalog.parentKind(of: kind) == .vignette)
            #expect(!EditorAdjustmentCatalog.isEnabled(kind, in: adjustments))
        }
        for kind in [PhotoAdjustmentKind.grainSize, .grainRoughness] {
            #expect(EditorAdjustmentCatalog.parentKind(of: kind) == .grain)
            #expect(!EditorAdjustmentCatalog.isEnabled(kind, in: adjustments))
        }
        // Exposure answers to nobody.
        #expect(EditorAdjustmentCatalog.parentKind(of: .exposure) == nil)
        #expect(EditorAdjustmentCatalog.isEnabled(.exposure, in: adjustments))

        adjustments.vignette = -0.2
        #expect(EditorAdjustmentCatalog.isEnabled(.vignetteMidpoint, in: adjustments))
        #expect(!EditorAdjustmentCatalog.isEnabled(.grainSize, in: adjustments))
    }

    /// A slider row is the target, and a precise instrument does not have to
    /// shove it as far as a fingertip does.
    @Test func aSliderRowIsBigEnoughToHitAndQuickEnoughToNudge() {
        // The whole row answers a drag, so the row height is the hit height.
        #expect(EditorLayoutMetrics.sidebarSliderRowHeight >= EditorLayoutMetrics.sidebarSliderHitHeight
            || max(EditorLayoutMetrics.sidebarSliderRowHeight, EditorLayoutMetrics.sidebarSliderHitHeight) == 46)
        #expect(EditorLayoutMetrics.sidebarSliderHitHeight == 44)

        // A finger must move 6pt before a value changes — it drifts while it
        // rests. A pencil or a pointer does not, and gets 2.
        #expect(EditorLayoutMetrics.sliderActivationDistance(isPrecise: false) == 6)
        #expect(EditorLayoutMetrics.sliderActivationDistance(isPrecise: true) == 2)
        #expect(
            EditorLayoutMetrics.sliderActivationDistance(isPrecise: true)
                < EditorLayoutMetrics.sliderActivationDistance(isPrecise: false)
        )
    }

    // MARK: Panel rebuild 2026-09-22 — what already works and must keep working

    /// Which sections are open is a property of the editing *session*, not of
    /// the photo: it never reaches the recipe, so it cannot reach History or a
    /// saved edit either. Locked here because the rebuild makes the open/closed
    /// state visible enough to be mistaken for an edit.
    @Test func openSectionsNeverReachTheRecipe() throws {
        var recipe = PhotoEditRecipe()
        recipe.adjustments.exposure = 0.4
        let json = try JSONEncoder().encode(recipe)
        let text = try #require(String(data: json, encoding: .utf8))

        for key in ["expanded", "sidebar", "section", "collapsed", "panel", "rail"] {
            #expect(!text.lowercased().contains(key), "recipe carries panel state: \(key)")
        }
    }

    /// FS-03.13 AC-20. Transform lists CROP · STRAIGHTEN · UPRIGHT ·
    /// GEOMETRY in order, none hidden now FS-03.15 has landed; the four ratio
    /// chips and More… reach every ratio exactly once.
    @Test func transformReachesEveryCropRatioOnce() {
        #expect(EditorTransformSection.shown.map { $0.title.uppercased() } == ["CROP", "STRAIGHTEN", "UPRIGHT", "GEOMETRY"])
        let reached = EditorCropRatioRow.chips + EditorCropRatioRow.more
        #expect(reached.count == EditorCropRatioRow.all.count)
        #expect(Set(reached) == Set(EditorCropRatioRow.all))
        // FS-03.01b §6: eight ratios on the touch editor. The Mac-only other
        // sides (2:3, 3:4, 5:4, for its ⇅ swap) stay out of More… and the
        // wide panel's chips.
        #expect(EditorCropRatioRow.all.map(\.displayName) == ["Free", "Original", "1:1", "4:3", "3:2", "16:9", "4:5", "9:16"])
        #expect(Set(CropAspect.allCases).subtracting(EditorCropRatioRow.all) == [.twoThree, .threeFour, .fiveFour])
        #expect(EditorCropRatioRow.chips.map(\.displayName) == ["Original", "Free", "1:1", "4:5"])
        #expect(EditorCropRatioRow.more.map(\.displayName) == ["4:3", "3:2", "16:9", "9:16"])
        // editor-look D4: the phone scrolls all eight in one row, everyday four
        // first, and its list has no Straighten section (Crop's action row).
        #expect(EditorCropRatioRow.ordered == EditorCropRatioRow.chips + EditorCropRatioRow.more)
        #expect(Set(EditorCropRatioRow.ordered) == Set(EditorCropRatioRow.all))
        #expect(EditorTransformSection.phoneShown.map { $0.title.uppercased() } == ["CROP", "UPRIGHT", "GEOMETRY"])
    }
}

/// The iPhone Duo's inner display held upright is regular width but 669pt wide, so
/// the editor takes the phone body with 44pt discs. The band must hold the row:
/// 11 above + 44 + 11 below, not the phone's 48 (which cut the discs in half).
@Test func theRegularWidthBandHoldsItsFortyFourPointRow() {
    let regular = EditorLayoutMetrics.editorTopBandHeight(isRegularWidth: true)
    let rowBottom = EditorLayoutMetrics.editorFloatingCommandRowTopInset
        + EditorLayoutMetrics.editorFloatingCommandButtonSize(isRegularWidth: true)
    #expect(regular >= rowBottom)
    #expect(regular == 66)
    #expect(EditorLayoutMetrics.editorTopBandHeight(isRegularWidth: false) == 48)
}
