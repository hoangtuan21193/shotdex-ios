import Foundation
import ShotDexKit

/// Keeps the crop frame on the photo when the photo is turned (FS-03.17 §5
/// D11: "the photo zooms itself, no corner shows").
///
/// The renderer turns the photo about its centre and normalizes the crop
/// against the turned photo's **bounding box** (`PhotoRenderService.applyCrop`),
/// so a full-frame crop at 3° holds four black wedges. Every crop the editor
/// writes goes through here instead: inside the turned photo, always.
///
/// Units: the unturned photo is `imageAspect` wide and 1 tall, centred on the
/// origin, y down. A positive angle turns it counter-clockwise on screen.
enum RotatedCropFit {
    /// Smallest frame side a fit may leave, normalized (as `CropFrameGeometry`).
    static let minimumEdge = CropFrameGeometry.minimumEdge

    struct Size: Equatable {
        var width: Double
        var height: Double
    }

    /// The turned photo's bounding box.
    static func boundingSize(imageAspect: Double, degrees: Double) -> Size {
        let radians = degrees * .pi / 180
        let c = abs(cos(radians))
        let s = abs(sin(radians))
        let a = max(0.0001, imageAspect)
        return Size(width: a * c + s, height: a * s + c)
    }

    /// Width over height of the space the crop rect is normalized in.
    static func boundingAspect(imageAspect: Double, degrees: Double) -> Double {
        let size = boundingSize(imageAspect: imageAspect, degrees: degrees)
        return size.width / max(0.0001, size.height)
    }

    /// How far the whole photo, centred, shrinks to fit inside itself turned
    /// by `degrees` — 1 at 0°. The stage draws the turned photo `1 / coverScale`
    /// larger so a full crop stays the size the photo was (board PH07: 1.082
    /// for 3:2 at 3.2°).
    static func coverScale(imageAspect: Double, degrees: Double) -> Double {
        let a = max(0.0001, imageAspect)
        return fitScale(
            center: (0, 0),
            half: (a / 2, 0.5),
            imageAspect: a,
            degrees: degrees
        )
    }

    /// Whether every corner of `rect` (normalized against the bounding box at
    /// `degrees`) is on the photo.
    static func isInside(
        _ rect: NormalizedRect,
        imageAspect: Double,
        degrees: Double,
        tolerance: Double = 1e-9
    ) -> Bool {
        let box = boundingSize(imageAspect: imageAspect, degrees: degrees)
        let (center, half) = absolute(rect, in: box)
        return fitScale(center: center, half: half, imageAspect: imageAspect, degrees: degrees) >= 1 - tolerance
    }

    /// `rect`, normalized at `fromDegrees`, carried to `toDegrees` and shrunk
    /// about its own centre until it is on the photo. Its place and shape on
    /// the photo do not change, only its size, and only as much as the turn
    /// needs — so turning back within the same drag gives the frame back.
    /// A centre that the turn puts off the photo moves to the photo's centre.
    static func rect(
        _ rect: NormalizedRect,
        from fromDegrees: Double,
        to toDegrees: Double,
        imageAspect: Double
    ) -> NormalizedRect {
        let a = max(0.0001, imageAspect)
        // Same angle and already on the photo: unchanged, bit for bit.
        if fromDegrees == toDegrees, isInside(rect, imageAspect: a, degrees: toDegrees) { return rect }
        let fromBox = boundingSize(imageAspect: a, degrees: fromDegrees)
        let toBox = boundingSize(imageAspect: a, degrees: toDegrees)
        var (center, half) = absolute(rect, in: fromBox)
        var scale = min(1, fitScale(center: center, half: half, imageAspect: a, degrees: toDegrees))
        let smallest = minimumEdge * min(toBox.width, toBox.height) / 2
        if scale * min(half.0, half.1) < smallest {
            center = (0, 0)
            scale = min(1, fitScale(center: center, half: half, imageAspect: a, degrees: toDegrees))
        }
        half = (half.0 * scale, half.1 * scale)
        return normalized(center: center, half: half, in: toBox)
    }

