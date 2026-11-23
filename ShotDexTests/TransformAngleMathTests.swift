import CoreGraphics
import Photos
import Testing
@testable import ShotDex
import ShotDexKit

/// FS-03.17 §5 D11: the Transform ruler, the two-finger turn and the crop
/// frame that stays on the turned photo.
struct TransformAngleMathTests {
    private typealias M = TransformAngleMath

    // MARK: Ruler (AC-9, AC-10)

    /// AC-9: swiped to +3.2° then back to 0.3° it stops at 0.3°; on to −0.2°
    /// it lands on 0 and says so (the haptic).
    @Test func rulerStopsAtThreeTenthsAndSnapsFromMinusTwoTenths() {
        let start = 0.0
        let out = M.angle(start: start, rulerTranslation: -3.2 * M.pointsPerDegree)
        #expect(out.degrees == 3.2 && !out.isSnapped)
        let back = M.angle(start: out.degrees, rulerTranslation: 2.9 * M.pointsPerDegree)
        #expect(abs(back.degrees - 0.3) < 1e-9)
        #expect(!back.isSnapped)
        let past = M.angle(start: back.degrees, rulerTranslation: 0.5 * M.pointsPerDegree)
        #expect(past.degrees == 0)
        #expect(past.isSnapped)
    }

    /// The detent is narrower than a quarter degree either side, symmetric.
    @Test func snapThresholdIsBetweenTwoAndThreeTenths() {
        #expect(M.snapped(0.2).degrees == 0)
        #expect(M.snapped(-0.2).degrees == 0)
        #expect(M.snapped(0.3).degrees == 0.3)
        #expect(M.snapped(-0.3).degrees == -0.3)
    }

    /// Dragging the strip right lowers the value; it never leaves ±45°.
    @Test func dragDirectionAndClamp() {
        #expect(M.angle(start: 10, rulerTranslation: 8).degrees == 9)
        #expect(M.angle(start: 40, rulerTranslation: -800).degrees == 45)
        #expect(M.angle(start: -40, rulerTranslation: 800).degrees == -45)
    }

    /// AC-11: fingers turning 5° counter-clockwise read +5.0°; clockwise −5.0°.
    @Test func twoFingerTurnIsTheSameAngle() {
        #expect(M.angle(start: 0, fingersTurnedClockwise: -5).degrees == 5)
        #expect(M.valueText(M.angle(start: 0, fingersTurnedClockwise: -5).degrees) == "+5.0°")
        #expect(M.angle(start: 2, fingersTurnedClockwise: 5).degrees == -3)
        #expect(M.angle(start: 0.4, fingersTurnedClockwise: 0.3).isSnapped)
    }

    @Test func valueTextUsesATrueMinus() {
        #expect(M.valueText(-3.2) == "\u{2212}3.2°")
        #expect(M.valueText(0) == "0.0°")
        #expect(M.valueText(-0.04) == "0.0°")
        #expect(M.valueText(12.34) == "+12.3°")
    }

    @Test func voiceOverStepsInTenths() {
        #expect(M.adjusted(0, increment: true) == 0.1)
        #expect(abs(M.adjusted(-3.2, increment: false) - -3.3) < 1e-9)
        #expect(M.adjusted(45, increment: true) == 45)
    }

    /// One tick a degree, a long one every 5°, only those on the strip.
    @Test func ticksFollowTheValue() {
        let ticks = M.ticks(current: -3.2, halfWidth: 185)
        let zero = ticks.first { $0.degrees == 0 }
        #expect(abs((zero?.offset ?? 0) - 3.2 * 8) < 1e-6)
        #expect(zero?.isMajor == true)
        #expect(ticks.first { $0.degrees == 1 }?.isMajor == false)
        #expect(ticks.allSatisfy { abs($0.offset) <= 185 })
        #expect(ticks.count == 46)
    }

    // MARK: Stage layout (AC-17, PH07)

