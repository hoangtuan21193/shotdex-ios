import CoreGraphics
import Foundation

/// The Transform ruler and two-finger turn on the photo (FS-03.17 §5 D11):
/// one angle, ±45°, in tenths, with a detent at 0.
///
/// The angle is `PhotoCropRecipe.straightenDegrees` — positive turns the
/// photo counter-clockwise on screen. The ruler's strip moves with the
/// finger, so dragging it right lowers the value under the centre line, and
/// a two-finger turn moves the photo the way the fingers go.
enum TransformAngleMath {
    static let range: ClosedRange<Double> = -45...45
    /// The ruler's resolution and the VoiceOver step.
    static let step = 0.1
    /// Closer to level than this is level (AC-9: a release at 0.3° stays,
    /// −0.2° lands on 0). Tighter than the layer handle's 3°: a horizon a
    /// quarter degree off is a correction someone meant.
    static let zeroSnapThreshold = 0.25

    // MARK: Ruler layout (board PH07: 16pt in from each side, 12pt above the panel)

    static let rulerHeight: CGFloat = 44
    static let rulerSideInset: CGFloat = 16
    static let rulerBottomGap: CGFloat = 12
    static let rulerCornerRadius: CGFloat = 12
    /// One degree on the strip.
    static let pointsPerDegree: CGFloat = 8
    /// A long tick every this many degrees.
    static let majorTickDegrees = 5
    /// Tick and centre-line geometry inside the 44pt plate (board PH07): a
    /// 1° tick from y 25, a 5° tick from y 20, both down to 30; the centre
    /// line 14…34, 2pt wide.
    static let minorTickTop: CGFloat = 25
    static let majorTickTop: CGFloat = 20
    static let tickBottom: CGFloat = 30
    static let tickWidth: CGFloat = 1
    static let centerLineTop: CGFloat = 14
    static let centerLineBottom: CGFloat = 34
    static let centerLineWidth: CGFloat = 2
    /// A drag moves the ruler only once it is more sideways than up or down.
    static func isSideways(_ translation: CGSize) -> Bool {
        abs(translation.width) >= abs(translation.height)
    }
    /// The crop frame's L corner arms and edge ticks: 20 long, 3 thick.
    static let cropMarkLength: CGFloat = 20
    static let cropMarkThickness: CGFloat = 3
    /// An edge's touch strip runs this share of its side (at least 44pt).
    static let cropEdgeTouchFraction: CGFloat = 0.3
    /// Two fingers count as turning the photo after this much rotation —
    /// low, so a small turn is a turn and never reads as a two-finger tap.
    static let turnMinimumDegrees = 0.3

    /// The value above the centre line, as drawn; its touch is 44pt tall,
    /// grown down over the ruler only (never up onto the photo).
    static let valueSize = CGSize(width: 52, height: 16)
    /// 44 mirrors `AppTheme.Size.minTouch`, which Domain cannot import.
    static let valueTouchGrowth: CGFloat = 44 - valueSize.height

    /// `degrees` on the ruler's grid: tenths, inside ±45°.
    static func rounded(_ degrees: Double) -> Double {
        let clamped = min(range.upperBound, max(range.lowerBound, degrees))
        return (clamped / step).rounded() * step
    }

    /// Onto 0 when within the threshold; `isSnapped` drives the haptic.
    static func snapped(_ degrees: Double) -> (degrees: Double, isSnapped: Bool) {
        abs(degrees) < zeroSnapThreshold ? (0, true) : (degrees, false)
    }

    /// The angle after the ruler moved `translation` points from where the
    /// drag began at `start`.
    static func angle(start: Double, rulerTranslation translation: CGFloat) -> (degrees: Double, isSnapped: Bool) {
        snapped(rounded(start - Double(translation / pointsPerDegree)))
    }

    /// The angle after two fingers turned `clockwise` degrees on screen
    /// (SwiftUI's sense: positive is clockwise). The photo follows the
    /// fingers, and a counter-clockwise photo is a positive angle.
    static func angle(start: Double, fingersTurnedClockwise clockwise: Double) -> (degrees: Double, isSnapped: Bool) {
        snapped(rounded(start - clockwise))
    }

