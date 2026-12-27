import CoreGraphics
import Foundation
import ShotDexKit
import SwiftUI

/// Fixed geometry of the editor. The panel never resizes — not while scrolling,
/// changing tab, entering a mask, or dragging a slider. Only full-bleed takes it
/// away, so its height is a pure function of the screen.
enum EditorLayoutMetrics {
    // MARK: Duo cover band touch areas (FS-03.17c §2, row 19b2)

    /// One row of the phone panel's grid: slider, switch, colour, font, hint, and the
    /// target strip. The fixed height is a tier-D exemption from sizing rows to the
    /// text (NF-06) — the grid is the point — so labels shrink instead (0.85 floor).
    static let editorPanelRowHeight: CGFloat = 40
    static let editorPanelRowLabelWidth: CGFloat = 78
    static let editorPanelRowValueWidth: CGFloat = 44
    static let editorPanelRowMinimumScale: CGFloat = 0.85
    /// The slider's cursor: a slim white bar like Video Studio's, not a round
    /// knob (editor-look D1). The whole row is still the drag target.
    static let editorSliderCursorWidth: CGFloat = 4
    static let editorSliderCursorHeight: CGFloat = 18
    /// The white dot before the name of a slider row whose value has left
    /// its rest point (tierd-unify D4).
    static let editedRowDot: CGFloat = 5
    /// The band over the Dynamic Island. It carries the floating command row; the
    /// photo starts at its bottom edge so it never touches the island. This 48 is a
    /// *floor*: the band is grown to the device's top safe-area inset (≈59 on Face-ID
    /// iPhones) when that is larger, so a tall aspect-fit photo begins below the
    /// island's bottom rather than being sliced by it.
    static let editorTopBandHeight: CGFloat = 48

    /// The band's floor for a window's width class. Regular width carries 44pt discs
    /// (`editorFloatingCommandButtonSize(isRegularWidth:)`), and 11 + 44 overruns the
    /// 48pt phone band — on a regular-width window too narrow for the sidebar (the
    /// iPhone Duo's inner display held upright, 669pt, no top inset) the row's bottom
    /// half was cut off by the photo. Regular width gets the disc plus the same 11pt
    /// above and below it.
    static func editorTopBandHeight(isRegularWidth: Bool) -> CGFloat {
        guard isRegularWidth else { return editorTopBandHeight }
        return editorFloatingCommandRowTopInset * 2 + editorFloatingCommandButtonSize(isRegularWidth: true)
    }

    // MARK: Wide-screen sidebar

    /// Window width from which the editor lays out like Lightroom on a desktop:
    /// the tools become a vertical sidebar beside the photo instead of a slab
    /// under it. Measured against the window, not the size class, so an iPad in
    /// a narrow Split View keeps the phone layout and a phone in landscape does
    /// not — below this the sidebar would leave the photo a letterbox.
    static let sidebarMinCanvasWidth: CGFloat = 700
    /// And tall enough that the sidebar's fixed chrome is not the whole panel.
    static let sidebarMinCanvasHeight: CGFloat = 600
    /// Portrait used to fail a third test — wider than it is tall — and fall back
    /// to the phone's slab. That test is gone (2026-09-22): rotating an iPad must
    /// not change the editor's vocabulary, and it did. Landscape showed five
    /// collapsible sections, portrait showed a fourteen-chip wheel, on the same
    /// device, and a person had to learn both.
    ///
    /// The price is real and was measured before the swap, with a 3:2 landscape
    /// frame: 11" portrait 834×1194 leaves the canvas 466 wide, so the photo is
    /// 311 of 1194pt — **27%** — against 62% under the old bottom slab; 13"
    /// portrait is 34% against 64%. Landscape is unaffected (11" 1210×834 keeps
    /// the photo at 71% of the canvas). The way out of a small photo is the rail:
    /// tapping the open mode's icon folds the panel away and gives the width back.
    static func usesSidebar(width: CGFloat, height: CGFloat) -> Bool {
        width >= sidebarMinCanvasWidth && height >= sidebarMinCanvasHeight
    }
    static let sidebarDefaultWidth: CGFloat = 320

    /// How tall a slider row's touch target is, whatever the row itself measures.
    /// The knob is 18pt (FS-03.12), still well short of what a pencil or a pointer
    /// needs, so the target around it is a full 44.
    static let sidebarSliderHitHeight: CGFloat = 44

    /// One stacked slider row in the sidebar: name and value on the first line,
    /// the track full width underneath. 46, against the phone's 34, because the
    /// track is the thing being bought — a 320pt panel gives it ~288pt of travel
    /// instead of the 170pt left over beside an inline label and value.
    static let sidebarSliderRowHeight: CGFloat = 46
    /// The filmstrip under a wide canvas. Shorter than the phone's 96/124: the
    /// sidebar already spends the width, so the strip should not also spend a
    /// tenth of the height, and at this size a frame is still judgeable.
    static let wideFilmstripThumbnailSide: CGFloat = 56