    /// Where a turn starts from. A frame that is the whole photo shrunk for
    /// its angle (nobody cropped by hand) starts from the whole photo at 0°,
    /// so turning back to level — or tapping the value — gives the whole
    /// photo back rather than keeping the zoom of the old angle. Any other
    /// frame starts from itself.
    static func turnBase(
        _ rect: NormalizedRect,
        degrees: Double,
        imageAspect: Double
    ) -> (rect: NormalizedRect, degrees: Double) {
        let cover = self.rect(.full, from: 0, to: degrees, imageAspect: imageAspect)
        return approximatelyEqual(rect, cover) ? (.full, 0) : (rect, degrees)
    }

    static func approximatelyEqual(_ a: NormalizedRect, _ b: NormalizedRect, tolerance: Double = 1e-6) -> Bool {
        abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance
            && abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }

    /// `rect` made to sit on the photo at `degrees`, about its own centre.
    static func fitted(_ rect: NormalizedRect, imageAspect: Double, degrees: Double) -> NormalizedRect {
        self.rect(rect, from: degrees, to: degrees, imageAspect: imageAspect)
    }

    /// As far from `valid` towards `proposed` as stays on the photo. A drag
    /// that runs into a turned corner stops there: the anchored corner of a
    /// corner drag, the far edge of an edge drag and the size of a move all
    /// hold, because every step between two such frames keeps them.
    static func furthestInside(
        from valid: NormalizedRect,
        toward proposed: NormalizedRect,
        imageAspect: Double,
        degrees: Double
    ) -> NormalizedRect {
        if isInside(proposed, imageAspect: imageAspect, degrees: degrees) { return proposed }
        guard isInside(valid, imageAspect: imageAspect, degrees: degrees) else {
            return fitted(proposed, imageAspect: imageAspect, degrees: degrees)
        }
        var low = 0.0
        var high = 1.0
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if isInside(mix(valid, proposed, middle), imageAspect: imageAspect, degrees: degrees) {
                low = middle
            } else {
                high = middle
            }
        }
        return mix(valid, proposed, low)
    }

    // MARK: Private

    private static func mix(_ a: NormalizedRect, _ b: NormalizedRect, _ t: Double) -> NormalizedRect {
        NormalizedRect(
            x: a.x + (b.x - a.x) * t,
            y: a.y + (b.y - a.y) * t,
            width: a.width + (b.width - a.width) * t,
            height: a.height + (b.height - a.height) * t
        )
    }

    private static func absolute(_ rect: NormalizedRect, in box: Size) -> ((Double, Double), (Double, Double)) {
        let center = ((rect.x + rect.width / 2 - 0.5) * box.width, (rect.y + rect.height / 2 - 0.5) * box.height)
        let half = (rect.width * box.width / 2, rect.height * box.height / 2)
        return (center, half)
    }

    private static func normalized(center: (Double, Double), half: (Double, Double), in box: Size) -> NormalizedRect {
        let width = min(1, 2 * half.0 / box.width)
        let height = min(1, 2 * half.1 / box.height)
        let x = min(1 - width, max(0, center.0 / box.width + 0.5 - width / 2))
        let y = min(1 - height, max(0, center.1 / box.height + 0.5 - height / 2))
        return NormalizedRect(x: x, y: y, width: width, height: height)
    }

    /// Largest factor the frame's half extents can be multiplied by, about its
    /// centre, with every corner still on the photo turned by `degrees`. A
    /// screen point goes onto the photo by the inverse turn,
    /// (x, y) → (x·cos − y·sin, x·sin + y·cos) for a counter-clockwise turn
    /// with y down; the farthest corner then reaches |centre′| + h·|cos| + v·|sin|
    /// across and |centre′| + h·|sin| + v·|cos| down.
    private static func fitScale(
        center: (Double, Double),
        half: (Double, Double),
        imageAspect: Double,
        degrees: Double
    ) -> Double {
        let radians = degrees * .pi / 180
        let c = cos(radians)
        let s = sin(radians)
        let onPhotoX = center.0 * c - center.1 * s
        let onPhotoY = center.0 * s + center.1 * c
        let reachX = half.0 * abs(c) + half.1 * abs(s)
        let reachY = half.0 * abs(s) + half.1 * abs(c)
        let roomX = imageAspect / 2 - abs(onPhotoX)
        let roomY = 0.5 - abs(onPhotoY)
        guard roomX > 0, roomY > 0 else { return 0 }
        return min(
            reachX > 0 ? roomX / reachX : .infinity,
            reachY > 0 ? roomY / reachY : .infinity
        )
    }
}