    /// The board's 3:2 photo on the 402×468 iPhone stage: 342×228 at
    /// 30,120 — the ruler and discs leave it where it was.
    @Test func boardPhotoStaysCentred() {
        let stage = CGSize(width: 402, height: 468)
        let rect = M.photoRect(stage: stage, inset: 30, imageAspect: 1.5, discSize: 34, showsRuler: true)
        #expect(abs(rect.minX - 30) < 0.01 && abs(rect.minY - 120) < 0.01)
        #expect(abs(rect.width - 342) < 0.01 && abs(rect.height - 228) < 0.01)
        #expect(M.rulerRect(stage: stage) == CGRect(x: 16, y: 412, width: 370, height: 44))
    }

    /// A 2:3 photo would run under the ruler and the discs: it is fitted in
    /// the room between them.
    @Test func tallPhotoClearsRulerAndDiscs() {
        let stage = CGSize(width: 402, height: 468)
        let rect = M.photoRect(stage: stage, inset: 30, imageAspect: 2.0 / 3.0, discSize: 34, showsRuler: true)
        #expect(rect.minY >= M.discTop + 34 + M.chromeClearance - 0.01)
        #expect(rect.maxY <= M.rulerRect(stage: stage).minY - M.chromeClearance + 0.01)
        #expect(abs(rect.width / rect.height - 2.0 / 3.0) < 1e-6)
    }

    /// Turned 3.2°, a 3:2 photo is drawn 1.082× (board PH07) so a full crop
    /// keeps the photo's size and centre.
    @Test func turnedPhotoZoomsByTheBoardFactor() {
        let photo = CGRect(x: 30, y: 120, width: 342, height: 228)
        let turned = M.turnedPhotoRect(photoRect: photo, imageAspect: 1.5, degrees: -3.2)
        let scale = 1 / RotatedCropFit.coverScale(imageAspect: 1.5, degrees: -3.2)
        #expect(abs(scale - 1.082) < 0.001)
        #expect(abs(turned.midX - photo.midX) < 1e-6 && abs(turned.midY - photo.midY) < 1e-6)
        let full = RotatedCropFit.rect(.full, from: 0, to: -3.2, imageAspect: 1.5)
        #expect(abs(full.width * turned.width - 342) < 0.01)
        #expect(abs(full.height * turned.height - 228) < 0.01)
    }

    // MARK: Boundaries

    /// Tenths grid and the ±45° clamp.
    @Test func roundedSnapsToTenthsAndClamps() {
        let cases: [(Double, Double)] = [(3.14, 3.1), (-3.16, -3.2), (50, 45), (-90, -45), (0.04, 0)]
        for (input, expected) in cases {
            #expect(abs(M.rounded(input) - expected) < 1e-9, "rounded(\(input)) should be \(expected)")
        }
    }

    /// The threshold itself is outside the detent (`<`, not `<=`).
    @Test func snapThresholdIsExclusive() {
        #expect(!M.snapped(M.zeroSnapThreshold).isSnapped)
        #expect(!M.snapped(-M.zeroSnapThreshold).isSnapped)
        #expect(M.snapped(0).isSnapped)
    }

    @Test func voiceOverDecrementClampsAtMinusFortyFive() {
        #expect(M.adjusted(-45, increment: false) == -45)
    }

    /// A zero-width strip keeps only a tick exactly under the centre line.
    @Test func ticksWithNoRoomKeepOnlyTheCentreTick() {
        let ticks = M.ticks(current: 3, halfWidth: 0)
        #expect(ticks.map(\.degrees) == [3])
        #expect(M.ticks(current: 3.5, halfWidth: 0).isEmpty)
    }

    @Test func rulerNeverGoesNegativeWidthOnATinyStage() {
        let rect = M.rulerRect(stage: CGSize(width: 20, height: 100))
        #expect(rect.width == 0, "16pt insets each side of a 20pt stage leave no strip")
    }

    /// No discs, no ruler: the photo is just fitted in the inset area.
    @Test func photoWithNoChromeIsFittedInTheInset() {
        let rect = M.photoRect(stage: CGSize(width: 400, height: 400), inset: 20, imageAspect: 2, discSize: nil, showsRuler: false)
        #expect(abs(rect.width - 360) < 1e-9 && abs(rect.height - 180) < 1e-9)
        #expect(abs(rect.midX - 200) < 1e-9 && abs(rect.midY - 200) < 1e-9)
    }

