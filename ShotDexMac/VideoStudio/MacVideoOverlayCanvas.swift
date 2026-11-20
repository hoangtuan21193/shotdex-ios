import AppKit
import ShotDexKit
import SwiftUI

/// Text and stickers on the stage (FS-18.04 §5i, board `MAC_VideoText`).
///
/// The preview player plays the video without them (`bakesOverlays ==
/// false`, as on iOS); this draws the ones live at the playhead with the
/// renderer's own `TextOverlayLayout`, so a title sits here where export
/// burns it. The selected one gets a white box with eight handles and a
/// knob above it: a click picks a layer, a drag moves it, a corner sizes
/// it, the knob turns it — each drag one undo step. Empty frame lets go.
struct MacVideoOverlayCanvas: View {
    @Bindable var model: VideoStudioModel
    let size: CGSize

    private enum Grab: Equatable {
        case move(UUID, start: NormalizedPoint)
        case resize(UUID, start: Double, from: CGFloat)
        case rotate(UUID)
        case empty
    }

    @State private var grab: Grab?
    @State private var images: [UUID: CGImage] = [:]

    fileprivate enum Metrics {
        static let handle: CGFloat = 8
        static let knob: CGFloat = 12
        static let knobStem: CGFloat = 22
        /// Box around the words: 6 at the sides, 4 above and below (board).
        static let boxInset: CGFloat = 6
        static let boxInsetY: CGFloat = 4
        /// Within this share of the frame of the middle, a moved layer lands on it.
        static let centerSnap = 0.01
    }

    private var shortEdge: CGFloat { min(size.width, size.height) }
    private var extent: CGRect { CGRect(origin: .zero, size: size) }

    /// Overlays shown at the playhead, in z order.
    private var live: [TimedOverlay] {
        model.recipe.overlays.filter {
            // The selected one stays even at Opacity 0 or with no words:
            // its box is how it is found again.
            $0.isActive(at: model.currentTime, total: model.totalDuration)
                && ($0.overlay.hasVisibleEffect || $0.id == model.selectedOverlayID)
        }
    }

    private var selected: PhotoOverlay? {
        guard let id = model.selectedOverlayID else { return nil }
        return live.first { $0.id == id }?.overlay
    }

    private var isLocked: Bool {
        guard let id = model.selectedOverlayID else { return false }
        return model.isLaneLocked(.overlay(model.overlayLaneAssignment[id] ?? 0)) || model.isFrameTrimming
    }

