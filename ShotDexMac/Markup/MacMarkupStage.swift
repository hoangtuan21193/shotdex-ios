import AppKit
import ShotDexKit
import SwiftUI

/// The photo and the layers on it (board `MAC_MarkupText`, FS-05.03): a click
/// picks a layer, a drag moves it, a corner sizes it, the knob turns it.
/// While a layer is picked the layers are drawn here, by the renderer's own
/// code, so a drag renders nothing.
struct MacMarkupStage: View {
    let model: MarkupModel
    /// Bumped to put the keys in the inspector's text field.
    @Binding var textFocus: Int
    /// Bumped to take the keys from a text field: Delete then removes the picked layer (the page's key).
    let stageFocus: Int

    @Environment(\.displayScale) private var displayScale
    @State private var images: [UUID: CGImage] = [:]
    @State private var press: Press?
    @State private var handle: (size: Double, rotation: Double)?
    @State private var isTurning = false
    @State private var snapped: (x: Bool, y: Bool) = (false, false)

    private struct Press {
        /// The layer under the pointer and where it was; nil on empty photo.
        var layer: (id: UUID, center: NormalizedPoint)?
        var isMoving = false
    }

    private static let space = "macMarkupStage"
    private static let margin = CGSize(width: 35, height: 24)
    /// A pointer needs less than a finger: 22pt a handle.
    private static let handleTarget: CGFloat = 22
    private static let snapDistance = 0.012

    var body: some View {
        GeometryReader { proxy in
            let rect = photoRect(in: proxy.size)
            ZStack {
                ground(rect)
                if let preview = model.preview {
                    Image(decorative: preview, scale: 1).resizable().interpolation(.high)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)
                    if model.selectedLayerID != nil {
                        MacMarkupLiveLayers(layers: model.recipe.overlays, resolve: model.resolved, images: images,
                                            picture: preview, selectedID: model.selectedLayerID)
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    guides(rect)
                    if let layer = model.selectedLayer, let frame = frame(layer, rect) {
                        handles(layer, frame, rect)
                            // A hidden layer, picked: its place, nothing to drag.
                            .opacity(layer.isVisible ? 1 : 0.5)
                            .allowsHitTesting(layer.isVisible)
                    }
                }
                status
            }
            .coordinateSpace(name: Self.space)
            .onChange(of: rect.size, initial: true) { _, size in model.setDisplaySize(size, scale: displayScale) }
        }
        .background(MacTheme.Editor.background)
        .clipped()
        .onChange(of: stageFocus) { NSApp.keyWindow?.makeFirstResponder(nil) }
        .task(id: model.recipe.overlays.compactMap(\.imageID)) { await loadImages() }
    }

    private func photoRect(in stage: CGSize) -> CGRect {
        let room = CGRect(origin: .zero, size: stage).insetBy(dx: Self.margin.width, dy: Self.margin.height)
        guard let aspect = model.aspect, aspect > 0, room.width > 0, room.height > 0 else { return .zero }
        let width = min(room.width, room.height * aspect), height = width / aspect
        return CGRect(x: room.midX - width / 2, y: room.midY - height / 2, width: width, height: height)
    }

