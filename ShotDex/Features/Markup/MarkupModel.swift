import CoreGraphics
import Foundation
import PencilKit
import Photos
import ShotDexKit
import SwiftUI

/// One photo open in Markup (FS-05): its layers, Undo, the preview behind
/// them, and the two ways to save.
///
/// It starts from the edit the photo already has and changes only the layers
/// in it, so an earlier crop, turn or adjustment is still there after a save.
/// Text keeps its `{camera}` templates here and in what is saved; only the
/// picture gets the values.
@MainActor
@Observable
final class MarkupModel {
    /// What a finger or a control is doing to the selected layer.
    enum Gesture: Hashable { case move, resize, rotate, value }

    struct Saved: Equatable, Sendable {
        enum Result: Equatable, Sendable {
            /// A new photo in Photos.
            case copy(assetID: String)
            /// A new file beside the original.
            case file(URL)
            /// The photo itself.
            case changed(assetID: String)
        }

        let result: Result
        /// HEIC was asked for and this device cannot write it.
        let fellBackToJPEG: Bool
    }

    /// The edit under the layers does not read, or not all of it: a save
    /// would lose what is missing.
    struct UnreadableEdit: LocalizedError {
        var errorDescription: String? {
            String(localized: "This photo has an edit ShotDex can’t read. Revert to Original first, then open Markup.",
                   comment: "Markup: why a photo would not open")
        }
    }

    private(set) var origin: PhotoEditOrigin
    let tokens: OverlayTokenValues
    private let sourceAlbum: PHAssetCollection?
    private let service: PhotoEditingService
    private let requestedSource: PhotoEditSource?
    /// The turn a photo in both Photos and a folder has in ShotDex only
    /// (FS-02.04 §9d). The viewer adds it to Photos' picture.
    private let shotDexTurns: Int

    private(set) var recipe = PhotoEditRecipe.identity
    private(set) var selectedLayerID: UUID?
    /// A tap on empty photo hides the box; the panel keeps the layer (FS-05.03 §4).
    var isSelectionBoxHidden = false
    /// The field over the photo is up.
    private(set) var isEditingText = false
    /// What the next layer looks like.
    var nextFont = OverlayFontChoice.system
    var nextFill = OverlayColor.white

    private(set) var isLoading = false
    /// The original's iCloud download, 0…1; nil when nothing downloads.
    private(set) var downloadFraction: Double?
    private(set) var loadFailure: EditorLoadFailure?
    /// Whether iOS read the RAW this opened, for the index of cameras it
    /// can't read (FS-03.04b AC-10); nil when what opened was no RAW.
    var openedRAW: Bool? {
        if loadFailure?.isUnsupportedRAW == true { return false }
        return source?.info.isRAW == true ? true : nil
    }
    private(set) var isSaving = false
    var errorMessage: String?

    /// The photo, with every layer the screen does not draw live.
    private(set) var preview: CGImage?
    /// Width over height of the photo as shown. Fixed: Markup never crops.
    private(set) var aspect: Double?
    /// Pictures asked of the renderer (FS-05.03 AC-65).
    @ObservationIgnored private(set) var renderCount = 0

    private var history = PhotoEditHistory()
    private var baseline = PhotoEditRecipe.identity
    /// A text or drawing layer made but still empty: no Undo step, and
    /// nothing to save, until it has content.
    private var pending: (id: UUID, before: PhotoEditRecipe, selection: UUID?)?
    @ObservationIgnored private var gestures: Set<Gesture> = []
    @ObservationIgnored private var beforeGestures: PhotoEditRecipe?
    @ObservationIgnored private var numbers: [UUID: (kind: String, number: Int)] = [:]

    @ObservationIgnored private var session: PhotoEditingSession?
    private var source: LoadedPhotoEditSource?
    @ObservationIgnored private var loading: Task<Void, Error>?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var requestedPreview: PreviewRequest?
    @ObservationIgnored private var previewEdge = MarkupModel.minimumPreviewEdge
    @ObservationIgnored private var sampledImage: CGImage?

    private static let minimumPreviewEdge: CGFloat = 2_400
    private static let maximumPreviewEdge: CGFloat = 4_800
    private static let previewEdgeStep: CGFloat = 400

