import CoreGraphics
import Foundation
import Testing
@testable import ShotDex

/// FS-03.17 §5 D12: the selected layer's corner dots and round handle.
struct OverlayHandleMathTests {
    private let center = CGPoint(x: 200, y: 300)

    // MARK: Scale (AC-12)

    /// AC-12: a caption tilted −8°, corner dragged to twice its distance from
    /// the centre → twice the size. The centre is never an input that changes
    /// and rotation is not touched, so the layer stays put and stays at −8°.
    @Test func cornerDragToTwiceTheDistanceDoublesTheSizeWhateverTheTilt() {
        let corners = OverlayHandleMath.cornerPoints(
            center: center,
            contentSize: CGSize(width: 120, height: 40),
            rotationDegrees: -8
        )
        let corner = corners[2]
        let twiceAsFar = CGPoint(
            x: center.x + (corner.x - center.x) * 2,
            y: center.y + (corner.y - center.y) * 2
        )
        let size = OverlayHandleMath.scaledSize(
            startSize: 0.05,
            center: center,
            dragStart: corner,
            dragCurrent: twiceAsFar
        )
        #expect(abs(size - 0.10) < 1e-9)
    }

    /// The direction of the drag does not matter, only the distance — which is
    /// what makes a tilted layer scale the right way.
    @Test func scaleDependsOnDistanceNotDirection() {
        let start = CGPoint(x: center.x + 50, y: center.y)
        let sideways = CGPoint(x: center.x, y: center.y - 75)
        let size = OverlayHandleMath.scaledSize(
            startSize: 0.1, center: center, dragStart: start, dragCurrent: sideways
        )
        #expect(abs(size - 0.15) < 1e-9)
    }

