import SwiftUI
import UIKit
import ShotDexKit

/// The photo and everything that floats over it. The image fills all the height
/// the panel does not use — there is no extra letterbox — and every control on
/// top of it is glass so it reads as chrome, not as part of the picture.
struct EditorImageStage: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: PhotoEditorController
    @Bindable var chrome: EditorChromeModel
    @Bindable var drawSession: EditorDrawSession
    /// Closes the editor — the stall card's Close (FS-02.06 AC-5).
    var onClose: (() -> Void)?
    @Environment(\.displayScale) private var displayScale

    @State private var isDrawing = false
    @State private var gradientStart: NormalizedPoint?
    /// Set while a drag is *moving* an already-placed gradient — the previous
    /// touch point, so each change applies only the movement since the last one.
    @State private var gradientMoveLocation: CGPoint?
    /// Fingertip of the brush stroke being painted, in image-rect coordinates —
    /// drives the live brush-size cursor.
    @State private var brushLocation: CGPoint?
    /// Fingertip while the point-color eyedropper is down — drives the loupe.
    @State private var sampleLocation: CGPoint?
    /// The Heal stroke under the finger, in stage points (FS-03.15c §2).
    @State private var healStroke: [CGPoint] = []
    /// The Straighten Tool's ruler while the finger is down, in stage points.
    @State private var ruler: (start: CGPoint, end: CGPoint)?
    /// Signature images decoded for the live overlay proxy. Loaded here rather than
    /// inside the `Canvas`, which cannot read files while drawing.
    @State private var overlayImages: [UUID: CGImage] = [:]
    /// Which centre axes the layer being dragged is currently snapped to — drives
    /// the guide lines, reported up from whichever layer's move target is active.
    @State private var overlaySnappedAxes: Set<String> = []
    @State private var pinchStartScale: CGFloat = 1
    /// Where the pinch's two fingers were centred when it began, in stage points.
    /// Held for the whole gesture so the photo scales about that point rather than
    /// about the middle of the stage.
    @State private var pinchAnchor: CGPoint?
    /// True only while a pinch is in progress: the zoom readout is louder then, and
    /// is not a permanent badge on the photo.
    @State private var isZooming = false
    @State private var panStartOffset = CGSize.zero
    /// The photo is being turned — ruler or two fingers — so the crop frame
    /// draws its fine 8×8 grid (FS-03.17 §5 D11).
    @State private var isTurningPhoto = false

    private var isMaskDetail: Bool {
        controller.selectedTool == .masks && controller.editingMaskAdjustments
    }

    /// While refining a mask the photo still has to be inspectable — pinch keeps
    /// zooming through the paint layer, and because that layer sits inside the
    /// zoomed stack, strokes and guides land where the finger is at any scale.
    private var isPaintingMask: Bool {
        isMaskDetail
    }

    /// The point-color eyedropper is armed: the next touch samples the photo.
    /// "subject", "sky" or "face" — what the selected mask's detection looks for.
    private var detectingNoun: String {
        switch controller.selectedMask?.components.first?.kind {
        case .sky: "sky"
        case .object: "object"
        case .people: "person"
        case .faceSkin, .eyes, .lips: "face"
        default: "subject"
        }
    }

    /// Upright Guided is on and Geometry is open — on the phone, Transform
    /// scrolled to Upright or Geometry: a drag on the photo draws a guide, so
    /// the guide layer owns the stage's touches like the crop frame.
    private var isDrawingGuides: Bool {
        guard controller.recipe.upright.mode == .guided else { return false }
        if chrome.selectedGroup == .geo { return true }
        return chrome.selectedGroup == .cropGeometry && !chrome.isWideLayout && !chrome.isStraightenToolOn
            && [.upright, .geometry].contains(chrome.transformListSection)
    }

    private var isRulingStraighten: Bool {
        chrome.isStraightenToolOn && controller.selectedTool == .crop && !chrome.isFullBleed
    }

    private func straightenRuler(imageRect: CGRect, stageSize: CGSize) -> some View {
        let scale = max(1, chrome.zoomScale)
        return ZStack {
            EditorPaintTouchLayer(
                origin: imageRect.origin,
                onTracked: { _ in },
                onBegan: { ruler = ($0.startLocation, $0.location) },
                onMoved: { ruler = ($0.startLocation, $0.location) },
                onEnded: { touch in
                    ruler = nil
                    guard let correction = StraightenToolMath.correction(
                        from: touch.startLocation,
                        to: touch.location,
                        zoom: chrome.zoomScale
                    ) else { return }
                    controller.straighten(byRuler: correction)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                },
                onCancelled: { ruler = nil },
                onPanBegan: beginPhotoPan,
                onPanChanged: { panPhoto($0, imageRect: imageRect, stage: stageSize) },
                onPanEnded: endPhotoPan
            )
            .frame(width: imageRect.width, height: imageRect.height)
            .position(x: imageRect.midX, y: imageRect.midY)

            if let ruler {
                Path { path in
                    path.move(to: ruler.start)
                    path.addLine(to: ruler.end)
                }
                .stroke(Color.black.opacity(0.5), lineWidth: 3 / scale)
                .overlay {
                    Path { path in
                        path.move(to: ruler.start)
                        path.addLine(to: ruler.end)
                    }
                    // design-lint: allow accent-stroke — straighten ruler drawn on the photo
                    .stroke(theme.accent, lineWidth: 1.5 / scale)
                }
                .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Straighten ruler")
        .accessibilityHint("Drag a line along something that should be level")
    }

    private var isSamplingColor: Bool {
        (controller.selectedTool == .pointColor && chrome.isEyedropperActive)
            || chrome.markupColorSampler != nil
    }

    /// An `EditorPaintTouchLayer` is installed over the photo, so it owns both the
    /// one-finger stroke and the two-finger pan.
    private var hasPaintLayer: Bool {
        isPaintingMask
    }

    /// A text or signature layer is selected, so the photo hands its gestures to
    /// the layer's own box. The alternative was a third touch arbiter next to
    /// `PaintTouchArbiter`; suspending the photo instead is what Crop already does,
    /// and deselecting is one tap away when the photo needs zooming again.
    private var isEditingOverlay: Bool {
        controller.isEditingOverlay
    }

    /// Disables the photo-level gestures (zoom, pan, double-tap, hold-before)
    /// while the Crop tool is up, the eyedropper is armed, an overlay layer is
    /// selected, or Guided guides are being drawn, so only the crop frame /
    /// sampling layer / layer box / guide reacts to a drag. Leaving them attached let the parent's
    /// recognisers swallow the child's drag — the original crop-frame bug.
    private var imageGestureMask: GestureMask {
        controller.selectedTool == .crop || isSamplingColor || isEditingOverlay
            || controller.isEditingDrawing || isDrawingGuides
            ? .subviews
            : .all
    }

    var body: some View {
        GeometryReader { proxy in
            // Cropping insets the photo so the frame's edges and corners are never
            // flush with the screen — a handle on the very edge of the display is
            // hard to grab, and the crop frame starts out on the photo's border.
            let inset = controller.selectedTool == .crop
                ? EditorLayoutMetrics.cropStageInset
                : 0
            let contentSize = CGSize(
                width: max(1, proxy.size.width - inset * 2),
                height: max(1, proxy.size.height - inset * 2)
            )
            let imageRect = controller.selectedTool == .crop
                ? cropImageRect(stage: proxy.size, inset: inset)
                : imageRect(in: contentSize)
                    .offsetBy(dx: (proxy.size.width - contentSize.width) / 2,
                              dy: (proxy.size.height - contentSize.height) / 2)
            ZStack {
                Color.black
                content(
                    imageRect: imageRect,
                    container: contentSize,
                    stageSize: proxy.size
                )
                overlays(
                    imageRect: imageRect,
                    stageRect: CGRect(origin: .zero, size: proxy.size)
                )
            }
            .contentShape(Rectangle())
            // The one way to compare for someone who cannot hold a finger
            // down: the compare button is gone (FS-03.13a §3).
            .accessibilityAction(named: "Show Original") {
                controller.showsOriginal.toggle()
            }
            // How big the photo actually is on screen, so the render that runs
            // while a slider is moving can aim at exactly that instead of a flat
            // 1024 — which was below the display on any modern phone and made
            // every drag look like the picture lost resolution.
            .onChange(of: imageRect.size, initial: true) { _, size in
                controller.setDisplaySize(size, scale: displayScale * chrome.zoomScale)
                // A rotation or a window resize leaves a zoom that was computed
                // for the old canvas: filled becomes over-filled, and the pan
                // offset is now outside the picture with no way back but the fit
                // button.
                if chrome.zoomScale > 1.02 {
                    chrome.zoomScale = min(
                        chrome.zoomScale,
                        max(proxy.size.width / size.width, proxy.size.height / size.height)
                    )
                }
                chrome.zoomOffset = EditorLayoutMetrics.clampedZoomOffset(
                    chrome.zoomOffset,
                    imageSize: size,
                    zoomScale: chrome.zoomScale,
                    stage: proxy.size
                )
            }
            .task(id: overlayImageIDs) { await loadOverlayImages() }
            .onChange(of: isTurningPhoto) { chrome.lastPhotoTurn = Date() }
        }
        .clipped()
    }

    /// Which signature files the proxy needs, as a stable key for the load task.
    private var overlayImageIDs: [UUID] {
        controller.recipe.overlays.compactMap(\.imageID)
    }

    private func loadOverlayImages() async {
        let ids = overlayImageIDs
        guard !ids.isEmpty else {
            if !overlayImages.isEmpty { overlayImages = [:] }
            return
        }
        let store = OverlayImageStore()
        let urls = ids.map { ($0, store.url(for: $0)) }
        let loaded = await Task.detached(priority: .userInitiated) {
            var images: [UUID: CGImage] = [:]
            for (id, url) in urls {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { continue }
                images[id] = image
            }
            return images
        }.value
        overlayImages = loaded
    }

    private func overlayFrame(
        _ overlay: PhotoOverlay,
        imageRect: CGRect
    ) -> EditorOverlayFrame? {
        EditorOverlayFrame.make(
            for: overlay,
            resolvedText: controller.resolvedText(for: overlay),
            imageRect: imageRect,
            image: overlay.imageID.flatMap { overlayImages[$0] }
        )
    }

    @ViewBuilder
    private func content(
        imageRect: CGRect,
        container: CGSize,
        stageSize: CGSize
    ) -> some View {
        if let image = controller.previewImage {
            ZStack {
                if controller.selectedTool == .crop {
                    // The turned photo's whole bounding box, zoomed so no
                    // corner reaches into the frame (FS-03.17 §5 D11).
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: imageRect.width, height: imageRect.height)
                        .position(x: imageRect.midX, y: imageRect.midY)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: container.width, height: container.height)
                        .position(x: stageSize.width / 2, y: stageSize.height / 2)
                }

                // Where the picture clips (FS-03.18 §4), over the image and
                // under every tool's handles; framing has the uncropped photo.
                if let clipping = controller.clippingOverlay, controller.selectedTool != .crop {
                    Image(uiImage: clipping)
                        .resizable()
                        .interpolation(.none)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: container.width, height: container.height)
                        .position(x: stageSize.width / 2, y: stageSize.height / 2)
                        .opacity(0.85)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                if chrome.showsSplitCompare, let original = controller.originalPreviewImage {
                    splitCompare(original: original, imageRect: imageRect)
                }

                if controller.selectedTool == .crop {
                    EditorCropOverlay(controller: controller, imageRect: imageRect, isTurning: $isTurningPhoto)
                        // The ruler, or the guides, have the photo instead.
                        .allowsHitTesting(!isRulingStraighten && !isDrawingGuides)
                }

                // Straighten Tool (FS-03.13b §3): one finger draws a ruler,
                // lifting it levels the line; two fingers still zoom and pan.
                if isRulingStraighten {
                    straightenRuler(imageRect: imageRect, stageSize: stageSize)
                }

                // Lens Blur open: a tap re-focuses on the depth under the
                // finger (FS-03.15e §1); two fingers still zoom and pan.
                if chrome.selectedGroup == .lensBlur, controller.isLensBlurAvailable, !chrome.isFullBleed {
                    EditorPaintTouchLayer(
                        origin: imageRect.origin,
                        onTracked: { _ in },
                        onBegan: { _ in },
                        onMoved: { _ in },
                        onEnded: { touch in
                            guard let point = normalized(touch.startLocation, in: imageRect) else { return }
                            controller.focusLensBlur(at: point)
                        },
                        onCancelled: {},
                        onPanBegan: beginPhotoPan,
                        onPanChanged: { panPhoto($0, imageRect: imageRect, stage: stageSize) },
                        onPanEnded: endPhotoPan
                    )
                    .frame(width: imageRect.width, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)
                }

                // Heal spots: tap empty photo for a round spot, drag for a
                // stroke, drag a circle to move it. The paint layer's arbiter
                // keeps one finger for the brush and two for zoom, as in Masks.
                if controller.selectedTool == .heal, !chrome.isFullBleed {
                    EditorPaintTouchLayer(
                        origin: imageRect.origin,
                        onTracked: { _ in },
                        onBegan: { healStroke = [$0.startLocation, $0.location] },
                        onMoved: { healStroke.append($0.location) },
                        onEnded: { endHealStroke($0, in: imageRect) },
                        onCancelled: { healStroke = [] },
                        onPanBegan: beginPhotoPan,
                        onPanChanged: { panPhoto($0, imageRect: imageRect, stage: stageSize) },
                        onPanEnded: endPhotoPan
                    )
                    .frame(width: imageRect.width, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)

                    if healStroke.count > 1, !controller.isRedEyeMode {
                        Path { path in path.addLines(healStroke) }
                            .stroke(
                                theme.accent.opacity(0.45),
                                style: StrokeStyle(
                                    lineWidth: 2 * controller.healingRadius * min(imageRect.width, imageRect.height)
                                        / max(1, chrome.zoomScale),
                                    lineCap: .round,
                                    lineJoin: .round
                                )
                            )
                            .allowsHitTesting(false)
                    }

                    EditorHealGuideOverlay(
                        controller: controller,
                        imageRect: imageRect,
                        zoomScale: chrome.zoomScale
                    )
                }

                // The Markup drawing canvas fits the photo exactly. Zoom is reset on
                // entry and suspended while drawing, so canvas points map straight to
                // the fitted rect and the strokes land where the finger is.
                if controller.isEditingDrawing {
                    EditorDrawingCanvas(
                        session: drawSession,
                        clearSignal: drawSession.clearToken,
                        // The panel's own rows set the tool on every layout now:
                        // the system palette floated over the photo and the
                        // panel foot on a wide screen (FS-03.09 AC-30, D8).
                        usesSystemToolPicker: false
                    )
                    .frame(width: imageRect.width, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)
                }

                // The paint layer sits *inside* the zoomed stack, so a stroke lands
                // where the finger is even at 4×. It reports in stage coordinates —
                // its own bounds plus `imageRect.origin` — because that is the space
                // the cursor and the guides above it position in.
                if isPaintingMask {
                    EditorPaintTouchLayer(
                        origin: imageRect.origin,
                        onTracked: { brushLocation = $0 },
                        onBegan: { paintMask($0, in: imageRect) },
                        onMoved: { paintMask($0, in: imageRect) },
                        onEnded: { endMaskPaint($0, in: imageRect) },
                        onCancelled: cancelMaskPaint,
                        onPanBegan: beginPhotoPan,
                        onPanChanged: { panPhoto($0, imageRect: imageRect, stage: stageSize) },
                        onPanEnded: endPhotoPan,
                        onPencilToggle: { controller.brushIsEraser.toggle() },
                        pointerDiameter: controller.selectedComponent?.kind == .brush
                            ? EditorLayoutMetrics.brushCursorDiameter(
                                size: controller.brushSize,
                                in: imageRect,
                                zoomScale: chrome.zoomScale
                            )
                            : 0
                    )
                    .frame(width: imageRect.width, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)

                    // Above the paint layer: knob drags win, empty-photo drags
                    // fall through and re-place the gradient as before.
                    if !chrome.isFullBleed {
                        EditorMaskGuideOverlay(
                            controller: controller,
                            imageRect: imageRect,
                            zoomScale: chrome.zoomScale
                        )
                    }


                    // Size changing from the brush row: the ring, in the
                    // middle of the photo, shows only (FS-03.13c §3).
                    if chrome.showsBrushSizePreview, brushLocation == nil,
                       controller.selectedComponent?.kind == .brush {
                        EditorBrushCursor(
                            point: CGPoint(x: imageRect.midX, y: imageRect.midY),
                            size: controller.brushSize,
                            feather: controller.brushFeather,
                            isEraser: controller.brushIsEraser,
                            imageRect: imageRect,
                            zoomScale: chrome.zoomScale
                        )
                        .allowsHitTesting(false)
                    }

                    if let brushLocation,
                       controller.selectedComponent?.kind == .brush {
                        EditorBrushCursor(
                            point: brushLocation,
                            size: controller.brushSize,
                            feather: controller.brushFeather,
                            isEraser: controller.brushIsEraser,
                            imageRect: imageRect,
                            zoomScale: chrome.zoomScale
                        )
                    }
                }

                // While a layer is selected the render leaves the overlays out and
                // this draws them instead — re-running the whole Core Image graph
                // per drag frame to move a caption is not affordable. Both paths
                // call the same rasterizer, so deselecting does not shift anything.
                // While drawing, the canvas owns every touch on the photo: the layer
                // move / pinch targets would swallow the strokes.
                if controller.selectedTool == .markup, !controller.isEditingDrawing {
                    // At the list level, a tap on empty photo drops the selection —
                    // clearing the box and handing zoom/pan back. Bottom-most, so the
                    // tap targets and box above it win a tap that lands on a layer.
                    // Not in detail: there a tap must not deselect (the panel is the
                    // way back), matching the old behaviour.
                    if isEditingOverlay, !controller.showsOverlayDetail {
                        Color.clear
                            .contentShape(Rectangle())
                            .frame(width: imageRect.width, height: imageRect.height)
                            .position(x: imageRect.midX, y: imageRect.midY)
                            .onTapGesture { controller.selectOverlay(nil) }
                    } else if isEditingOverlay, !chrome.isWideLayout {
                        // Phone: the panel keeps the layer; the tap only hides its box.
                        Color.clear
                            .contentShape(Rectangle())
                            .frame(width: imageRect.width, height: imageRect.height)
                            .position(x: imageRect.midX, y: imageRect.midY)
                            .onTapGesture { controller.isOverlayBoxHidden = true }
                    }

                    // Bottom-most, so the move targets above it still get one-finger
                    // touches: two fingers anywhere on the photo scale and turn the
                    // selected layer.
                    if let selected = controller.selectedOverlay {
                        EditorOverlayPinchLayer(
                            controller: controller,
                            overlay: selected,
                            imageRect: imageRect
                        )
                    }

                    // A tap/drag target for every layer, whether or not it is the
                    // selected one: a tap selects, a drag picks the layer up and
                    // moves it under the finger from the first millimetre. Rendered
                    // for all layers so selecting one mid-drag never changes this
                    // view's identity and cancels the gesture. Gating on selection
                    // was a trap: with nothing selected there was no way to pick a
                    // caption up, so a pinch meant to scale it zoomed the photo.
                    ForEach(controller.recipe.overlays) { overlay in
                        if let frame = overlayFrame(overlay, imageRect: imageRect) {
                            EditorOverlayMoveTarget(
                                controller: controller,
                                overlay: overlay,
                                frame: frame,
                                imageRect: imageRect,
                                zoomScale: chrome.zoomScale,
                                onSnap: { overlaySnappedAxes = $0 }
                            )
                        }
                    }

                    EditorOverlaySnapGuides(
                        snappedAxes: overlaySnappedAxes,
                        imageRect: imageRect,
                        zoomScale: chrome.zoomScale
                    )

                    if isEditingOverlay {
                        EditorOverlayProxyLayer(
                            controller: controller,
                            imageRect: imageRect,
                            images: overlayImages,
                            selectedID: controller.selectedOverlayID
                        )
                    }

                    // Frame and handles of the selected layer (FS-03.17 §5 D12):
                    // above the move targets, so a corner or the round handle wins
                    // the touch; hidden with the box after a tap on empty photo.
                    if isEditingOverlay, !controller.isOverlayBoxHidden,
                       let selected = controller.selectedOverlay,
                       let frame = overlayFrame(selected, imageRect: imageRect) {
                        EditorOverlaySelectionHandles(
                            controller: controller,
                            overlay: selected,
                            frame: frame,
                            imageRect: imageRect,
                            zoomScale: chrome.zoomScale
                        )
                    }
                }

                // Same slot and shape as the mask paint layer, and for the same
                // reason: inside the zoomed stack, a sample lands where the
                // finger is at any zoom.
                if isSamplingColor {
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: imageRect.width, height: imageRect.height)
                        .position(x: imageRect.midX, y: imageRect.midY)
                        .gesture(eyedropperGesture(in: imageRect))

                    if let sampleLocation {
                        let anchor = clamped(sampleLocation, in: imageRect)
                        if let sample = pinnedNormalized(anchor, in: imageRect) {
                            EditorColorLoupe(
                                point: sampleLocation,
                                anchor: anchor,
                                readout: controller.previewColorReadout(at: sample),
                                image: image,
                                imageRect: imageRect,
                                zoomScale: chrome.zoomScale
                            )
                        }
                    }
                }

                // Upright Guided: same slot as the eyedropper, for the same
                // reason — inside the zoomed stack a guide lands under the finger.
                if isDrawingGuides {
                    EditorUprightGuideLayer(
                        controller: controller,
                        imageRect: imageRect,
                        image: image,
                        zoomScale: chrome.zoomScale
                    )
                }
            }
            // Anchor for the eyedropper's touches: the un-zoomed stack, the same
            // space every overlay in it positions in. The paint layers do not need
            // it — a `UIView` reports in its own bounds, transform and all.
            .coordinateSpace(name: Self.stageSpace)
            .scaleEffect(chrome.zoomScale)
            .offset(chrome.zoomOffset)
            // While cropping, the frame's own corner/edge/move gestures own the
            // photo. Leaving zoom, pan, double-tap and hold-before attached let
            // the parent's high-priority recognisers swallow handle drags, which
            // is what made the crop frame jump around.
            // Zoom is simultaneous, not exclusive: the paint layer inside the
            // stack has a recogniser of its own, and an exclusive pinch here lost
            // every arbitration against it — which is why two fingers did nothing
            // at all while the mask brush was up.
            .simultaneousGesture(
                zoomGesture(imageRect: imageRect, stage: stageSize),
                including: imageGestureMask
            )
            // A paint layer takes panning over entirely: one finger there is a
            // stroke, so leaving this gesture attached meant either no pan at all
            // or two recognisers moving the photo twice as far.
            .simultaneousGesture(
                panGesture(imageRect: imageRect, stage: stageSize),
                including: hasPaintLayer ? .subviews : imageGestureMask
            )
            // In a paint tool a double tap is two dabs — which is what tapping a
            // brush twice should do — so it must not also toggle full-bleed. It
            // stays live in one case only: getting *out* of full-bleed, which
            // nothing else in the chrome can do.
            .onChange(of: chrome.fillZoomToken) {
                withAnimation(EditorTheme.animation) {
                    toggleFill(imageRect: imageRect, stage: stageSize)
                }
            }
            .highPriorityGesture(
                doubleTapGesture(imageRect: imageRect, stage: stageSize),
                including: hasPaintLayer && !chrome.isFullBleed
                    ? .subviews
                    : imageGestureMask
            )
            // Off in a paint tool as well: a finger resting on the photo there is
            // the start of a stroke, not a request to see the original, and a
            // press that flashed the original and then laid down a dab on release
            // was the worst of both.
            .simultaneousGesture(
                holdBeforeGesture,
                including: hasPaintLayer ? .subviews : imageGestureMask
            )
        } else if controller.isLoading {
            // The photo the user was looking at, not a black screen: a fast
            // local frame sits under the spinner until the real preview lands.
            // Dimmed and un-interactive so nobody mistakes it for something they
            // can edit yet.
            //
            // In a multi-photo run the frame is usually the photo's own
            // full-quality preview from the run's cache (FS-03.09b §2) — the
            // picture it is about to show. That one is drawn plainly, with only
            // a small pill while the tools finish opening: dimming the finished
            // picture behind a spinner on every filmstrip tap was the bug.
            let isFullQuality = controller.isPlaceholderFullQuality
            ZStack {
                if let placeholder = controller.placeholderImage {
                    Image(uiImage: placeholder)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .opacity(isFullQuality ? 1 : 0.35)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                if !isFullQuality {
                    loadingCard
                }
            }
            .frame(width: container.width, height: container.height)
            .position(x: stageSize.width / 2, y: stageSize.height / 2)
            .overlay(alignment: .topLeading) {
                if isFullQuality {
                    preparingPill
                        .padding(AppTheme.Spacing.md)
                        .transition(.opacity)
                }
            }
            .animation(EditorTheme.animation, value: controller.placeholderImage == nil)
        }
    }

    /// What the stage says while the photo opens. A download from iCloud gets
    /// its percent and a determinate bar (FS-02.06 AC-3); one stuck at 0%
    /// for 15 s says iCloud is not answering, with Close (AC-5).
    @ViewBuilder private var loadingCard: some View {
        Group {
            if controller.isDownloadStalled {
                VStack(spacing: AppTheme.Spacing.md) {
                    Label(OriginalPreparationState.stallMessage, systemImage: "exclamationmark.icloud")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                    if let onClose {
                        Button("Close", action: onClose)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: 280)
            } else if let fraction = controller.downloadFraction {
                let percent = Int((min(1, max(0, fraction)) * 100).rounded(.down))
                VStack(spacing: AppTheme.Spacing.sm) {
                    Text("Downloading from iCloud… \(percent)%")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.white)
                    ProgressView(value: min(1, max(0, fraction)))
                        .progressTint(.tool)
                        .frame(width: 200)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OriginalPreparationState.accessibilityProgress(fraction))
            } else {
                ProgressView(
                    controller.isDownloadingFromCloud
                        ? "Downloading from iCloud…"
                        : "Loading full-quality preview…"
                )
                .tint(.white)
                .foregroundStyle(.white)
            }
        }
        .padding(AppTheme.Spacing.lg)
        .background(theme.tools.glass, in: RoundedRectangle.app(AppTheme.Radius.lg))
    }

    /// The tools are still opening under a finished picture. A pill in the
    /// zoom readout's corner — which is empty until the photo is zoomed — not
    /// a card over the photo.
    private var preparingPill: some View {
        HStack(spacing: 5) {
            ProgressView()
                .controlSize(.mini)
                .tint(theme.tools.secondaryText)
            Text("PREPARING")
                .font(EditorTheme.pillLabel)
                .tracking(0.8)
                .lineLimit(1)
        }
        .fixedSize()
        .foregroundStyle(theme.tools.secondaryText)
        .padding(.horizontal, AppTheme.Spacing.sm)
        .frame(height: 28)
        .editorGlass(cornerRadius: AppTheme.Radius.lg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preparing editing tools")
    }

    @ViewBuilder
    private func overlays(imageRect: CGRect, stageRect: CGRect) -> some View {
        ZStack {
            // The histogram parks as a mini in the Dynamic Island band above the
            // photo; when the user taps it open, the floating card is overlaid on
            // this stage by `PhotoEditorScreen` (not here). Only transient, on-photo
            // affordances remain below.

            // Live zoom readout while the fingers are still on the photo, top-left
            // like Lightroom's. It replaces a permanent `1:1` pill that said
            // nothing true past 100% and had to be read at the wrong corner.
            //
            // It stays up while the photo is zoomed, because it is also the way
            // back to 100%: pinching a photo all the way out again is fiddly, and
            // in a paint tool a double tap is two dabs, so nothing else could do
            // it. Tapping while the fingers are still down would fight the pinch,
            // so the button only acts once the gesture is over.
            if isZooming || chrome.isZoomedIn {
                Button {
                    withAnimation(EditorTheme.animation) { chrome.resetZoom() }
                    pinchStartScale = 1
                    panStartOffset = .zero
                    refreshRenderResolution(imageRect: imageRect)
                } label: {
                    EditorPillLabel(
                        text: "\(EditorLayoutMetrics.zoomPercent(chrome.zoomScale))%",
                        systemImage: isZooming
                            ? nil
                            : "arrow.down.right.and.arrow.up.left",
                        isActive: isZooming
                    )
                }
                .buttonStyle(.plain)
                .disabled(isZooming)
                .position(x: stageRect.minX + 52, y: stageRect.minY + 24)
                .transition(.opacity)
                .accessibilityLabel("Zoom \(EditorLayoutMetrics.zoomPercent(chrome.zoomScale)) percent")
                .accessibilityHint("Tap to fit the photo")
            }

            if showsTransformChrome {
                EditorTransformRuler(
                    degrees: controller.recipe.crop.straightenDegrees,
                    onBegin: {
                        controller.beginContinuousChange()
                        isTurningPhoto = true
                    },
                    onChange: { controller.setStraighten($0) },
                    onEnd: {
                        isTurningPhoto = false
                        controller.endContinuousChange()
                    },
                    onSet: { controller.setStraighten($0) }
                )
                .frame(
                    width: TransformAngleMath.rulerRect(stage: stageRect.size).width,
                    height: TransformAngleMath.rulerHeight
                )
                .position(
                    x: stageRect.minX + TransformAngleMath.rulerRect(stage: stageRect.size).midX,
                    y: stageRect.minY + TransformAngleMath.rulerRect(stage: stageRect.size).midY
                )

                EditorTransformDiscs(controller: controller)
                    .position(
                        x: stageRect.minX + TransformAngleMath.discLeading + EditorTransformDiscs.width / 2,
                        y: stageRect.minY + TransformAngleMath.discTop
                            + EditorLayoutMetrics.editorFloatingCommandButtonSize / 2
                    )
            }

            // FS-27 §5 (row 29f): once per session after the free week.
            if chrome.showsUnlockPill {
                EditorPillLabel(text: UnlockCopy.editorPill, systemImage: "lock")
                    .fixedSize()
                    .position(x: imageRect.midX, y: imageRect.minY + 24)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.isStaticText)
            }

            // Fix Red Eye found nothing: said on the photo for 3s, no alert.
            if let notice = controller.redEyeNotice, controller.selectedTool == .heal {
                EditorPillLabel(text: notice.uppercased())
                    .position(x: imageRect.midX, y: imageRect.minY + 24)
                    .transition(.opacity)
            }

            if chrome.selectedGroup == .lensBlur, controller.isLensBlurAvailable, !chrome.isFullBleed {
                EditorPillLabel(text: "TAP TO FOCUS")
                    .position(x: imageRect.midX, y: imageRect.maxY - 24)
            }

            if chrome.isFullBleed {
                EditorPillLabel(text: "DOUBLE TAP TO EXIT · PINCH TO ZOOM")
                    .position(x: imageRect.midX, y: imageRect.maxY - 24)
            }

            // Mask detection (FS-03.05 §2): "Detecting…" while Vision runs on a new
            // automatic mask, then — only if it found nothing — why the mask is empty.
            if chrome.selectedGroup == .mask {
                if controller.selectedComponent?.kind == .object, controller.selectedComponent?.objectPoint == nil,
                   controller.maskDetectionNotice == nil {
                    EditorPillLabel(text: "TAP AN OBJECT IN THE PHOTO")
                        .position(x: imageRect.midX, y: imageRect.minY + 24)
                        .transition(.opacity)
                } else if controller.isDetectingSelectedMask {
                    EditorPillLabel(text: "DETECTING \(detectingNoun.uppercased())…")
                        .position(x: imageRect.midX, y: imageRect.minY + 24)
                        .transition(.opacity)
                } else if let notice = controller.maskDetectionNotice {
                    EditorPillLabel(text: notice.uppercased())
                        .position(x: imageRect.midX, y: imageRect.minY + 24)
                        .transition(.opacity)
                }
            }

            // On the phone the empty Point Color panel already says what to do, so
            // the pill only joins once there is a point (FS-03.12 §4).
            if isSamplingColor, chrome.isWideLayout || !controller.pointColors.isEmpty {
                EditorPillLabel(
                    text: "DRAG ON THE PHOTO · LIFT TO PICK",
                    systemImage: "eyedropper"
                )
                    .position(x: imageRect.midX, y: imageRect.maxY - 24)
            }
        }
    }

    private func splitCompare(original: UIImage, imageRect: CGRect) -> some View {
        let dividerX = imageRect.minX + imageRect.width * chrome.splitFraction
        return ZStack {
            Image(uiImage: original)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: imageRect.width, height: imageRect.height)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: imageRect.width * chrome.splitFraction)
                }
                .position(x: imageRect.midX, y: imageRect.midY)

            Rectangle()
                .fill(.white.opacity(0.9))
                .frame(width: 1, height: imageRect.height)
                .position(x: dividerX, y: imageRect.midY)

            Circle()
                .fill(.white)
                .frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: "arrow.left.and.right")
                        .font(EditorTheme.font(size: 12, weight: .bold))
                        .foregroundStyle(.black)
                }
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Circle())
                .position(x: dividerX, y: imageRect.midY)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            guard imageRect.width > 0 else { return }
                            let fraction = (value.location.x - imageRect.minX)
                                / imageRect.width
                            chrome.splitFraction = min(1, max(0, fraction))
                        }
                )

            EditorPillLabel(text: "BEFORE")
                .position(x: imageRect.minX + 46, y: imageRect.minY + 24)
            EditorPillLabel(text: "AFTER", isActive: true)
                .position(x: imageRect.maxX - 44, y: imageRect.minY + 24)
        }
    }

    // MARK: Gestures

    private func doubleTapGesture(imageRect: CGRect, stage: CGSize) -> some Gesture {
        TapGesture(count: 2)
            .onEnded {
                guard controller.selectedTool != .crop else { return }
                withAnimation(EditorTheme.animation) {
                    if chrome.isWideLayout {
                        toggleFill(imageRect: imageRect, stage: stage)
                    } else {
                        chrome.isFullBleed.toggle()
                    }
                }
            }
    }

    /// Fit ⇄ fill, the way a desktop editor's double click works.
    ///
    /// A landscape photo fitted into a tall canvas leaves most of the window
    /// black, and on a wide layout that is the bulk of the screen. Filling scales
    /// the picture until it covers the canvas — the overflow is cropped by the
    /// stage, not by the edit — and a second double tap puts it back. The phone
    /// keeps its full-bleed toggle here: there the canvas is nearly square
    /// already, and hiding the chrome is what buys the photo room. On a wide
    /// window the sidebar's collapse control does that job.
    private func toggleFill(imageRect: CGRect, stage: CGSize) {
        guard imageRect.width > 0, imageRect.height > 0 else { return }
        let fill = max(stage.width / imageRect.width, stage.height / imageRect.height)
        // Already filled (or the photo matches the canvas, so there is nothing to
        // fill): go back to fit.
        if chrome.zoomScale > 1.02 || fill <= 1.02 {
            chrome.zoomScale = 1
        } else {
            chrome.zoomScale = fill
        }
        chrome.zoomOffset = .zero
    }

    /// Press and hold anywhere on the photo to see the original, exactly like the
    /// `HOLD · BEFORE` pill. Sequencing a long press before a zero-distance drag
    /// is what gives a press that stays down until the finger lifts.
    private var holdBeforeGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                if case .second = value {
                    controller.showsOriginal = true
                }
            }
            .onEnded { _ in
                controller.showsOriginal = false
            }
    }

    private func zoomGesture(imageRect: CGRect, stage: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let anchor = pinchAnchor ?? CGPoint(
                    x: value.startAnchor.x * stage.width,
                    y: value.startAnchor.y * stage.height
                )
                if pinchAnchor == nil {
                    pinchAnchor = anchor
                    pinchStartScale = chrome.zoomScale
                }
                let scale = min(
                    EditorLayoutMetrics.maximumZoomScale,
                    max(1, pinchStartScale * value.magnification)
                )
                // Stepped from the *previous* frame rather than from the start of
                // the gesture, so a two-finger drag arriving between frames is not
                // undone: that gesture writes the offset too, and rebuilding it
                // from a start value would put it back every frame — which is
                // exactly what stopped the photo panning while zoomed.
                chrome.zoomOffset = EditorLayoutMetrics.anchoredZoomOffset(
                    anchor: anchor,
                    stage: stage,
                    startScale: chrome.zoomScale,
                    startOffset: chrome.zoomOffset,
                    scale: scale
                )
                chrome.zoomScale = scale
                // Pinching back out shrinks the photo, so an offset that was legal
                // a moment ago can now be pushing empty space onto the screen.
                clampPan(imageRect: imageRect, stage: stage)
                isZooming = true
            }
            .onEnded { _ in
                pinchAnchor = nil
                pinchStartScale = chrome.zoomScale
                if chrome.zoomScale <= 1.02 {
                    withAnimation(EditorTheme.animation) { chrome.resetZoom() }
                    pinchStartScale = 1
                }
                panStartOffset = chrome.zoomOffset
                // The picture is now drawn at `zoomScale` times the size it was
                // rendered for, so re-render at the resolution it is actually being
                // shown at. Nothing else in the editor asks for this: an edit
                // schedules its own render, a zoom does not change the recipe.
                refreshRenderResolution(imageRect: imageRect)
                withAnimation(EditorTheme.animation) { isZooming = false }
            }
    }

    /// Tells the controller how many pixels of photo are actually on screen, zoom
    /// included, and re-renders for it.
    private func refreshRenderResolution(imageRect: CGRect) {
        controller.setDisplaySize(
            imageRect.size,
            scale: displayScale * chrome.zoomScale
        )
        controller.scheduleRender()
    }

    /// Drags the zoomed photo around with one finger. Only attached when there is
    /// no paint layer: inside the brush tools the layer's own two-finger recogniser
    /// pans instead, because one finger there means paint.
    private func panGesture(imageRect: CGRect, stage: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                panPhoto(value.translation, imageRect: imageRect, stage: stage)
            }
            .onEnded { _ in
                panStartOffset = chrome.zoomOffset
            }
    }

    // MARK: Two-finger pan from a paint layer

    private func beginPhotoPan() {
        panStartOffset = chrome.zoomOffset
    }

    private func panPhoto(_ translation: CGSize, imageRect: CGRect, stage: CGSize) {
        guard chrome.isZoomedIn else { return }
        chrome.zoomOffset = EditorLayoutMetrics.clampedZoomOffset(
            CGSize(
                width: panStartOffset.width + translation.width,
                height: panStartOffset.height + translation.height
            ),
            imageSize: imageRect.size,
            zoomScale: chrome.zoomScale,
            stage: stage
        )
    }

    private func endPhotoPan() {
        panStartOffset = chrome.zoomOffset
    }

    /// Pulls the photo back until it covers at least half the stage on both axes.
    /// Without this the picture could be flung until a sliver was left at the edge,
    /// with nothing under the finger to drag it back with.
    private func clampPan(imageRect: CGRect, stage: CGSize) {
        chrome.zoomOffset = EditorLayoutMetrics.clampedZoomOffset(
            chrome.zoomOffset,
            imageSize: imageRect.size,
            zoomScale: chrome.zoomScale,
            stage: stage
        )
    }

    /// Coordinate space name for the un-zoomed content stack — what the paint
    /// gesture reads and what the brush cursor positions in.
    static let stageSpace = "editorStage"

    private func paintMask(_ touch: EditorPaintTouchLayer.Touch, in imageRect: CGRect) {
        guard let point = normalized(touch.location, in: imageRect)
        else { return }
        switch controller.selectedComponent?.kind {
        case .brush:
            brushLocation = touch.location
            if isDrawing {
                controller.continueBrushStroke(at: point, pressure: touch.pressure)
            } else {
                isDrawing = true
                controller.beginBrushStroke(
                    at: point,
                    pressure: touch.pressure,
                    zoomScale: chrome.zoomScale
                )
            }
        case .linearGradient, .radialGradient:
            // Either way, nothing happens until the finger has clearly
            // dragged. Without the gate a plain tap edited the gradient —
            // a radial collapsed to its minimum ellipse — when all the
            // tap meant was "show me the mask".
            guard gradientStart != nil || gradientMoveLocation != nil
                || hypot(touch.translation.width, touch.translation.height)
                    >= EditorLayoutMetrics.gestureArbitrationDistance
            else { return }
            if controller.selectedComponentAwaitsPlacement {
                // First drag after adding the mask: draw the shape out.
                if gradientStart == nil {
                    gradientStart = normalized(
                        touch.startLocation,
                        in: imageRect
                    ) ?? point
                    controller.beginContinuousChange()
                    controller.beginMaskShaping()
                }
                controller.setGradient(start: gradientStart ?? point, end: point)
            } else if let previous = gradientMoveLocation {
                // Placed already: a drag anywhere on the photo moves the
                // whole shape, Snapseed control-point style. Re-dragging
                // from scratch destroyed the gradient the user was trying
                // to adjust — the single biggest "I can't refine this".
                gradientMoveLocation = touch.location
                controller.moveSelectedComponent(
                    dx: (touch.location.x - previous.x) / imageRect.width,
                    dy: (touch.location.y - previous.y) / imageRect.height
                )
            } else {
                gradientMoveLocation = touch.location
                controller.beginContinuousChange()
                controller.beginMaskShaping()
            }
        default:
            break
        }
    }

    private func endMaskPaint(_ touch: EditorPaintTouchLayer.Touch, in imageRect: CGRect) {
        defer { resetMaskPaintState() }
        guard let point = normalized(touch.location, in: imageRect)
        else { return }
        switch controller.selectedComponent?.kind {
        case .brush:
            controller.endBrushStroke()
        case .linearGradient, .radialGradient:
            if gradientStart == nil, gradientMoveLocation == nil {
                // The finger never travelled: a tap on the mask, answered
                // by lighting the shape (and its guides) back up.
                controller.revealMaskShape()
            } else {
                controller.endContinuousChange()
                controller.endMaskShaping()
            }
        case .object, .colorRange:
            controller.setAutomaticMaskPoint(point)
        default:
            // Sky and luminance masks have no on-image geometry to edit;
            // a tap still answers with "where is the mask".
            controller.revealMaskShape()
        }
    }

    /// A second finger arrived, so the touch was a pinch. A brush stroke rolls
    /// all the way back — a dab of paint is not what "zoom in" asks for — while a
    /// gradient that was already being dragged just settles where it is, since
    /// moving a shape is reversible by eye and by one undo.
    /// A lift that barely moved is a tap — a round spot, as before strokes;
    /// anything longer is a stroke, its width fixed on screen, so zooming in
    /// paints a thinner line on the photo (FS-03.05b §2).
    private func endHealStroke(_ touch: EditorPaintTouchLayer.Touch, in imageRect: CGRect) {
        defer { healStroke = [] }
        guard imageRect.width > 0, imageRect.height > 0 else { return }
        func normalized(_ p: CGPoint) -> NormalizedPoint {
            NormalizedPoint(
                x: min(1, max(0, (p.x - imageRect.minX) / imageRect.width)),
                y: min(1, max(0, (p.y - imageRect.minY) / imageRect.height))
            )
        }
        if controller.isRedEyeMode {
            controller.addRedEye(at: normalized(touch.startLocation))
            return
        }
        let points = healStroke.isEmpty ? [touch.startLocation, touch.location] : healStroke + [touch.location]
        let travelled = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        if travelled < EditorLayoutMetrics.gestureArbitrationDistance {
            controller.addHealingSpot(at: normalized(touch.startLocation))
        } else {
            controller.addHealingStroke(
                through: points.map(normalized),
                radius: controller.healingRadius / Double(max(1, chrome.zoomScale))
            )
        }
    }

    private func cancelMaskPaint() {
        defer { resetMaskPaintState() }
        if isDrawing {
            controller.cancelBrushStroke()
        } else if gradientStart != nil || gradientMoveLocation != nil {
            controller.endContinuousChange()
            controller.endMaskShaping()
        }
    }

    private func resetMaskPaintState() {
        isDrawing = false
        gradientStart = nil
        gradientMoveLocation = nil
        brushLocation = nil
    }

    /// Touch-down shows the loupe, dragging refines the spot, lifting commits
    /// the sample and disarms the eyedropper. The spot is pinned to the photo, so
    /// a finger that wanders onto the letterbox picks the nearest pixel — the one
    /// the loupe was showing all along — rather than nothing at all.
    private func eyedropperGesture(in imageRect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.stageSpace))
            .onChanged { value in
                sampleLocation = value.location
            }
            .onEnded { value in
                defer { sampleLocation = nil }
                let anchor = clamped(value.location, in: imageRect)
                guard let point = pinnedNormalized(anchor, in: imageRect) else { return }
                if let sampler = chrome.markupColorSampler {
                    // The Markup palette's eyedropper: the photo's colour, into the layer.
                    if let picked = controller.sampledOverlayColor(at: point) { sampler(picked) }
                    chrome.markupColorSampler = nil
                } else {
                    controller.addPointColor(sampledAt: point)
                    withAnimation(EditorTheme.animation) {
                        chrome.isEyedropperActive = false
                    }
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
    }

    // MARK: Geometry

    /// Laid out from the controller's *stable* aspect rather than the preview
    /// bitmap: re-rendering the same recipe at a different resolution must not move
    /// the photo, or every guide and stroke on top of it shifts with it.
    /// The Transform ruler and the Rotate 90° / Flip discs: the phone's
    /// Transform, on the photo (FS-03.17 §5 D11). The wide layouts keep their
    /// sidebar rows until FS-21 / the Duo boards move them.
    private var showsTransformChrome: Bool {
        controller.selectedTool == .crop && !chrome.isWideLayout && !chrome.isFullBleed
    }

    /// Cropping: the turned photo's bounding box, which is what the preview
    /// renders while the Crop tool is up and what `crop.rect` is normalized in.
    private func cropImageRect(stage: CGSize, inset: CGFloat) -> CGRect {
        let aspect = controller.cropImageAspect
        let photo = TransformAngleMath.photoRect(
            stage: stage,
            inset: inset,
            imageAspect: aspect,
            discSize: showsTransformChrome ? EditorLayoutMetrics.editorFloatingCommandButtonSize : nil,
            showsRuler: showsTransformChrome
        )
        return TransformAngleMath.turnedPhotoRect(
            photoRect: photo,
            imageAspect: aspect,
            degrees: controller.recipe.crop.straightenDegrees
        )
    }

    private func imageRect(in container: CGSize) -> CGRect {
        guard controller.previewImage != nil else {
            return CGRect(origin: .zero, size: container)
        }
        return EditorLayoutMetrics.fittedRect(
            aspectRatio: controller.previewAspectRatio,
            in: container
        )
    }

    /// Keeps the brush ring on the photo. A drag that started on the picture keeps
    /// arriving once the finger wanders onto the letterbox, and points out there
    /// are dropped — so a ring floating over the black would promise a stroke that
    /// never lands.
    private func clamped(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(rect.maxX, max(rect.minX, point.x)),
            y: min(rect.maxY, max(rect.minY, point.y))
        )
    }

    private func normalized(_ point: CGPoint, in rect: CGRect) -> NormalizedPoint? {
        guard rect.contains(point), rect.width > 0, rect.height > 0 else { return nil }
        return NormalizedPoint(
            x: min(1, max(0, (point.x - rect.minX) / rect.width)),
            y: min(1, max(0, (point.y - rect.minY) / rect.height))
        )
    }

    /// Same conversion, minus the "must be on the photo" guard: a point already
    /// clamped to the image rect lands exactly on its edge, which `contains`
    /// rejects on the trailing side.
    private func pinnedNormalized(_ point: CGPoint, in rect: CGRect) -> NormalizedPoint? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        return NormalizedPoint(
            x: min(1, max(0, (point.x - rect.minX) / rect.width)),
            y: min(1, max(0, (point.y - rect.minY) / rect.height))
        )
    }
}

