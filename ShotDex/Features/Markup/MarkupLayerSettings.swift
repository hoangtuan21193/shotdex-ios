import ShotDexKit
import SwiftUI

/// What a panel asks the screen to do: things that open a sheet, an alert or
/// the field over the photo.
struct MarkupActions {
    let add: (MarkupKind) -> Void
    let openPresets: () -> Void
    let pickFont: () -> Void
    let replaceImage: () -> Void
    let rename: () -> Void
    let savePreset: () -> Void
    let removeAll: () -> Void
}

/// The rows of the selected layer, on every device (FS-05.01 §6).
struct MarkupLayerSettings: View {
    @Environment(\.theme) private var theme
    let model: MarkupModel
    let chrome: MarkupChrome
    let metrics: MarkupMetrics
    let actions: MarkupActions

    @FocusState private var isTyping: Bool
    @State private var isTypingPixels = false
    @State private var typedPixels = ""

    var body: some View {
        Group {
            if let palette = chrome.colorPalette {
                EditorColorPalettePanel(chrome: chrome, request: palette)
            } else if let layer = model.selectedLayer {
                if layer.kind == .drawing {
                    MarkupDrawRows(model: model, chrome: chrome, metrics: metrics)
                } else {
                    rows(layer)
                }
            }
        }
        .environment(\.editorUsesPanelStyle, true)
        .environment(\.editorPanelRowMetrics, metrics.row)
        .environment(\.editorPanelScrolls, false)
        .alert(Text("Text Size", comment: "Markup: alert to type a text size"), isPresented: $isTypingPixels) {
            TextField("Pixels", text: $typedPixels).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Set", action: applyTypedPixels)
        } message: {
            Text("Size in pixels of this photo, \(pixelRange.lowerBound) to \(pixelRange.upperBound).")
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func rows(_ layer: PhotoOverlay) -> some View {
        let values = MarkupRow.rows(for: layer, first: metrics.first)
        VStack(spacing: 0) {
            if layer.kind == .text {
                textHead(layer)
                let sliders = values.filter { ![.font, .color, .content, .style].contains($0) }
                if metrics.layout == .split {
                    // The photo's caption is typed on the photo too: the
                    // sliders in sight come first.
                    list(Array(sliders.prefix(metrics.first.count)), layer)
                    contentRow(layer)
                    list(Array(sliders.dropFirst(metrics.first.count)), layer)
                } else {
                    list(sliders, layer)
                }
            } else {
                list(values, layer)
            }
        }
    }

    /// Two rows a line on the Duo held upright, which is wide and short.
    @ViewBuilder
    private func list(_ rows: [MarkupRow], _ layer: PhotoOverlay) -> some View {
        if metrics.layout == .split {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 2), spacing: 0) {
                ForEach(rows, id: \.self) { row($0, layer) }
            }
        } else {
            ForEach(rows, id: \.self) { row($0, layer) }
        }
    }

    @ViewBuilder
    private func row(_ row: MarkupRow, _ layer: PhotoOverlay) -> some View {
        switch row {
        case .font: fontRow(layer)
        case .content: contentRow(layer)
        case .style: styleRow(layer)
        case .size: sizeRow(layer)
        case .color:
            colorRow(layer.kind == .magnifier
                ? String(localized: "Rim Color", comment: "Markup: the color of the ring around a magnifier")
                : String(localized: "Color", comment: "Markup: a row of colors"), \.fill, layer)
        case .outlineColor:
            colorRow(String(localized: "Outline", comment: "Markup: a slider, the line around text"), \.outlineColor, layer)
        case .shape: shapeRow(layer)
        case .filled:
            EditorToggleRow(title: String(localized: "Filled", comment: "Markup: the shape is filled, not outlined"), isOn: layer.isFilled) { isFilled in
                model.updateSelectedLayer { $0.isFilled = isFilled }
            }
        case .chooseImage:
            MarkupImageRow(isMissing: layer.isMissingImage, metrics: metrics, choose: actions.replaceImage)
        case .value(let value): slider(value, layer)
        }
    }

    // MARK: Text

