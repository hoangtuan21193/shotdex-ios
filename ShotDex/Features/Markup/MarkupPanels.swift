import PencilKit
import ShotDexKit
import SwiftUI

typealias MarkupKind = EditorMarkupPhonePanel.Choice

/// "Add a layer": eleven kinds, one tap each (FS-05.01 §6).
struct MarkupTiles: View {
    let metrics: MarkupMetrics
    let add: (MarkupKind) -> Void

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: AppTheme.Spacing.sm), count: metrics.tileColumns),
            spacing: AppTheme.Spacing.sm
        ) {
            ForEach(EditorMarkupPhonePanel.gridOrder, id: \.self) { kind in
                Button { add(kind) } label: { tile(kind) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Add \(kind.title)", comment: "Markup, VoiceOver: adds a layer of this kind"))
            }
        }
        .padding(.horizontal, metrics.row.inset)
        .padding(.bottom, AppTheme.Spacing.sm)
    }

    private func tile(_ kind: MarkupKind) -> some View {
        VStack(spacing: AppTheme.Spacing.xs) {
            Image(systemName: kind.systemImage).font(EditorTheme.font(.headline))
            Text(kind == .shape(.speechBubble) ? String(localized: "Bubble", comment: "Markup: tile that adds a speech bubble") : kind.title)
                .font(EditorTheme.font(metrics.layout == .panel ? .footnote : .caption, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(EditorLayoutMetrics.editorPanelRowMinimumScale)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: metrics.tileHeight)
        .markupBox()
    }
}

/// The layer in hand: its tile, its name over what it is; the name opens the
/// list of layers.
struct MarkupLayerHeader: View {
    @Environment(\.theme) private var theme
    let model: MarkupModel
    let chrome: MarkupChrome
    let metrics: MarkupMetrics
    let actions: MarkupActions

    var body: some View {
        HStack(spacing: 0) {
            if let layer = model.selectedLayer {
                EditorLayerThumbnail(overlay: layer, side: MarkupPanelMetrics.thumbnail)
                    .accessibilityHidden(true)
                    .padding(.trailing, AppTheme.Spacing.sm)
                Button {
                    withAnimation(EditorTheme.animation) { chrome.panel = chrome.panel == .layers ? .settings : .layers }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: AppTheme.Spacing.xs) {
                            Text(verbatim: model.displayName(of: layer))
                                .font(EditorTheme.font(.subhead, weight: .semibold))
                                .lineLimit(1)
                            Image(systemName: chrome.panel == .layers ? "chevron.up" : "chevron.down")
                                .font(EditorTheme.font(.tiny, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        Text(verbatim: kind(of: layer))
                            .font(EditorTheme.font(.footnote))
                            .foregroundStyle(theme.tools.secondaryText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: MarkupPanelMetrics.headerHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(model.displayName(of: layer)), \(kind(of: layer)), show layers", comment: "Markup, VoiceOver: name and kind of the layer; the button opens the list of layers"))
            }
            if metrics.layout == .panel {
                Button {
                    chrome.panel = .add
                } label: {
                    Image(systemName: "plus")
                        .font(EditorTheme.font(.subhead, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: MarkupPanelMetrics.headerButton, height: MarkupPanelMetrics.headerButton)
                        .markupBox()
                        .minimumHitTarget(drawnHeight: MarkupPanelMetrics.headerButton)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add a layer", comment: "Markup: the grid of layers to add, and the button that opens it"))
                .padding(.leading, AppTheme.Spacing.sm + 2)
            }
            MarkupLayerMenu(model: model, actions: actions, side: MarkupPanelMetrics.headerButton)
                .padding(.leading, AppTheme.Spacing.lg)
                .padding(.trailing, metrics.layout == .panel ? 2 : 0)
        }
        .padding(.leading, metrics.row.inset)
        .padding(.trailing, metrics.row.inset + (metrics.layout == .rail ? 2 : 0))
        .frame(height: MarkupPanelMetrics.headerHeight)
    }

    private func kind(of layer: PhotoOverlay) -> String {
        layer.kind == .drawing ? MarkupInk(layer.drawing, pen: chrome.pen).name : MarkupModel.kindName(of: layer)
    }
}

/// The ink of a drawing layer and how many strokes it has.
struct MarkupInk: Equatable {
    let name: String
    let strokes: Int
    var color: OverlayColor?

    @MainActor
    init(_ drawing: PhotoDrawing?, pen: EditorDrawSession) {
        let strokes = drawing.flatMap { try? PKDrawing(data: $0.data) }?.strokes ?? []
        self.strokes = strokes.count
        guard let last = strokes.last else {
            name = pen.ink.title
            color = pen.color
            return
        }
        name = (EditorDrawInk.allCases.first { $0.pkType == last.ink.inkType } ?? .pen).title
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        if last.ink.color.getRed(&red, green: &green, blue: &blue, alpha: nil) {
            color = OverlayColor(red: Double(red), green: Double(green), blue: Double(blue))
        }
    }
}

/// Every layer, front to back. The tile is the handle: drag it to restack.
struct MarkupLayerList: View {
    let model: MarkupModel
    let chrome: MarkupChrome
    let metrics: MarkupMetrics
    let pick: (UUID) -> Void

    @State private var dragged: UUID?
    @State private var offset: CGFloat = 0

    private var rowHeight: CGFloat { metrics.layout == .inspector ? 52 : MarkupPanelMetrics.headerHeight }
    private static let gap: CGFloat = 2

    var body: some View {
        let layers = Array(model.recipe.overlays.reversed())
        VStack(spacing: Self.gap) {
            ForEach(Array(layers.enumerated()), id: \.element.id) { index, layer in
                MarkupLayerRow(
                    model: model, chrome: chrome, layer: layer, height: rowHeight,
                    isSelected: model.selectedLayerID == layer.id,
                    pick: { pick(layer.id) },
                    drag: drag(layer.id, from: index, of: layers.count),
                    restack: { step in
                        let to = index + step
                        guard layers.indices.contains(to) else { return }
                        model.moveLayers(fromDisplay: [index], toDisplay: step < 0 ? to : to + 1)
                    }
                )
                .id(layer.id)
                .offset(y: dragged == layer.id ? offset : 0)
                .zIndex(dragged == layer.id ? 1 : 0)
            }
        }
        .padding(.horizontal, AppTheme.Spacing.sm)
    }

    private func drag(_ id: UUID, from index: Int, of count: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                dragged = id
                offset = value.translation.height
            }
            .onEnded { value in
                let to = EditorLayerOrder.destination(
                    from: index, offset: value.translation.height, rowHeight: rowHeight + Self.gap, count: count
                )
                withAnimation(EditorTheme.animation) {
                    dragged = nil
                    offset = 0
                    if to != index {
                        model.moveLayers(fromDisplay: [index], toDisplay: EditorLayerOrder.moveOffset(from: index, to: to))
                    }
                }
            }
    }
}

private struct MarkupLayerRow<Drag: Gesture>: View {
    @Environment(\.theme) private var theme
    let model: MarkupModel
    let chrome: MarkupChrome
    let layer: PhotoOverlay
    let height: CGFloat
    let isSelected: Bool
    let pick: () -> Void
    let drag: Drag
    let restack: (Int) -> Void

    var body: some View {
        let name = model.displayName(of: layer)
        let ink = layer.kind == .drawing ? MarkupInk(layer.drawing, pen: chrome.pen) : nil
        HStack(spacing: 0) {
            EditorLayerThumbnail(overlay: layer, side: MarkupPanelMetrics.thumbnail, tint: tint(ink))
                .padding(.horizontal, AppTheme.Spacing.sm)
                .frame(height: height)
                .contentShape(Rectangle())
                .gesture(drag)
                .accessibilityHidden(true)
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name)
                        .font(EditorTheme.font(.subhead, weight: .semibold))
                        .foregroundStyle(.white)
                    if layer.isMissingImage {
                        MarkupMissingFile()
                    } else {
                        Text(verbatim: detail(ink))
                            .font(EditorTheme.font(.footnote))
                            .foregroundStyle(theme.tools.secondaryText)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, AppTheme.Spacing.xs / 2)
            .accessibilityLabel(Text(verbatim: "\(name), \(layer.isMissingImage ? String(localized: "Missing file") : detail(ink))"))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAction(named: Text("Move Up", comment: "Markup, VoiceOver: one place toward the front")) { restack(-1) }
            .accessibilityAction(named: Text("Move Down", comment: "Markup, VoiceOver: one place toward the back")) { restack(1) }
            Button {
                model.toggleVisibility(layer.id)
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .font(EditorTheme.font(.subhead))
                    .foregroundStyle(theme.tools.secondaryText)
                    .frame(width: AppTheme.Size.minTouch, height: height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(layer.isVisible
                ? Text("Hide \(name)", comment: "Markup, VoiceOver: hide this layer")
                : Text("Show \(name)", comment: "Markup, VoiceOver: show this layer"))
        }
        .background(isSelected ? theme.tools.chipSelected : .clear, in: RoundedRectangle.app(AppTheme.Radius.sm))
    }

    private func tint(_ ink: MarkupInk?) -> Color? {
        switch layer.kind {
        case .shape: MarkupPalette.color(layer.fill)
        case .drawing: ink?.color.map(MarkupPalette.color)
        default: nil
        }
    }

    /// "Text · System 96 px", "Orange · 3 px", "Pen · 2 strokes".
    private func detail(_ ink: MarkupInk?) -> String {
        let shortEdge = model.shortEdgePixels
        switch layer.kind {
        case .text:
            let font = layer.fontFamilyName.isEmpty ? OverlayFontChoice.system.displayName : layer.fontFamilyName
            return "\(MarkupModel.kindName(of: layer)) · \(font) \(TextOverlaySizeStep.label(for: layer.size, shortEdge: shortEdge))"
        case .shape:
            let filled = layer.isFilled && layer.shapeStyle.supportsFill
            let line = filled ? String(localized: "Filled") : MarkupValue.strokeText(layer.strokeWidth, shortEdge: shortEdge)
            return "\(MarkupPalette.name(layer.fill)) · \(line)"
        case .magnifier:
            return MarkupValue.zoom.text(layer, shortEdge: shortEdge)
        case .image:
            return MarkupModel.kindName(of: layer)
        case .drawing:
            guard let ink else { return "" }
            return "\(ink.name) · \(String(localized: "\(ink.strokes) strokes", comment: "Markup: how many lines a drawing layer has"))"
        }
    }
}

/// `⋯`: what is done to the layer in hand, then to all of them.
struct MarkupLayerMenu: View {
    @Environment(\.theme) private var theme
    let model: MarkupModel
    let actions: MarkupActions
    let side: CGFloat

    var body: some View {
        Menu {
            if let layer = model.selectedLayer {
                Section {
                    Button(action: actions.rename) { Label("Rename", systemImage: "pencil") }
                    Button { model.duplicate(layer.id) } label: { Label("Duplicate", systemImage: "square.on.square") }
                    Button { model.toggleVisibility(layer.id) } label: {
                        layer.isVisible ? Label("Hide", systemImage: "eye.slash") : Label("Show", systemImage: "eye")
                    }
                    Button { model.move(layer.id, forward: true) } label: { Label("Bring Forward", systemImage: "square.2.layers.3d.top.filled") }
                        .disabled(!model.canMove(layer.id, forward: true))
                    Button { model.move(layer.id, forward: false) } label: { Label("Send Backward", systemImage: "square.2.layers.3d.bottom.filled") }
                        .disabled(!model.canMove(layer.id, forward: false))
                }
                Section {
                    if layer.kind == .image {
                        Button(action: actions.replaceImage) { Label("Replace Image", systemImage: "photo") }
                    }
                    if layer.kind == .drawing {
                        Button { model.clearStrokes(layer.id) } label: { Label("Clear Strokes", systemImage: "eraser") }
                            .disabled(layer.drawing == nil)
                    }
                    Button(action: actions.savePreset) { Label("Save as Preset", systemImage: "signature") }
                }
                Section {
                    Button(role: .destructive) { model.delete(layer.id) } label: { Label("Delete", systemImage: "trash") }
                    Button(role: .destructive, action: actions.removeAll) { Label("Remove All Layers", systemImage: "trash") }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(EditorTheme.font(.button, weight: .semibold))
                .foregroundStyle(model.selectedLayer == nil ? theme.tools.glyphDisabled : .white)
                .frame(width: side, height: side)
                .minimumHitTarget(drawnHeight: side)
        }
        .menuOrder(.fixed)
        .tint(.white)
        .disabled(model.selectedLayer == nil)
        .accessibilityLabel(Text("Layer actions", comment: "Markup, VoiceOver: the menu of a layer"))
    }
}

struct MarkupPresetsButton: View {
    let height: CGFloat
    var width: CGFloat = 72
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Text("Presets", comment: "Markup: opens the saved sets of layers")
                .font(EditorTheme.font(.subhead, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(minWidth: width, alignment: .trailing)
                .frame(height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