    /// Unturned, the stage draws the photo exactly where `photoRect` is.
    @Test func unturnedPhotoRectIsUnchanged() {
        let photo = CGRect(x: 30, y: 120, width: 342, height: 228)
        let turned = M.turnedPhotoRect(photoRect: photo, imageAspect: 1.5, degrees: 0)
        #expect(abs(turned.minX - photo.minX) < 1e-6 && abs(turned.width - photo.width) < 1e-6)
        #expect(abs(turned.minY - photo.minY) < 1e-6 && abs(turned.height - photo.height) < 1e-6)
    }

    /// A drag counts as a ruler drag once it is at least as wide as tall.
    @Test func rulerDragIsSidewaysOnlyWhenWiderThanTall() {
        let cases: [(CGSize, Bool)] = [
            (CGSize(width: 10, height: 3), true),
            (CGSize(width: -10, height: 10), true),   // a tie goes sideways
            (CGSize(width: 3, height: -10), false),
            (.zero, true),
        ]
        for (translation, expected) in cases {
            #expect(M.isSideways(translation) == expected, "translation \(translation)")
        }
    }

    /// The value is drawn 16pt tall and touched at 44, all of the growth
    /// below it over the ruler (row 19d: grown upward it stole the crop
    /// frame's bottom handle).
    @Test func resetValueTouchIsFortyFourTallGrownDown() {
        #expect(M.valueSize.height + M.valueTouchGrowth == 44)
        #expect(M.valueTouchGrowth <= M.rulerHeight)
    }
}

/// The crop frame on a turned photo: never a black corner.
struct RotatedCropFitTests {
    /// Turning a full 3:2 crop to 10° shrinks it, keeps it centred and
    /// keeps the photo's own shape; every corner is on the photo.
    @Test func fullCropTurnedStaysOnThePhoto() {
        let rect = RotatedCropFit.rect(.full, from: 0, to: 10, imageAspect: 1.5)
        #expect(RotatedCropFit.isInside(rect, imageAspect: 1.5, degrees: 10))
        #expect(!RotatedCropFit.isInside(.full, imageAspect: 1.5, degrees: 10))
        #expect(abs(rect.x + rect.width / 2 - 0.5) < 1e-9)
        #expect(abs(rect.y + rect.height / 2 - 0.5) < 1e-9)
        let box = RotatedCropFit.boundingSize(imageAspect: 1.5, degrees: 10)
        #expect(abs(rect.width * box.width / (rect.height * box.height) - 1.5) < 1e-9)
    }

