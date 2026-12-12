import CoreGraphics
import Foundation
import Photos
import SwiftUI
import Testing
@testable import ShotDexKit
@testable import ShotDex

struct EditorPanelLayoutTests {

    /// The phone panel (FS-03.12 AC-1) is one fixed 264pt slab: a parameter zone on
    /// a 40pt row grid, the group strip (a wheel flanked by Back and Save) and a bare
    /// home-indicator inset. The target strip is exactly one grid row and eats into
    /// the zone rather than adding to the panel, so the panel is one height on
    /// every tab and row n of every group lands on the same y.
    @Test func thePhonePanelIsA264SlabOnA40PointGrid() {
        #expect(EditorLayoutMetrics.editorPanelHeight == 264)
        #expect(EditorLayoutMetrics.editorParamZoneHeight == 185)
        #expect(EditorLayoutMetrics.editorParamZoneTopInset == 8)
        #expect(EditorLayoutMetrics.editorGroupStripHeight == 54)
        #expect(EditorLayoutMetrics.editorPanelSafeAreaInset == 25)
        #expect(EditorLayoutMetrics.editorPanelRowHeight == 40)
        #expect(EditorLayoutMetrics.editorTargetStripHeight == EditorLayoutMetrics.editorPanelRowHeight)
        #expect(EditorLayoutMetrics.editorPanelCornerRadius == 22)

        // Light · Curve · Color · Mix · Point · Grade · Effects · Lens Blur ·
        // Detail · Optics · Geo · Calibration · Crop · Heal · Mask · Markup ·
        // Presets — all in the wheel, each with an icon. Heal joined in FS-03.11;
        // Lens Blur and Calibration in FS-03.15.
        #expect(EditorGroup.allCases.count == 17)
        #expect(EditorGroup.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(EditorGroup.allCases.allSatisfy { !$0.icon.isEmpty })

        // The three tiers total the slab.
        #expect(
            EditorLayoutMetrics.editorParamZoneHeight
                + EditorLayoutMetrics.editorGroupStripHeight
                + EditorLayoutMetrics.editorPanelSafeAreaInset
                == EditorLayoutMetrics.editorPanelHeight
        )

