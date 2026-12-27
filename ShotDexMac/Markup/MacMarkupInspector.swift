import AppKit
import ShotDexKit
import SwiftUI
import UniformTypeIdentifiers

/// The inspector's fields that take typing: Esc, Delete and ⌘Z are theirs then.
enum MacMarkupField { case words, size }

/// Markup's inspector of 320 (boards `MAC_Markup`, `MAC_MarkupText`): the
/// layers, the picked layer's settings, and Add Layer.
struct MacMarkupInspector: View {
    let model: MarkupModel
    @Binding var textFocus: Int
    @Binding var stageFocus: Int
    @Binding var typing: Set<MacMarkupField>
    /// A picture chosen for an image layer did not read.
    @State private var imageNote: String?
    @State private var closed: Set<Group> = []

    static let width: CGFloat = 320

    private enum Group: String { case layers, layer, add }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(.layers, String(localized: "Layers", comment: "Mac editor markup: a group")) {
                    Menu {
                        ForEach(Kind.allCases) { kind in
                            Button { add(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                        }
                    } label: {
                        Image(systemName: "plus").font(.system(size: 13)).frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(String(localized: "Add Layer", comment: "Mac editor markup: the + menu"))
                    .accessibilityLabel(String(localized: "Add Layer", comment: "Mac editor markup: the + menu"))
                    .accessibilityIdentifier("markup.addMenu")
                }
                if !closed.contains(.layers) { list.padding(.bottom, 10) }
                rule
                if let layer = model.selectedLayer {
                    header(.layer, model.numberedName(of: layer)) {
                        icon("trash", String(localized: "Delete Layer", comment: "Mac editor markup"), id: "delete") { model.delete(layer.id) }
                        icon("arrow.clockwise", String(localized: "Reset Style", comment: "Mac editor markup"), id: "reset") { model.resetStyle(layer.id) }
                    }
                    if !closed.contains(.layer) {
                        MacMarkupLayerSettings(model: model, layer: layer, textFocus: textFocus, typing: $typing)
                            .padding(.horizontal, 16)
                            .padding(.top, 2)
                            .padding(.bottom, 14)
                    }
                    rule
                }
                header(.add, String(localized: "Add Layer", comment: "Mac editor markup: a group")) { EmptyView() }
                if !closed.contains(.add) { grid }
                if let imageNote {
                    Text(imageNote).font(.system(size: 11)).foregroundStyle(MacTheme.Editor.secondaryText)
                        .padding(.horizontal, 16).padding(.top, 8)
                }
            }
            .padding(.bottom, 16)
        }
        .scrollIndicators(.automatic)
        .frame(width: Self.width)
        .background(MacTheme.Editor.panelSolid)
        .foregroundStyle(MacTheme.Editor.label)
        .disabled(model.preview == nil)
    }

    private var rule: some View { Rectangle().fill(MacTheme.Editor.hairline).frame(height: 1) }