    /// Same angle: bit for bit. Turned and back from the turned frame: never
    /// larger than it was (the gesture's own start is what restores it).
    @Test func turningBackRestoresTheFrame() {
        let start = NormalizedRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4)
        let back = RotatedCropFit.rect(start, from: 0, to: 0, imageAspect: 1.5)
        #expect(back == start)
        let turned = RotatedCropFit.rect(start, from: 0, to: 20, imageAspect: 1.5)
        #expect(RotatedCropFit.isInside(turned, imageAspect: 1.5, degrees: 20))
        let again = RotatedCropFit.rect(turned, from: 20, to: 0, imageAspect: 1.5)
        #expect(again.width <= start.width + 1e-9)
        #expect(RotatedCropFit.isInside(again, imageAspect: 1.5, degrees: 0))
    }

    /// The sign matters for an off-centre frame: a corner frame turned one
    /// way and the other is fitted against the right corner of the photo.
    @Test func offCentreFrameIsFittedBothWays() {
        let corner = NormalizedRect(x: 0, y: 0, width: 0.4, height: 0.4)
        for degrees in [-30.0, -5, 5, 30] {
            let fitted = RotatedCropFit.rect(corner, from: 0, to: degrees, imageAspect: 1.5)
            #expect(RotatedCropFit.isInside(fitted, imageAspect: 1.5, degrees: degrees))
            #expect(fitted.width >= CropFrameGeometry.minimumEdge)
        }
    }

    /// A drag that runs into a turned corner stops at it, anchor held.
    @Test func dragStopsAtTheTurnedEdge() {
        let degrees = 15.0
        let valid = RotatedCropFit.rect(
            NormalizedRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4), from: 0, to: degrees, imageAspect: 1
        )
        let proposed = NormalizedRect(x: valid.x, y: valid.y, width: 1 - valid.x, height: 1 - valid.y)
        let result = RotatedCropFit.furthestInside(from: valid, toward: proposed, imageAspect: 1, degrees: degrees)
        #expect(RotatedCropFit.isInside(result, imageAspect: 1, degrees: degrees))
        #expect(abs(result.x - valid.x) < 1e-9 && abs(result.y - valid.y) < 1e-9)
        #expect(result.width > valid.width)
        #expect(result.width < proposed.width)
    }

    @Test func unturnedPhotoIsUntouched() {
        let proposed = NormalizedRect(x: 0, y: 0.5, width: 1, height: 0.5)
        #expect(RotatedCropFit.furthestInside(from: .full, toward: proposed, imageAspect: 1.5, degrees: 0) == proposed)
        #expect(RotatedCropFit.coverScale(imageAspect: 1.5, degrees: 0) == 1)
    }

    @Test func boundingBoxAtNinetyDegreesSwapsSides() {
        let box = RotatedCropFit.boundingSize(imageAspect: 1.5, degrees: 90)
        #expect(abs(box.width - 1) < 1e-9 && abs(box.height - 1.5) < 1e-9)
        let sameBothWays = RotatedCropFit.boundingSize(imageAspect: 1.5, degrees: -20)
        let plus = RotatedCropFit.boundingSize(imageAspect: 1.5, degrees: 20)
        #expect(sameBothWays == plus, "the box does not depend on the turn's sign")
    }

    /// Cover scale shrinks monotonically with the angle and stays positive at 45.
    @Test func coverScaleShrinksWithAngle() {
        var last = 1.0
        for degrees in [5.0, 15, 30, 45] {
            let scale = RotatedCropFit.coverScale(imageAspect: 1.5, degrees: degrees)
            #expect(scale < last && scale > 0, "coverScale at \(degrees) deg")
            last = scale
        }
        #expect(abs(RotatedCropFit.coverScale(imageAspect: 1.5, degrees: 3) - RotatedCropFit.coverScale(imageAspect: 1.5, degrees: -3)) < 1e-12)
    }

    /// A frame the turn puts off the photo goes to the photo's centre and
    /// still honours the minimum edge.
    @Test func frameStrandedOffThePhotoMovesToCentre() {
        let corner = NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1)
        let fitted = RotatedCropFit.rect(corner, from: 0, to: 45, imageAspect: 1.5)
        #expect(RotatedCropFit.isInside(fitted, imageAspect: 1.5, degrees: 45))
        #expect(abs(fitted.x + fitted.width / 2 - 0.5) < 1e-9 && abs(fitted.y + fitted.height / 2 - 0.5) < 1e-9)
        #expect(fitted.width > 0 && fitted.height > 0)
    }

    /// Whole photo shrunk for its angle starts over from the whole photo;
    /// a hand crop starts from itself.
    @Test func turnBaseRecognisesTheUntouchedFrame() {
        let cover = RotatedCropFit.rect(.full, from: 0, to: 12, imageAspect: 1.5)
        let fromCover = RotatedCropFit.turnBase(cover, degrees: 12, imageAspect: 1.5)
        #expect(fromCover.rect == .full && fromCover.degrees == 0)
        let hand = NormalizedRect(x: 0.3, y: 0.3, width: 0.2, height: 0.2)
        let fromHand = RotatedCropFit.turnBase(hand, degrees: 12, imageAspect: 1.5)
        #expect(fromHand.rect == hand && fromHand.degrees == 12)
        let level = RotatedCropFit.turnBase(.full, degrees: 0, imageAspect: 1.5)
        #expect(level.rect == .full && level.degrees == 0)
    }

    /// A frame that was already off the photo has no valid start: the
    /// proposal is fitted about its own centre instead.
    @Test func dragFromAnInvalidFrameFallsBackToFitting() {
        let result = RotatedCropFit.furthestInside(from: .full, toward: .full, imageAspect: 1.5, degrees: 10)
        #expect(RotatedCropFit.isInside(result, imageAspect: 1.5, degrees: 10))
        #expect(result.width < 1)
    }

    @Test func approximatelyEqualHonoursTolerance() {
        let a = NormalizedRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
        let near = NormalizedRect(x: 0.1 + 1e-8, y: 0.1, width: 0.5, height: 0.5)
        let far = NormalizedRect(x: 0.1 + 1e-3, y: 0.1, width: 0.5, height: 0.5)
        #expect(RotatedCropFit.approximatelyEqual(a, near))
        #expect(!RotatedCropFit.approximatelyEqual(a, far))
    }

    @Test func tallPhotoTurnedStaysOnThePhoto() {
        for degrees in [-40.0, -7, 7, 40] {
            let rect = RotatedCropFit.rect(.full, from: 0, to: degrees, imageAspect: 2.0 / 3.0)
            #expect(RotatedCropFit.isInside(rect, imageAspect: 2.0 / 3.0, degrees: degrees), "tall photo at \(degrees)")
        }
    }

    /// A quarter turn flips the photo's aspect: a frame that sat on the 3:2
    /// photo at 15° is off the 2:3 one until `fitted` pulls it back.
    @Test func frameFromTheOldAspectIsFittedAfterAQuarterTurn() {
        let onLandscape = RotatedCropFit.rect(.full, from: 0, to: 15, imageAspect: 1.5)
        #expect(!RotatedCropFit.isInside(onLandscape, imageAspect: 2.0 / 3.0, degrees: 15),
                "premise: the landscape cover frame sticks out of the portrait photo")
        let fitted = RotatedCropFit.fitted(onLandscape, imageAspect: 2.0 / 3.0, degrees: 15)
        #expect(RotatedCropFit.isInside(fitted, imageAspect: 2.0 / 3.0, degrees: 15))
        #expect(fitted.width < onLandscape.width || fitted.height < onLandscape.height)
    }

    /// Moving a frame into a turned corner keeps its size and stops at the edge.
    @Test func moveStopsAtTheTurnedEdgeKeepingSize() {
        let degrees = 15.0
        let valid = RotatedCropFit.rect(
            NormalizedRect(x: 0.3, y: 0.3, width: 0.3, height: 0.3), from: 0, to: degrees, imageAspect: 1.5
        )
        let proposed = NormalizedRect(x: 1 - valid.width, y: 1 - valid.height, width: valid.width, height: valid.height)
        let result = RotatedCropFit.furthestInside(from: valid, toward: proposed, imageAspect: 1.5, degrees: degrees)
        #expect(RotatedCropFit.isInside(result, imageAspect: 1.5, degrees: degrees))
        #expect(abs(result.width - valid.width) < 1e-9 && abs(result.height - valid.height) < 1e-9, "a move holds its size")
        #expect(result.x > valid.x && result.x < proposed.x, "moved, but stopped short of the corner")
    }

    /// A frame 1e-3 off the cover frame is a hand crop, not "untouched".
    @Test func turnBaseKeepsAFrameThatIsOnlySlightlyOffTheCover() {
        var cover = RotatedCropFit.rect(.full, from: 0, to: 12, imageAspect: 1.5)
        cover.width -= 1e-3
        let base = RotatedCropFit.turnBase(cover, degrees: 12, imageAspect: 1.5)
        #expect(RotatedCropFit.approximatelyEqual(base.rect, cover, tolerance: 1e-12) && base.degrees == 12)
    }
}