    @Test func scaleIsClampedAndIgnoresAStartOnTheCentre() {
        let start = CGPoint(x: center.x + 10, y: center.y)
        let far = CGPoint(x: center.x + 10_000, y: center.y)
        #expect(OverlayHandleMath.scaledSize(
            startSize: 0.5, center: center, dragStart: start, dragCurrent: far
        ) == OverlayHandleMath.sizeRange.upperBound)
        #expect(OverlayHandleMath.scaledSize(
            startSize: 0.5, center: center, dragStart: start, dragCurrent: center
        ) == OverlayHandleMath.sizeRange.lowerBound)
        #expect(OverlayHandleMath.scaledSize(
            startSize: 0.3, center: center, dragStart: center, dragCurrent: far
        ) == 0.3)
    }

    // MARK: Layout

    /// 6pt outside the glyphs, corners turned with the layer about its centre.
    @Test func cornersSitSixPointsOutsideTheContentAndTurnWithTheLayer() {
        let upright = OverlayHandleMath.cornerPoints(
            center: center, contentSize: CGSize(width: 100, height: 20), rotationDegrees: 0
        )
        #expect(upright[0] == CGPoint(x: 144, y: 284))
        #expect(upright[2] == CGPoint(x: 256, y: 316))

        let quarter = OverlayHandleMath.cornerPoints(
            center: center, contentSize: CGSize(width: 100, height: 20), rotationDegrees: 90
        )
        // Clockwise a quarter turn: top-leading goes to top-trailing.
        #expect(abs(quarter[0].x - 216) < 1e-9)
        #expect(abs(quarter[0].y - 244) < 1e-9)
    }

    /// Straight above the top edge: half height + 6 inset + 16 stem + 12 radius.
    @Test func rotateHandleSitsOnTheStemAboveTheTopEdge() {
        let handle = OverlayHandleMath.rotateHandleCenter(
            center: center, contentSize: CGSize(width: 100, height: 20), rotationDegrees: 0
        )
        #expect(handle == CGPoint(x: 200, y: 300 - 10 - 6 - 16 - 12))

        let zoomed = OverlayHandleMath.rotateHandleCenter(
            center: center, contentSize: CGSize(width: 100, height: 20), rotationDegrees: 0, unit: 0.5
        )
        #expect(zoomed == CGPoint(x: 200, y: 300 - 10 - 3 - 8 - 6))
    }

    // MARK: Rotate (AC-13)

    @Test func angleIsZeroStraightUpAndGrowsClockwise() {
        #expect(abs(OverlayHandleMath.angle(of: CGPoint(x: 200, y: 200), around: center)) < 1e-9)
        #expect(abs(OverlayHandleMath.angle(of: CGPoint(x: 300, y: 300), around: center) - 90) < 1e-9)
        #expect(abs(OverlayHandleMath.angle(of: CGPoint(x: 100, y: 300), around: center) + 90) < 1e-9)
    }

    /// AC-13: an upright caption, handle dragged round to 88° → snaps to 90°,
    /// reports the snap (the haptic), and the chip reads "90°".
    @Test func handleDraggedToEightyEightDegreesSnapsToNinety() {
        let start = OverlayHandleMath.rotateHandleCenter(
            center: center, contentSize: CGSize(width: 100, height: 20), rotationDegrees: 0
        )
        let radius = Double(center.y - start.y)
        let radians = 88 * Double.pi / 180
        let current = CGPoint(
            x: center.x + CGFloat(sin(radians) * radius),
            y: center.y - CGFloat(cos(radians) * radius)
        )
        let result = OverlayHandleMath.rotation(
            startRotation: 0, center: center, dragStart: start, dragCurrent: current
        )
        #expect(result.degrees == 90)
        #expect(result.isSnapped)
        #expect(OverlayHandleMath.chipText(result.degrees) == "90°")
    }

    /// Grabbing the handle off its middle does not make the layer jump: only
    /// the angle swept counts.
    @Test func rotationIsRelativeToWhereTheFingerLanded() {
        let landed = CGPoint(x: 230, y: 200)
        let result = OverlayHandleMath.rotation(
            startRotation: 20, center: center, dragStart: landed, dragCurrent: landed
        )
        #expect(abs(result.degrees - 20) < 1e-9)
        #expect(!result.isSnapped)
    }

    @Test func snapsOnlyNearTheQuarterTurnsAndWraps() {
        #expect(OverlayHandleMath.snapped(2.9) == (0, true))
        #expect(OverlayHandleMath.snapped(3.5).isSnapped == false)
        #expect(OverlayHandleMath.snapped(-178.5) == (180, true))
        #expect(OverlayHandleMath.snapped(268) == (-90, true))
        #expect(OverlayHandleMath.snapped(45).isSnapped == false)
        #expect(OverlayHandleMath.wrapped(270) == -90)
        #expect(OverlayHandleMath.wrapped(-190) == 170)
        #expect(OverlayHandleMath.chipText(-7.6) == "-8°")
    }

    // MARK: Placement near the edges

    /// A caption at the top of the photo would put the handle under the band:
    /// it goes below the layer instead. In the middle it stays above.
    @Test func handleGoesBelowOnlyWhenAboveLeavesThePhoto() {
        let photo = CGRect(x: 0, y: 162, width: 402, height: 268)
        let content = CGSize(width: 80, height: 20)
        #expect(!OverlayHandleMath.placesHandleBelow(
            center: CGPoint(x: 200, y: 300), contentSize: content, rotationDegrees: 0, bounds: photo
        ))
        #expect(OverlayHandleMath.placesHandleBelow(
            center: CGPoint(x: 200, y: 180), contentSize: content, rotationDegrees: 0, bounds: photo
        ))
        let below = OverlayHandleMath.rotateHandleCenter(
            center: CGPoint(x: 200, y: 180), contentSize: content, rotationDegrees: 0, isBelow: true
        )
        #expect(below == CGPoint(x: 200, y: 180 + 10 + 6 + 16 + 12))
    }

    /// Handle touch boxes shrink on a small caption so its middle still moves
    /// it, never below 24 and never above 44.
    @Test func handleTouchBoxesShrinkOnSmallLayers() {
        #expect(OverlayHandleMath.handleTouchSide(contentSize: CGSize(width: 300, height: 120)) == 44)
        #expect(OverlayHandleMath.handleTouchSide(contentSize: CGSize(width: 60, height: 40)) == 26)
        #expect(OverlayHandleMath.handleTouchSide(contentSize: CGSize(width: 10, height: 4)) == 24)
    }

    /// A photo too short for the handle on either side keeps it above, and a
    /// zoomed stage measures in screen points.
    @Test func handleStaysAboveWhenNeitherSideFitsAndScalesWithZoom() {
        let strip = CGRect(x: 0, y: 100, width: 402, height: 40)
        #expect(!OverlayHandleMath.placesHandleBelow(
            center: CGPoint(x: 200, y: 120), contentSize: CGSize(width: 80, height: 20),
            rotationDegrees: 0, bounds: strip
        ))
        let photo = CGRect(x: 0, y: 162, width: 402, height: 268)
        // At 2x zoom the handle sits half as far in stage points: 10 + 3 + 8 + 6.
        #expect(!OverlayHandleMath.placesHandleBelow(
            center: CGPoint(x: 200, y: 200), contentSize: CGSize(width: 80, height: 20),
            rotationDegrees: 0, unit: 0.5, bounds: photo
        ))
        #expect(OverlayHandleMath.placesHandleBelow(
            center: CGPoint(x: 200, y: 200), contentSize: CGSize(width: 80, height: 20),
            rotationDegrees: 0, bounds: photo
        ))
    }
}