    var body: some View {
        let live = self.live
        ZStack(alignment: .topLeading) {
            Canvas { context, canvasSize in
                context.withCGContext { cg in
                    cg.translateBy(x: 0, y: canvasSize.height)
                    cg.scaleBy(x: 1, y: -1)
                    draw(live, in: cg)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // Clicks only where there is something to take: an empty stage
            // stays the player's.
            if !live.isEmpty || model.selectedOverlayID != nil {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged(changed).onEnded { _ in ended() })
                    // Double-click a title: its words, ready to type.
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        guard let overlay = selected, overlay.kind == .text, !isLocked else { return }
                        NotificationCenter.default.post(name: .macVideoEditTitleWords, object: overlay.id)
                    })
                    .accessibilityHidden(true)
                    // The layer can go mid-drag (the playhead leaves the
                    // title, an undo): the drag's undo step closes with it.
                    .onDisappear { ended() }
            }
            if let overlay = selected {
                selectionBox(overlay)
            }
            ForEach(live) { timed in
                // VoiceOver: each title on the frame is an element.
                let box = box(timed.overlay)
                Color.clear
                    .frame(width: max(1, box.width), height: max(1, box.height))
                    .position(view(timed.overlay.center))
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(timed.overlay.kind == .text ? timed.overlay.text : String(localized: "Sticker", comment: "Mac Video Studio stage: a sticker, VoiceOver"))
                    .accessibilityAddTraits(timed.id == model.selectedOverlayID ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.selectOverlay(timed.id) }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .task(id: live.compactMap(\.overlay.imageID)) { await loadImages(live) }
    }

    // MARK: Drawing

    private func draw(_ live: [TimedOverlay], in context: CGContext) {
        let point: (NormalizedPoint) -> CGPoint = { CGPoint(x: size.width * $0.x, y: size.height * (1 - $0.y)) }
        for timed in live {
            let anim = timed.animationTransform(at: model.currentTime, total: model.totalDuration)
            guard anim.opacity > 0.001, anim.scale > 0.0001 else { continue }
            // The kit's draw sets the alpha to the layer's opacity (replaces,
            // not multiplies): the fade rides on that.
            var overlay = timed.overlay
            overlay.opacity *= anim.opacity
            context.saveGState()
            if anim.scale != 1 || anim.translation != .zero {
                let cx = size.width * overlay.center.x, cy = size.height * (1 - overlay.center.y)
                context.translateBy(x: cx + anim.translation.width * size.width, y: cy - anim.translation.height * size.height)
                context.scaleBy(x: CGFloat(anim.scale), y: CGFloat(anim.scale))
                context.translateBy(x: -cx, y: -cy)
            }
            switch overlay.kind {
            case .text:
                TextOverlayLayout.drawText(overlay, resolvedText: overlay.text, in: context, extent: extent, shortEdge: shortEdge, point: point)
            case .image:
                if let id = overlay.imageID, let image = images[id] {
                    TextOverlayLayout.drawImage(overlay, image: image, in: context, extent: extent, shortEdge: shortEdge, point: point)
                }
            case .shape, .magnifier, .drawing:
                // Photo-editor markup: the studio never makes these and
                // export does not draw them, so neither does the stage.
                break
            }
            context.restoreGState()
        }
    }

    /// Stickers decode off the main actor, at most the stage's pixels.
    private func loadImages(_ live: [TimedOverlay]) async {
        for id in live.compactMap(\.overlay.imageID) where images[id] == nil {
            let url = model.overlayImages.url(for: id)
            let decoded = await Task.detached(priority: .userInitiated) { StickerImage(Self.decode(url)) }.value
            guard !Task.isCancelled, let image = decoded.image else { continue }
            images[id] = image
        }
    }

    nonisolated private static func decode(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary)
    }

    // MARK: Geometry

    private func view(_ point: NormalizedPoint) -> CGPoint {
        CGPoint(x: CGFloat(point.x) * size.width, y: CGFloat(point.y) * size.height)
    }

    /// The layer's box in view points, before its turn.
    private func box(_ overlay: PhotoOverlay) -> CGSize {
        switch overlay.kind {
        case .text:
            return TextOverlayLayout.textContentSize(for: overlay, resolvedText: overlay.text, extent: extent, shortEdge: shortEdge)
        case .image:
            if let id = overlay.imageID, let image = images[id] {
                return TextOverlayLayout.imageContentSize(for: overlay, image: image, shortEdge: shortEdge)
            }
            let side = CGFloat(overlay.size) * shortEdge
            return CGSize(width: side, height: side)
        case .shape, .magnifier, .drawing:
            return .zero
        }
    }

    /// `point` in the layer's own unturned space, centred on it.
    private func local(_ overlay: PhotoOverlay, _ point: CGPoint) -> CGPoint {
        let center = view(overlay.center)
        let angle = -overlay.rotationDegrees * .pi / 180
        let dx = point.x - center.x, dy = point.y - center.y
        return CGPoint(x: dx * cos(angle) - dy * sin(angle), y: dx * sin(angle) + dy * cos(angle))
    }

    private func contains(_ overlay: PhotoOverlay, _ point: CGPoint) -> Bool {
        let p = local(overlay, point), half = box(overlay)
        return abs(p.x) <= max(12, half.width / 2 + Metrics.boxInset) && abs(p.y) <= max(12, half.height / 2 + Metrics.boxInsetY)
    }

    private func isOnCorner(_ overlay: PhotoOverlay, _ point: CGPoint) -> Bool {
        let p = local(overlay, point), size = box(overlay)
        let hx = size.width / 2 + Metrics.boxInset, hy = size.height / 2 + Metrics.boxInsetY
        return abs(abs(p.x) - hx) <= 6 && abs(abs(p.y) - hy) <= 6
    }