    @ViewBuilder
    private func textHead(_ layer: PhotoOverlay) -> some View {
        switch metrics.layout {
        case .panel:
            fontRow(layer)
            row(.color, layer)
            contentRow(layer)
            styleRow(layer)
        case .rail:
            fontRow(layer)
            row(.color, layer)
            contentField(layer).padding(.horizontal, metrics.row.inset).padding(.vertical, AppTheme.Spacing.xs)
            styleRow(layer).padding(.vertical, AppTheme.Spacing.xs / 2)
            sizeRow(layer).padding(.bottom, AppTheme.Spacing.xs + 1)
        case .split:
            HStack(spacing: 0) {
                fontRow(layer)
                row(.color, layer).padding(.leading, MarkupPanelMetrics.splitGutter)
            }
            styleRow(layer).padding(.top, AppTheme.Spacing.sm).padding(.bottom, AppTheme.Spacing.xs + 1)
        case .inspector:
            VStack(spacing: AppTheme.Spacing.sm) {
                contentField(layer)
                fontMenuRow(layer)
            }
            .padding(.horizontal, metrics.row.inset)
            .padding(.bottom, AppTheme.Spacing.sm)
            styleRow(layer)
            sizeRow(layer).padding(.top, AppTheme.Spacing.sm + 2)
            row(.color, layer).padding(.top, AppTheme.Spacing.sm + 2).padding(.bottom, AppTheme.Spacing.xs + 1)
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(metrics.row.labelFont)
            .foregroundStyle(theme.tools.panelText)
            .lineLimit(1)
            .minimumScaleFactor(EditorLayoutMetrics.editorPanelRowMinimumScale)
            .frame(width: metrics.row.labelWidth, alignment: .leading)
            .accessibilityHidden(true)
    }

    private func fontRow(_ layer: PhotoOverlay) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            label("Font")
            Button(action: actions.pickFont) {
                HStack(spacing: AppTheme.Spacing.sm) {
                    fontName(layer)
                    Spacer(minLength: 0)
                    DisclosureChevron(.tool)
                }
                .frame(height: MarkupPanelMetrics.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(fontLabel(layer))
        }
        .padding(.horizontal, metrics.row.inset)
    }

    /// The iPad's font box, as wide as the inspector.
    private func fontMenuRow(_ layer: PhotoOverlay) -> some View {
        Button(action: actions.pickFont) {
            HStack(spacing: AppTheme.Spacing.sm) {
                fontName(layer)
                Spacer(minLength: 0)
                MenuChevron(.tool, compact: true)
            }
            .padding(.horizontal, AppTheme.Spacing.md + 2)
            .frame(height: metrics.chipHeight)
            .markupBox()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fontLabel(layer))
    }

    @ViewBuilder
    private func fontName(_ layer: PhotoOverlay) -> some View {
        let resolved = TextOverlayLayout.resolvedFont(for: layer, pointSize: EditorTheme.Step.subhead.rawValue)
        Text(verbatim: Self.fontName(layer))
            .font(Font(resolved.font))
            .foregroundStyle(.white)
            .lineLimit(1)
        if resolved.didSubstitute {
            // Never silent: the text is set in another face than the one asked for.
            Text("Unavailable")
                .font(EditorTheme.font(.tiny, weight: .bold))
                .foregroundStyle(DataColors.clipping)
        }
    }

    private static func fontName(_ layer: PhotoOverlay) -> String {
        if layer.fontPostScriptName.isEmpty { return OverlayFontChoice.system.displayName }
        return layer.fontFamilyName.isEmpty ? layer.fontPostScriptName : layer.fontFamilyName
    }

    private func fontLabel(_ layer: PhotoOverlay) -> Text {
        let isMissing = TextOverlayLayout.resolvedFont(for: layer, pointSize: EditorTheme.Step.subhead.rawValue).didSubstitute
        return isMissing
            ? Text("Font, \(Self.fontName(layer)), Unavailable", comment: "Markup, VoiceOver: the font of a text layer is not on this device")
            : Text("Font, \(Self.fontName(layer))", comment: "Markup, VoiceOver: the font of a text layer")
    }

    private func contentRow(_ layer: PhotoOverlay) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            label("Content")
            Button(action: model.beginTextEntry) {
                HStack(spacing: AppTheme.Spacing.sm) {
                    Text(verbatim: layer.text.replacingOccurrences(of: "\n", with: " "))
                        .font(EditorTheme.font(.subhead))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    DisclosureChevron(.tool)
                }
                .frame(height: MarkupPanelMetrics.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Content, \(layer.text)", comment: "Markup, VoiceOver: what a text layer says"))
        }
        .padding(.horizontal, metrics.row.inset)
    }

    /// Typed straight into the panel where there is room for it. One visit to
    /// the field is one Undo step.
    private func contentField(_ layer: PhotoOverlay) -> some View {
        TextField(
            String(localized: "Type a caption", comment: "Markup: placeholder of an empty text layer"),
            text: Binding(get: { layer.text }, set: { text in model.updateSelectedLayer { $0.text = text } }),
            axis: .vertical
        )
        .lineLimit(1...4)
        .font(EditorTheme.font(metrics.layout == .inspector ? .button : .subhead))
        .foregroundStyle(.white)
        .tint(theme.accent)
        .focused($isTyping)
        .onChange(of: isTyping) { _, isTyping in
            isTyping ? model.beginGesture(.value) : model.endGesture(.value)
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .padding(.vertical, AppTheme.Spacing.sm)
        .frame(minHeight: metrics.layout == .inspector ? metrics.chipHeight : MarkupPanelMetrics.rowHeight)
        .markupBox()
        .accessibilityLabel(Text("Content", comment: "Markup, VoiceOver: the field with what a text layer says"))
        .toolbar {
            if isTyping {
                ToolbarItemGroup(placement: .keyboard) { MarkupTokenBar(values: model.tokens) }
            }
        }
    }

    /// B I U · alignment, and the size beside them where they fit in a line.
    private func styleRow(_ layer: PhotoOverlay) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: EditorStripLayout.styleChipGap) {
                styleChip(Text("Bold"), layer.isBold, \.isBold) { Text(verbatim: "B").fontWeight(.bold) }
                styleChip(Text("Italic"), layer.isItalic, \.isItalic) { Text(verbatim: "I").font(EditorTheme.font(.callout, design: .serif)).italic() }
                styleChip(Text("Underline"), layer.isUnderlined, \.isUnderlined) { Text(verbatim: "U").underline() }
            }
            if metrics.layout == .panel || metrics.layout == .split {
                alignment(layer).padding(.leading, AppTheme.Spacing.md)
                Spacer(minLength: AppTheme.Spacing.sm)
                stepper(layer)
            } else {
                Spacer(minLength: AppTheme.Spacing.sm)
                alignment(layer)
            }
        }
        .padding(.horizontal, metrics.row.inset)
        .frame(height: metrics.layout == .inspector ? metrics.chipHeight : MarkupPanelMetrics.rowHeight)
    }

    private func styleChip(
        _ name: Text, _ isOn: Bool, _ key: WritableKeyPath<PhotoOverlay, Bool>, @ViewBuilder glyph: () -> Text
    ) -> some View {
        Button {
            model.updateSelectedLayer { $0[keyPath: key].toggle() }
        } label: {
            glyph()
                .font(EditorTheme.font(.callout, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: metrics.chipWidth, height: metrics.chipHeight)
                .markupBox(isOn: isOn)
                .minimumHitTarget(drawnHeight: metrics.chipHeight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func alignment(_ layer: PhotoOverlay) -> some View {
        HStack(spacing: 0) {
            ForEach(OverlayTextAlignment.allCases) { alignment in
                let isOn = layer.alignment == alignment
                Button {
                    model.updateSelectedLayer { $0.alignment = alignment }
                } label: {
                    Image(systemName: alignment.systemImage)
                        .font(EditorTheme.font(.body, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: metrics.alignWidth, height: metrics.chipHeight)
                        .markupBox(isOn: isOn, idle: .clear)
                        .minimumHitTarget(drawnHeight: metrics.chipHeight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(alignment.accessibilityName)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .markupBox()
    }

    private func sizeRow(_ layer: PhotoOverlay) -> some View {
        HStack(spacing: 0) {
            Text("Size")
                .font(metrics.layout == .inspector ? EditorTheme.font(.headline) : metrics.row.labelFont)
                .foregroundStyle(metrics.layout == .inspector ? .white : theme.tools.panelText)
            Spacer(minLength: AppTheme.Spacing.sm)
            stepper(layer)
        }
        .padding(.horizontal, metrics.row.inset)
        .frame(height: metrics.layout == .inspector ? metrics.chipHeight : MarkupPanelMetrics.rowHeight)
    }

    /// − 96 px +: a step is 1% of the photo's short edge; the number opens
    /// an exact one.
    private func stepper(_ layer: PhotoOverlay) -> some View {
        let size = TextOverlaySizeStep.label(for: layer.size, shortEdge: model.shortEdgePixels)
        return HStack(spacing: 0) {
            stepButton("minus", Text("Smaller"), -1, layer)
            Button {
                typedPixels = String(TextOverlaySizeStep.pixels(for: layer.size, shortEdge: model.shortEdgePixels))
                isTypingPixels = true
            } label: {
                Text(verbatim: size)
                    .font(EditorTheme.font(metrics.layout == .inspector ? .subhead : .callout, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: metrics.chipHeight)
                    .minimumHitTarget(drawnHeight: metrics.chipHeight)
            }
            .buttonStyle(.plain)
            .disabled(model.shortEdgePixels <= 0)
            .accessibilityHint(Text("Type the size in pixels", comment: "Markup, VoiceOver hint: the number between the size buttons"))
            stepButton("plus", Text("Larger"), 1, layer)
        }
        .frame(width: metrics.stepperWidth)
        .markupBox()
    }

    private func stepButton(_ glyph: String, _ name: Text, _ direction: Int, _ layer: PhotoOverlay) -> some View {
        let canStep = TextOverlaySizeStep.canStep(layer.size, direction: direction)
        return Button {
            model.updateSelectedLayer { $0.size = TextOverlaySizeStep.stepped($0.size, direction: direction) }
        } label: {
            Image(systemName: glyph)
                .font(EditorTheme.font(.footnote, weight: .semibold))
                .foregroundStyle(canStep ? .white : theme.tools.glyphDisabled)
                .frame(width: MarkupPanelMetrics.stepButtonWidth, height: metrics.chipHeight)
                .minimumHitTarget(drawnHeight: metrics.chipHeight)
        }
        .buttonStyle(.plain)
        .disabled(!canStep)
        .accessibilityLabel(name)
    }

    private var pixelRange: ClosedRange<Int> {
        let range = TextOverlaySizeStep.range, edge = model.shortEdgePixels
        return TextOverlaySizeStep.pixels(for: range.lowerBound, shortEdge: edge)
            ... TextOverlaySizeStep.pixels(for: range.upperBound, shortEdge: edge)
    }

    private func applyTypedPixels() {
        guard let pixels = Int(typedPixels.trimmingCharacters(in: .whitespaces)),
              let size = TextOverlaySizeStep.size(forPixels: pixels, shortEdge: model.shortEdgePixels) else { return }
        model.updateSelectedLayer { $0.size = size }
    }

    // MARK: Shape, color, numbers

    /// The five shapes: one placed by mistake is changed, not made again.
    private func shapeRow(_ layer: PhotoOverlay) -> some View {
        HStack(spacing: EditorStripLayout.chipSpacing) {
            ForEach(OverlayShapeStyle.allCases) { style in
                let isOn = layer.shapeStyle == style
                Button {
                    model.updateSelectedLayer { $0.shapeStyle = style }
                } label: {
                    Image(systemName: style.systemImage)
                        .font(EditorTheme.font(.subhead))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: metrics.chipHeight)
                        .markupBox(isOn: isOn)
                        .minimumHitTarget(drawnHeight: metrics.chipHeight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(style.displayName)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, metrics.row.inset)
        .frame(height: max(MarkupPanelMetrics.rowHeight, metrics.chipHeight + AppTheme.Spacing.sm))
    }

    private func colorRow(_ title: String, _ key: WritableKeyPath<PhotoOverlay, OverlayColor>, _ layer: PhotoOverlay) -> some View {
        MarkupColorRow(
            title: title, colors: MarkupPalette.layer, color: layer[keyPath: key], metrics: metrics,
            pick: { color in model.updateSelectedLayer { $0[keyPath: key] = color } },
            openPalette: {
                chrome.colorPalette = EditorColorPaletteRequest(
                    id: "markup.\(title)",
                    color: { model.selectedLayer?[keyPath: key] ?? .white },
                    onBegin: { model.beginGesture(.value) },
                    onChange: { color in model.updateSelectedLayer { $0[keyPath: key] = color } },
                    onEnd: { model.endGesture(.value) }
                )
            }
        )
    }

    private func slider(_ value: MarkupValue, _ layer: PhotoOverlay) -> some View {
        let shown = layer[keyPath: value.keyPath] * value.scale
        let change: (Double) -> Void = { shown in
            if value == .rotate {
                model.rotateSelectedLayer(to: shown)
            } else {
                model.updateSelectedLayer { value.set(shown, in: &$0) }
            }
        }
        return MarkupSlider(
            id: value.rawValue, title: value.title, value: shown, range: value.range,
            text: value.text(layer, shortEdge: model.shortEdgePixels), isBipolar: value.isBipolar, detent: value.detent,
            model: model, chrome: chrome, change: change, reset: { change(value.rest(for: layer) * value.scale) }
        )
    }
}

/// A slider that writes one Undo step a sweep and holds the panel still.
struct MarkupSlider: View {
    let id: String
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let text: String
    var isBipolar = false
    var detent: Double?
    let model: MarkupModel
    let chrome: MarkupChrome
    let change: (Double) -> Void
    let reset: () -> Void

    var body: some View {
        EditorPlainSliderRow(
            title: title, value: value, range: range, isBipolar: isBipolar, valueText: text,
            isActive: chrome.activePlainSliderID == id, detent: detent,
            onBeginDrag: {
                chrome.activePlainSliderID = id
                model.beginGesture(.value)
            },
            onDrag: change,
            onEndDrag: {
                chrome.activePlainSliderID = nil
                model.endGesture(.value)
            },
            onReset: reset
        )
    }
}

/// Six colours, a rule and the custom one, whose middle is the colour now.
struct MarkupColorRow: View {
    @Environment(\.theme) private var theme
    var title: String?
    let colors: [OverlayColor]
    let color: OverlayColor
    let metrics: MarkupMetrics
    let pick: (OverlayColor) -> Void
    let openPalette: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let title {
                Text(title)
                    .font(metrics.layout == .inspector ? EditorTheme.font(.headline) : metrics.row.labelFont)
                    .foregroundStyle(metrics.layout == .inspector ? .white : theme.tools.panelText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: metrics.swatchLabel, alignment: .leading)
            }
            ForEach(Array(colors.enumerated()), id: \.offset) { _, candidate in
                swatch(candidate).frame(maxWidth: .infinity)
            }
            custom
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) { Hairline(.toolRule, axis: .vertical).frame(height: AppTheme.Spacing.xl) }
        }
        .padding(.leading, title == nil ? metrics.row.inset / 2 : metrics.row.inset)
        .padding(.trailing, title == nil ? metrics.row.inset / 2 : metrics.swatchTrailing)
        .frame(height: MarkupPanelMetrics.rowHeight)
    }

    private var isCustom: Bool { !colors.contains { MarkupPalette.isClose($0, color) } }

    private func swatch(_ candidate: OverlayColor) -> some View {
        let isOn = MarkupPalette.isClose(candidate, color)
        return Button { pick(candidate) } label: {
            Circle()
                .fill(MarkupPalette.color(candidate))
                .overlay { Circle().strokeBorder(theme.tools.hairline, lineWidth: 1) }
                .frame(width: MarkupPanelMetrics.swatch, height: MarkupPanelMetrics.swatch)
                .selectionRing(isOn, in: Circle(), outset: AppTheme.Size.selectionRingGap)
                .contentShape(Rectangle().inset(by: -MarkupPanelMetrics.swatchReach))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MarkupPalette.name(candidate))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var custom: some View {
        Button(action: openPalette) {
            Circle()
                .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                .overlay { Circle().fill(isCustom ? MarkupPalette.color(color) : theme.tools.panelSolid).padding(AppTheme.Spacing.sm - 1) }
                .frame(width: MarkupPanelMetrics.swatch + 2, height: MarkupPanelMetrics.swatch + 2)
                .selectionRing(isCustom, in: Circle(), outset: AppTheme.Size.selectionRingGap)
                .contentShape(Rectangle().inset(by: -MarkupPanelMetrics.swatchReach))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Custom color", comment: "Name of a color that has none"))
        .accessibilityAddTraits(isCustom ? .isSelected : [])
    }
}

/// An image layer's first row, and what is wrong when its file is gone.
private struct MarkupImageRow: View {
    let isMissing: Bool
    let metrics: MarkupMetrics
    let choose: () -> Void

    var body: some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Button(action: choose) {
                Text("Choose Image", comment: "Markup: pick another picture for an image layer")
                    .font(EditorTheme.font(.callout, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .frame(height: metrics.chipHeight)
                    .markupBox()
                    .minimumHitTarget(drawnHeight: metrics.chipHeight)
            }
            .buttonStyle(.plain)
            if isMissing { MarkupMissingFile() }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, metrics.row.inset)
        .frame(minHeight: max(MarkupPanelMetrics.rowHeight, metrics.chipHeight))
    }
}

struct MarkupMissingFile: View {
    var body: some View {
        Text("Missing file", comment: "Markup: the picture of an image layer is no longer on this device")
            .font(EditorTheme.font(.footnote))
            .foregroundStyle(DataColors.clipping)
            .lineLimit(1)
    }
}

/// EXIF tokens over the keyboard: what each reads on this photo.
struct MarkupTokenBar: View {
    @Environment(\.theme) private var theme
    let values: OverlayTokenValues

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.lg) {
                ForEach(OverlayToken.allCases) { token in
                    Button {
                        _ = TokenInsertion.atCaret(token.placeholder)
                    } label: {
                        VStack(spacing: 0) {
                            Text(token.displayName).font(EditorTheme.font(.footnote, weight: .medium))
                            Text(verbatim: values.value(for: token) ?? "—")
                                .font(EditorTheme.font(.tiny))
                                .foregroundStyle(theme.tools.secondaryText)
                        }
                        .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                }
            }
        }
    }
}

/// Measures shared by every Markup panel.
enum MarkupPanelMetrics {
    static let rowHeight: CGFloat = 40
    static let headerHeight: CGFloat = 44
    static let stepButtonWidth: CGFloat = 34
    static let swatch: CGFloat = 20
    /// Swatches are drawn 20 and touched 40, up to the next one.
    static let swatchReach: CGFloat = 10
    static let thumbnail: CGFloat = 30
    static let headerButton: CGFloat = 32
    /// Between the two columns of the Duo's upright panel.
    static let splitGutter: CGFloat = 4
}

extension View {
    /// The panel's control ground: a tile, a field, a chip.
    func markupBox(isOn: Bool = false, idle: Color? = nil) -> some View {
        modifier(MarkupBox(isOn: isOn, idle: idle))
    }
}

private struct MarkupBox: ViewModifier {
    @Environment(\.theme) private var theme
    let isOn: Bool
    let idle: Color?

    func body(content: Content) -> some View {
        content
            .background(isOn ? theme.tools.chipSelected : idle ?? theme.tools.chipIdle, in: RoundedRectangle.app(AppTheme.Radius.sm))
            .contentShape(Rectangle())
    }
}

extension PhotoOverlay {
    /// An image layer whose picture is no longer on this device.
    var isMissingImage: Bool {
        guard kind == .image else { return false }
        guard let imageID else { return true }
        return !OverlayImageStore().imageExists(id: imageID)
    }
}

extension OverlayTextAlignment {
    /// What VoiceOver reads for each of the three alignment buttons.
    var accessibilityName: String {
        switch self {
        case .leading: String(localized: "Align left", comment: "Editor text row: alignment button (VoiceOver)")
        case .center: String(localized: "Align center", comment: "Editor text row: alignment button (VoiceOver)")
        case .trailing: String(localized: "Align right", comment: "Editor text row: alignment button (VoiceOver)")
        }
    }
}
