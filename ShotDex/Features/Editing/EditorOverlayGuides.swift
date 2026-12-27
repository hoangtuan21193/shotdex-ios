import SwiftUI
import UIKit
import ShotDexKit

/// Where an overlay layer sits on screen, in stage coordinates.
///
/// Computed from the same `TextOverlayLayout` functions the renderer uses, with the
/// displayed photo's rect standing in for the render extent. That is what keeps the
/// selection box, the live proxy and the baked pixels agreeing: one layout, three
/// consumers, no second implementation to drift.
struct EditorOverlayFrame {
    var center: CGPoint
    var size: CGSize
    var rotationDegrees: Double

    static func make(
        for overlay: PhotoOverlay,
        resolvedText: String,
        imageRect: CGRect,
        image: CGImage?
    ) -> EditorOverlayFrame? {
        let shortEdge = min(imageRect.width, imageRect.height)
        guard shortEdge > 0 else { return nil }
        let size: CGSize
        switch overlay.kind {
        case .text:
            guard !resolvedText.isEmpty else { return nil }
            size = TextOverlayLayout.textContentSize(
                for: overlay,
                resolvedText: resolvedText,
                extent: CGRect(origin: .zero, size: imageRect.size),
                shortEdge: shortEdge
            )
        case .image:
            guard let image else { return nil }
            size = TextOverlayLayout.imageContentSize(
                for: overlay,
                image: image,
                shortEdge: shortEdge
            )
        case .shape, .magnifier:
            size = ShapeOverlayLayout.contentSize(for: overlay, shortEdge: shortEdge)
        case .drawing:
            // A drawing layer covers the frame; it has no box to drag.
            return nil
        }
        guard size.width > 0, size.height > 0 else { return nil }
        return EditorOverlayFrame(
            center: CGPoint(
                x: imageRect.minX + imageRect.width * overlay.center.x,
                y: imageRect.minY + imageRect.height * overlay.center.y
            ),
            size: size,
            rotationDegrees: overlay.rotationDegrees
        )
    }
}

/// What the on-photo layer views read and change: the photo editor's
/// controller and Markup's model.
@MainActor
protocol OverlayLayerEditing: AnyObject {
    /// Back to front, as they are drawn.
    var overlayLayers: [PhotoOverlay] { get }
    var pickedLayerID: UUID? { get }
    func pickLayer(_ id: UUID)
    /// A gesture is one Undo step. A pinch and a twist open and close on their
    /// own; the step closes with the last of them.
    func beginLayerGesture(_ gesture: OverlayLayerGesture)
    func endLayerGesture(_ gesture: OverlayLayerGesture)
    func changePickedLayer(_ edit: (inout PhotoOverlay) -> Void)
    func resolvedText(for overlay: PhotoOverlay) -> String
}

enum OverlayLayerGesture { case move, resize, rotate }

extension PhotoEditorController: OverlayLayerEditing {
    var overlayLayers: [PhotoOverlay] { recipe.overlays }
    var pickedLayerID: UUID? { isOverlayBoxHidden ? nil : selectedOverlayID }
    func pickLayer(_ id: UUID) { selectOverlay(id) }
    func beginLayerGesture(_ gesture: OverlayLayerGesture) { beginOverlayGesture() }
    func endLayerGesture(_ gesture: OverlayLayerGesture) { endOverlayGesture() }
    func changePickedLayer(_ edit: (inout PhotoOverlay) -> Void) { updateSelectedOverlay(edit) }
}