/// The controller writes only frames that sit on the turned photo, and a
/// turn is one history step (AC-11).
@MainActor
struct TransformTurnControllerTests {
    private func controller() -> PhotoEditorController {
        PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
    }

    /// AC-11: a two-finger turn of 5° is one step; Undo once is 0° and the
    /// full frame again.
    @Test func aTurnIsOneStepAndUndoGivesTheFrameBack() {
        let c = controller()
        let depth = c.historyTimeline.count
        c.beginContinuousChange()
        for step in 1...5 {
            c.setStraighten(TransformAngleMath.angle(start: 0, fingersTurnedClockwise: -Double(step)).degrees)
        }
        c.endContinuousChange()
        #expect(c.recipe.crop.straightenDegrees == 5)
        #expect(c.recipe.crop.rect != .full)
        #expect(RotatedCropFit.isInside(c.recipe.crop.rect, imageAspect: c.cropImageAspect, degrees: 5))
        #expect(c.historyTimeline.count == depth + 1)
        c.undo()
        #expect(c.recipe.crop.straightenDegrees == 0)
        #expect(c.recipe.crop.rect == .full)
    }

    /// AC-10: tapping the value (one step) puts 0° back from 7°, and the
    /// frame is the full photo again rather than the 7° one. A frame cropped
    /// by hand is kept as it was.
    @Test func resetToZeroFromSevenDegrees() {
        let c = controller()
        c.setStraighten(7)
        #expect(c.recipe.crop.rect != .full)
        c.setStraighten(0)
        #expect(c.recipe.crop.straightenDegrees == 0)
        #expect(c.recipe.crop.rect == .full)

        c.setCropRect(NormalizedRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
        c.setStraighten(3)
        c.setStraighten(0)
        #expect(RotatedCropFit.approximatelyEqual(
            c.recipe.crop.rect,
            NormalizedRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        ))
    }

    /// Within one ruler swipe the frame is fitted from where it began, so
    /// going to 20° and back to 2° does not keep the 20° frame.
    @Test func aSwipeFitsFromWhereItBegan() {
        let c = controller()
        c.beginContinuousChange()
        c.setStraighten(20)
        let small = c.recipe.crop.rect
        c.setStraighten(2)
        c.endContinuousChange()
        #expect(c.recipe.crop.rect.width > small.width)
        let expected = RotatedCropFit.rect(.full, from: 0, to: 2, imageAspect: c.cropImageAspect)
        #expect(c.recipe.crop.rect == expected)
    }

    /// Dragging a corner, an edge or the frame of a turned photo never pulls
    /// it off the photo.
    @Test func framingDragsStayOnTheTurnedPhoto() {
        let c = controller()
        c.setStraighten(12)
        c.setCropCorner(NormalizedPoint(x: 1, y: 1), fixedAnchor: NormalizedPoint(x: 0.4, y: 0.4), movesRight: true, movesDown: true)
        #expect(RotatedCropFit.isInside(c.recipe.crop.rect, imageAspect: c.cropImageAspect, degrees: 12))
        c.setCropEdge(.left, position: 0)
        #expect(RotatedCropFit.isInside(c.recipe.crop.rect, imageAspect: c.cropImageAspect, degrees: 12))
        c.moveCropRect(dx: -1, dy: -1)
        #expect(RotatedCropFit.isInside(c.recipe.crop.rect, imageAspect: c.cropImageAspect, degrees: 12))
        c.chooseCropAspect(.square, imageAspect: nil)
        #expect(RotatedCropFit.isInside(c.recipe.crop.rect, imageAspect: c.cropImageAspect, degrees: 12))
    }

    /// On the screen the crop is as wide as it is tall times the ratio — the
    /// box it is normalized in is not the photo, so 1:1 at 10° must still look 1:1.
    @Test func ratioLockMeasuresOnTheTurnedPhoto() {
        let c = controller()
        c.setStraighten(10)
        c.chooseCropAspect(.square, imageAspect: nil)
        let box = RotatedCropFit.boundingSize(imageAspect: c.cropImageAspect, degrees: 10)
        let r = c.recipe.crop.rect
        #expect(abs(r.width * box.width / (r.height * box.height) - 1) < 1e-6, "1:1 frame's on-photo ratio")
    }

    /// The photo's shape for a ratio-lock test: a source of this size, so
    /// `cropImageAspect` is the photo's and not the square default.
    private func controller(photoWidth: Int, photoHeight: Int) -> PhotoEditorController {
        let c = controller()
        c.useSourceForTesting(PhotoRenderSourceInfo(
            url: URL(fileURLWithPath: "/dev/null"),
            type: .jpeg,
            pixelWidth: photoWidth,
            pixelHeight: photoHeight,
            orientation: .up,
            isRAW: false,
            properties: [:]
        ))
        return c
    }

    /// A ratio lock on a 3:2 and on a 2:3 photo, level and turned 10°: the
    /// frame is the chosen ratio on the photo, it sits on the photo, and level
    /// it is as large as the photo allows (one side touches both edges).
    @Test(arguments: [(3000, 2000), (2000, 3000)], [0.0, 10.0])
    func ratioLockOnANonSquarePhoto(size: (Int, Int), degrees: Double) {
        for aspect in [CropAspect.square, .sixteenNine, .fourFive, .threeTwo, .twoThree] {
            let c = controller(photoWidth: size.0, photoHeight: size.1)
            #expect(abs(c.cropImageAspect - Double(size.0) / Double(size.1)) < 1e-9, "seam sets the photo's aspect")
            c.setStraighten(degrees)
            c.chooseCropAspect(aspect, imageAspect: nil)
            let box = RotatedCropFit.boundingSize(imageAspect: c.cropImageAspect, degrees: degrees)
            let r = c.recipe.crop.rect
            guard let ratio = aspect.ratio else { Issue.record("\(aspect) has no ratio"); continue }
            #expect(abs(r.width * box.width / (r.height * box.height) - ratio) < 1e-6, "\(aspect) on-photo ratio at \(degrees)°")
            #expect(RotatedCropFit.isInside(r, imageAspect: c.cropImageAspect, degrees: degrees), "\(aspect) stays on the photo")
            if degrees == 0 {
                #expect(abs(r.width - 1) < 1e-6 || abs(r.height - 1) < 1e-6, "\(aspect) level frame fills one side")
            }
        }
    }

    /// The photo's own ratio on a 3:2 photo is the whole photo; on a 2:3 photo
    /// 3:2 is a landscape band across the full width.
    @Test func threeTwoOnLandscapeIsWholeAndOnPortraitIsABand() {
        let landscape = controller(photoWidth: 3000, photoHeight: 2000)
        landscape.chooseCropAspect(.threeTwo, imageAspect: nil)
        #expect(RotatedCropFit.approximatelyEqual(landscape.recipe.crop.rect, .full))
        let portrait = controller(photoWidth: 2000, photoHeight: 3000)
        portrait.chooseCropAspect(.threeTwo, imageAspect: nil)
        let r = portrait.recipe.crop.rect
        #expect(abs(r.width - 1) < 1e-6)
        #expect(abs(r.height - 4.0 / 9.0) < 1e-6, "3:2 band on a 2:3 photo is 4/9 of its height")
    }

    /// Original on a turned photo is the whole photo carried to the angle.
    @Test func originalOnATurnedPhotoIsTheCoverFrame() {
        let c = controller()
        c.setStraighten(10)
        c.chooseCropAspect(.square, imageAspect: nil)
        c.chooseCropAspect(.original, imageAspect: nil)
        let expected = RotatedCropFit.rect(.full, from: 0, to: 10, imageAspect: c.cropImageAspect)
        #expect(RotatedCropFit.approximatelyEqual(c.recipe.crop.rect, expected))
    }

    /// Picking the ratio already chosen is a no-op and adds no history step.
    @Test func choosingTheSameAspectAddsNoHistory() {
        let c = controller()
        c.chooseCropAspect(.square, imageAspect: nil)
        let depth = c.historyTimeline.count
        let rect = c.recipe.crop.rect
        c.chooseCropAspect(.square, imageAspect: nil)
        #expect(c.historyTimeline.count == depth)
        #expect(c.recipe.crop.rect == rect)
    }

    /// Beyond the ruler's ends the angle is clamped to ±45.
    @Test func straightenClampsAtFortyFive() {
        let c = controller()
        c.setStraighten(90)
        #expect(c.recipe.crop.straightenDegrees == 45)
        c.setStraighten(-90)
        #expect(c.recipe.crop.straightenDegrees == -45)
        #expect(RotatedCropFit.isInside(c.recipe.crop.rect, imageAspect: c.cropImageAspect, degrees: -45))
    }

    /// A quarter turn re-fits a frame that no longer sits on the photo.
    @Test func rotateKeepsTheFrameOnTheTurnedPhoto() {
        let c = controller()
        c.setStraighten(15)
        for _ in 0..<4 {
            c.rotate()
            #expect(RotatedCropFit.isInside(c.recipe.crop.rect, imageAspect: c.cropImageAspect, degrees: 15))
        }
        #expect(c.recipe.crop.quarterTurns == 0)
    }

    /// Each non-continuous Straighten is its own history step.
    @Test func eachDiscreteStraightenIsAStep() {
        let c = controller()
        let depth = c.historyTimeline.count
        c.setStraighten(3)
        c.setStraighten(6)
        #expect(c.historyTimeline.count == depth + 2)
        c.undo()
        #expect(c.recipe.crop.straightenDegrees == 3)
    }
}