/// Magnifying glass over the eyedropper finger: the photo blown up around the
/// crosshair with one cell per photo pixel, the cell being read outlined in the
/// middle, and the color's hex under it. A plain swatch said *what* was under
/// the finger but not *where* to move it — the fingertip covers the pixels, so
/// aiming at one of them needs the pixels drawn somewhere the finger is not.
///
/// Held above the fingertip and free to leave the photo with it: the glass is
/// chrome floating over the stage, so at the picture's edges it hangs over the
/// letterbox instead of being shoved back inside — pinning it to the photo
/// dragged the glass out from under the hand exactly where aiming is hardest.
private struct EditorColorLoupe: View {
    @Environment(\.theme) private var theme
    /// The fingertip, unpinned — where the glass and the crosshair go.
    let point: CGPoint
    /// The same touch pinned to the photo — which pixel is being read. The two
    /// part company only once the finger has wandered past the edge, where the
    /// glass keeps showing the nearest column of real pixels.
    let anchor: CGPoint
    let readout: (color: Color, hex: String)?
    let image: UIImage
    let imageRect: CGRect
    /// The loupe lives inside the zoomed stack, so every length it draws is
    /// multiplied by the zoom on screen. All of them divide by it here: the glass
    /// is chrome, and chrome stays the same size under the finger at 100% and at
    /// 800% alike. Only the photo inside the glass magnifies.
    var zoomScale: CGFloat = 1