/// Draws the overlay layers live while one of them is selected.
///
/// A `Canvas` running the *renderer's own* rasterizer rather than SwiftUI `Text`:
/// an outline, a shadow and Core Text's line breaking are not reproducible with
/// SwiftUI modifiers, and a proxy that lays out even slightly differently would
/// make the caption jump the moment it is deselected and the bake takes over.
struct EditorOverlayProxyLayer: View {
    let controller: any OverlayLayerEditing
    let imageRect: CGRect
    /// Decoded signature images, loaded by the parent — a `Canvas` body cannot
    /// read files.
    let images: [UUID: CGImage]
    /// The selected loupe draws its rim here; the frame and handles are
    /// `EditorOverlaySelectionHandles`, placed from the same Core Text numbers.
    let selectedID: UUID?

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cgContext in
                // SwiftUI hands out a top-left origin; the rasterizer and Core Text
                // both want bottom-up, the same as the render bitmap.
                cgContext.translateBy(x: 0, y: size.height)
                cgContext.scaleBy(x: 1, y: -1)
                draw(in: cgContext, size: size)
            }
        }
        .frame(width: imageRect.width, height: imageRect.height)
        .position(x: imageRect.midX, y: imageRect.midY)
        .allowsHitTesting(false)
    }

    private func draw(in context: CGContext, size: CGSize) {
        let extent = CGRect(origin: .zero, size: size)
        let shortEdge = min(size.width, size.height)
        let point: (NormalizedPoint) -> CGPoint = { normalized in
            CGPoint(x: size.width * normalized.x, y: size.height * (1 - normalized.y))
        }
        for overlay in controller.overlayLayers where overlay.hasVisibleEffect {
            switch overlay.kind {
            case .text:
                let text = controller.resolvedText(for: overlay)
                TextOverlayLayout.drawText(
                    overlay,
                    resolvedText: text,
                    in: context,
                    extent: extent,
                    shortEdge: shortEdge,
                    point: point
                )
            case .image:
                guard let id = overlay.imageID, let image = images[id] else { continue }
                TextOverlayLayout.drawImage(
                    overlay,
                    image: image,
                    in: context,
                    extent: extent,
                    shortEdge: shortEdge,
                    point: point
                )
            case .shape:
                ShapeOverlayLayout.drawShape(
                    overlay, in: context, shortEdge: shortEdge, point: point
                )
            case .magnifier:
                // Rim only, and only for the selected loupe. The proxy draws on
                // a transparent canvas over the photo, so it has no pixels to
                // magnify; every other loupe is still in the baked image
                // underneath, rim included, and drawing it again here would
                // double the stroke.
                guard overlay.id == selectedID else { continue }
                ShapeOverlayLayout.drawMagnifierRim(
                    overlay, in: context, shortEdge: shortEdge, point: point
                )
            case .drawing:
                // Drawing layers stay in the baked image; the proxy only carries
                // layers that move with a finger.
                continue
            }
        }
    }
}

/// One layer's on-photo touch area: tap to select it, drag to pick it up and move
/// it — even a layer that was not selected yet. A drag anywhere on a layer grabs
/// *that* layer and moves it under the finger from the first millimetre, the way
/// Snapseed lets you shove any sticker around without selecting it first.
///
/// Rendered for every layer, selected or not, so that selecting one mid-drag never
/// changes this view's identity and cancels the gesture in progress.
///
/// The handles are a separate view on top (`EditorOverlaySelectionHandles`):
/// they sit *outside* the glyphs and work from the layer's centre, which is
/// what the first, removed handles got wrong. Two fingers anywhere on the photo
/// still scale and rotate (`EditorOverlayPinchLayer`).
struct EditorOverlayMoveTarget: View {
    let controller: any OverlayLayerEditing
    let overlay: PhotoOverlay
    let frame: EditorOverlayFrame
    let imageRect: CGRect
    let zoomScale: CGFloat
    /// Reports which centre axes are currently snapped, so the parent can draw the
    /// guide lines across the whole photo rather than inside this small target.
    let onSnap: (Set<String>) -> Void
    /// Two taps on the layer: Markup opens a caption to type in it.
    var onDoubleTap: (() -> Void)?

    /// Normalized centre at the moment a *move* began, so every frame positions from
    /// one fixed origin instead of accumulating rounding error. Nil until the finger
    /// has travelled far enough to count as a drag rather than a tap.
    @State private var dragStartCenter: NormalizedPoint?
    @State private var snappedAxes: Set<String> = []

