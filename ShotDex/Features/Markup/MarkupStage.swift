import ShotDexKit
import SwiftUI

/// The photo and the layers on it (FS-05.03). With a layer in hand the
/// touches are the layer's; with its box hidden, or none, they zoom and pan.
struct MarkupStage: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var displayScale
    let model: MarkupModel
    let chrome: MarkupChrome
    /// A quick picture until the photo is open.
    let placeholder: UIImage?
    /// What the bars and panels cover: the photo is fitted between them.
    let insets: EdgeInsets
    var isAddingImage = false

    @State private var images: [UUID: CGImage] = [:]
    @State private var snappedAxes: Set<String> = []
    @State private var samplePoint: CGPoint?
    /// The strokes the canvas last handed over: they need no loading back.
    @State private var drawnData: Data?
    @State private var pinch: (scale: CGFloat, anchor: CGPoint)?
    @State private var panStart: CGSize?

    private static let space = "markupStage"

    var body: some View {
        GeometryReader { proxy in
            let stage = proxy.size
            let rect = photoRect(in: stage)
            ZStack {
                Color.clear.contentShape(Rectangle())
                photo(rect)
                if model.preview != nil { layers(rect) }
            }
            .coordinateSpace(name: Self.space)
            .scaleEffect(chrome.zoomScale)
            .offset(chrome.zoomOffset)
            .simultaneousGesture(zoom(rect, stage), including: zoomsPhoto ? .all : .subviews)
            .simultaneousGesture(pan(rect, stage), including: zoomsPhoto && chrome.zoomScale > 1 ? .all : .subviews)
            .simultaneousGesture(TapGesture(count: 2).onEnded { toggleFill(rect, stage) }, including: zoomsPhoto ? .all : .subviews)
            .clipped()
            .overlay { status }
            .onChange(of: rect.size, initial: true) { _, size in
                model.setDisplaySize(size, scale: displayScale * chrome.zoomScale)
                chrome.pen.reconcile(to: size)
                chrome.zoomOffset = clamped(chrome.zoomOffset, rect, stage)
            }
            .onChange(of: model.selectedLayerID, initial: true) { loadStrokes(rect.size, force: true) }
            .onChange(of: model.selectedLayer?.drawing?.data) { loadStrokes(rect.size, force: false) }
        }
        .accessibilityElement(children: .contain)
        .task(id: model.recipe.overlays.compactMap(\.imageID)) { await loadImages() }
    }

    private var zoomsPhoto: Bool {
        chrome.markupColorSampler == nil && !model.isDrawing && (model.selectedLayer == nil || model.isSelectionBoxHidden)
    }

    // MARK: Photo

    private func photoRect(in stage: CGSize) -> CGRect {
        let room = CGRect(origin: .zero, size: stage).inset(by: UIEdgeInsets(
            top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing
        ))
        let size = model.origin.pixelSize
        let aspect = model.aspect ?? (size.height > 0 ? Double(size.width) / Double(size.height) : 1.5)
        guard room.width > 0, room.height > 0, aspect > 0 else { return .zero }
        let width = min(room.width, room.height * aspect)
        let fitted = CGSize(width: width, height: width / aspect)
        return CGRect(x: room.midX - fitted.width / 2, y: room.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }

    @ViewBuilder
    private func photo(_ rect: CGRect) -> some View {
        Group {
            if let preview = model.preview {
                Image(decorative: preview, scale: 1).resizable()
            } else if let placeholder {
                Image(uiImage: placeholder).resizable().aspectRatio(contentMode: .fill).opacity(EditorTheme.rowDisabled)
            } else {
                Color.clear
            }
        }
        .frame(width: rect.width, height: rect.height)
        .clipped()
        .accessibilityElement()
        .accessibilityLabel(Text("Photo", comment: "Markup, VoiceOver: the photo being marked up"))
        .accessibilityAddTraits(.isImage)
        .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder
    private var status: some View {
        if model.isLoading || isAddingImage {
            VStack(spacing: AppTheme.Spacing.sm) {
                ProgressView().progressTint(.tool)
                if isAddingImage {
                    Text("Adding image…", comment: "Markup: a picture is being put on the photo")
                } else if let fraction = model.downloadFraction, fraction < 1 {
                    Text("Downloading original… \(Int((fraction * 100).rounded()))%", comment: "Markup: the photo is coming from iCloud")
                }
            }
            .font(EditorTheme.font(.footnote, weight: .medium))
            .foregroundStyle(.white)
            .padding(AppTheme.Spacing.lg)
            .editorGlass(RoundedRectangle.app(AppTheme.Radius.md))
            .accessibilityElement(children: .combine)
        } else if chrome.zoomScale > 1.02 {
            EditorPillLabel(text: "\(Int((chrome.zoomScale * 100).rounded()))%")
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, insets.top + AppTheme.Spacing.sm)
                .allowsHitTesting(false)
        }
    }

    // MARK: Layers

    @ViewBuilder
    private func layers(_ rect: CGRect) -> some View {
        if model.selectedLayerID != nil {
            if !model.isDrawing {
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .onTapGesture { model.isSelectionBoxHidden = true }
                    .accessibilityHidden(true)
            }
            EditorOverlayProxyLayer(controller: model, imageRect: rect, images: images, selectedID: model.selectedLayerID)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        if let selected = model.selectedLayer, selected.kind == .drawing {
            EditorDrawingCanvas(session: chrome.pen, clearSignal: chrome.pen.clearToken, usesSystemToolPicker: false)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .opacity(selected.isVisible ? selected.opacity : 0)
                .allowsHitTesting(selected.isVisible && chrome.markupColorSampler == nil)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: model.displayName(of: selected)))
                .accessibilityAddTraits([.isImage, .allowsDirectInteraction])
        } else {
            if let selected = model.selectedLayer, !model.isSelectionBoxHidden {
                EditorOverlayPinchLayer(controller: model, overlay: selected, imageRect: rect)
                    .simultaneousGesture(TapGesture().onEnded { model.isSelectionBoxHidden = true })
                    .accessibilityHidden(true)
            }
            // Drawings are picked in the list: their box is the whole photo.
            ForEach(model.recipe.overlays.filter { $0.isVisible && $0.kind != .drawing }) { layer in
                if let frame = frame(layer, rect) {
                    EditorOverlayMoveTarget(
                        controller: model, overlay: layer, frame: frame, imageRect: rect, zoomScale: chrome.zoomScale,
                        onSnap: { snappedAxes = $0 },
                        onDoubleTap: layer.kind == .text ? { model.beginTextEntry() } : nil
                    )
                }
            }
            EditorOverlaySnapGuides(snappedAxes: snappedAxes, imageRect: rect, zoomScale: chrome.zoomScale)
            if let selected = model.selectedLayer, !model.isSelectionBoxHidden, let frame = frame(selected, rect) {
                EditorOverlaySelectionHandles(controller: model, overlay: selected, frame: frame, imageRect: rect, zoomScale: chrome.zoomScale)
            }
        }
        if let sampler = chrome.markupColorSampler { eyedropper(rect, sampler) }
    }

    private func frame(_ layer: PhotoOverlay, _ rect: CGRect) -> EditorOverlayFrame? {
        EditorOverlayFrame.make(
            for: layer, resolvedText: model.resolved(layer.text), imageRect: rect, image: layer.imageID.flatMap { images[$0] }
        )
    }

    private func loadImages() async {
        let store = OverlayImageStore()
        let urls = model.recipe.overlays.compactMap(\.imageID).map { ($0, store.url(for: $0)) }
        images = await Task.detached(priority: .userInitiated) {
            urls.reduce(into: [UUID: CGImage]()) { images, entry in
                guard let source = CGImageSourceCreateWithURL(entry.1 as CFURL, nil) else { return }
                images[entry.0] = CGImageSourceCreateImageAtIndex(source, 0, nil)
            }
        }.value
    }

    // MARK: Drawing

    /// The canvas shows the layer's strokes: on picking it, and after an Undo,
    /// a turn or Clear Strokes changed them.
    private func loadStrokes(_ size: CGSize, force: Bool) {
        guard let layer = model.selectedLayer, layer.kind == .drawing else {
            chrome.pen.onStrokeCommitted = nil
            return
        }
        if force { chrome.resetZoom() }
        let id = layer.id, pen = chrome.pen
        pen.onStrokeCommitted = {
            let data = pen.drawing.dataRepresentation()
            drawnData = data
            model.setStrokes(data, canvasSize: pen.canvasSize, in: id)
        }
        guard force || layer.drawing?.data != drawnData else { return }
        drawnData = nil
        pen.load(data: layer.drawing?.data, canvasSize: layer.drawing.map { CGSize(width: $0.canvasWidth, height: $0.canvasHeight) } ?? size)
        pen.reconcile(to: size)
    }

    // MARK: Eyedropper

    @ViewBuilder
    private func eyedropper(_ rect: CGRect, _ sampler: @escaping (OverlayColor) -> Void) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { samplePoint = $0.location }
                    .onEnded { value in
                        samplePoint = nil
                        if let color = model.color(at: normalized(value.location, rect)) { sampler(color) }
                        chrome.markupColorSampler = nil
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
            )
        if let samplePoint, let preview = model.preview {
            let at = normalized(samplePoint, rect)
            EditorColorLoupe(
                point: samplePoint,
                anchor: CGPoint(x: rect.minX + at.x * rect.width, y: rect.minY + at.y * rect.height),
                readout: model.color(at: at).map { (MarkupPalette.color($0), EditorColorPalettePanel.hex(of: $0)) },
                image: UIImage(cgImage: preview), imageRect: rect, zoomScale: chrome.zoomScale
            )
        }
    }

    private func normalized(_ point: CGPoint, _ rect: CGRect) -> NormalizedPoint {
        NormalizedPoint(
            x: min(1, max(0, (point.x - rect.minX) / max(1, rect.width))),
            y: min(1, max(0, (point.y - rect.minY) / max(1, rect.height)))
        )
    }

    // MARK: Zoom

    private func zoom(_ rect: CGRect, _ stage: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinch ?? (chrome.zoomScale, CGPoint(x: value.startAnchor.x * stage.width, y: value.startAnchor.y * stage.height))
                pinch = start
                let scale = min(EditorLayoutMetrics.maximumZoomScale, max(1, start.scale * value.magnification))
                let offset = EditorLayoutMetrics.anchoredZoomOffset(
                    anchor: start.anchor, stage: stage, startScale: chrome.zoomScale, startOffset: chrome.zoomOffset, scale: scale
                )
                chrome.zoomScale = scale
                chrome.zoomOffset = clamped(offset, rect, stage)
            }
            .onEnded { _ in
                pinch = nil
                if chrome.zoomScale <= 1.02 { withAnimation(EditorTheme.animation) { chrome.resetZoom() } }
                model.setDisplaySize(rect.size, scale: displayScale * chrome.zoomScale)
            }
    }

    private func pan(_ rect: CGRect, _ stage: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let start = panStart ?? chrome.zoomOffset
                panStart = start
                chrome.zoomOffset = clamped(
                    CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height), rect, stage
                )
            }
            .onEnded { _ in panStart = nil }
    }

    private func toggleFill(_ rect: CGRect, _ stage: CGSize) {
        guard rect.width > 0, rect.height > 0 else { return }
        let fill = max(stage.width / rect.width, stage.height / rect.height)
        withAnimation(EditorTheme.animation) {
            chrome.zoomScale = chrome.zoomScale > 1.02 || fill <= 1.02 ? 1 : min(fill, EditorLayoutMetrics.maximumZoomScale)
            chrome.zoomOffset = .zero
        }
        model.setDisplaySize(rect.size, scale: displayScale * chrome.zoomScale)
    }

    private func clamped(_ offset: CGSize, _ rect: CGRect, _ stage: CGSize) -> CGSize {
        EditorLayoutMetrics.clampedZoomOffset(offset, imageSize: rect.size, zoomScale: chrome.zoomScale, stage: stage)
    }
}