    /// One VoiceOver swipe up or down.
    static func adjusted(_ degrees: Double, increment: Bool) -> Double {
        rounded(degrees + (increment ? step : -step))
    }

    /// "+3.2°", "−3.2°" (a true minus, as the board), "0.0°".
    static func valueText(_ degrees: Double) -> String {
        let value = rounded(degrees)
        if abs(value) < step / 2 { return "0.0°" }
        let magnitude = String(format: "%.1f°", abs(value))
        return (value > 0 ? "+" : "\u{2212}") + magnitude
    }

    // MARK: Stage

    /// Space above a disc row at the stage's top edge, when one is passed to
    /// `photoRect(discSize:)`. The phone's Rotate/Flip discs left the photo
    /// for Crop's action row (editor-look D4), so production passes nil.
    static let discTop: CGFloat = 8
    /// Clear space between the photo and the discs above or the ruler below.
    static let chromeClearance: CGFloat = 12

    /// The ruler's frame in the stage.
    static func rulerRect(stage: CGSize) -> CGRect {
        CGRect(
            x: rulerSideInset,
            y: stage.height - rulerBottomGap - rulerHeight,
            width: max(0, stage.width - rulerSideInset * 2),
            height: rulerHeight
        )
    }

    /// Where the unturned photo sits while cropping: fitted inside the stage
    /// less `inset`, centred — and, when that would run under the discs or the
    /// ruler (a tall photo), fitted in the room between them instead. A 3:2
    /// photo on the phone stays centred exactly as the board draws it.
    static func photoRect(
        stage: CGSize,
        inset: CGFloat,
        imageAspect: Double,
        discSize: CGFloat?,
        showsRuler: Bool
    ) -> CGRect {
        let area = CGRect(origin: .zero, size: stage).insetBy(dx: inset, dy: inset)
        let fitted = fit(aspect: imageAspect, in: area)
        let top = discSize.map { discTop + $0 + chromeClearance } ?? area.minY
        let bottom = showsRuler ? rulerRect(stage: stage).minY - chromeClearance : area.maxY
        guard fitted.minY < top - 0.5 || fitted.maxY > bottom + 0.5 else { return fitted }
        let room = CGRect(
            x: area.minX,
            y: max(area.minY, top),
            width: area.width,
            height: max(1, min(area.maxY, bottom) - max(area.minY, top))
        )
        return fit(aspect: imageAspect, in: room)
    }

    /// The turned photo's bounding box on screen, for an unturned photo at
    /// `photoRect`: centred on it and `1 / coverScale` larger, so a full crop
    /// keeps `photoRect`'s size at any angle (no corner shows).
    static func turnedPhotoRect(photoRect: CGRect, imageAspect: Double, degrees: Double) -> CGRect {
        let box = RotatedCropFit.boundingSize(imageAspect: imageAspect, degrees: degrees)
        let unit = photoRect.height / CGFloat(max(0.0001, RotatedCropFit.coverScale(imageAspect: imageAspect, degrees: degrees)))
        let size = CGSize(width: CGFloat(box.width) * unit, height: CGFloat(box.height) * unit)
        return CGRect(
            x: photoRect.midX - size.width / 2,
            y: photoRect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private static func fit(aspect: Double, in area: CGRect) -> CGRect {
        let ratio = CGFloat(max(0.0001, aspect))
        let width = min(area.width, area.height * ratio)
        let height = width / ratio
        return CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }

    /// One tick of the strip: its x from the ruler's centre and whether it is long.
    struct Tick: Equatable {
        let degrees: Int
        let offset: CGFloat
        let isMajor: Bool
    }

    /// The whole-degree ticks within `halfWidth` of the centre line while the
    /// ruler reads `current`.
    static func ticks(current: Double, halfWidth: CGFloat) -> [Tick] {
        (Int(range.lowerBound)...Int(range.upperBound))
            .map { degree -> Tick in
                Tick(
                    degrees: degree,
                    offset: CGFloat(Double(degree) - current) * pointsPerDegree,
                    isMajor: degree % majorTickDegrees == 0
                )
            }
            .filter { abs($0.offset) <= halfWidth }
    }
}