    private func isOnKnob(_ overlay: PhotoOverlay, _ point: CGPoint) -> Bool {
        let p = local(overlay, point), size = box(overlay)
        let knobY = -(size.height / 2 + Metrics.boxInsetY + Metrics.knobStem + 2)
        return hypot(p.x, p.y - knobY) <= 9
    }

    // MARK: Clicks and drags

    private var padDiagonal: CGFloat { hypot(Metrics.boxInset, Metrics.boxInsetY) }

    private func isLaneLocked(_ id: UUID) -> Bool {
        model.isLaneLocked(.overlay(model.overlayLaneAssignment[id] ?? 0))
    }

    private func changed(_ value: DragGesture.Value) {
        // An open frame trim owns the studio until ✓ or ✕ (FS-12.17).
        guard !model.isFrameTrimming else { return }
        if grab == nil {
            let start = value.startLocation
            if let overlay = selected, !isLocked, isOnKnob(overlay, start) {
                grab = .rotate(overlay.id)
            } else if let overlay = selected, !isLocked, isOnCorner(overlay, start) {
                let center = view(overlay.center)
                // From the words' own corner, not the padded box's, so the
                // corner stays under the pointer.
                grab = .resize(overlay.id, start: overlay.size, from: max(1, hypot(start.x - center.x, start.y - center.y) - padDiagonal))
            } else if let hit = live.reversed().first(where: { contains($0.overlay, start) }) {
                // A locked lane's title is not picked on the frame, as on the timeline.
                if isLaneLocked(hit.id) {
                    grab = .empty
                } else {
                    if model.selectedOverlayID != hit.id { model.selectOverlay(hit.id) }
                    grab = .move(hit.id, start: hit.overlay.center)
                }
            } else {
                // Empty frame: the selection goes, as an empty part of the timeline.
                if model.selectedOverlayID != nil { model.selectOverlay(nil) }
                grab = .empty
            }
        }
        // A click is not an edit: the undo step opens once the pointer moves.
        if case .empty = grab { return }
        guard grab != nil, hypot(value.translation.width, value.translation.height) >= 3 else { return }
        if !model.isOverlayGestureActive, model.selectedOverlayID != nil {
            // A title field holding its own undo step lets go first, and the
            // drag gets a step of its own.
            if NSApp.keyWindow?.firstResponder is NSText {
                NSApp.keyWindow?.makeFirstResponder(nil)
                model.endUndoGroup()
            }
            model.beginOverlayGesture()
        }
        switch grab {
        case let .move(id, start):
            guard id == model.selectedOverlayID else { return }
            var x = start.x + Double(value.translation.width / size.width)
            let y = start.y + Double(value.translation.height / size.height)
            var yy = y
            if abs(x - 0.5) < Metrics.centerSnap { x = 0.5 }
            if abs(yy - 0.5) < Metrics.centerSnap { yy = 0.5 }
            model.moveSelectedOverlay(toCenter: NormalizedPoint(x: min(1, max(0, x)), y: min(1, max(0, yy))))
        case let .resize(id, start, from):
            guard id == model.selectedOverlayID, let overlay = selected else { return }
            let center = view(overlay.center)
            let now = max(1, hypot(value.location.x - center.x, value.location.y - center.y) - padDiagonal)
            model.setSelectedOverlaySize(MacVideoOverlayCanvas.sizeRange(overlay.kind).clamped(start * Double(now / from)))
        case let .rotate(id):
            guard id == model.selectedOverlayID, let overlay = selected else { return }
            let center = view(overlay.center)
            var degrees = atan2(value.location.x - center.x, -(value.location.y - center.y)) * 180 / .pi
            // Lands on every 45° within 3°, as on iOS.
            let nearest = (degrees / 45).rounded() * 45
            if abs(degrees - nearest) < 3 { degrees = nearest }
            model.setSelectedOverlayRotation(degrees)
        case .empty, nil:
            break
        }
    }

    private func ended() {
        model.endOverlayGesture()
        grab = nil
    }

    /// Size's range — the iPad text panel's (0.02…0.4) for a title.
    static func sizeRange(_ kind: PhotoOverlayKind) -> ClosedRange<Double> {
        kind == .text ? 0.02...0.4 : 0.05...1
    }