    // MARK: Multi-photo filmstrip

    static let filmstripThumbnailSide: CGFloat = 96
    static let filmstripHeight: CGFloat = 124
    /// The floating command row inside the band: 34pt circular buttons, 37 tall,
    /// inset 11 from the band's top so the row sits level with the Dynamic Island.
    static let editorFloatingCommandRowHeight: CGFloat = 37
    static let editorFloatingCommandRowTopInset: CGFloat = 11
    static let editorFloatingCommandButtonSize: CGFloat = 34

    /// 34pt is what fits beside the Dynamic Island on a 393pt phone, where the
    /// band is the scarce thing. On a 1032pt iPad there is no island and no
    /// scarcity, and 34pt discs read as specks with a hand's width of empty
    /// band between them — so regular width gets the 44pt the rest of the
    /// system uses.
    static func editorFloatingCommandButtonSize(isRegularWidth: Bool) -> CGFloat {
        isRegularWidth ? 44 : editorFloatingCommandButtonSize
    }

    // MARK: Legacy panel constants (Collage / Video Studio, draw takeover)

    /// One parameter row. Every gesture surface (label, track, value) spans the
    /// full row width at this height, so a value can be dragged from anywhere on it.
    static let editorRowHeight: CGFloat = 34
    static let editorRowLabelWidth: CGFloat = 88
    static let editorRowValueWidth: CGFloat = 40

    // MARK: Floating histogram card

    /// Fine-adjust: press in place this long, then drag, and the value moves at
    /// `sliderFineGain` of the normal rate.
    static let sliderFineHoldSeconds: Double = 0.3
    static let sliderFineGain: Double = 0.25

    /// Top padding for the editor's first row so `Cancel` / `Done` sit level with
    /// the Dynamic Island instead of below it, giving the photo the safe-area
    /// height back. The status bar is hidden in the editor, so nothing collides.
    static let dynamicIslandRowTopInset: CGFloat = 10
    /// Breathing room around the photo while the Crop tool is up, so the frame's
    /// handles sit inside the screen rather than on its edge.
    static let cropStageInset: CGFloat = 30
    /// Total height of one slider/toggle row in the edit panel. 36pt on purpose —
    /// under the 44pt HIG tap minimum — so the panel fits more sliders per
    /// screenful. The track's pan area still spans the full row.
    static let sliderRowTotalHeight: CGFloat = 36
    static let sliderLabelWidth: CGFloat = 78
    static let sliderValueWidth: CGFloat = 44
    /// The pan has to travel this far before either the scroll view or a slider
    /// is declared the owner of the gesture. Deliberately below
    /// `UIPanGestureRecognizer`'s own ~10pt threshold: the slider must reject a
    /// vertical pan *before* the recognizer would otherwise begin and lock the
    /// scroll view out.
    static let gestureArbitrationDistance: CGFloat = 8
    /// And this far before a claimed slider actually writes a value, so a tap or
    /// a flick across the panel never nudges an adjustment.
    static let sliderActivationDistance: CGFloat = 6
    /// What a **pencil or a pointer** has to travel instead. Those two do not
    /// drift: a finger resting on a track wanders a few points on its own, which
    /// is what the 6 is guarding against, while a pencil tip that moves 2pt
    /// moved because the hand meant it to. Holding both to the finger's number
    /// is why a small deliberate nudge felt like the control had missed.
    static let sliderPreciseActivationDistance: CGFloat = 2

    /// The activation threshold for the input doing the dragging.
    static func sliderActivationDistance(isPrecise: Bool) -> CGFloat {
        isPrecise ? sliderPreciseActivationDistance : sliderActivationDistance
    }
    /// How far off the horizontal a pan may be and still belong to a slider.
    /// Comparing |dy| against |dx| was far too generous — a 40° diagonal flick
    /// counted as horizontal — so a list of sliders was hard to scroll.
    static let sliderAngleTolerance: CGFloat = 25
    /// Distance in points either side of a slider's identity value where the knob
    /// snaps onto it, so returning a slider to 0 does not need pixel precision.
    /// Small on purpose: a wide detent makes small values near 0 unreachable.
    static let sliderDetentDistance: CGFloat = 6

    /// True when a pan is within `sliderAngleTolerance` of the horizontal axis.
    static func isHorizontalPan(dx: CGFloat, dy: CGFloat) -> Bool {
        guard dx != 0 || dy != 0 else { return false }
        guard dx != 0 else { return false }
        return abs(dy) <= abs(dx) * tan(sliderAngleTolerance * .pi / 180)
    }