    /// Screen points the finger must travel before a touch becomes a move. Below it
    /// the touch is a tap — select only — so a small wobble while tapping a layer
    /// does not nudge it.
    private static let moveThreshold: CGFloat = 4

    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.001))
            .contentShape(Rectangle())
            .frame(width: touchSize.width, height: touchSize.height)
            .position(frame.center)
            .gesture(dragGesture)
            .simultaneousGesture(TapGesture(count: 2).onEnded { onDoubleTap?() }, including: onDoubleTap == nil ? .subviews : .all)
            // An invisible drag target on the canvas: there is nothing here
            // for VoiceOver to read, and stopping on a blank rectangle over
            // the photo tells a blind user nothing. The overlay itself is
            // reachable from the panel, which is where it can be operated.
            .accessibilityHidden(true)
    }

    private var touchSize: CGSize {
        let radians = frame.rotationDegrees * .pi / 180
        let cosine = abs(cos(radians))
        let sine = abs(sin(radians))
        let width = frame.size.width * cosine + frame.size.height * sine
        let height = frame.size.width * sine + frame.size.height * cosine
        let minimum = 44 / zoomScale
        return CGSize(width: max(minimum, width), height: max(minimum, height))
    }

    private var dragGesture: some Gesture {
        // `minimumDistance: 0` so a plain tap still selects — the finger touching
        // the layer is enough to pick it. Movement past the threshold turns the same
        // touch into a move without a second gesture.
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // Touch-down selects at once: the box appears the instant a finger
                // lands on the layer, before it has moved.
                if controller.pickedLayerID != overlay.id {
                    controller.pickLayer(overlay.id)
                }
                let travelled = hypot(value.translation.width, value.translation.height)
                if dragStartCenter == nil {
                    guard travelled >= Self.moveThreshold else { return }
                    controller.beginLayerGesture(.move)
                    dragStartCenter = overlay.center
                }
                guard let start = dragStartCenter else { return }
                // The drag is in unrotated stage points, and the layer may be
                // rotated, so the translation is taken from the gesture rather than
                // the view's own space — moving a tilted caption sideways should move
                // it sideways on screen, not along its own baseline.
                var x = start.x + value.translation.width / max(1, imageRect.width)
                var y = start.y + value.translation.height / max(1, imageRect.height)
                var axes: Set<String> = []
                if abs(x - 0.5) < 0.012 {
                    x = 0.5
                    axes.insert("x")
                }
                if abs(y - 0.5) < 0.012 {
                    y = 0.5
                    axes.insert("y")
                }
                if axes != snappedAxes, !axes.isEmpty {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                setSnapped(axes)
                let center = NormalizedPoint(x: min(1, max(0, x)), y: min(1, max(0, y)))
                controller.changePickedLayer { $0.center = center }
            }
            .onEnded { _ in
                if dragStartCenter != nil {
                    controller.endLayerGesture(.move)
                }
                dragStartCenter = nil
                setSnapped([])
            }
    }

    private func setSnapped(_ axes: Set<String>) {
        guard axes != snappedAxes else { return }
        snappedAxes = axes
        onSnap(axes)
    }
}

/// The centre-snap guide lines for a layer being dragged, drawn across the whole
/// photo. A separate view from the move target because a target is only as big as
/// its layer, and these lines span the picture.
struct EditorOverlaySnapGuides: View {
    @Environment(\.theme) private var theme
    let snappedAxes: Set<String>
    let imageRect: CGRect
    let zoomScale: CGFloat

    private var lineWidth: CGFloat { 1 / zoomScale }