    private func header(_ group: Group, _ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        let isOpen = !closed.contains(group)
        return HStack(spacing: 4) {
            Button {
                if isOpen { closed.insert(group) } else { closed.remove(group) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 20, height: 20)
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isOpen ? String(localized: "Expanded", comment: "Mac editor group, VoiceOver")
                                       : String(localized: "Collapsed", comment: "Mac editor group, VoiceOver"))
            .accessibilityIdentifier("markup.group.\(group.rawValue)")
            trailing()
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(height: 36)
        .padding(.top, 4)
    }

    private func icon(_ symbol: String, _ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12)).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(MacTheme.Editor.secondaryText)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier("markup.\(id)")
    }

    // MARK: Layers

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.recipe.overlays.isEmpty {
                Text("No layers yet. Add text, a shape, an arrow or a magnifier below.", comment: "Mac editor markup: empty list")
                    .font(.system(size: 12)).foregroundStyle(MacTheme.Editor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
            // The front layer first, as a layer list reads.
            ForEach(model.recipe.overlays.reversed()) { row($0) }
        }
    }

    private func row(_ layer: PhotoOverlay) -> some View {
        let isOn = layer.id == model.selectedLayerID, title = model.numberedName(of: layer)
        let detail = MacMarkupWords.detail(layer, text: model.resolved(layer.text), shortEdgePixels: model.shortEdgePixels)
        let eye = layer.isVisible ? String(localized: "Hide Layer", comment: "Mac editor markup") : String(localized: "Show Layer", comment: "Mac editor markup")
        return HStack(spacing: 0) {
            Button {
                model.select(layer.id)
                stageFocus += 1
            } label: {
                HStack(spacing: 10) {
                    MacMarkupLayerGlyph(layer: layer)
                        .frame(width: 32, height: 24)
                        .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(detail).font(.system(size: 11)).foregroundStyle(MacTheme.Editor.secondaryText).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(detail)")
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("markup.row")
            Button { model.toggleVisibility(layer.id) } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash").font(.system(size: 11))
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(MacTheme.Editor.secondaryText)
            .help(eye)
            .accessibilityLabel(eye)
            .accessibilityIdentifier("markup.visible")
        }
        .opacity(layer.isVisible ? 1 : 0.6)
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background(isOn ? MacTheme.Editor.rowSelected : Color.clear, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius))
        .padding(.horizontal, 8)
        .contextMenu {
            Button(String(localized: "Bring to Front", comment: "Mac editor markup menu")) { restack(layer.id, toFront: true) }
                .disabled(!model.canMove(layer.id, forward: true))
            Button(String(localized: "Send to Back", comment: "Mac editor markup menu")) { restack(layer.id, toFront: false) }
                .disabled(!model.canMove(layer.id, forward: false))
            Divider()
            Button(String(localized: "Delete Layer", comment: "Mac editor markup menu"), role: .destructive) { model.delete(layer.id) }
        }
    }

    private func restack(_ id: UUID, toFront: Bool) {
        guard let index = model.recipe.overlays.reversed().map(\.id).firstIndex(of: id) else { return }
        model.moveLayers(fromDisplay: [index], toDisplay: toFront ? 0 : model.recipe.overlays.count)
    }

    // MARK: Add Layer

    /// The layers the Mac makes: drawing and signatures need a canvas it does
    /// not have, so there is no button for them.
    enum Kind: String, CaseIterable, Identifiable {
        case text, image, rectangle, oval, speechBubble, arrow, line, magnifier
        var id: String { rawValue }

        var title: String {
            switch self {
            case .text: String(localized: "Text", comment: "Mac editor markup: add a layer")
            case .image: String(localized: "Image", comment: "Markup: kind of layer")
            case .rectangle: OverlayShapeStyle.rectangle.displayName
            case .oval: OverlayShapeStyle.oval.displayName
            case .speechBubble: String(localized: "Bubble", comment: "Markup: tile that adds a speech bubble")
            case .arrow: OverlayShapeStyle.arrow.displayName
            case .line: OverlayShapeStyle.line.displayName
            case .magnifier: String(localized: "Magnifier", comment: "Mac editor markup: add a layer")
            }
        }

        var symbol: String {
            switch self {
            case .text: "textformat"
            case .image: "photo"
            case .rectangle: "rectangle"
            case .oval: "oval"
            case .speechBubble: "bubble.left"
            case .arrow: "arrow.up.right"
            case .line: "line.diagonal"
            case .magnifier: "plus.magnifyingglass"
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(Kind.allCases) { kind in
                Button { add(kind) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: kind.symbol).font(.system(size: 15)).frame(height: 18)
                        Text(kind.title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.tileRadius))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Add \(kind == .speechBubble ? OverlayShapeStyle.speechBubble.displayName : kind.title)", comment: "Mac Markup, VoiceOver: add a layer of this kind"))
                .accessibilityIdentifier("markup.add.\(kind.rawValue)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
    }

    private func add(_ kind: Kind) {
        imageNote = nil
        switch kind {
        case .text:
            model.addText()
            closed.remove(.layer)
            textFocus += 1
            return
        case .image: return pickImage()
        case .rectangle: model.addShape(.rectangle)
        case .oval: model.addShape(.oval)
        case .speechBubble: model.addShape(.speechBubble)
        case .arrow: model.addShape(.arrow)
        case .line: model.addShape(.line)
        case .magnifier: model.addMagnifier()
        }
        stageFocus += 1
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Choose a picture to lay over the photo, like a logo", comment: "Mac editor markup: image layer open panel")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let id = await MacMarkupImages.add(from: url) else {
                    imageNote = String(localized: "ShotDex can't read that picture.", comment: "Mac editor markup: an image layer's file failed")
                    return
                }
                model.addImage(id: id, assetIdentifier: nil)
                stageFocus += 1
            }
        }
    }
}

/// A layer's mark in its tile, in its own colour.
private struct MacMarkupLayerGlyph: View {
    let layer: PhotoOverlay