    /// Everything a click can land on that is not a handle.
    private func ground(_ rect: CGRect) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                .onChanged { drag($0, rect) }
                .onEnded { _ in
                    if press?.isMoving == true { model.endGesture(.move) }
                    press = nil
                    snapped = (false, false)
                })
            .accessibilityElement()
            .accessibilityLabel(String(localized: "Photo, layers", comment: "Mac editor markup canvas, VoiceOver"))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("markup.canvas")
    }

    @ViewBuilder
    private var status: some View {
        if model.isLoading {
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                if let fraction = model.downloadFraction, fraction < 1 {
                    Text("Downloading original… \(Int((fraction * 100).rounded()))%", comment: "Markup: the photo is coming from iCloud")
                        .font(.system(size: 12)).foregroundStyle(MacTheme.Editor.secondaryText)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Layers

    /// Where a layer sits, from the renderer's own numbers.
    private func frame(_ layer: PhotoOverlay, _ rect: CGRect) -> (center: CGPoint, size: CGSize)? {
        MacMarkupLiveLayers.frame(layer, text: model.resolved(layer.text), image: layer.imageID.flatMap { images[$0] }, in: rect)
    }

    private func contains(_ layer: PhotoOverlay, _ point: CGPoint, _ rect: CGRect) -> Bool {
        guard let frame = frame(layer, rect) else { return false }
        let angle = -layer.rotationDegrees * .pi / 180
        let dx = point.x - frame.center.x, dy = point.y - frame.center.y
        let x = dx * cos(angle) - dy * sin(angle), y = dx * sin(angle) + dy * cos(angle)
        return abs(x) <= max(12, frame.size.width / 2 + OverlayHandleMath.frameInset)
            && abs(y) <= max(12, frame.size.height / 2 + OverlayHandleMath.frameInset)
    }

    private func drag(_ value: DragGesture.Value, _ rect: CGRect) {
        if press == nil {
            // Typing ends here: its Undo step is not this drag's.
            model.endGesture(.value)
            NSApp.keyWindow?.makeFirstResponder(nil)
            // The picked layer first, then the topmost under the pointer.
            let ordered = (model.selectedLayer.map { [$0] } ?? []) + model.recipe.overlays.reversed()
            let hit = ordered.first { $0.isVisible && $0.kind != .drawing && contains($0, value.startLocation, rect) }
            model.select(hit?.id)
            press = Press(layer: hit.map { ($0.id, $0.center) })
            if hit?.kind == .text, NSApp.currentEvent?.clickCount == 2 { textFocus += 1 }
        }
        guard let layer = press?.layer, press?.isMoving == true
                || hypot(value.translation.width, value.translation.height) >= OverlayHandleMath.dragThreshold else { return }
        if press?.isMoving == false {
            press?.isMoving = true
            model.beginGesture(.move)
        }
        var x = layer.center.x + Double(value.translation.width / max(1, rect.width))
        var y = layer.center.y + Double(value.translation.height / max(1, rect.height))
        snapped = (abs(x - 0.5) < Self.snapDistance, abs(y - 0.5) < Self.snapDistance)
        if snapped.x { x = 0.5 }
        if snapped.y { y = 0.5 }
        model.moveSelectedLayer(to: NormalizedPoint(x: x, y: y))
    }

    /// The photo's middle, while a drag holds a layer on it.
    @ViewBuilder
    private func guides(_ rect: CGRect) -> some View {
        if snapped.x {
            Rectangle().fill(MacTheme.Editor.centerGuide).frame(width: 1, height: rect.height).position(x: rect.midX, y: rect.midY)
        }
        if snapped.y {
            Rectangle().fill(MacTheme.Editor.centerGuide).frame(width: rect.width, height: 1).position(x: rect.midX, y: rect.midY)
        }
    }

    // MARK: The picked layer's box

    private func handles(_ layer: PhotoOverlay, _ frame: (center: CGPoint, size: CGSize), _ rect: CGRect) -> some View {
        let half = OverlayHandleMath.frameHalfSize(contentSize: frame.size)
        let isBelow = OverlayHandleMath.placesHandleBelow(center: frame.center, contentSize: frame.size,
                                                          rotationDegrees: layer.rotationDegrees, bounds: rect.insetBy(dx: -24, dy: -24))
        let knob = OverlayHandleMath.rotateHandleCenter(center: frame.center, contentSize: frame.size,
                                                        rotationDegrees: layer.rotationDegrees, isBelow: isBelow)
        let stem = half.height + OverlayHandleMath.stemLength / 2
        let corners = OverlayHandleMath.cornerPoints(center: frame.center, contentSize: frame.size, rotationDegrees: layer.rotationDegrees)
        return ZStack {
            ZStack {
                Rectangle().stroke(MacTheme.Editor.overlayHalo, lineWidth: 2.5)
                Rectangle().stroke(Color.white, lineWidth: 1)
                Rectangle().fill(Color.white).frame(width: 1.5, height: OverlayHandleMath.stemLength)
                    .offset(y: isBelow ? stem : -stem)
            }
            .frame(width: half.width * 2, height: half.height * 2)
            .rotationEffect(.degrees(layer.rotationDegrees))
            .position(frame.center)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            ForEach(corners.indices, id: \.self) { index in
                Circle().fill(Color.white)
                    .overlay(Circle().strokeBorder(Color.black.opacity(OverlayHandleMath.ringOpacity), lineWidth: 1))
                    .frame(width: OverlayHandleMath.cornerDotDiameter, height: OverlayHandleMath.cornerDotDiameter)
                    .frame(width: Self.handleTarget, height: Self.handleTarget)
                    .contentShape(Rectangle())
                    .highPriorityGesture(resize(frame.center))
                    .pointerStyle(.frameResize(position: [.topLeading, .topTrailing, .bottomTrailing, .bottomLeading][index]))
                    .position(corners[index])
                    .accessibilityElement()
                    .accessibilityLabel(String(localized: "Resize", comment: "Mac editor markup: a corner handle"))
                    .accessibilityIdentifier("markup.handle.\(index)")
            }
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: OverlayHandleMath.rotateHandleDiameter, height: OverlayHandleMath.rotateHandleDiameter)
                .background(MacTheme.Editor.knobFill, in: Circle())
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 1))
                .contentShape(Circle())
                .gesture(turn(frame.center))
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.rotateSelectedLayer(to: 0) })
                .help(String(localized: "Drag to turn · double-click for level", comment: "Mac editor markup: the turn knob tooltip"))
                .position(knob)
                .accessibilityElement()
                .accessibilityLabel(String(localized: "Rotate", comment: "Mac editor markup: the turn knob"))
                .accessibilityValue(OverlayHandleMath.chipText(layer.rotationDegrees))
                .accessibilityIdentifier("markup.rotate")
            if isTurning {
                Text(verbatim: OverlayHandleMath.chipText(layer.rotationDegrees))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(MacTheme.Editor.readoutShade, in: Capsule())
                    .position(x: knob.x + OverlayHandleMath.chipOffset + 6, y: knob.y)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func resize(_ center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: OverlayHandleMath.dragThreshold, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if handle == nil, let layer = model.selectedLayer {
                    handle = (layer.size, layer.rotationDegrees)
                    model.beginGesture(.resize)
                }
                guard let handle else { return }
                model.resizeSelectedLayer(to: OverlayHandleMath.scaledSize(startSize: handle.size, center: center,
                                                                          dragStart: value.startLocation, dragCurrent: value.location))
            }
            .onEnded { _ in
                handle = nil
                model.endGesture(.resize)
            }
    }

    private func turn(_ center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: OverlayHandleMath.dragThreshold, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if handle == nil, let layer = model.selectedLayer {
                    handle = (layer.size, layer.rotationDegrees)
                    isTurning = true
                    model.beginGesture(.rotate)
                }
                guard let handle else { return }
                model.rotateSelectedLayer(to: OverlayHandleMath.rotation(startRotation: handle.rotation, center: center,
                                                                        dragStart: value.startLocation, dragCurrent: value.location).degrees)
            }
            .onEnded { _ in
                handle = nil
                isTurning = false
                model.endGesture(.rotate)
            }
    }

    private func loadImages() async {
        let urls = model.recipe.overlays.compactMap(\.imageID).map { ($0, MacMarkupImages.store.url(for: $0)) }
        images = await Task.detached(priority: .userInitiated) {
            urls.reduce(into: [UUID: CGImage]()) { images, entry in
                guard let source = CGImageSourceCreateWithURL(entry.1 as CFURL, nil) else { return }
                images[entry.0] = CGImageSourceCreateImageAtIndex(source, 0, nil)
            }
        }.value
    }
}