        // The rows get the zone less its inset, and less one grid row when a target
        // strip shows — the panel height is unchanged either way, and the first row
        // of a strip-less group starts exactly where the strip would have been.
        let plain = EditorLayoutMetrics.editorParamAreaHeight(hasTargetStrip: false)
        let withTarget = EditorLayoutMetrics.editorParamAreaHeight(hasTargetStrip: true)
        #expect(plain == 177)
        #expect(withTarget == 137)
        #expect(plain - withTarget == EditorLayoutMetrics.editorPanelRowHeight)
    }

    /// The floating histogram card snaps to whichever corner it is dropped in and
    /// parks there inset from the image edges.
    @Test func histogramCardSnapsToTheNearestCorner() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 600)
        #expect(EditorLayoutMetrics.nearestHistogramCorner(to: CGPoint(x: 10, y: 10), in: bounds) == .topLeading)
        #expect(EditorLayoutMetrics.nearestHistogramCorner(to: CGPoint(x: 390, y: 10), in: bounds) == .topTrailing)
        #expect(EditorLayoutMetrics.nearestHistogramCorner(to: CGPoint(x: 10, y: 590), in: bounds) == .bottomLeading)
        #expect(EditorLayoutMetrics.nearestHistogramCorner(to: CGPoint(x: 390, y: 590), in: bounds) == .bottomTrailing)

        // The expanded card is larger than the parked mini, and its resting centre
        // sits a card-half plus the inset in from the chosen corner.
        let size = EditorLayoutMetrics.histogramSize(collapsed: false)
        #expect(size == CGSize(width: 152, height: 86))
        let center = EditorLayoutMetrics.histogramCenter(for: .topTrailing, cardSize: size, in: bounds)
        #expect(center.x == bounds.maxX - EditorLayoutMetrics.histogramInset - size.width / 2)
        #expect(center.y == bounds.minY + EditorLayoutMetrics.histogramInset + size.height / 2)
    }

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
        /// the transform `EditorImageStage` applies, so the assertions below read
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

    @Test func maskPointsRoundTripBetweenNormalizedAndViewSpace() {
        let rect = CGRect(x: 30, y: 100, width: 300, height: 200)
        let point = NormalizedPoint(x: 0.25, y: 0.75)
        let view = EditorLayoutMetrics.maskViewPoint(point, in: rect)
        #expect(view == CGPoint(x: 105, y: 250))
        let back = EditorLayoutMetrics.maskNormalizedPoint(view, in: rect)
        #expect(abs(back.x - 0.25) < 0.0001)
        #expect(abs(back.y - 0.75) < 0.0001)
        // Off-photo drags pin to the edge instead of going out of range.
        let outside = EditorLayoutMetrics.maskNormalizedPoint(
            CGPoint(x: -50, y: 500),
            in: rect
        )
        #expect(outside.x == 0)
        #expect(outside.y == 1)
    }

    @Test func radialGuideScalesEachAxisByItsOwnImageDimension() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 200)
        let outer = EditorLayoutMetrics.radialGuideRect(
            center: NormalizedPoint(x: 0.5, y: 0.5),
            radiusX: 0.25,
            radiusY: 0.25,
            in: rect
        )
        // Same normalized radius, different dimensions: the ellipse is not a circle.
        #expect(outer.width == 200)
        #expect(outer.height == 100)
        #expect(outer.midX == 200)
        #expect(outer.midY == 100)
        // Feather shrinks the box to the solid core the renderer keeps.
        let inner = EditorLayoutMetrics.radialGuideRect(
            center: NormalizedPoint(x: 0.5, y: 0.5),
            radiusX: 0.25,
            radiusY: 0.25,
            feather: 0.5,
            in: rect
        )
        #expect(inner.width == 100)
        #expect(inner.height == 50)
        #expect(inner.midX == outer.midX)
    }

    @Test func maskRadiusClampsToTheSameFloorAsPlacement() {
        #expect(EditorLayoutMetrics.clampedMaskRadius(0) == 0.02)
        #expect(EditorLayoutMetrics.clampedMaskRadius(0.4) == 0.4)
        #expect(EditorLayoutMetrics.clampedMaskRadius(3) == 1)
    }

    @Test func featherReadsZeroOnTheRimAndOneAtTheCentre() {
        let center = CGPoint(x: 100, y: 100)
        let radii = CGSize(width: 80, height: 40)
        #expect(
            EditorLayoutMetrics.maskFeather(
                at: CGPoint(x: 180, y: 100),
                center: center,
                radii: radii
            ) == 0
        )
        #expect(
            EditorLayoutMetrics.maskFeather(at: center, center: center, radii: radii) == 1
        )
        // Halfway out along the short axis is the same reading as halfway out
        // along the long one: the gauge follows the ellipse, not a circle.
        let vertical = EditorLayoutMetrics.maskFeather(
            at: CGPoint(x: 100, y: 120),
            center: center,
            radii: radii
        )
        let horizontal = EditorLayoutMetrics.maskFeather(
            at: CGPoint(x: 140, y: 100),
            center: center,
            radii: radii
        )
        #expect(abs(vertical - 0.5) < 0.0001)
        #expect(abs(vertical - horizontal) < 0.0001)
    }

    @Test func brushCursorGeometryMatchesTheRenderer() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
        // Size is a fraction of the short edge, so 0.2 is a 60pt footprint.
        #expect(EditorLayoutMetrics.brushDiameter(size: 0.2, in: rect) == 60)
        // The core ring is the renderer's hard centre before the feather ramp;
        // no feather means the whole stamp is core, full feather keeps a nub.
        #expect(EditorLayoutMetrics.brushCoreScale(feather: 0) == 1)
        #expect(abs(EditorLayoutMetrics.brushCoreScale(feather: 0.5) - 0.6) < 0.0001)
        #expect(abs(EditorLayoutMetrics.brushCoreScale(feather: 1) - 0.2) < 0.0001)
    }

    @Test func zoomingInShrinksWhatAStrokeRecordsSoDetailIsReachable() {
        // The Size slider is a screen size: at 4× the same ring under the finger
        // covers a quarter of the image it did at 1×, which is the whole point of
        // zooming in to paint an eyelash.
        #expect(EditorLayoutMetrics.paintedSize(0.2, zoomScale: 1) == 0.2)
        #expect(abs(EditorLayoutMetrics.paintedSize(0.2, zoomScale: 4) - 0.05) < 0.000001)
        // And at the 10× ceiling a half-of-the-short-edge brush is down to 2% of it.
        #expect(
            abs(
                EditorLayoutMetrics.paintedSize(
                    0.2,
                    zoomScale: EditorLayoutMetrics.maximumZoomScale
                ) - 0.02
            ) < 0.000001
        )
        // Zooming out past 1× is not a thing, so it never *grows* a stroke.
        #expect(EditorLayoutMetrics.paintedSize(0.2, zoomScale: 0.5) == 0.2)
    }

    @Test func theBrushKeepsItsScreenSizeAtEveryZoom() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
        let size = 0.2
        // The invariant the whole screen-sized-brush design rests on: the cursor is
        // drawn inside a stack scaled by the zoom, so `diameter × zoom` — what the
        // eye actually sees — must not move.
        let onScreen = EditorLayoutMetrics.brushDiameter(size: size, in: rect)
        for zoom in [CGFloat(1), 2, 4, EditorLayoutMetrics.maximumZoomScale] {
            let drawn = EditorLayoutMetrics.brushCursorDiameter(
                size: size,
                in: rect,
                zoomScale: zoom
            )
            #expect(abs(drawn * zoom - onScreen) < 0.0001)
        }

        // And the ring keeps promising what the stroke records: the footprint of
        // `paintedSize` at that zoom is the same 60pt on screen.
        for zoom in [CGFloat(1), 4, EditorLayoutMetrics.maximumZoomScale] {
            let painted = EditorLayoutMetrics.brushDiameter(
                size: EditorLayoutMetrics.paintedSize(size, zoomScale: zoom),
                in: rect
            )
            #expect(abs(painted * zoom - onScreen) < 0.0001)
        }

        // The 8pt floor is a *screen* floor — it survives the multiply back out,
        // so the smallest brush is still visible at 800% instead of vanishing.
        let tiny = EditorLayoutMetrics.brushCursorDiameter(
            size: 0.001,
            in: rect,
            zoomScale: EditorLayoutMetrics.maximumZoomScale
        )
        #expect(abs(tiny * EditorLayoutMetrics.maximumZoomScale - 8) < 0.0001)

        // Zoom below 1× cannot inflate the ring, matching `paintedSize`.
        #expect(
            EditorLayoutMetrics.brushCursorDiameter(size: size, in: rect, zoomScale: 0.5)
                == onScreen
        )
    }

    @Test func brushControlsReadOutAsBareNumbersOutOfAHundred() {
        // Lightroom's brush numbers, and for the same reason: what each control is a
        // fraction *of* differs, so a `%` sign would be read as "of the photo".
        #expect(
            EditorLayoutMetrics.brushAmountText(0.25, in: EditorLayoutMetrics.brushSizeRange)
                == "50"
        )
        // The top of every brush slider is 100, whatever its underlying range —
        // that is what lets Size, Feather and Flow be compared at a glance.
        #expect(
            EditorLayoutMetrics.brushAmountText(
                EditorLayoutMetrics.brushSizeRange.upperBound,
                in: EditorLayoutMetrics.brushSizeRange
            ) == "100"
        )
        #expect(EditorLayoutMetrics.brushAmountText(0.45, in: 0...1) == "45")
        #expect(EditorLayoutMetrics.brushAmountText(0, in: 0...1) == "0")
        // Nothing overflows the value column: out-of-range input clamps.
        #expect(EditorLayoutMetrics.brushAmountText(3, in: 0...1) == "100")
        #expect(EditorLayoutMetrics.brushAmountText(-1, in: 0...1) == "0")
        #expect(EditorLayoutMetrics.brushAmountText(0.5, in: 0...0) == "0")
    }

    @Test func theZoomReadoutIsRoundedPercent() {
        #expect(EditorLayoutMetrics.zoomPercent(1) == 100)
        #expect(EditorLayoutMetrics.zoomPercent(3.456) == 346)
        #expect(
            EditorLayoutMetrics.zoomPercent(EditorLayoutMetrics.maximumZoomScale) == 1_000
        )
    }

    @Test func gradientRailsRunPerpendicularToTheAxis() {
        // Vertical axis (the default top-to-bottom gradient): rails are horizontal.
        let (a, b) = EditorLayoutMetrics.perpendicularSegment(
            through: CGPoint(x: 100, y: 50),
            axis: CGVector(dx: 0, dy: 1),
            length: 200
        )
        #expect(abs(a.y - 50) < 0.0001)
        #expect(abs(b.y - 50) < 0.0001)
        #expect(abs(abs(a.x - b.x) - 200) < 0.0001)
        // A diagonal axis: the rail's dot product with the axis is zero.
        let axis = CGVector(dx: 3, dy: 4)
        let (c, d) = EditorLayoutMetrics.perpendicularSegment(
            through: CGPoint(x: 10, y: 10),
            axis: axis,
            length: 100
        )
        let rail = CGVector(dx: d.x - c.x, dy: d.y - c.y)
        #expect(abs(rail.dx * axis.dx + rail.dy * axis.dy) < 0.0001)
        #expect(abs(hypot(rail.dx, rail.dy) - 100) < 0.0001)
        // Degenerate axis still produces a horizontal rail rather than nothing.
        let (e, f) = EditorLayoutMetrics.perpendicularSegment(
            through: .zero,
            axis: CGVector(dx: 0, dy: 0),
            length: 10
        )
        #expect(abs(e.y - f.y) < 0.0001)
        #expect(abs(abs(e.x - f.x) - 10) < 0.0001)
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

    /// Five sections, and the panel says so in one place: the catalog. A screen
    /// that hand-listed them is how Color went missing from one device once.
    /// AC-1: the list the screen actually draws, not a catalog copy of it.
    /// Tone Curve, Color Mixer, Point Color and Grading are sections of their
    /// own (board `IP1_Edit`), named in full there.
    @Test func thePanelListsElevenSections() {
        #expect(PhotoEditorScreen.sidebarParameterGroups == [
            .light, .curve, .color, .colorMix, .pointColor, .grade,
            .effects, .lensBlur, .detail, .optics, .calibration,
        ])
        #expect(EditorGroup.curve.sidebarTitle() == "Tone Curve")
        #expect(EditorGroup.colorMix.sidebarTitle() == "Color Mixer")
        #expect(EditorGroup.pointColor.sidebarTitle() == "Point Color")
        #expect(EditorGroup.grade.sidebarTitle() == "Grading")
        #expect(EditorGroup.light.sidebarTitle() == EditorGroup.light.title)
        #expect(EditorGroup.colorMix.sidebarTitle(blackAndWhite: true) == "B&W Mix")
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

    /// The short column keeps the histogram and pays for it by shrinking it, and
    /// buys another 20pt back across five cards by tightening their spacing.
    @Test func theShortColumnShrinksChromeInsteadOfDroppingIt() {
        let duo = Self.duoInner.height
        let iPad = Self.iPad11Landscape.height

        #expect(EditorLayoutMetrics.isShortColumn(duo))
        #expect(!EditorLayoutMetrics.isShortColumn(iPad))

        #expect(EditorLayoutMetrics.sidebarHistogramHeight(forColumnHeight: duo) == 56)
        #expect(EditorLayoutMetrics.sidebarHistogramHeight(forColumnHeight: iPad) == 92)
        // The Duo's inner display drops the mode title and shrinks the graph
        // again (DUO_LOOP 20b); an iPad that is merely short does not.
        #expect(EditorLayoutMetrics.sidebarHistogramHeight(forColumnHeight: duo, isDuoInner: true) == 40)
        #expect(EditorLayoutMetrics.sidebarHistogramHeight(forColumnHeight: iPad, isDuoInner: false) == 92)

        // Every closed group still fits the Duo's scroll area: one 44pt
        // hairline row each (editor-look D5, no card gap; eleven since Tone
        // Curve and the colour tools became sections) against the column left after the
        // fixed parts.
        let fixed = EditorLayoutMetrics.sidebarHistogramHeight(forColumnHeight: duo)
            + EditorLayoutMetrics.sidebarModeHeaderHeight
        let cards = CGFloat(PhotoEditorScreen.sidebarParameterGroups.count)
            * EditorLayoutMetrics.sidebarSectionHeaderHeight
        #expect(fixed <= 180)
        #expect(cards <= duo - EditorLayoutMetrics.editorTopBandHeight - fixed)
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

    /// Primary actions are told apart by colour, not by size.
    @Test func primaryActionsAreSmall() {
        #expect(EditorLayoutMetrics.editorPrimaryButtonHeight == 32)
        #expect(EditorLayoutMetrics.editorPrimaryButtonMaxWidth <= 96)
        #expect(EditorLayoutMetrics.sidebarCommitBarHeight == 48)
        // And a slider's target is a full 44 even though its cursor is a 2pt bar.
        #expect(EditorLayoutMetrics.sidebarSliderHitHeight == 44)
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

    /// The canvas the photo gets on an 11" iPad in landscape (AC-20). The
    /// 2026-09-22 baseline was 842 wide; the resize handle between canvas and
    /// panel takes 10 of it, which this test used to leave out while the
    /// device measured 832. 832 is the floor now (D5, 2026-09-30) — measured,
    /// not the number the arithmetic wished for. Height: window minus the
    /// command band. Cards, the footer move and the Save pill must all come
    /// out of chrome the panel already had.
    @Test func theCanvasDoesNotShrinkBelowTheMeasuredBaseline() {
        let canvasWidth = Self.iPad11Landscape.width
            - EditorLayoutMetrics.sidebarDefaultWidth
            - EditorLayoutMetrics.sidebarRailWidth
            - EditorLayoutMetrics.sidebarResizeHandleWidth
        let canvasHeight = Self.iPad11Landscape.height - EditorLayoutMetrics.editorTopBandHeight

        #expect(canvasWidth >= 832)
        #expect(canvasHeight >= 782)

        // And the panel is still paid for in width, never in canvas height: the
        // sidebar range has not crept upwards.
        #expect(EditorLayoutMetrics.sidebarWidthRange.upperBound <= 420)
    }

    /// The Duo's inner display is the reason the short-column rule exists: it
    /// passes the sidebar gate and then leaves the panel less than 600pt, of
    /// which the histogram and the Look row would be 165.
    @Test func duoInnerIsAShortColumnAndTheIPadIsNot() {
        #expect(Self.duoInner.height < EditorLayoutMetrics.sidebarShortColumnHeight)
        #expect(Self.iPadLandscape.height > EditorLayoutMetrics.sidebarShortColumnHeight)

        // What the fold buys, in points: the fixed furniture without those two
        // rows has to leave room for Light — a 44pt header and eight 46pt rows.
        let barAndInsets: CGFloat = 52 + 24 + 24
        let column = Self.duoInner.height - barAndInsets
        let modeHeader = EditorLayoutMetrics.sidebarModeHeaderHeight
        let footer = AppTheme.Size.primaryActionHeight + AppTheme.Spacing.md + 24
        let foldedFurniture = modeHeader + footer + 2
        let lightGroup = EditorLayoutMetrics.sidebarSectionHeaderHeight
            + 8 * EditorLayoutMetrics.sidebarSliderRowHeight
        #expect(column - foldedFurniture > lightGroup)

        // And that it was not, before: histogram block plus Look row is what
        // pushed the same column under the group it opens on.
        let histogramBlock = EditorLayoutMetrics.sidebarHistogramHeight
            + AppTheme.Spacing.md + AppTheme.Spacing.sm
        let unfolded = foldedFurniture + histogramBlock
            + EditorLayoutMetrics.sidebarLookRowHeight + 1
        #expect(column - unfolded < lightGroup)
    }

    /// FS-03.13 AC-16. The Edit index lists every Edit group of the catalog,
    /// each once, in order — "Grading", never "Grade" — and no Geometry,
    /// which is Transform's.
    @Test func phoneIndexListsEveryEditGroupOnce() {
        let groups = EditorEditIndex.groups
        #expect(Set(groups).count == groups.count)
        let titles = groups.map { EditorEditIndex.title(of: $0, blackAndWhite: false) }
        #expect(titles.contains("Grading") && !titles.contains("Grade"))
        #expect(!groups.contains(.geo) && !groups.contains(.cropGeometry))
        // Every parameter group of the wheel's adjust tool is in the list.
        let adjust = EditorGroup.allCases.filter { $0.tool == .adjust && $0 != .geo }
        #expect(Set(adjust).isSubset(of: Set(groups)))
        #expect(groups.first == .light && groups[1] == .curve)
    }

    /// FS-03.13 AC-14. Six tools, fixed, in order; every group lights exactly
    /// one of them; the four that build on the photo open a session.
    @Test func sixToolsCoverEveryGroup() {
        #expect(EditorTool.allCases.map(\.title) == ["Presets", "Adjust", "Crop", "Mask", "Heal", "Markup"])
        #expect(EditorTool.allCases.filter(\.isSession) == [.transform, .mask, .heal, .markup])
        for group in EditorGroup.allCases {
            let tool = EditorTool.tool(for: group)
            #expect(EditorTool.allCases.contains(tool))
        }
        #expect(EditorTool.tool(for: .grade) == .edit && EditorTool.tool(for: .cropGeometry) == .transform)
        #expect(EditorTool.edit.group(editListGroup: .detail) == .detail)
        #expect(EditorTool.edit.group(editListGroup: nil) == .light)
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

    /// FS-03.13 AC-37. The 49 looks make 13 rows of the 4-column grid, a
    /// 62pt thumbnail and its name 90pt a row with the gap.
    @Test func presetGridIsFourColumnsOfThirteenRows() {
        #expect(PhotoFilter.allCases.count == 49)
        let rows = (PhotoFilter.allCases.count + EditorFiltersPanel.gridColumns - 1) / EditorFiltersPanel.gridColumns
        #expect(rows == 13)
        #expect(EditorFiltersPanel.tileThumbnailHeight == 62)
    }

    /// FS-03.13 AC-42. A multi-photo edit on an iPhone 17: a 3:4 photo gets
    /// 264 and a 492pt stage (874 − 62 − 56 − 264), where it is 369×492; a
    /// 3:2 photo gets 344. AC-41: a tool hides the strip and the panel takes
    /// its 56 back — 400 — so the stage keeps its height.
    @Test func batchPanelCountsTheFilmstrip() {
        func base(_ aspect: Double) -> CGFloat {
            EditorLayoutMetrics.phonePanelHeight(
                screenHeight: 874, topBand: 62, filmstrip: EditorPhoneFilmstrip.height, stageWidth: 402, aspect: aspect
            )
        }
        #expect(base(0.75) == 264)
        let stage: CGFloat = 874 - 62 - EditorPhoneFilmstrip.height - base(0.75)
        #expect(stage == 492)
        #expect(abs(stage * 0.75 - 369) < 0.5)
        #expect(base(1.5) == 344)
        let inTool = EditorLayoutMetrics.phonePanelHeight(base: base(1.5), showsCurve: false, hiddenFilmstrip: EditorPhoneFilmstrip.height)
        #expect(inTool == 400)
        #expect(874 - 62 - inTool == 874 - 62 - EditorPhoneFilmstrip.height - base(1.5), "the stage does not move")
    }

    // MARK: Panel by photo (FS-03.13a §2)

    static func panel(_ aspect: Double, screen: CGSize = CGSize(width: 402, height: 874), band: CGFloat = 62) -> CGFloat {
        EditorLayoutMetrics.phonePanelHeight(
            screenHeight: screen.height, topBand: band, filmstrip: 0, stageWidth: screen.width, aspect: aspect
        )
    }

    /// AC-1, AC-2, AC-3. The 80pt extra comes only out of letterbox: 3:2 and
    /// 1:1 get 344 on an iPhone 17, 4:5 gets 264; on an SE (375×667, band 48)
    /// 1:1 no longer fits and gets 264 while 3:2 still gets 344. The zone is
    /// 265 on 344 — six 40pt rows and change — and 185 on 264.
    @Test func phonePanelIs344OnlyWhenTheExtraIsLetterbox() {
        #expect(Self.panel(1.5) == 344)
        #expect(Self.panel(0.8) == 264)
        #expect(Self.panel(1) == 344)
        let se = CGSize(width: 375, height: 667)
        #expect(Self.panel(1, screen: se, band: 48) == 264)
        #expect(Self.panel(1.5, screen: se, band: 48) == 344)
        #expect(EditorLayoutMetrics.paramZoneHeight(panel: 344) == 265)
        #expect(EditorLayoutMetrics.paramZoneHeight(panel: 264) == 185)
        #expect(Int(EditorLayoutMetrics.paramZoneHeight(panel: 344) / EditorLayoutMetrics.editorPanelRowHeight) == 6)
        // AC-5: Curve grows a 264 panel to 315 (a 236 zone); 344 has room.
        #expect(EditorLayoutMetrics.phonePanelHeight(base: 264, showsCurve: true) == 315)
        #expect(EditorLayoutMetrics.phonePanelHeight(base: 344, showsCurve: true) == 344)
        #expect(EditorLayoutMetrics.paramZoneHeight(panel: 315) == 236)
    }

    /// AC-6. The shape needs only the asset's pixel size and the saved crop —
    /// nothing downloaded — quarter turns swapping the sides.
    @Test func panelHeightNeedsOnlyAssetPixelSize() {
        #expect(EditorLayoutMetrics.panelAspect(pixelWidth: 6000, pixelHeight: 4000, crop: .identity) == 1.5)
        var square = PhotoCropRecipe.identity
        square.rect = NormalizedRect(x: 1.0 / 6, y: 0, width: 4.0 / 6, height: 1)
        #expect(abs((EditorLayoutMetrics.panelAspect(pixelWidth: 6000, pixelHeight: 4000, crop: square) ?? 0) - 1) < 1e-9)
        var turned = PhotoCropRecipe.identity
        turned.quarterTurns = 1
        #expect(abs((EditorLayoutMetrics.panelAspect(pixelWidth: 6000, pixelHeight: 4000, crop: turned) ?? 0) - 2.0 / 3) < 1e-9)
        #expect(EditorLayoutMetrics.panelAspect(pixelWidth: 0, pixelHeight: 0, crop: .identity) == nil)
    }

    /// AC-4. The shape settles once, from the photo as saved; a crop made in
    /// the session does not move the panel.
    @MainActor @Test func phonePanelStaysFixedForTheSession() {
        let controller = PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
        var saved = PhotoEditRecipe.identity
        saved.crop.rect = NormalizedRect(x: 0, y: 0, width: 0.5, height: 1)
        controller.settlePanelAspect(with: saved)
        let settled = controller.panelAspect
        var cropped = PhotoEditRecipe.identity
        cropped.crop.rect = NormalizedRect(x: 0, y: 0, width: 1, height: 0.2)
        controller.settlePanelAspect(with: cropped)
        controller.recipe.crop = cropped.crop
        #expect(controller.panelAspect == settled)
    }

    /// The compact bands of FS-03.17 (FS-03.18 §6, user 2026-11-22): the Duo
    /// cover's 382pt band holds Back · Undo · Redo · History · Reset All ·
    /// Revert · Recall · Compare and the 46pt histogram with no ⋯; a 669pt
    /// upright Duo band takes the four edit-state discs and a 402pt phone does
    /// not — beside its island there is room for histogram · Compare · Save only.
    @Test func compactBandsFitTheirDiscs() {
        let disc = EditorLayoutMetrics.editorFloatingCommandButtonSize
        let histogram = EditorLayoutMetrics.duoBandHistogramSize.width
        // The cover band spans the whole 382pt safe width, above the photo
        // *and* the tool column (FS-03.17c §2, row 19b).
        let coverBand: CGFloat = 382
        let cover = 16 + disc * 8 + 5 * 7 + 5 + histogram + 4
        #expect(cover <= coverBand)

        #expect(669 >= EditorLayoutMetrics.editorBandEditStateDiscsMinWidth)
        #expect(402 < EditorLayoutMetrics.editorBandEditStateDiscsMinWidth)
        // Upright Duo: Back · 12 · Undo · Redo … 4 discs · histogram · Compare · Save.
        let upright = 20 + disc + 12 + disc * 2 + 5 + 12 + disc * 4 + 5 * 4 + histogram + 5 + disc * 2 + 5 * 2 + 20
        #expect(upright <= 669)
    }

    /// FS-03.17c §2 (row 19b): under the 382pt band, the photo and list keep
    /// 326 and the 56pt column beside the vertical bar holds six cells and —
    /// at its foot — Save, or ✕ over ✓ at 44 inside a tool, clear of the
    /// home inset. Drawn numbers the DC boards copy.
    @Test func duoCoverColumnFitsBetweenBandAndHomeInset() {
        typealias Column = EditorToolColumn<EmptyView>
        let window = CGSize(width: 466, height: 678)
        let safeWidth: CGFloat = 382
        let homeInset: CGFloat = 34
        let top = EditorLayoutMetrics.duoCoverBandHeight
        let columnHeight = window.height - top - homeInset
        let cellsEnd = AppTheme.Spacing.sm + Column.cellSize.height * CGFloat(EditorTool.allCases.count)
        let foot = Column.sessionDiscSide * 2 + Column.sessionSpacing + Column.footInset
        #expect(cellsEnd + AppTheme.Spacing.md + foot <= columnHeight)
        #expect(Column.cellSize.width <= Column.width)
        // Board numbers: cells y52…376, ✓ / Save target y584–628, ✕ y528–572.
        #expect(top + cellsEnd == 376)
        let footBottom = window.height - homeInset - Column.footInset
        #expect(footBottom == 628)
        #expect(footBottom - Column.sessionDiscSide * 2 - Column.sessionSpacing == 528)
        // Photo and list: 326 wide; photo 300 tall over the 300 list.
        #expect(safeWidth - Column.width == 326)
        #expect(columnHeight - EditorLayoutMetrics.duoCoverListHeight == 300)
    }

    /// FS-03.17c §2 (row 19b2): the cover's band keeps its discs drawn at y9
    /// (the DC boards) and every touch area starts at y19, below the dead
    /// band, 44 tall (the histogram over the column stops at its first cell);
    /// the areas tile the band with no overlap, stay out of the vertical bar
    /// and the column's cells, and AC-47's tap at (33, 46) lands on Back.
    @Test func duoCoverBandTouchAreasClearTheDeadBand() {
        typealias Metrics = EditorLayoutMetrics
        let bandWidth: CGFloat = 382
        let half = Metrics.duoCoverBandGap / 2
        // Lay the band out the way `duoCoverBand` does: seven discs flush from
        // 16 − half, Compare and the histogram flush against 382 − (4 − half).
        let leadingItems = Array(repeating: DuoCoverBandItem.disc, count: 7)
        var x = Metrics.duoCoverBandLeadingInset
        var hits: [(item: DuoCoverBandItem, hit: CGRect, drawn: CGRect)] = []
        func place(_ item: DuoCoverBandItem, at minX: CGFloat) {
            let padding = Metrics.duoCoverBandHitPadding(item)
            let size = Metrics.duoCoverBandHitSize(item)
            let hit = CGRect(x: minX, y: Metrics.duoCoverDeadBandHeight, width: size.width, height: size.height)
            let drawn = CGRect(
                x: hit.minX + padding.leading,
                y: hit.minY + padding.top,
                width: item.drawnSize.width,
                height: item.drawnSize.height
            )
            hits.append((item, hit, drawn))
        }
        for item in leadingItems {
            place(item, at: x)
            x += Metrics.duoCoverBandHitSize(item).width
        }
        let trailingEdge = bandWidth - Metrics.duoCoverBandTrailingInset
        let histogramWidth = Metrics.duoCoverBandHitSize(.histogram).width
        let compareWidth = Metrics.duoCoverBandHitSize(.compare).width
        place(.compare, at: trailingEdge - histogramWidth - compareWidth)
        place(.histogram, at: trailingEdge - histogramWidth)

        // Drawn where the DC boards draw them.
        #expect(hits.map(\.drawn.minX) == [16, 55, 94, 133, 172, 211, 250, 293, 332])
        for entry in hits where entry.item != .histogram {
            #expect(entry.drawn.minY == Metrics.duoCoverBandDiscTop)
        }
        #expect(hits.last?.drawn.maxX == 378)
        #expect(hits.last?.drawn.midY == hits.first?.drawn.midY)

        for (index, entry) in hits.enumerated() {
            // Nothing tappable in the dead band, and every drawn control is
            // still under its own area below it.
            #expect(entry.hit.minY == Metrics.duoCoverDeadBandHeight)
            #expect(entry.hit.minX <= entry.drawn.minX && entry.hit.maxX >= entry.drawn.maxX)
            #expect(entry.hit.maxY >= entry.drawn.maxY)
            #expect(entry.hit.maxX <= bandWidth)
            if entry.item == .histogram {
                #expect(entry.hit.maxY == Metrics.duoCoverColumnCellsTop)
            } else {
                #expect(entry.hit.height == AppTheme.Size.minTouch)
            }
            // Clear of the column's cells (x ≥ 328 from y52).
            if entry.hit.maxX > Metrics.duoCoverColumnCellsMinX {
                #expect(entry.hit.maxY <= Metrics.duoCoverColumnCellsTop)
            }
            if index > 0 {
                #expect(hits[index - 1].hit.maxX <= entry.hit.minX)
            }
        }
        // Edge to edge with no seam: one area ends where the next begins —
        // Recall's meets Compare's too, because Compare carries the 4pt slack
        // — so a tap anywhere in the band lands on a control, never on the
        // photo under it.
        for index in 1..<hits.count {
            #expect(hits[index - 1].hit.maxX == hits[index].hit.minX)
        }
        #expect(hits.first?.hit.minX == AppTheme.Spacing.lg - half)
        #expect(hits.last?.drawn.maxX == bandWidth - AppTheme.Spacing.xs)
        #expect(hits.last?.hit.maxX == trailingEdge)
        #expect(hits[7].hit.maxX == Metrics.duoCoverColumnCellsMinX)
        // AC-47: Back takes a tap under its drawing, at (33, 46).
        #expect(hits[0].hit.contains(CGPoint(x: 33, y: 46)))
        #expect(!hits[0].drawn.contains(CGPoint(x: 33, y: 46)))
    }

    /// FS-03.17c §2, D10: the four sessions and Curve (from Edit or a mask)
    /// lock the column and put ✕ / ✓ at its foot; Presets and Edit leave the
    /// cells live and Save there.
    @Test func duoCoverColumnLocksInEverySessionAndInCurve() {
        typealias Column = EditorToolColumn<EmptyView>
        for tool in EditorTool.allCases {
            #expect(Column.isInTool(current: tool, isInSubTool: false) == tool.isSession)
            #expect(Column.isInTool(current: tool, isInSubTool: true))
        }
        #expect(!Column.isInTool(current: .presets, isInSubTool: false))
        #expect(!Column.isInTool(current: .edit, isInSubTool: false))
        #expect(Column.isInTool(current: EditorTool.tool(for: .curve), isInSubTool: true))
        #expect(Column.isInTool(current: EditorTool.tool(for: .cropGeometry), isInSubTool: false))
    }

    /// PH01: on an island phone the histogram pill starts just right of the
    /// island and runs to Save, 5pt apart — the phone band has no Compare
    /// disc since 2026-12-12 — which gives the pill 76pt on a 402pt iPhone 17
    /// and keeps it clear of the island.
    @Test func phoneBandHistogramClearsTheIslandAndIsWideEnoughToRead() {
        let leading = EditorLayoutMetrics.editorHistogramPillLeading(bandWidth: 402)
        let width = EditorLayoutMetrics.editorPhoneBandHistogramWidth(bandWidth: 402)
        #expect(leading == 267)
        #expect(width == 76)
        // The iPhone 17's island is 126pt, centred: its right edge is 264,
        // and the metric's island allowance is at least that wide.
        let islandWidth: CGFloat = 126
        #expect(EditorLayoutMetrics.editorDynamicIslandWidth >= islandWidth)
        #expect(leading >= 402 / 2 + islandWidth / 2)
        // A 393pt phone (iPhone 16) still gets about twice the old 37.
        #expect(EditorLayoutMetrics.editorPhoneBandHistogramWidth(bandWidth: 393) >= 67)
    }

    /// The view's reserve lands the pill on its leading edge: side inset,
    /// Back · 2 · Undo · Redo (with the HStack's 5pt gaps), 5, reserve, 5.
    @Test func phoneBandReserveLandsThePillOnItsLeading() {
        let disc = EditorLayoutMetrics.editorFloatingCommandButtonSize
        let gap = EditorLayoutMetrics.editorBandGroupSpacing
        let left = disc * 3 + gap * 2 + 2 + gap
        // A cluster wider than the island's left edge gets no reserve, not a negative one.
        #expect(EditorLayoutMetrics.editorPhoneBandReserve(bandWidth: 402, leftClusterWidth: 300) == 0)
        for width: CGFloat in [393, 402, 430] {
            let reserve = EditorLayoutMetrics.editorPhoneBandReserve(bandWidth: width, leftClusterWidth: left)
            let pillX = EditorLayoutMetrics.editorFloatingCommandSideInset + left + gap + reserve + gap
            #expect(pillX == EditorLayoutMetrics.editorHistogramPillLeading(bandWidth: width), "width \(width)")
        }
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