    var body: some View {
        Image(systemName: layer.kind == .text ? "textformat" : MacMarkupWords.symbol(layer))
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(layer.kind == .shape ? Color(cgColor: TextOverlayLayout.cgColor(layer.fill)) : MacTheme.Editor.label)
    }
}

/// The picked layer's settings: what its kind has on the Mac (FS-05.01 §6).
private struct MacMarkupLayerSettings: View {
    let model: MarkupModel
    let layer: PhotoOverlay
    let textFocus: Int
    @Binding var typing: Set<MacMarkupField>

    private var short: Double { max(1, model.shortEdgePixels) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if layer.kind == .text { text }
            if layer.kind == .text || layer.kind == .shape { colors }
            if layer.kind == .shape {
                if layer.shapeStyle.supportsFill {
                    Toggle(String(localized: "Filled", comment: "Mac editor markup: a shape filled, not outlined"),
                           isOn: Binding(get: { layer.isFilled }, set: { on in model.updateSelectedLayer { $0.isFilled = on } }))
                        .toggleStyle(.checkbox)
                        .tint(MacTheme.Editor.accent)
                        .font(.system(size: 13))
                        .accessibilityIdentifier("markup.filled")
                }
                row(String(localized: "Line", comment: "Mac editor markup: a shape's stroke width"), "line", layer.strokeWidth * short,
                    1...max(2, 0.05 * short), "\(Int((layer.strokeWidth * short).rounded())) px", reset: PhotoOverlay.shape(layer.shapeStyle).strokeWidth * short) {
                    $0.strokeWidth = $1 / short
                }
            }
            if layer.kind == .magnifier {
                row(String(localized: "Zoom", comment: "Mac editor markup: magnifier power"), "zoom", layer.magnification * 100, 120...600,
                    "\(Int((layer.magnification * 100).rounded()))%", reset: PhotoOverlay.magnifier().magnification * 100) { $0.magnification = $1 / 100 }
            }
            if layer.kind != .text {
                row(String(localized: "Size", comment: "Mac editor markup"), "size", layer.size * 100, 3...100,
                    "\(Int((layer.size * short).rounded())) px", reset: PhotoOverlay(kind: layer.kind).size * 100) { $0.size = $1 / 100 }
            }
            row(String(localized: "Rotate", comment: "Mac editor markup: the turn knob"), "turn", layer.rotationDegrees, -180...180,
                MacMarkupWords.degrees(layer.rotationDegrees), isBipolar: true, reset: 0) {
                $0.rotationDegrees = OverlayHandleMath.snapped($1).degrees
            }
            row(String(localized: "Opacity", comment: "Mac editor markup"), "opacity", layer.opacity * 100, 0...100,
                "\(Int((layer.opacity * 100).rounded()))", reset: 100) { $0.opacity = $1 / 100 }
            if layer.kind == .text {
                row(String(localized: "Shadow", comment: "Mac editor markup: a soft drop shadow"), "shadow", layer.shadowOpacity * 100, 0...100,
                    "\(Int((layer.shadowOpacity * 100).rounded()))", reset: 0) { layer, value in
                    layer.shadowOpacity = value / 100
                    // One slider: the strength; blur and drop follow the size.
                    layer.shadowRadius = value > 0 ? 0.08 : 0
                    layer.shadowOffsetY = value > 0 ? 0.04 : 0
                }
            }
        }
    }

    /// 80 for the word, 160 of slider, 48 for the value (board). A drag is one Undo step.
    private func row(_ title: String, _ key: String, _ value: Double, _ range: ClosedRange<Double>, _ words: String, isBipolar: Bool = false,
                     reset: Double, _ set: @escaping (inout PhotoOverlay, Double) -> Void) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.system(size: 13)).lineLimit(1).frame(width: 80, alignment: .leading)
            MacEditorSlider(value: value, range: range, isBipolar: isBipolar,
                            begin: { model.beginGesture(.value) },
                            change: { value in model.updateSelectedLayer { set(&$0, value) } },
                            end: { model.endGesture(.value) },
                            reset: { model.updateSelectedLayer { set(&$0, reset) } })
                .help(String(localized: "Drag to adjust · double-click to reset", comment: "Mac editor slider tooltip"))
                .accessibilityLabel(title)
                .accessibilityValue(words)
                .accessibilityIdentifier("markup.\(key)")
            Text(verbatim: words).font(.system(size: 12).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 48, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(height: 20)
    }

    // MARK: Text

    @ViewBuilder
    private var text: some View {
        // One field a layer: words typed for one never land on the next.
        MacMarkupWordsField(model: model, layerId: layer.id, text: layer.text, focusToken: textFocus, typing: $typing).id(layer.id)
        HStack(spacing: 8) {
            popup(layer.fontFamilyName.isEmpty ? MacMarkupWords.systemFamily : layer.fontFamilyName,
                  String(localized: "Font", comment: "Mac editor markup"), id: "font",
                  options: MacMarkupWords.families, title: { $0 }) { family in
                model.updateSelectedLayer { layer in
                    let weight = MacMarkupWords.weight(of: layer)
                    layer.fontFamilyName = family == MacMarkupWords.systemFamily ? "" : family
                    MacMarkupWords.setWeight(weight, of: &layer)
                }
            }
            let weights = MacMarkupWords.weights(in: layer.fontFamilyName), current = MacMarkupWords.weight(of: layer)
            popup(current, String(localized: "Weight", comment: "Mac editor markup"), id: "weight",
                  options: weights.map(\.value), title: { value in MacMarkupWords.weights.first { $0.value == value }?.name ?? "" }) { weight in
                model.updateSelectedLayer { MacMarkupWords.setWeight(weight, of: &$0) }
            }
            .frame(width: 108)
        }
        HStack(spacing: 5) {
            // B is the face's weight: a flag would do nothing on a bold face.
            let isBold = MacMarkupWords.weight(of: layer) >= 0.4
            let canBold = MacMarkupWords.weights(in: layer.fontFamilyName).contains { $0.value >= 0.4 }
            square(String(localized: "Bold", comment: "Mac editor markup"), id: "bold", isOn: isBold,
                   { MacMarkupWords.setWeight(isBold ? 0 : 0.4, of: &$0) }) { Text(verbatim: "B").fontWeight(.bold) }
                .disabled(!canBold)
                .opacity(canBold ? 1 : 0.4)
            square(String(localized: "Italic", comment: "Mac editor markup"), id: "italic", isOn: layer.isItalic,
                   { $0.isItalic.toggle() }) { Text(verbatim: "I").font(.system(size: 13, design: .serif)).italic() }
            square(String(localized: "Alignment", comment: "Mac editor markup"), id: "align", isOn: false, {
                let all = OverlayTextAlignment.allCases
                $0.alignment = all[((all.firstIndex(of: $0.alignment) ?? 0) + 1) % all.count]
            }) { Image(systemName: layer.alignment.systemImage) }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                step("minus", String(localized: "Smaller", comment: "Mac Markup: the text size, a step down"), 1 / 1.1)
                MacMarkupSizeField(pixels: Int((layer.size * short).rounded()), typing: $typing) { pixels in model.resizeSelectedLayer(to: pixels / short) }
                    .frame(width: 56)
                step("plus", String(localized: "Larger", comment: "Mac Markup: the text size, a step up"), 1.1)
            }
            .frame(height: 28)
            .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius))
        }
    }

    private func step(_ symbol: String, _ title: String, _ factor: Double) -> some View {
        Button { model.resizeSelectedLayer(to: layer.size * factor) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).frame(width: 34, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier("markup.\(symbol == "plus" ? "larger" : "smaller")")
    }

    private func square(_ title: String, id: String, isOn: Bool, _ change: @escaping (inout PhotoOverlay) -> Void,
                        @ViewBuilder glyph: () -> some View) -> some View {
        Button { model.updateSelectedLayer(change) } label: {
            glyph()
                .font(.system(size: 13))
                .frame(width: 34, height: 28)
                .background(isOn ? MacTheme.Editor.segmentOn : MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("markup.\(id)")
    }

    private func popup<Value: Hashable>(_ value: Value, _ label: String, id: String, options: [Value], title: @escaping (Value) -> String,
                                        set: @escaping (Value) -> Void) -> some View {
        MacMarkupPopup(value: value, label: label, options: options, title: title, set: set)
            .accessibilityIdentifier("markup.\(id)")
    }

    // MARK: Colour

    private var colors: some View {
        HStack(spacing: 10) {
            Text("Color", comment: "Mac editor markup: a layer's colour").font(.system(size: 13)).frame(width: 70, alignment: .leading)
            ForEach(MacMarkupWords.palette, id: \.name) { swatch in
                let isOn = swatch.color == layer.fill
                Button { model.updateSelectedLayer { $0.fill = swatch.color } } label: {
                    Circle().fill(Color(cgColor: TextOverlayLayout.cgColor(swatch.color)))
                        .overlay(Circle().strokeBorder(MacTheme.Editor.thumbnailStroke))
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(isOn ? MacTheme.Editor.accent : Color.clear, lineWidth: 2).padding(-4))
                        .contentShape(Circle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .help(swatch.name)
                .accessibilityLabel(swatch.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("markup.swatch.\(swatch.name)")
            }
            Spacer(minLength: 0)
            ColorPicker(String(localized: "Custom color", comment: "Mac Markup: the colour well"), selection: Binding(
                get: { Color(cgColor: TextOverlayLayout.cgColor(layer.fill)) },
                set: { color in
                    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                    model.updateSelectedLayer {
                        $0.fill = OverlayColor(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent))
                    }
                }), supportsOpacity: false)
                .labelsHidden()
                .accessibilityIdentifier("markup.colorWell")
        }
        .frame(height: 30)
    }
}

/// A popup in the inspector and the save sheet (board): the value, small
/// arrows at its end.
struct MacMarkupPopup<Value: Hashable>: View {
    let value: Value
    let label: String
    let options: [Value]
    let title: (Value) -> String
    let set: (Value) -> Void

    var body: some View {
        Menu {
            Picker(label, selection: Binding(get: { value }, set: set)) {
                ForEach(options, id: \.self) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 4) {
                Text(title(value)).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .medium))
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
        .accessibilityValue(title(value))
    }
}

/// A text layer's words, its `{camera}` fields as typed; the photo shows them
/// filled in as they are typed. One visit to the field is one Undo step.
private struct MacMarkupWordsField: View {
    let model: MarkupModel
    let layerId: UUID
    let text: String
    let focusToken: Int
    @Binding var typing: Set<MacMarkupField>
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(String(localized: "Text", comment: "Mac editor markup: the words field"), text: Binding(
            get: { text },
            set: { words in
                guard words != text else { return }
                model.beginGesture(.value)
                model.updateSelectedLayer { $0.text = words }
            }), prompt: Text("Type text, or {camera}", comment: "Mac Markup: an empty text layer's field; keep {camera} as it is"), axis: .vertical)
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(.system(size: 13))
            .lineLimit(1...5)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(MacTheme.Editor.field, in: RoundedRectangle(cornerRadius: MacTheme.Editor.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: MacTheme.Editor.controlRadius).strokeBorder(MacTheme.Editor.fieldStroke))
            .focused($isFocused)
            .onSubmit { isFocused = false }
            .onExitCommand { isFocused = false }
            .onAppear { if model.isEditingText { isFocused = true } }
            .onChange(of: focusToken) { isFocused = true }
            .onChange(of: isFocused) { _, focused in
                if focused { typing.insert(.words) } else { typing.remove(.words) }
                if focused { model.beginTextEntry() } else { finish() }
            }
            .onDisappear {
                typing.remove(.words)
                finish()
            }
            .accessibilityIdentifier("markup.text")
    }

    /// An empty layer goes as if it had never been added.
    private func finish() {
        model.endGesture(.value)
        if model.isEditingText, let layer = model.selectedLayer, layer.id == layerId { model.commitText(layer.text) }
    }
}

/// "96 px" between − and +: takes a number, Return applies it.
private struct MacMarkupSizeField: View {
    let pixels: Int
    @Binding var typing: Set<MacMarkupField>
    let commit: (Double) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var words: String { "\(pixels) px" }

    var body: some View {
        TextField(String(localized: "Text size", comment: "Mac editor markup"), text: $draft)
            .textFieldStyle(.plain)
            .labelsHidden()
            .multilineTextAlignment(.center)
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .focused($isFocused)
            .onAppear { draft = words }
            .onChange(of: pixels) { draft = words }
            .onSubmit { isFocused = false }
            .onExitCommand {
                draft = words
                isFocused = false
            }
            .onDisappear { typing.remove(.size) }
            .onChange(of: isFocused) { _, focused in
                if focused { typing.insert(.size) } else { typing.remove(.size) }
                guard !focused else { return }
                let typed = draft.replacingOccurrences(of: "px", with: "").trimmingCharacters(in: .whitespaces)
                if draft != words, let value = try? Double(typed, format: .number), value > 0 { commit(value) }
                draft = words
            }
            .accessibilityIdentifier("markup.textSize")
    }
}