    var body: some View {
        ZStack {
            if snappedAxes.contains("x") {
                Rectangle()
                    .fill(theme.accent.opacity(0.7))
                    .frame(width: lineWidth, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)
            }
            if snappedAxes.contains("y") {
                Rectangle()
                    .fill(theme.accent.opacity(0.7))
                    .frame(width: imageRect.width, height: lineWidth)
                    .position(x: imageRect.midX, y: imageRect.midY)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Two-finger scale and rotate for the selected layer, over the whole photo.
///
/// Over the *whole photo* rather than over the layer's own box, which is where these
/// gestures started out: a caption is routinely narrower than the gap between two
/// fingertips, so requiring the pinch to land inside it made resizing all but
/// impossible. Snapseed pinches anywhere too.
///
/// Sits below the layer tap targets and the selection box so a one-finger tap still
/// picks a layer and a one-finger drag still moves the selected one — neither gesture
/// here can begin with a single finger, so nothing is taken away from them.
struct EditorOverlayPinchLayer: View {
    let controller: any OverlayLayerEditing
    let overlay: PhotoOverlay
    let imageRect: CGRect

    @State private var startSize: Double?
    @State private var startRotation: Double?
    @State private var isSnappedToDetent = false

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: imageRect.width, height: imageRect.height)
            .position(x: imageRect.midX, y: imageRect.midY)
            // Simultaneous with each other so one pinch can scale and turn at once.
            .simultaneousGesture(pinchGesture)
            .simultaneousGesture(rotateGesture)
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                let start = begin(.resize, current: overlay.size, state: $startSize)
                controller.changePickedLayer {
                    $0.size = min(1, max(0.005, start * Double(value.magnification)))
                }
            }
            .onEnded { _ in
                startSize = nil
                endIfIdle()
            }
    }

    private var rotateGesture: some Gesture {
        RotateGesture(minimumAngleDelta: .degrees(1))
            .onChanged { value in
                let start = begin(.rotate, current: overlay.rotationDegrees, state: $startRotation)
                controller.changePickedLayer {
                    $0.rotationDegrees = detented(start + value.rotation.degrees)
                }
            }
            .onEnded { _ in
                startRotation = nil
                endIfIdle()
            }
    }

    /// Wraps to −180…180 and snaps to the quarter turns, the same detents as the
    /// round handle (FS-03.17 §5 D12), with a tick on the way in.
    private func detented(_ value: Double) -> Double {
        let result = OverlayHandleMath.snapped(OverlayHandleMath.wrapped(value))
        if result.isSnapped, !isSnappedToDetent {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        isSnappedToDetent = result.isSnapped
        return result.degrees
    }

    private func begin<Value>(_ gesture: OverlayLayerGesture, current: Value, state: Binding<Value?>) -> Value {
        if let existing = state.wrappedValue { return existing }
        controller.beginLayerGesture(gesture)
        state.wrappedValue = current
        return current
    }

    /// A pinch and a rotation end independently, so the undo step only closes
    /// once every finger is off — otherwise letting go of the pinch a frame
    /// before the rotation would split one gesture into two history steps.
    private func endIfIdle() {
        guard startSize == nil, startRotation == nil else { return }
        isSnappedToDetent = false
        controller.endLayerGesture(.resize)
        controller.endLayerGesture(.rotate)
    }
}

/// The selected layer's frame and handles (FS-03.17 §5 D12, `PH15_MarkupText`):
/// a white 1.5pt line with a shadow 6pt outside the glyphs, a 10pt white dot at
/// each corner that scales the layer about its centre, and a 24pt round handle
/// on a 16pt stem above the top edge that turns it, snapping to the quarter
/// turns with a tick and a degree chip. Never the accent colour. A layer near
/// the top of the photo gets its handle below instead, out from under the band.
///
/// Sizes are in screen points: the stage is zoomed, so every length is divided
/// by `zoomScale`. The maths is `OverlayHandleMath`.
struct EditorOverlaySelectionHandles: View {
    @Environment(\.theme) private var theme
    let controller: any OverlayLayerEditing
    let overlay: PhotoOverlay
    let frame: EditorOverlayFrame
    let imageRect: CGRect
    let zoomScale: CGFloat

    @State private var startSize: Double?
    @State private var startRotation: Double?
    @State private var isSnapped = false
    /// Which side the handle is on, held for the length of a drag: a turn or
    /// a scale can carry the layer across the line where the handle would
    /// flip, and a handle that jumps away from the finger mid-drag is lost.
    @State private var latchedBelow: Bool?

    /// Gesture locations in the stage's own points: the handles move while
    /// they are dragged, so a location local to a handle would drift.
    private static let space = "overlaySelectionHandles"

    private var unit: CGFloat { 1 / max(zoomScale, 0.01) }

    var body: some View {
        let corners = OverlayHandleMath.cornerPoints(
            center: frame.center,
            contentSize: frame.size,
            rotationDegrees: frame.rotationDegrees,
            unit: unit
        )
        let isBelow = latchedBelow ?? OverlayHandleMath.placesHandleBelow(
            center: frame.center,
            contentSize: frame.size,
            rotationDegrees: frame.rotationDegrees,
            unit: unit,
            bounds: imageRect
        )
        let handle = OverlayHandleMath.rotateHandleCenter(
            center: frame.center,
            contentSize: frame.size,
            rotationDegrees: frame.rotationDegrees,
            unit: unit,
            isBelow: isBelow
        )
        let half = OverlayHandleMath.frameHalfSize(contentSize: frame.size, unit: unit)
        let touch = OverlayHandleMath.handleTouchSide(contentSize: frame.size, unit: unit)
        let stem = OverlayHandleMath.stemLength * unit
        ZStack {
            // Frame and stem, drawn unrotated and turned with the layer.
            ZStack {
                Rectangle()
                    .stroke(Color.white, lineWidth: OverlayHandleMath.frameLineWidth * unit)
                    .frame(width: half.width * 2, height: half.height * 2)
                Rectangle()
                    .fill(Color.white)
                    .frame(width: OverlayHandleMath.frameLineWidth * unit, height: stem)
                    .offset(y: (half.height + stem / 2) * (isBelow ? 1 : -1))
            }
            .rotationEffect(.degrees(frame.rotationDegrees))
            .position(frame.center)
            .shadow(
                color: .black.opacity(OverlayHandleMath.shadowOpacity),
                radius: OverlayHandleMath.frameShadowRadius * unit
            )
            .allowsHitTesting(false)

            ForEach(corners.indices, id: \.self) { index in
                cornerDot(at: corners[index], touch: touch, isBelow: isBelow)
            }

            rotateHandle(at: handle, touch: touch, isBelow: isBelow)

            if startRotation != nil {
                Text(verbatim: OverlayHandleMath.chipText(overlay.rotationDegrees))
                    .font(EditorTheme.font(.footnote, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, AppTheme.Spacing.sm)
                    .frame(height: OverlayHandleMath.chipHeight)
                    .editorGlass(Capsule(), tint: theme.tools.sidebarGlass)
                    .scaleEffect(unit)
                    .position(
                        x: handle.x,
                        y: handle.y + OverlayHandleMath.chipOffset * unit * (isBelow ? 1 : -1)
                    )
                    .allowsHitTesting(false)
            }
        }
        .coordinateSpace(name: Self.space)
        // The panel's Size stepper and Rotate row are the accessible way to
        // change the layer; these are drawn handles for a finger.
        .accessibilityHidden(true)
    }

    private func cornerDot(at point: CGPoint, touch: CGFloat, isBelow: Bool) -> some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.black.opacity(OverlayHandleMath.shadowOpacity), lineWidth: unit))
            .frame(
                width: OverlayHandleMath.cornerDotDiameter * unit,
                height: OverlayHandleMath.cornerDotDiameter * unit
            )
            .frame(width: touch, height: touch)
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        if startSize == nil {
                            guard hasMoved(value) else { return }
                            controller.beginLayerGesture(.resize)
                            latchedBelow = isBelow
                            startSize = overlay.size
                        }
                        guard let start = startSize else { return }
                        let size = OverlayHandleMath.scaledSize(
                            startSize: start,
                            center: frame.center,
                            dragStart: value.startLocation,
                            dragCurrent: value.location
                        )
                        controller.changePickedLayer { $0.size = size }
                    }
                    .onEnded { _ in
                        guard startSize != nil else { return }
                        startSize = nil
                        latchedBelow = nil
                        controller.endLayerGesture(.resize)
                    }
            )
    }

    private func rotateHandle(at point: CGPoint, touch: CGFloat, isBelow: Bool) -> some View {
        Image(systemName: "arrow.clockwise")
            .font(EditorTheme.font(.caption, weight: .semibold))
            .foregroundStyle(.white)
            .frame(
                width: OverlayHandleMath.rotateHandleDiameter,
                height: OverlayHandleMath.rotateHandleDiameter
            )
            .editorGlass(Circle(), tint: theme.tools.sidebarGlass)
            .overlay(Circle().stroke(Color.white.opacity(OverlayHandleMath.ringOpacity), lineWidth: 1))
            .scaleEffect(unit)
            .frame(width: touch, height: touch)
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        if startRotation == nil {
                            guard hasMoved(value) else { return }
                            controller.beginLayerGesture(.rotate)
                            latchedBelow = isBelow
                            startRotation = overlay.rotationDegrees
                        }
                        guard let start = startRotation else { return }
                        let result = OverlayHandleMath.rotation(
                            startRotation: start,
                            center: frame.center,
                            dragStart: value.startLocation,
                            dragCurrent: value.location
                        )
                        if result.isSnapped, !isSnapped {
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                        isSnapped = result.isSnapped
                        controller.changePickedLayer { $0.rotationDegrees = result.degrees }
                    }
                    .onEnded { _ in
                        guard startRotation != nil else { return }
                        startRotation = nil
                        isSnapped = false
                        latchedBelow = nil
                        controller.endLayerGesture(.rotate)
                    }
            )
    }

    /// A touch that has not travelled is not a drag: no undo step, no write.
    private func hasMoved(_ value: DragGesture.Value) -> Bool {
        hypot(value.translation.width, value.translation.height)
            >= OverlayHandleMath.dragThreshold * unit
    }
}