/// The layers drawn live, by the renderer's own layout and rasterizer: a
/// caption does not jump when its layer is let go and the render takes over.
/// Drawings and the other magnifiers are already in the picture.
struct MacMarkupLiveLayers: View {
    let layers: [PhotoOverlay]
    let resolve: (String) -> String
    let images: [UUID: CGImage]
    /// The photo behind them, for what the picked magnifier shows.
    let picture: CGImage
    let selectedID: UUID?

    var body: some View {
        Canvas { context, size in
            context.withCGContext { context in
                // Bottom-up, as the rasterizer and Core Text want it.
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                draw(in: context, size: size)
            }
        }
    }

    private func draw(in context: CGContext, size: CGSize) {
        let extent = CGRect(origin: .zero, size: size), shortEdge = min(size.width, size.height)
        let point: (NormalizedPoint) -> CGPoint = { CGPoint(x: size.width * $0.x, y: size.height * (1 - $0.y)) }
        for layer in layers where layer.hasVisibleEffect {
            switch layer.kind {
            case .text:
                TextOverlayLayout.drawText(layer, resolvedText: resolve(layer.text), in: context, extent: extent, shortEdge: shortEdge, point: point)
            case .image:
                guard let image = layer.imageID.flatMap({ images[$0] }) else { continue }
                TextOverlayLayout.drawImage(layer, image: image, in: context, extent: extent, shortEdge: shortEdge, point: point)
            case .shape:
                ShapeOverlayLayout.drawShape(layer, in: context, shortEdge: shortEdge, point: point)
            case .magnifier where layer.id == selectedID:
                magnify(layer, in: context, extent: extent, center: point(layer.center), diameter: CGFloat(layer.size) * shortEdge)
                ShapeOverlayLayout.drawMagnifierRim(layer, in: context, shortEdge: shortEdge, point: point)
            case .magnifier, .drawing:
                continue
            }
        }
    }