    init(
        origin: PhotoEditOrigin,
        service: PhotoEditingService,
        sourceAlbum: PHAssetCollection? = nil,
        metadata: PhotoMetadata? = nil,
        requestedSource: PhotoEditSource? = nil,
        shotDexTurns: Int = 0
    ) {
        self.origin = origin
        self.service = service
        self.sourceAlbum = sourceAlbum
        self.requestedSource = requestedSource
        self.shotDexTurns = origin.asset == nil ? 0 : QuarterTurn.normalized(shotDexTurns)
        tokens = OverlayTokenValues(metadata: metadata)
    }

    // MARK: Open and close

    func load() async {
        guard source == nil, loading == nil else { return }
        isLoading = true
        loadFailure = nil
        let task = Task { try await open() }
        loading = task
        do {
            try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch is CancellationError {
            // Closed while it opened.
        } catch {
            loadFailure = EditorLoadFailure.classify(
                error, accessIsLimited: PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
            )
        }
        loading = nil
        downloadFraction = nil
        isLoading = false
    }

    private func open() async throws {
        // As Photos has it now: a list's own copy can be from before an edit.
        if let asset = origin.asset, let current = PhotoLibraryService.fetchAssets(ids: [asset.localIdentifier]).first {
            origin = .asset(current)
        }
        let session = try await service.beginSession(for: origin, isOnCanvas: true) { [weak self] in
            self?.downloadFraction = $0
        }
        guard session.recallsWholeEdit else { throw UnreadableEdit() }
        self.session = session
        let saved = session.recalledRecipe
        // An edit made in Photos or another app: start from its picture, not
        // from the RAW under it, whichever file was asked for (AC-94).
        let isEditedElsewhere = saved == nil && origin.asset?.hasAdjustments == true
        let options = session.sourceOptions
        guard let preferred = (isEditedElsewhere ? options.first { !$0.isRAW } : nil)
            ?? options.first(where: { $0.source == requestedSource })
            ?? session.preferredSource(for: saved)
        else { throw PhotoEditingError.missingSource }
        let loaded = try await ReadableSource.load(preferred: preferred, among: options, isRAW: \.isRAW) {
            try await service.loadSource($0, in: session)
        }
        try Task.checkCancellation()
        let option = options.first { $0.id == loaded.optionID } ?? preferred
        recipe = Self.startingRecipe(saved: saved, source: option.source, filename: option.filename, turns: shotDexTurns)
        baseline = recipe
        history.clear()
        source = loaded
        refreshPreview(after: .zero)
        await renderTask?.value
    }

    /// The saved edit, whole: also onto the other file of a RAW + JPEG pair,
    /// because Markup has no Crop to make it again with.
    static func startingRecipe(saved: PhotoEditRecipe?, source: PhotoEditSource, filename: String?, turns: Int) -> PhotoEditRecipe {
        var recipe = EditSourceChoice.startingRecipe(saved: saved, opening: source) ?? saved ?? .identity
        recipe.source = source
        recipe.sourceFilename = filename
        return turned(recipe, turns)
    }

    private static func turned(_ recipe: PhotoEditRecipe, _ turns: Int) -> PhotoEditRecipe {
        (0..<QuarterTurn.normalized(turns)).reduce(recipe) { recipe, _ in PhotoRotation.rotated(recipe, .clockwise) }
    }

    func close() {
        loading?.cancel()
        renderTask?.cancel()
        if let url = source?.info.url {
            let renderer = service.renderer
            Task { await renderer.releaseDecodedOriginal(of: url) }
        }
        service.releaseCachedSessions()
    }

    // MARK: Undo

    /// The layers as a save writes them: an empty text or drawing is no layer.
    private var settledRecipe: PhotoEditRecipe { Self.withoutEmptyLayers(pending?.before ?? recipe) }

    private static func withoutEmptyLayers(_ recipe: PhotoEditRecipe) -> PhotoEditRecipe {
        var recipe = recipe
        recipe.overlays.removeAll { ($0.kind == .text || $0.kind == .drawing) && !hasContent($0) }
        return recipe
    }

    private static func hasContent(_ layer: PhotoOverlay) -> Bool {
        switch layer.kind {
        case .text: !layer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .drawing: layer.drawing.map { !$0.isEmpty } ?? false
        case .image, .shape, .magnifier: true
        }
    }

    /// Something to save, and something Close asks about.
    var hasChanges: Bool { settledRecipe != Self.withoutEmptyLayers(baseline) }
    var canUndo: Bool { pending != nil || history.canUndo }
    var canRedo: Bool { history.canRedo }

    /// One Undo step. Nothing is recorded when nothing changed.
    private func change(_ edit: (inout PhotoEditRecipe) -> Void) {
        endAllGestures()
        dropPendingLayer()
        var next = recipe
        edit(&next)
        guard next != recipe else { return refreshPreview() }
        history.record(recipe)
        recipe = next
        keepSelectionValid()
        refreshPreview()
    }

    func undo() {
        endAllGestures()
        if pending != nil {
            dropPendingLayer()
        } else if let previous = history.undo(current: recipe) {
            let drawn = selectedLayer.flatMap { $0.kind == .drawing ? $0.id : nil }
            recipe = previous
            // Undoing the first stroke leaves the pen on an empty layer.
            if let drawn, !previous.overlays.contains(where: { $0.id == drawn }) {
                pending = (drawn, previous, nil)
                var layer = PhotoOverlay.drawing(nil)
                layer.id = drawn
                recipe.overlays.append(layer)
            }
            keepSelectionValid()
        }
        refreshPreview()
    }

    func redo() {
        endAllGestures()
        guard let next = history.redo(current: pending?.before ?? recipe) else { return }
        pending = nil
        recipe = next
        keepSelectionValid()
        refreshPreview()
    }

    private func keepSelectionValid() {
        guard let selectedLayerID, !recipe.overlays.contains(where: { $0.id == selectedLayerID }) else { return }
        self.selectedLayerID = nil
        isEditingText = false
    }

    private func dropPendingLayer() {
        guard let pending else { return }
        self.pending = nil
        recipe = pending.before
        if selectedLayerID == pending.id { selectedLayerID = pending.selection }
        isEditingText = false
        keepSelectionValid()
    }

    /// A drag, a pinch with a twist, a slider sweep or typing: one Undo step,
    /// closed when the last of them ends (FS-05.03 AC-64).
    func beginGesture(_ gesture: Gesture) {
        if gestures.isEmpty { beforeGestures = recipe }
        gestures.insert(gesture)
    }

    func endGesture(_ gesture: Gesture) {
        gestures.remove(gesture)
        if gestures.isEmpty { endAllGestures() }
    }

    private func endAllGestures() {
        gestures = []
        defer { beforeGestures = nil }
        guard pending == nil, let beforeGestures, beforeGestures != recipe else { return }
        history.record(beforeGestures)
    }

    // MARK: Selection

    var selectedLayer: PhotoOverlay? { layer(selectedLayerID) }

    private func layer(_ id: UUID?) -> PhotoOverlay? { recipe.overlays.first { $0.id == id } }

    /// One finger on the photo draws: a drawing layer is selected.
    var isDrawing: Bool { selectedLayer?.kind == .drawing }

    func select(_ id: UUID?) {
        isSelectionBoxHidden = false
        guard id != selectedLayerID else { return }
        endAllGestures()
        dropPendingLayer()
        isEditingText = false
        selectedLayerID = layer(id)?.id
        refreshPreview()
    }

    // MARK: Add a layer

    func addText() {
        var layer = PhotoOverlay.text()
        layer.fontPostScriptName = nextFont.postScriptName
        layer.fontFamilyName = nextFont.familyName
        layer.fill = nextFill
        addEmpty(layer)
        isEditingText = selectedLayerID == layer.id
    }

    /// Pen or Marker: strokes land in this new layer.
    func addDrawing() { addEmpty(.drawing(nil)) }

    func addShape(_ style: OverlayShapeStyle) {
        var layer = PhotoOverlay.shape(style)
        layer.fill = nextFill
        add([layer])
    }

    func addMagnifier() {
        var layer = PhotoOverlay.magnifier()
        layer.fill = nextFill
        add([layer])
    }

    func addImage(id: UUID, assetIdentifier: String?) {
        add([.image(id: id, assetIdentifier: assetIdentifier)])
    }

    /// Adds a preset's layers on top of the ones there, each with a new id
    /// and the preset's, so an export does not stamp it again (FS-05.03 §7).
    func apply(_ preset: SignaturePreset) {
        add(preset.layers.map { layer in
            var layer = layer
            layer.id = UUID()
            layer.signaturePresetID = preset.id
            return layer
        })
    }

    /// The layers as a preset, with the shape they were placed on. Nil when there are none.
    func preset(named name: String) -> SignaturePreset? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), layers = settledRecipe.overlays
        guard !name.isEmpty, !layers.isEmpty else { return nil }
        return SignaturePreset(name: name, createdAt: Date(), layers: layers, sourceAspect: aspect)
    }

    private func add(_ layers: [PhotoOverlay]) {
        // The edit still being read would replace them (AC-93).
        guard !isLoading, let last = layers.last else { return }
        change { $0.overlays += layers }
        show(last.id)
    }

    private func addEmpty(_ layer: PhotoOverlay) {
        guard !isLoading else { return }
        endAllGestures()
        dropPendingLayer()
        pending = (layer.id, recipe, selectedLayerID)
        recipe.overlays.append(layer)
        show(layer.id)
    }

    private func show(_ id: UUID) {
        selectedLayerID = id
        isSelectionBoxHidden = false
        isEditingText = false
        refreshPreview()
    }

    // MARK: Text

    func beginTextEntry() {
        guard selectedLayer?.kind == .text else { return }
        isEditingText = true
    }

    /// Done. A layer still empty goes as if it had never been added.
    func commitText(_ text: String) {
        guard isEditingText else { return }
        isEditingText = false
        updateSelectedLayer { $0.text = text }
        if pending != nil { cancelTextEntry() }
    }

    func cancelTextEntry() {
        isEditingText = false
        guard let pending, layer(pending.id)?.kind == .text else { return }
        dropPendingLayer()
        refreshPreview()
    }

    /// What `text` reads on this photo, its tokens filled in.
    func resolved(_ text: String) -> String { OverlayTokenResolver.resolve(text, values: tokens) }

    /// The user's name for the layer, else what it says or is.
    func displayName(of layer: PhotoOverlay) -> String {
        if !layer.name.isEmpty { return layer.name }
        switch layer.kind {
        case .text:
            let text = resolved(layer.text).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? String(localized: "Empty text", comment: "Markup: name of a text layer with nothing in it") : text
        case .image, .shape, .magnifier, .drawing: return numberedName(of: layer)
        }
    }

    /// The user's name for the layer, else its kind and number: Text 1, Arrow 2.
    func numberedName(of layer: PhotoOverlay) -> String {
        layer.name.isEmpty ? "\(Self.kindName(of: layer)) \(number(of: layer))" : layer.name
    }

    /// What the layer is, whatever the user called it.
    static func kindName(of layer: PhotoOverlay) -> String {
        switch layer.kind {
        case .text: String(localized: "Text", comment: "Markup: kind of layer")
        case .image: String(localized: "Image", comment: "Markup: kind of layer")
        case .shape: layer.shapeStyle.displayName
        case .magnifier: String(localized: "Magnifier", comment: "Markup: kind of layer")
        case .drawing: String(localized: "Drawing", comment: "Markup: kind of layer, drawn by hand")
        }
    }

    /// Arrow 1, Arrow 2: given once, so restacking does not rename a layer.
    private func number(of layer: PhotoOverlay) -> Int {
        let kind = Self.kindName(of: layer)
        if let known = numbers[layer.id], known.kind == kind { return known.number }
        let taken = recipe.overlays.compactMap { $0.id == layer.id ? nil : numbers[$0.id] }
        let next = (taken.filter { $0.kind == kind }.map(\.number).max() ?? 0) + 1
        numbers[layer.id] = (kind, next)
        return next
    }

    // MARK: Drawing

    /// The canvas's strokes: one Undo step each time they change. The canvas
    /// also reports strokes it was given (an Undo); those change nothing.
    func setStrokes(_ data: Data, canvasSize: CGSize, in id: UUID) {
        guard let layer = layer(id), layer.kind == .drawing else { return }
        let hasStrokes = (try? PKDrawing(data: data)).map { !$0.strokes.isEmpty } ?? false
        let drawing = hasStrokes
            ? PhotoDrawing(data: data, canvasWidth: canvasSize.width, canvasHeight: canvasSize.height) : nil
        guard drawing?.data != layer.drawing?.data else { return }
        update(id) { $0.drawing = drawing }
    }

    func clearStrokes(_ id: UUID) { change(id) { $0.drawing = nil } }

    // MARK: Change a layer

    func updateSelectedLayer(_ edit: (inout PhotoOverlay) -> Void) {
        guard let selectedLayerID else { return }
        update(selectedLayerID, edit)
        guard let layer = selectedLayer, layer.kind != .image, layer.kind != .drawing else { return }
        nextFill = layer.fill
        guard layer.kind == .text, layer.fontPostScriptName != nextFont.postScriptName else { return }
        nextFont = layer.fontPostScriptName.isEmpty ? .system : OverlayFontChoice(
            postScriptName: layer.fontPostScriptName, familyName: layer.fontFamilyName, displayName: layer.fontFamilyName
        )
    }

    private func update(_ id: UUID, _ edit: (inout PhotoOverlay) -> Void) {
        guard pending?.id == id || !gestures.isEmpty else { return change(id, edit) }
        guard let index = recipe.overlays.firstIndex(where: { $0.id == id }) else { return }
        edit(&recipe.overlays[index])
        if let pending, Self.hasContent(recipe.overlays[index]) {
            history.record(pending.before)
            self.pending = nil
            // The rest of this gesture belongs to the same step.
            beforeGestures = nil
        }
        refreshPreview()
    }

    private func change(_ id: UUID, _ edit: (inout PhotoOverlay) -> Void) {
        change { recipe in
            guard let index = recipe.overlays.firstIndex(where: { $0.id == id }) else { return }
            edit(&recipe.overlays[index])
        }
    }

    /// Moves the centre, kept on the photo so the layer can be reached again.
    func moveSelectedLayer(to center: NormalizedPoint) {
        updateSelectedLayer {
            $0.center = NormalizedPoint(x: min(1, max(0, center.x)), y: min(1, max(0, center.y)))
        }
    }

    /// Resizes about the centre.
    func resizeSelectedLayer(to size: Double) {
        updateSelectedLayer {
            $0.size = min(OverlayHandleMath.sizeRange.upperBound, max(OverlayHandleMath.sizeRange.lowerBound, size))
        }
    }

    /// Turns the layer; true when it snapped to a quarter turn.
    @discardableResult
    func rotateSelectedLayer(to degrees: Double) -> Bool {
        let snapped = OverlayHandleMath.snapped(degrees)
        // A drawing has no box to turn: its strokes turn about the middle of
        // the photo, always from where the gesture found them.
        let start = beforeGestures?.overlays.first { $0.id == selectedLayerID } ?? selectedLayer
        updateSelectedLayer {
            $0.rotationDegrees = snapped.degrees
            guard $0.kind == .drawing, let start, let drawing = start.drawing else { return }
            $0.drawing = Self.turned(drawing, by: snapped.degrees - start.rotationDegrees)
        }
        return snapped.isSnapped
    }

    private static func turned(_ drawing: PhotoDrawing, by degrees: Double) -> PhotoDrawing {
        guard degrees != 0, var strokes = try? PKDrawing(data: drawing.data) else { return drawing }
        let middle = CGPoint(x: drawing.canvasWidth / 2, y: drawing.canvasHeight / 2)
        strokes.transform(using: CGAffineTransform(translationX: middle.x, y: middle.y)
            .rotated(by: degrees * .pi / 180)
            .translatedBy(x: -middle.x, y: -middle.y))
        return PhotoDrawing(data: strokes.dataRepresentation(), canvasWidth: drawing.canvasWidth,
                            canvasHeight: drawing.canvasHeight, isVisible: drawing.isVisible)
    }

    /// The look a new layer of this kind has. What it says or shows, its
    /// place, size and turn stay.
    func resetStyle(_ id: UUID) {
        change(id) { layer in
            var plain = layer.kind == .shape ? PhotoOverlay.shape(layer.shapeStyle) : PhotoOverlay(kind: layer.kind)
            plain.id = layer.id
            plain.name = layer.name
            plain.isVisible = layer.isVisible
            plain.center = layer.center
            plain.size = layer.size
            plain.rotationDegrees = layer.rotationDegrees
            plain.text = layer.text
            plain.imageID = layer.imageID
            plain.imageAssetIdentifier = layer.imageAssetIdentifier
            plain.signaturePresetID = layer.signaturePresetID
            plain.drawing = layer.drawing
            layer = plain
        }
    }

    func rename(_ id: UUID, to name: String) {
        change(id) { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    func toggleVisibility(_ id: UUID) { change(id) { $0.isVisible.toggle() } }

    /// A copy just above the layer, a little off it so both are seen.
    func duplicate(_ id: UUID) {
        guard var copy = layer(id), pending?.id != id else { return }
        copy.id = UUID()
        if copy.kind != .drawing {
            copy.center = NormalizedPoint(x: min(1, copy.center.x + 0.04), y: min(1, copy.center.y + 0.04))
        }
        change { recipe in
            guard let index = recipe.overlays.firstIndex(where: { $0.id == id }) else { return }
            recipe.overlays.insert(copy, at: index + 1)
        }
        show(copy.id)
    }

    func delete(_ id: UUID) { change { $0.overlays.removeAll { $0.id == id } } }

    func deleteAll() { change { $0.overlays.removeAll() } }

    /// Layers are drawn back to front: forward is later in the recipe.
    func canMove(_ id: UUID, forward: Bool) -> Bool {
        guard let index = recipe.overlays.firstIndex(where: { $0.id == id }) else { return false }
        return recipe.overlays.indices.contains(index + (forward ? 1 : -1))
    }

    func move(_ id: UUID, forward: Bool) {
        change { recipe in
            guard let index = recipe.overlays.firstIndex(where: { $0.id == id }) else { return }
            let target = index + (forward ? 1 : -1)
            if recipe.overlays.indices.contains(target) { recipe.overlays.swapAt(index, target) }
        }
    }

    /// A drag in the layer list, which shows the front layer first.
    func moveLayers(fromDisplay offsets: IndexSet, toDisplay destination: Int) {
        change { recipe in
            var displayed = Array(recipe.overlays.reversed())
            displayed.move(fromOffsets: offsets, toOffset: destination)
            recipe.overlays = displayed.reversed()
        }
    }

    /// The photo's short edge in its own pixels, which layer sizes are a share of.
    var shortEdgePixels: Double {
        guard let info = source?.info else { return 0 }
        let isSideways = (5...8).contains(info.orientation.rawValue) != QuarterTurn.swapsSides(recipe.crop.quarterTurns)
        return TextOverlaySizeStep.shortEdge(
            pixelWidth: isSideways ? info.pixelHeight : info.pixelWidth,
            pixelHeight: isSideways ? info.pixelWidth : info.pixelHeight,
            cropWidth: recipe.crop.rect.width, cropHeight: recipe.crop.rect.height
        )
    }

    // MARK: Preview

    private struct PreviewRequest: Equatable {
        var recipe: PhotoEditRecipe
        var edge: CGFloat
    }

    /// How large the photo is drawn, zoom included, in pixels.
    func setDisplaySize(_ size: CGSize, scale: CGFloat) {
        let edge = (max(size.width, size.height) * max(1, scale) / Self.previewEdgeStep).rounded(.up) * Self.previewEdgeStep
        previewEdge = min(Self.maximumPreviewEdge, max(Self.minimumPreviewEdge, edge))
        refreshPreview()
    }

    /// The layers in the preview. While one is selected the screen draws the
    /// others too, except what it cannot: the pixels in a magnifier, and
    /// strokes. The selected one is never in the preview, or it would show twice.
    static func layersInPreview(_ layers: [PhotoOverlay], selected: UUID?) -> [PhotoOverlay] {
        guard let selected else { return layers }
        return layers.filter { $0.id != selected && ($0.kind == .magnifier || $0.kind == .drawing) }
    }

    /// Renders only when the picture behind the live layers changed, so a
    /// drag asks for nothing.
    private func refreshPreview(after delay: Duration = .milliseconds(90)) {
        guard let source else { return }
        var drawn = recipe
        drawn.overlays = Self.layersInPreview(recipe.overlays, selected: selectedLayerID)
        let request = PreviewRequest(recipe: drawn.expandingTokens(tokens), edge: previewEdge)
        guard request != requestedPreview else { return }
        requestedPreview = request
        renderCount += 1
        renderTask?.cancel()
        let renderer = service.renderer
        renderTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            do {
                let images = try await renderer.renderPreviewImages(
                    source: source.info, recipe: request.recipe, maximumDimension: request.edge, keepsDecodedOriginal: true
                )
                guard let self, self.requestedPreview == request else { return }
                self.preview = images.displayImage
                self.sampledImage = images.cleanImage
                if self.aspect == nil {
                    self.aspect = Double(images.displayImage.width) / Double(max(1, images.displayImage.height))
                }
            } catch {
                guard let self, self.requestedPreview == request else { return }
                self.requestedPreview = nil
                self.errorMessage = error.localizedDescription
            }
        }
    }

    /// Waits for the picture asked for last (tests).
    func settlePreview() async { await renderTask?.value }

    /// The photo's own colour at a point, layers left out: the eyedropper.
    func color(at point: NormalizedPoint) -> OverlayColor? {
        guard let image = sampledImage else { return nil }
        let x = min(image.width - 1, max(0, Int(point.x * Double(image.width))))
        let y = min(image.height - 1, max(0, Int(point.y * Double(image.height))))
        guard let spot = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(spot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let pixel = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return OverlayColor(red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
    }

    // MARK: Save

    /// The edit to draw for a server photo's Export…, which has its own sheet.
    var exportRecipe: PhotoEditRecipe { settledRecipe.expandingTokens(tokens) }

    /// Folder and server photos are never changed; nor is one Photos will not
    /// let go of, a shared album's.
    var canChangePhoto: Bool {
        #if DEBUG
        if demoPhotos != nil { return true }
        #endif
        return origin.asset?.canPerform(.content) == true
    }

    /// The photo is one in Photos: a copy goes there, not beside a file.
    var isInPhotos: Bool {
        #if DEBUG
        if demoPhotos != nil { return true }
        #endif
        return origin.asset != nil
    }

    #if DEBUG
    /// The Mac demo's Photos library, which is files and never PhotoKit.
    struct DemoPhotos {
        /// Takes the copy just written; returns the new photo's id.
        let add: @MainActor (URL) async throws -> String
        /// Takes the edit and its drawn picture for the open photo.
        let change: @MainActor (PhotoEditRecipe, URL) async throws -> String
    }

    @ObservationIgnored var demoPhotos: DemoPhotos?
    #endif

    /// A new flat photo in Photos, or a new file beside a folder photo.
    /// Nil on failure: the layers stay, and `errorMessage` says why.
    func saveCopy(format: PhotoOutputFormat, metadata: MetadataLevel) async -> Saved? {
        await save { session, source, recipe in
            let drawn = recipe.expandingTokens(self.tokens)
            switch self.origin {
            case .asset:
                let saved = try await self.service.saveFlatCopy(
                    session: session, source: source, renderRecipe: drawn,
                    requestedFormat: format, metadata: metadata, album: self.sourceAlbum
                )
                return Saved(result: .copy(assetID: saved.assetID), fellBackToJPEG: saved.fellBackToJPEG)
            case .fileCopy(let file):
                let url = try await EditedCopyWriter(renderer: self.service.renderer)
                    .write(drawn, of: file.url, format: format, metadata: metadata)
                #if DEBUG
                if let demoPhotos = self.demoPhotos {
                    return Saved(result: .copy(assetID: try await demoPhotos.add(url)), fellBackToJPEG: false)
                }
                #endif
                return Saved(result: .file(url), fellBackToJPEG: format == .heic && !PhotoEditingService.supportsHEICEncoding)
            case .serverFile:
                throw PhotoEditingError.unavailable
            }
        }
    }

    /// Changes the photo itself. Photos keeps the original.
    func saveChanges() async -> Saved? {
        await save { session, source, recipe in
            #if DEBUG
            if let demoPhotos = self.demoPhotos, let file = self.origin.fileCopy {
                let drawn = try await EditedCopyWriter(renderer: self.service.renderer)
                    .write(recipe.expandingTokens(self.tokens), of: file.url, format: .jpeg)
                return Saved(result: .changed(assetID: try await demoPhotos.change(recipe, drawn)), fellBackToJPEG: false)
            }
            #endif
            // The viewer adds the turn ShotDex keeps to what Photos holds:
            // take it out here, layers with it, or it would be there twice.
            let recipe = Self.turned(recipe, -self.shotDexTurns)
            try await self.service.checkUnchanged(session)
            let saved = try await self.service.saveChanges(
                session: session, source: source, recipe: recipe,
                renderRecipe: recipe.expandingTokens(self.tokens), requestedFormat: .preserve
            )
            return Saved(result: .changed(assetID: saved.assetID), fellBackToJPEG: false)
        }
    }

    private func save(_ write: (PhotoEditingSession, LoadedPhotoEditSource, PhotoEditRecipe) async throws -> Saved) async -> Saved? {
        guard !isSaving, let session, let source else { return nil }
        endAllGestures()
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        let recipe = settledRecipe
        do {
            let saved = try await write(session, source, recipe)
            baseline = recipe
            return saved
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
