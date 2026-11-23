import CoreGraphics
import Foundation

/// The geometry behind the selected layer's frame and its handles
/// (FS-03.17 §5 D12): four corner dots that scale the layer about its centre,
/// and a round handle on a stem above the top edge that turns it.
///
/// Everything works from the layer's centre, never from a corner's own
/// translation — that was the bug that had handles removed once: a corner drag
/// reported in the layer's rotated space pulled a tilted caption the wrong way.
/// Distance and angle to the centre are the same whatever the tilt.
enum OverlayHandleMath {
    /// Gap between the glyphs and the frame line.
    static let frameInset: CGFloat = 6
    /// Corner dot diameter.
    static let cornerDotDiameter: CGFloat = 10
    /// Rotate handle diameter.
    static let rotateHandleDiameter: CGFloat = 24
    /// Stem between the top edge and the rotate handle.
    static let stemLength: CGFloat = 16
    /// The frame line, and the shadow that keeps it readable on a white sky.
    static let frameLineWidth: CGFloat = 1.5
    static let frameShadowRadius: CGFloat = 2
    /// Black under the white frame and around each dot; the rotate disc's rim.
    static let shadowOpacity = 0.6
    static let ringOpacity = 0.35
    /// The degree chip shown while turning: its height, and how far its
    /// centre sits from the handle's, on the side away from the layer.
    static let chipHeight: CGFloat = 24
    static let chipOffset: CGFloat = 34
    /// A handle's touch box never covers more than this share of the frame's
    /// short side, so the middle of a small caption still moves it; never less
    /// than `minimumHandleTouch`, never more than 44.
    static let minimumHandleTouch: CGFloat = 24
    static let maximumHandleTouch: CGFloat = 44
    /// How close to 0/90/180/270 a turn has to come to snap there.
    static let rotationSnapThreshold = 3.0
    /// The layer never shrinks below this size, nor grows past the frame.
    static let sizeRange: ClosedRange<Double> = 0.005...1

    // MARK: Layout

    /// The frame's half extents: the content box plus the inset on every side.
    /// `unit` is one screen point in the caller's space — `1 / zoomScale` on a
    /// zoomed stage — so the gap stays 6 screen points at any zoom.
    static func frameHalfSize(contentSize: CGSize, unit: CGFloat = 1) -> CGSize {
        CGSize(
            width: contentSize.width / 2 + frameInset * unit,
            height: contentSize.height / 2 + frameInset * unit
        )
    }

    /// The four corners of the frame on screen, top-leading first, clockwise.
    /// `rotationDegrees` is clockwise on screen (y down), the same sense the
    /// renderer gives `PhotoOverlay.rotationDegrees`.
    static func cornerPoints(
        center: CGPoint,
        contentSize: CGSize,
        rotationDegrees: Double,
        unit: CGFloat = 1
    ) -> [CGPoint] {
        let half = frameHalfSize(contentSize: contentSize, unit: unit)
        return [
            CGPoint(x: -half.width, y: -half.height),
            CGPoint(x: half.width, y: -half.height),
            CGPoint(x: half.width, y: half.height),
            CGPoint(x: -half.width, y: half.height),
        ].map { rotate($0, by: rotationDegrees, about: center) }
    }

    /// Centre of the rotate handle: straight above the top edge, at the end
    /// of the stem, turned with the layer — or below the bottom edge when
    /// `isBelow`, for a layer whose handle would leave the photo.
    static func rotateHandleCenter(
        center: CGPoint,
        contentSize: CGSize,
        rotationDegrees: Double,
        unit: CGFloat = 1,
        isBelow: Bool = false
    ) -> CGPoint {
        let half = frameHalfSize(contentSize: contentSize, unit: unit)
        let distance = half.height + (stemLength + rotateHandleDiameter / 2) * unit
        let offset = CGPoint(x: 0, y: isBelow ? distance : -distance)
        return rotate(offset, by: rotationDegrees, about: center)
    }