    /// Snaps `value` onto `detent` while the finger is within
    /// `sliderDetentDistance` of it. `width` is the track's on-screen width, so
    /// the pull is a constant distance in points at any range.
    static func snapped(
        _ value: Double,
        detent: Double,
        range: ClosedRange<Double>,
        trackWidth: CGFloat
    ) -> Double {
        guard trackWidth > 0 else { return value }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return value }
        let tolerance = span * Double(sliderDetentDistance / trackWidth)
        return abs(value - detent) <= tolerance ? detent : value
    }

    // MARK: Mask guides

    /// Matches the Size slider in the mask popup.
    static let brushSizeRange = 0.02...0.5

    // MARK: Zoom

    /// How far the photo can be pinched open in the editor. 10×, one stop past
    /// Lightroom's own 8× ceiling: painting a mask into small detail — an eyelash,
    /// a power line — is what the zoom is for, and the brush is a screen size, so
    /// every extra stop is a finer brush rather than just a bigger picture.
    ///
    /// The picture itself stops sharpening before here: the settle render caps at
    /// `zoomedSettleEdge` (4800px), which on a phone is roughly 400%. Past that the
    /// photo is being magnified rather than resolved — still the right trade, since
    /// what is being aimed at is the *mask*, not the grain.
    static let maximumZoomScale: CGFloat = 10

    /// Offset that keeps the pixel under the pinch's own anchor point still while
    /// the scale changes from `startScale` to `scale`.
    ///
    /// Without it the photo scales about the middle of the stage, so pinching open
    /// on a corner walks that corner off screen and finding the detail again costs
    /// a two-finger pan — which is most of the work when the reason for zooming was
    /// to paint one small thing.
    ///
    /// `anchor` and `startOffset` are in stage points; the maths is the inverse of
    /// the stage's own `scaleEffect(scale).offset(offset)`, which scales about the
    /// stage's centre.
    static func anchoredZoomOffset(
        anchor: CGPoint,
        stage: CGSize,
        startScale: CGFloat,
        startOffset: CGSize,
        scale: CGFloat
    ) -> CGSize {
        guard startScale > 0 else { return startOffset }
        let ratio = scale / startScale
        let dx = anchor.x - stage.width / 2
        let dy = anchor.y - stage.height / 2
        return CGSize(
            width: dx - (dx - startOffset.width) * ratio,
            height: dy - (dy - startOffset.height) * ratio
        )
    }

    /// How much of the stage may be left empty on one side by panning. Half:
    /// dragging a zoomed photo until only a sliver of it is left on screen is a
    /// dead end — there is nothing under the finger to drag it back with.
    static let maximumPannedAwayFraction: CGFloat = 0.5

    /// Furthest the zoomed photo may be pushed along one axis before at least
    /// `1 − maximumPannedAwayFraction` of the stage would stop being covered.
    ///
    /// `content` is the photo's on-screen length once zoomed, `viewport` the
    /// stage's. A photo shorter than the viewport (a panorama's height, or any
    /// photo at 1×) can still slide until its edge reaches the stage edge and no
    /// further — it never leaves, so nothing is gained by pinning it.
    static func panLimit(content: CGFloat, viewport: CGFloat) -> CGFloat {
        guard viewport > 0 else { return 0 }
        let slack = abs(viewport - content) / 2
        let coverage = min(content, viewport)
        return slack + max(0, coverage - viewport * maximumPannedAwayFraction)
    }

    /// Pulls a pan offset back inside `panLimit` on both axes. Applied to every
    /// pan *and* to every zoom change, because pinching back out shrinks the
    /// content and can leave a previously legal offset out of bounds.
    static func clampedZoomOffset(
        _ offset: CGSize,
        imageSize: CGSize,
        zoomScale: CGFloat,
        stage: CGSize
    ) -> CGSize {
        let limitX = panLimit(content: imageSize.width * zoomScale, viewport: stage.width)
        let limitY = panLimit(content: imageSize.height * zoomScale, viewport: stage.height)
        return CGSize(
            width: min(limitX, max(-limitX, offset.width)),
            height: min(limitY, max(-limitY, offset.height))
        )
    }

    /// Aspect-fit rect of an image inside a container, used by the stage for
    /// overlay placement and for mapping taps back to normalized coordinates.
    static func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        fittedRect(aspectRatio: imageSize.width / imageSize.height, in: container)
    }

    /// The same fit expressed as a ratio, which is what the editor stage uses.
    ///
    /// Laying out from the preview bitmap's pixel size meant the photo — and every
    /// guide over it — shifted a fraction of a point whenever the same recipe was
    /// re-rendered at a different resolution. Invisible at 1×; at 800% the same
    /// fraction is eight times as wide and reads as the picture jumping.
    static func fittedRect(aspectRatio: CGFloat, in container: CGSize) -> CGRect {
        guard aspectRatio > 0, aspectRatio.isFinite,
              container.width > 0, container.height > 0
        else { return CGRect(origin: .zero, size: container) }
        let scale = min(1, container.height * aspectRatio / container.width)
        let size = CGSize(
            width: container.width * scale,
            height: container.width * scale / aspectRatio
        )
        return CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }
}