    private static let diameter: CGFloat = 84
    /// Photo pixels across the glass. 10 over 84pt is 8.4pt a pixel: still an
    /// easy cell to aim at, and the glass covers a quarter less of the photo.
    private static let pixelsAcross: CGFloat = 10
    private static let hexHeight: CGFloat = 18
    private static let hexSpacing: CGFloat = 5

    var body: some View {
        let scale = max(1, zoomScale)
        ZStack {
            glass
                .scaleEffect(1 / scale)
                .position(center(scale: scale))

            // Crosshair at the exact pixel being read, left uncovered by the
            // glass so the finger has something to aim with.
            Group {
                Rectangle().frame(width: 11 / scale, height: 1 / scale)
                Rectangle().frame(width: 1 / scale, height: 11 / scale)
            }
            .foregroundStyle(.white.opacity(0.9))
            .shadow(color: .black.opacity(0.6), radius: 1 / scale)
            .position(point)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Full height of the glass plus its hex label — the lift above the fingertip
    /// is measured from it.
    private static var height: CGFloat {
        diameter + hexSpacing + hexHeight
    }

    /// Straight above the finger, nothing clamped: the glass goes where the hand
    /// goes, off the edge of the picture included.
    private func center(scale: CGFloat) -> CGPoint {
        CGPoint(
            x: point.x,
            y: point.y - (Self.height / 2 + 30) / scale
        )
    }

    private var glass: some View {
        VStack(spacing: Self.hexSpacing) {
            ZStack {
                magnifiedPhoto
                pixelGrid
                sampledCell
            }
            .frame(width: Self.diameter, height: Self.diameter)
            .background(.black)
            .clipShape(Circle())
            // The rim carries the sampled color, so the answer is readable
            // without looking away from the pixels.
            .overlay {
                Circle().strokeBorder(readout?.color ?? DataColors.unreadSample, lineWidth: 3)
            }
            .overlay {
                Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 5, y: 2)

            Text(readout?.hex ?? "—")
                .font(EditorTheme.font(size: 10, weight: .semibold).monospaced())
                .foregroundStyle(.white)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .frame(height: Self.hexHeight)
                .background(theme.overlayPill, in: Capsule())
        }
    }

    /// Layout points one photo pixel occupies on the un-zoomed stage, and the
    /// magnification that turns it into one cell of the glass.
    private var pixelSize: CGFloat {
        guard let cgImage = image.cgImage, cgImage.width > 0, imageRect.width > 0 else {
            return 1
        }
        return imageRect.width / CGFloat(cgImage.width)
    }

    private var cell: CGFloat { Self.diameter / Self.pixelsAcross }

    private var magnification: CGFloat { cell / pixelSize }

    /// The photo, scaled about the *centre of the pixel* under the finger rather
    /// than about the finger itself: the cell being read then sits square in the
    /// middle of the glass instead of straddling the crosshair.
    private var magnifiedPhoto: some View {
        let centre = CGPoint(
            x: imageRect.minX + (floor((anchor.x - imageRect.minX) / pixelSize) + 0.5) * pixelSize,
            y: imageRect.minY + (floor((anchor.y - imageRect.minY) / pixelSize) + 0.5) * pixelSize
        )
        return Image(uiImage: image)
            .resizable()
            // Nearest-neighbour: a pixel loupe that smooths its pixels is a
            // blur, and the cell under the crosshair has to be one flat colour.
            .interpolation(.none)
            .frame(
                width: imageRect.width * magnification,
                height: imageRect.height * magnification
            )
            .offset(
                x: (imageRect.midX - centre.x) * magnification,
                y: (imageRect.midY - centre.y) * magnification
            )
    }

    private var pixelGrid: some View {
        Canvas { context, size in
            let cellSize = cell
            guard cellSize >= 4 else { return }
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let steps = Int(ceil(size.width / cellSize / 2)) + 1
            var path = Path()
            for step in -steps...steps {
                let x = middle.x + (CGFloat(step) + 0.5) * cellSize
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                let y = middle.y + (CGFloat(step) + 0.5) * cellSize
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.16)), lineWidth: 0.5)
        }
        .frame(width: Self.diameter, height: Self.diameter)
    }