    /// The photo about the loupe's centre, enlarged, inside its circle.
    private func magnify(_ layer: PhotoOverlay, in context: CGContext, extent: CGRect, center: CGPoint, diameter: CGFloat) {
        guard diameter > 1 else { return }
        let zoom = CGFloat(layer.magnification)
        context.saveGState()
        context.setAlpha(CGFloat(layer.opacity))
        context.addEllipse(in: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter))
        context.clip()
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: center.x - center.x * zoom, y: center.y - center.y * zoom,
                                         width: extent.width * zoom, height: extent.height * zoom))
        context.restoreGState()
    }

    /// A layer's middle and size before its turn, in the space of `rect`;
    /// nil for one with nothing to hold (no words yet, a picture gone).
    static func frame(_ layer: PhotoOverlay, text: String, image: CGImage?, in rect: CGRect) -> (center: CGPoint, size: CGSize)? {
        let shortEdge = min(rect.width, rect.height)
        guard shortEdge > 0 else { return nil }
        let size: CGSize
        switch layer.kind {
        case .text:
            guard !text.isEmpty else { return nil }
            size = TextOverlayLayout.textContentSize(for: layer, resolvedText: text, extent: CGRect(origin: .zero, size: rect.size), shortEdge: shortEdge)
        case .image:
            guard let image else { return nil }
            size = TextOverlayLayout.imageContentSize(for: layer, image: image, shortEdge: shortEdge)
        case .shape, .magnifier: size = ShapeOverlayLayout.contentSize(for: layer, shortEdge: shortEdge)
        case .drawing: return nil
        }
        guard size.width > 0, size.height > 0 else { return nil }
        return (CGPoint(x: rect.minX + rect.width * layer.center.x, y: rect.minY + rect.height * layer.center.y), size)
    }
}