    // MARK: Selection

    private func selectionBox(_ overlay: PhotoOverlay) -> some View {
        let content = box(overlay)
        let width = content.width + 2 * Metrics.boxInset, height = content.height + 2 * Metrics.boxInsetY
        let center = view(overlay.center)
        let isCentered = abs(overlay.center.x - 0.5) < 0.0005
        return ZStack(alignment: .topLeading) {
            // Board: a dashed yellow line down the middle while the layer sits on it.
            if isCentered {
                Path { path in
                    path.move(to: CGPoint(x: size.width / 2, y: 0))
                    path.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                }
                .stroke(MacTheme.Editor.centerGuide, style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                .allowsHitTesting(false)
            }
            ZStack {
                // Board: a 1px dark spread outside the white line, so it reads on white.
                Rectangle()
                    .strokeBorder(Color.black.opacity(0.25), lineWidth: 1)
                    .frame(width: width + 2, height: height + 2)
                Rectangle()
                    .strokeBorder(Color.white, lineWidth: 1.5)
                    .frame(width: width, height: height)
                ForEach(0..<8, id: \.self) { index in
                    let x = [0, 0.5, 1, 1, 1, 0.5, 0, 0][index], y = [0, 0, 0, 0.5, 1, 1, 1, 0.5][index]
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.black.opacity(0.5)))
                        .frame(width: Metrics.handle, height: Metrics.handle)
                        .offset(x: (x - 0.5) * width, y: (y - 0.5) * height)
                }
                Rectangle().fill(Color.white).frame(width: 1, height: Metrics.knobStem)
                    .offset(y: -height / 2 - Metrics.knobStem / 2)
                Circle().fill(Color.white)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.5)))
                    .frame(width: Metrics.knob, height: Metrics.knob)
                    .offset(y: -height / 2 - Metrics.knobStem - 2)
            }
            .rotationEffect(.degrees(overlay.rotationDegrees))
            .position(center)
            .allowsHitTesting(false)
            .opacity(isLocked ? 0.5 : 1)
            // "Centered · Size 12% · 0°": 8 right of the box, 2 under it;
            // left of the box when it would run off the frame. Its own
            // full-frame layer, so its place never moves the box.
            let label = MacVideoOverlayCanvas.poseLabel(overlay)
            let right = center.x + width / 2 + 8
            let top = min(size.height - 24, center.y + height / 2 + 2)
            let chipWidth = CGFloat(label.count) * 6.6 + 16
            // Right of the box; else left of it; a box the frame's width
            // keeps the chip inside the frame, under the box.
            let chipX = right + chipWidth <= size.width ? right
                : max(4, min(size.width - chipWidth - 4, center.x - width / 2 - 8 - chipWidth))
            Text(verbatim: label)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
                .fixedSize()
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .offset(x: chipX, y: top)
                .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    static func poseLabel(_ overlay: PhotoOverlay) -> String {
        let size = String(localized: "Size \(Int((overlay.size * 100).rounded()))%", comment: "Mac Video Studio stage: a title's size as a share of the frame")
        let angle = "\(Int(overlay.rotationDegrees.rounded()))°"
        guard abs(overlay.center.x - 0.5) < 0.0005 else { return "\(size) · \(angle)" }
        return String(localized: "Centered", comment: "Mac Video Studio stage: the title sits on the frame's middle") + " · \(size) · \(angle)"
    }
}

private extension ClosedRange where Bound == Double {
    func clamped(_ value: Double) -> Double { Swift.min(upperBound, Swift.max(lowerBound, value)) }
}

/// A decoded sticker across the hop back to the main actor (CGImage is
/// immutable once made).
private struct StickerImage: @unchecked Sendable {
    let image: CGImage?
    init(_ image: CGImage?) { self.image = image }
}

extension Notification.Name {
    /// The selected title's words field takes the keys, words selected
    /// (Add Text, a double-click on the title). Object: the overlay's id.
    static let macVideoEditTitleWords = Notification.Name("macVideoEditTitleWords")
}