    /// The one cell the sample comes from — black under white so it reads on a
    /// pale pixel as well as a dark one.
    private var sampledCell: some View {
        ZStack {
            Rectangle().strokeBorder(.black.opacity(0.7), lineWidth: 3)
            Rectangle().strokeBorder(.white, lineWidth: 1.5)
        }
        .frame(width: cell, height: cell)
    }
}

/// Crop frame, dimming and grids (FS-03.17 §5 D11): a white 1.5pt frame with
/// a shadow, L corners and edge ticks; the rule-of-thirds grid while the
/// frame is dragged and a fine 8×8 grid while the photo turns, nothing at
/// rest. The three ways Photos lets you reframe — drag a corner, drag an
/// edge, drag inside to move — plus two fingers turning the photo, the same
/// angle the ruler sets. A corner keeps its opposite corner as a fixed anchor
/// for the whole drag.
struct EditorCropOverlay: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: PhotoEditorController
    let imageRect: CGRect
    /// The photo is turning (ruler or fingers): the 8×8 grid shows.
    @Binding var isTurning: Bool
    @State private var activeCorner: EditorCropCorner?
    @State private var fixedAnchor: NormalizedPoint?
    @State private var activeEdge: CropEdge?
    @State private var isMovingFrame = false
    @State private var moveOrigin = CGPoint.zero
    /// The angle a two-finger turn started from, while one is under way.
    @State private var turnStart: Double?
    @State private var isTurnSnapped = false
    /// Gestures holding the controller's continuous change open: a turn can
    /// start while a finger is already moving the frame, and the history step
    /// must close only when the last of them lifts.
    @State private var openGestures: Set<String> = []

    /// Corner squares, edge strips and the move area's inset (DESIGN.md 44pt).
    private let touch = AppTheme.Size.minTouch

    private var isFraming: Bool {
        activeCorner != nil || activeEdge != nil || isMovingFrame
    }

    var body: some View {
        let cropRect = displayRect
        ZStack {
            Path { path in
                path.addRect(imageRect)
                path.addRect(cropRect)
            }
            .fill(theme.tools.cropDim, style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // Two fingers anywhere on the photo turn it, outside the frame
            // too; inside, the move area carries the same gesture.
            Color.clear
                .contentShape(Rectangle())
                .frame(width: imageRect.width, height: imageRect.height)
                .position(x: imageRect.midX, y: imageRect.midY)
                .gesture(turnGesture)
                .accessibilityHidden(true)

            if isTurning || turnStart != nil {
                grid(cropRect, divisions: Self.turningGridDivisions)
            } else if isFraming {
                grid(cropRect, divisions: 3)
            }

            // Inside the frame: pan it around. Sits below the handles so the
            // edges and corners keep priority where they overlap.
            Color.clear
                .contentShape(Rectangle())
                .frame(width: max(0, cropRect.width - touch), height: max(0, cropRect.height - touch))
                .position(x: cropRect.midX, y: cropRect.midY)
                .gesture(moveGesture)
                .simultaneousGesture(turnGesture)
                .accessibilityHidden(true)

            frameMarks(cropRect)

            ForEach(CropEdge.allCases) { edge in
                edgeHandle(edge, in: cropRect)
            }

            ForEach(EditorCropCorner.allCases) { corner in
                Color.clear
                    .frame(width: touch, height: touch)
                    .contentShape(Rectangle())
                    .position(corner.point(in: cropRect))
                    .gesture(handleGesture(corner: corner))
                    // Drag-only: VoiceOver gets the ratio chips and the
                    // Angle ruler instead of a handle it cannot move.
                    .accessibilityHidden(true)
            }
        }
        .coordinateSpace(name: "cropCanvas")
    }

    static let turningGridDivisions = 8
    /// The frame line and its shadow (the layer frame's tokens, D12).
    private static let lineWidth = OverlayHandleMath.frameLineWidth
    /// L corner arm and edge tick: 20 long, 3 thick (board PH07).
    private static let markLength = TransformAngleMath.cropMarkLength
    private static let markThickness = TransformAngleMath.cropMarkThickness

    /// The frame, its L corners just outside it and a tick centred on each
    /// side — one shape, one shadow. Accessibility reads the whole frame.
    private func frameMarks(_ frame: CGRect) -> some View {
        let length = Self.markLength
        let thick = Self.markThickness
        // Drawn in the frame's own space so the element VoiceOver and the
        // UI driver see is the frame itself; the marks reach 3pt past it.
        let rect = CGRect(origin: .zero, size: frame.size)
        return ZStack {
            Rectangle()
                .strokeBorder(.white, lineWidth: Self.lineWidth)
            Path { path in
                for corner in EditorCropCorner.allCases {
                    let point = corner.point(in: rect)
                    let outerX = point.x + (corner.movesRight ? thick : -thick)
                    let outerY = point.y + (corner.movesDown ? thick : -thick)
                    let barX = corner.movesRight ? outerX - length : outerX
                    let barY = corner.movesDown ? outerY - thick : outerY
                    path.addRect(CGRect(x: barX, y: barY, width: length, height: thick))
                    let postX = corner.movesRight ? outerX - thick : outerX
                    let postY = corner.movesDown ? outerY - length : outerY
                    path.addRect(CGRect(x: postX, y: postY, width: thick, height: length))
                }
                path.addRect(CGRect(x: rect.midX - length / 2, y: rect.minY - thick / 2, width: length, height: thick))
                path.addRect(CGRect(x: rect.midX - length / 2, y: rect.maxY - thick / 2, width: length, height: thick))
                path.addRect(CGRect(x: rect.minX - thick / 2, y: rect.midY - length / 2, width: thick, height: length))
                path.addRect(CGRect(x: rect.maxX - thick / 2, y: rect.midY - length / 2, width: thick, height: length))
            }
            .fill(.white)
        }
        .frame(width: frame.width, height: frame.height)
        .compositingGroup()
        .shadow(
            color: .black.opacity(OverlayHandleMath.shadowOpacity),
            radius: OverlayHandleMath.frameShadowRadius
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // The element VoiceOver and the UI driver read is the frame itself:
        // the marks and the shadow reach past it and would widen it.
        .overlay {
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Crop frame")
                .accessibilityHint("Drag a corner or an edge to crop, drag inside to move it, turn with two fingers to straighten. With VoiceOver, use the ratios in the panel and the Angle ruler.")
        }
        .position(x: frame.midX, y: frame.midY)
    }

    /// A 44pt touch strip along the middle of each side; the tick is drawn
    /// by `frameMarks`.
    private func edgeHandle(_ edge: CropEdge, in rect: CGRect) -> some View {
        let fraction = TransformAngleMath.cropEdgeTouchFraction
        let length: CGFloat = edge.isHorizontal ? max(touch, rect.height * fraction) : max(touch, rect.width * fraction)
        return Color.clear
            .frame(
                width: edge.isHorizontal ? touch : min(length, max(touch, rect.width - touch)),
                height: edge.isHorizontal ? min(length, max(touch, rect.height - touch)) : touch
            )
            .contentShape(Rectangle())
            .position(position(of: edge, in: rect))
            .gesture(edgeGesture(edge))
            .accessibilityHidden(true)
    }

    private func position(of edge: CropEdge, in rect: CGRect) -> CGPoint {
        switch edge {
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .top: CGPoint(x: rect.midX, y: rect.minY)
        case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
        }
    }

    private func open(_ gesture: String) {
        if openGestures.isEmpty { controller.beginContinuousChange() }
        openGestures.insert(gesture)
    }

    private func close(_ gesture: String) {
        guard openGestures.remove(gesture) != nil else { return }
        if openGestures.isEmpty { controller.endContinuousChange() }
    }

    private func edgeGesture(_ edge: CropEdge) -> some Gesture {
        DragGesture(coordinateSpace: .named("cropCanvas"))
            .onChanged { value in
                guard turnStart == nil else { return }
                if activeEdge != edge {
                    activeEdge = edge
                    open("edge")
                }
                guard imageRect.width > 0, imageRect.height > 0 else { return }
                let position: Double = edge.isHorizontal
                    ? (value.location.x - imageRect.minX) / imageRect.width
                    : (value.location.y - imageRect.minY) / imageRect.height
                controller.setCropEdge(edge, position: min(1, max(0, position)))
            }
            .onEnded { _ in
                activeEdge = nil
                close("edge")
            }
    }

    private var moveGesture: some Gesture {
        DragGesture(coordinateSpace: .named("cropCanvas"))
            .onChanged { value in
                if !isMovingFrame {
                    isMovingFrame = true
                    moveOrigin = value.location
                    open("move")
                }
                // A second finger turned this into a turn: the frame holds.
                guard turnStart == nil, imageRect.width > 0, imageRect.height > 0 else {
                    moveOrigin = value.location
                    return
                }
                controller.moveCropRect(
                    dx: (value.location.x - moveOrigin.x) / imageRect.width,
                    dy: (value.location.y - moveOrigin.y) / imageRect.height
                )
                moveOrigin = value.location
            }
            .onEnded { _ in
                isMovingFrame = false
                close("move")
            }
    }

    /// Two fingers turn the photo (AC-11): the same angle, snap and haptic as
    /// the ruler, one history step for the whole turn.
    private var turnGesture: some Gesture {
        RotateGesture(minimumAngleDelta: .degrees(TransformAngleMath.turnMinimumDegrees))
            .onChanged { value in
                if turnStart == nil {
                    isTurning = true
                    turnStart = controller.recipe.crop.straightenDegrees
                    isTurnSnapped = controller.recipe.crop.straightenDegrees == 0
                    open("turn")
                }
                guard let turnStart else { return }
                let result = TransformAngleMath.angle(start: turnStart, fingersTurnedClockwise: value.rotation.degrees)
                if result.isSnapped, !isTurnSnapped {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                isTurnSnapped = result.isSnapped
                if result.degrees != controller.recipe.crop.straightenDegrees {
                    controller.setStraighten(result.degrees)
                }
            }
            .onEnded { _ in
                turnStart = nil
                isTurning = false
                close("turn")
            }
    }

    private var displayRect: CGRect {
        let rect = controller.recipe.crop.rect
        return CGRect(
            x: imageRect.minX + imageRect.width * rect.x,
            y: imageRect.minY + imageRect.height * rect.y,
            width: imageRect.width * rect.width,
            height: imageRect.height * rect.height
        )
    }

    /// `divisions` − 1 lines each way, 1pt white at 28% (board PH07).
    private func grid(_ rect: CGRect, divisions: Int) -> some View {
        Path { path in
            for index in 1..<divisions {
                let fraction = CGFloat(index) / CGFloat(divisions)
                path.move(to: CGPoint(x: rect.minX + rect.width * fraction, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * fraction, y: rect.maxY))
                path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * fraction))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * fraction))
            }
        }
        .stroke(theme.tools.cropGridLine, lineWidth: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func handleGesture(corner: EditorCropCorner) -> some Gesture {
        DragGesture(coordinateSpace: .named("cropCanvas"))
            .onChanged { value in
                guard turnStart == nil else { return }
                if activeCorner != corner {
                    activeCorner = corner
                    let anchorPoint = corner.opposite.point(
                        in: controller.recipe.crop.rect.cgRect
                    )
                    fixedAnchor = NormalizedPoint(x: anchorPoint.x, y: anchorPoint.y)
                    open("corner")
                }
                guard let fixedAnchor else { return }
                let point = NormalizedPoint(
                    x: min(1, max(0, (value.location.x - imageRect.minX) / imageRect.width)),
                    y: min(1, max(0, (value.location.y - imageRect.minY) / imageRect.height))
                )
                controller.setCropCorner(
                    point,
                    fixedAnchor: fixedAnchor,
                    movesRight: corner.movesRight,
                    movesDown: corner.movesDown
                )
            }
            .onEnded { _ in
                activeCorner = nil
                fixedAnchor = nil
                close("corner")
            }
    }
}