    /// Whether the handle goes below the layer: only when above would put it
    /// (with its touch box) outside `bounds` — under the island and the band,
    /// where a finger cannot have it — and below would not.
    static func placesHandleBelow(
        center: CGPoint,
        contentSize: CGSize,
        rotationDegrees: Double,
        unit: CGFloat = 1,
        bounds: CGRect
    ) -> Bool {
        let reach = minimumHandleTouch * unit / 2
        func fits(_ point: CGPoint) -> Bool {
            bounds.insetBy(dx: -reach, dy: 0).contains(point)
                && point.y - reach >= bounds.minY && point.y + reach <= bounds.maxY
        }
        let above = rotateHandleCenter(
            center: center, contentSize: contentSize, rotationDegrees: rotationDegrees, unit: unit
        )
        guard !fits(above) else { return false }
        let below = rotateHandleCenter(
            center: center, contentSize: contentSize, rotationDegrees: rotationDegrees,
            unit: unit, isBelow: true
        )
        return fits(below)
    }

    /// Side of a handle's square touch box: 44 when the frame has room, down
    /// to half the frame's short side so the dots never cover a small caption.
    static func handleTouchSide(contentSize: CGSize, unit: CGFloat = 1) -> CGFloat {
        let half = frameHalfSize(contentSize: contentSize, unit: unit)
        let room = min(half.width, half.height)
        return min(maximumHandleTouch * unit, max(minimumHandleTouch * unit, room))
    }

    /// Movement, in screen points, before a touch on a handle becomes a drag;
    /// below it nothing is recorded, so a tap leaves no empty undo step.
    static let dragThreshold: CGFloat = 2

    // MARK: Scale

    /// Size after a corner drag: the layer's size times how much farther the
    /// finger is from the centre than where it started. Uniform — the layer
    /// keeps its shape and its tilt; the centre does not move.
    static func scaledSize(
        startSize: Double,
        center: CGPoint,
        dragStart: CGPoint,
        dragCurrent: CGPoint
    ) -> Double {
        let startDistance = hypot(dragStart.x - center.x, dragStart.y - center.y)
        guard startDistance > 1 else { return startSize }
        let distance = hypot(dragCurrent.x - center.x, dragCurrent.y - center.y)
        let scaled = startSize * Double(distance / startDistance)
        return min(sizeRange.upperBound, max(sizeRange.lowerBound, scaled))
    }

    // MARK: Rotate

    /// Screen angle of `point` around `center`: 0 straight up, growing
    /// clockwise, in −180…180.
    static func angle(of point: CGPoint, around center: CGPoint) -> Double {
        atan2(Double(point.x - center.x), Double(center.y - point.y)) * 180 / .pi
    }

    /// Rotation after the round handle moved from `dragStart` to `dragCurrent`:
    /// the start rotation plus the angle the finger swept around the centre,
    /// wrapped and snapped. Relative, so grabbing the handle off its middle
    /// does not make the layer jump.
    static func rotation(
        startRotation: Double,
        center: CGPoint,
        dragStart: CGPoint,
        dragCurrent: CGPoint
    ) -> (degrees: Double, isSnapped: Bool) {
        let swept = angle(of: dragCurrent, around: center) - angle(of: dragStart, around: center)
        return snapped(wrapped(startRotation + swept))
    }

    /// −180…180, so the chip never reads 270°.
    static func wrapped(_ degrees: Double) -> Double {
        var value = degrees.truncatingRemainder(dividingBy: 360)
        if value > 180 { value -= 360 }
        if value <= -180 { value += 360 }
        return value
    }

    /// Snaps to the nearest quarter turn within the threshold.
    static func snapped(_ degrees: Double) -> (degrees: Double, isSnapped: Bool) {
        let nearest = (degrees / 90).rounded() * 90
        guard abs(degrees - nearest) <= rotationSnapThreshold else { return (degrees, false) }
        return (wrapped(nearest), true)
    }

    /// What the chip beside the handle reads while turning: whole degrees.
    static func chipText(_ degrees: Double) -> String {
        let rounded = Int(wrapped(degrees).rounded())
        return "\(rounded)°"
    }

    private static func rotate(_ offset: CGPoint, by degrees: Double, about center: CGPoint) -> CGPoint {
        let radians = degrees * .pi / 180
        let cosine = CGFloat(cos(radians))
        let sine = CGFloat(sin(radians))
        return CGPoint(
            x: center.x + offset.x * cosine - offset.y * sine,
            y: center.y + offset.x * sine + offset.y * cosine
        )
    }
}