enum EditorCropCorner: String, CaseIterable, Identifiable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }
    var movesRight: Bool { self == .topRight || self == .bottomRight }
    var movesDown: Bool { self == .bottomLeft || self == .bottomRight }

    var opposite: EditorCropCorner {
        switch self {
        case .topLeft: .bottomRight
        case .topRight: .bottomLeft
        case .bottomLeft: .topRight
        case .bottomRight: .topLeft
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }
}

/// Upright Guided on the photo (FS-03.15b §4): the guides drawn so far, with
/// their two end handles (18pt, 44pt to grab — the crop frame's sizes), and
/// the gesture that draws a new one or moves an end. Guides live on the
/// photo; the controller maps them to where the correction shows them.
private struct EditorUprightGuideLayer: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: PhotoEditorController
    let imageRect: CGRect
    let image: UIImage
    let zoomScale: CGFloat

    private enum Drag: Equatable {
        case end(index: Int, isEnd: Bool)
        case new(start: CGPoint)
    }

    @State private var drag: Drag?
    @State private var location: CGPoint?

    private static let handleDiameter: CGFloat = 18
    private static let grabRadius: CGFloat = 22
    private static let minimumLength: CGFloat = 24

    var body: some View {
        let scale = max(1, zoomScale)
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .frame(width: imageRect.width, height: imageRect.height)
                .position(x: imageRect.midX, y: imageRect.midY)
                .gesture(gesture(scale: scale))

            Canvas { context, _ in
                for guide in controller.recipe.upright.guides {
                    var path = Path()
                    path.move(to: stagePoint(guide.start))
                    path.addLine(to: stagePoint(guide.end))
                    context.stroke(path, with: .color(.black.opacity(0.5)), lineWidth: 3 / scale)
                    // design-lint: allow accent-stroke — upright guides drawn on the photo
                    context.stroke(path, with: .color(theme.accent), lineWidth: 1.5 / scale)
                }
                if case let .new(start) = drag, let location {
                    var path = Path()
                    path.move(to: start)
                    path.addLine(to: location)
                    context.stroke(path, with: .color(theme.accent), style: StrokeStyle(lineWidth: 1.5 / scale, dash: [6 / scale, 4 / scale]))
                }
            }
            .allowsHitTesting(false)

            ForEach(Array(controller.recipe.upright.guides.enumerated()), id: \.offset) { _, guide in
                ForEach([guide.start, guide.end], id: \.self) { point in
                    Circle()
                        .fill(.white)
                        .frame(width: Self.handleDiameter / scale, height: Self.handleDiameter / scale)
                        .overlay(Circle().stroke(.black.opacity(0.35), lineWidth: 1 / scale))
                        .shadow(color: .black.opacity(0.5), radius: 2 / scale)
                        .position(stagePoint(point))
                        .allowsHitTesting(false)
                }
            }

            if case .end = drag, let location {
                EditorColorLoupe(
                    point: location,
                    anchor: CGPoint(
                        x: min(max(location.x, imageRect.minX), imageRect.maxX),
                        y: min(max(location.y, imageRect.minY), imageRect.maxY)
                    ),
                    readout: nil,
                    image: image,
                    imageRect: imageRect,
                    zoomScale: zoomScale
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Upright guides")
        .accessibilityValue("\(controller.recipe.upright.guides.count) of \(PhotoUprightRecipe.maximumGuides) drawn")
    }

    private func stagePoint(_ photo: NormalizedPoint) -> CGPoint {
        let shown = controller.uprightDisplayPoint(for: photo)
        return CGPoint(
            x: imageRect.minX + CGFloat(shown.x) * imageRect.width,
            y: imageRect.minY + CGFloat(shown.y) * imageRect.height
        )
    }

    private func photoPoint(_ stage: CGPoint) -> NormalizedPoint {
        let clampedX = min(max(stage.x, imageRect.minX), imageRect.maxX)
        let clampedY = min(max(stage.y, imageRect.minY), imageRect.maxY)
        return controller.uprightPhotoPoint(forDisplay: NormalizedPoint(
            x: Double((clampedX - imageRect.minX) / imageRect.width),
            y: Double((clampedY - imageRect.minY) / imageRect.height)
        ))
    }

    private func gesture(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(EditorImageStage.stageSpace))
            .onChanged { value in
                if drag == nil {
                    drag = hit(value.startLocation, scale: scale) ?? .new(start: value.startLocation)
                    if case .end = drag { controller.beginContinuousChange() }
                }
                location = value.location
                if case let .end(index, isEnd) = drag {
                    controller.moveUprightGuide(at: index, end: isEnd, to: photoPoint(value.location))
                }
            }
            .onEnded { value in
                defer {
                    drag = nil
                    location = nil
                }
                switch drag {
                case .end:
                    controller.endContinuousChange()
                case let .new(start):
                    guard hypot(value.location.x - start.x, value.location.y - start.y) * scale >= Self.minimumLength
                    else { return }
                    if controller.addUprightGuide(from: photoPoint(start), to: photoPoint(value.location)) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                case nil:
                    break
                }
            }
    }

    /// The nearest end handle within grabbing distance of `point`.
    private func hit(_ point: CGPoint, scale: CGFloat) -> Drag? {
        var best: (Drag, CGFloat)?
        for (index, guide) in controller.recipe.upright.guides.enumerated() {
            for (isEnd, end) in [(false, guide.start), (true, guide.end)] {
                let p = stagePoint(end)
                let distance = hypot(p.x - point.x, p.y - point.y) * scale
                if distance <= Self.grabRadius, distance < (best?.1 ?? .infinity) {
                    best = (.end(index: index, isEnd: isEnd), distance)
                }
            }
        }
        return best?.0
    }
}
