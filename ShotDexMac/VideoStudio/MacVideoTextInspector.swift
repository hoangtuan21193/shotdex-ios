import AppKit
import ShotDexKit
import SwiftUI

/// A selected title's inspector (FS-18.04 §5i, board `MAC_VideoText`): its
/// words and how they look — Font · Weight, Size, Alignment, Bold · Italic,
/// Color, Opacity, Outline · Shadow · Blur, Animate In · Out. Every control
/// writes the selected overlay through the shared model; a drag is one undo
/// step, a click one step. A sticker gets Size, Opacity and Animate.
struct MacVideoTextInspector: View {
    @Bindable var model: VideoStudioModel
    let timed: TimedOverlay

    private typealias M = MacVideoClipInspectorMetrics

    @State private var lastColorChange = Date.distantPast

    private var overlay: PhotoOverlay { timed.overlay }
    private var isText: Bool { overlay.kind == .text }

    private var isLocked: Bool {
        model.isLaneLocked(.overlay(model.overlayLaneAssignment[timed.id] ?? 0)) || model.isFrameTrimming
    }

    var body: some View {
        VStack(alignment: .leading, spacing: M.blockGap) {
            header
            if !timed.isActive(at: model.currentTime, total: model.totalDuration) {
                HStack(spacing: 6) {
                    Text("Not on screen at the playhead", comment: "Mac Video Studio text inspector: the selected title is outside the playhead's time")
                        .font(.system(size: 12))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                    Spacer(minLength: 0)
                    Button(String(localized: "Go to Title", comment: "Mac Video Studio text inspector: moves the playhead to the title's start")) {
                        model.seek(to: timed.start)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MacTheme.Editor.label)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            Group {
                if isText {
                    MacVideoTitleWordsField(model: model, text: overlay.text)
                        .id(timed.id)
                    fontRow
                }
                slider(String(localized: "Size", comment: "Mac Video Studio text inspector: how big the title is, as a share of the frame"),
                       overlay.size, MacVideoOverlayCanvas.sizeRange(overlay.kind), reset: PhotoOverlay(kind: overlay.kind).size,
                       display: { "\(Int(($0 * 100).rounded()))%" }) { $0.size = $1 }
                if isText {
                    HStack(spacing: 8) {
                        alignment
                        Spacer(minLength: 0)
                        style
                    }
                    sectionHeader(String(localized: "Color", comment: "Mac Video Studio text inspector: section over the title's color"))
                    colors
                }
                slider(String(localized: "Opacity", comment: "Mac Video Studio text inspector"), overlay.opacity, 0...1, reset: 1,
                       display: { "\(Int(($0 * 100).rounded()))" }) { $0.opacity = $1 }
                if isText {
                    sectionHeader(String(localized: "Style", comment: "Mac Video Studio text inspector: section over outline and shadow"))
                    slider(String(localized: "Outline", comment: "Mac Video Studio text inspector"), overlay.outlineWidth, 0...0.15, reset: 0,
                           display: { "\(Int(($0 * 100).rounded()))" }) { $0.outlineWidth = $1 }
                    slider(String(localized: "Shadow", comment: "Mac Video Studio text inspector"), overlay.shadowOpacity, 0...1, reset: 0,
                           display: { "\(Int(($0 * 100).rounded()))" }) { layer, value in
                        layer.shadowOpacity = value
                        // A shadow from nothing needs a blur and a drop to be seen.
                        if value > 0.001, layer.shadowRadius == 0, layer.shadowOffsetY == 0 {
                            layer.shadowRadius = 0.06
                            layer.shadowOffsetY = 0.03
                        }
                    }
                    slider(String(localized: "Blur", comment: "Mac Video Studio text inspector: the shadow's softness"), overlay.shadowRadius, 0...0.2, reset: 0.06,
                           display: { "\(Int(($0 * 100).rounded()))" }) { layer, value in
                        layer.shadowRadius = value
                        // Blur on no shadow brings the shadow in, so the drag shows something.
                        if value > 0.001, layer.shadowOpacity <= 0.001 {
                            layer.shadowOpacity = 0.45
                            if layer.shadowOffsetY == 0 { layer.shadowOffsetY = 0.03 }
                        }
                    }
                }
                sectionHeader(String(localized: "Animate", comment: "Mac Video Studio text inspector: section over the in and out animations"))
                HStack(spacing: 8) {
                    animation(isIn: true)
                    animation(isIn: false)
                }
            }
            .disabled(isLocked)
        }
        .padding(.top, 8)
    }

    // MARK: Header

    private var header: some View {
        let title = model.selectionTitle
        let name = title?.name ?? ""
        let kind = isText ? String(localized: "Text", comment: "Mac Video Studio timeline: an item's kind")
                          : String(localized: "Sticker", comment: "Mac Video Studio timeline: an item's kind")
        let hasChanges = model.session.map { $0.startRecipe != model.recipe } ?? false
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MacTheme.Editor.label)
                    .lineLimit(1)
                Text(verbatim: "\(kind) · \(Self.time(timed.start)) – \(Self.time(timed.duration.map { timed.start + $0 } ?? model.totalDuration))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(MacTheme.Editor.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                MacVideoIconButton(systemImage: "arrow.uturn.backward",
                                   label: String(localized: "Discard Changes to \(kind)", comment: "Mac Video Studio text inspector: put the title back as it was when selected"),
                                   isEnabled: hasChanges,
                                   help: hasChanges ? String(localized: "Put \(name) back as it was when you selected it, and deselect it", comment: "Mac Video Studio clip inspector: what Discard does")
                                                    : String(localized: "Nothing changed since you selected this", comment: "Mac Video Studio text inspector: Discard off"),
                                   tint: MacTheme.Editor.secondaryText, size: M.discardButton) { model.cancelSession() }
                MacVideoIconButton(systemImage: "plus.square.on.square",
                                   label: String(localized: "Duplicate", comment: "Mac Video Studio clip inspector"),
                                   isEnabled: !isLocked, tint: MacTheme.Editor.secondaryText, size: M.discardButton) { model.duplicateSelectedOverlay() }
                MacVideoIconButton(systemImage: "trash",
                                   label: String(localized: "Delete \(kind)", comment: "Mac Video Studio text inspector: removes the title or sticker"),
                                   isEnabled: !isLocked, tint: MacTheme.Timeline.destructive, size: M.discardButton) { model.deleteSelectedOverlay() }
            }
        }
        .frame(minHeight: M.headerHeight)
    }

    static func time(_ seconds: Double) -> String {
        let whole = Int(seconds), tenths = Int(((seconds - Double(whole)) * 10).rounded(.down))
        return String(format: "%d:%02d.%d", whole / 60, whole % 60, tenths)
    }

    // MARK: Rows

    private func sectionHeader(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(MacTheme.Editor.secondaryText)
            .frame(height: M.sectionHeader, alignment: .bottom)
            .accessibilityAddTraits(.isHeader)
    }

    private func update(_ change: (inout PhotoOverlay) -> Void) {
        model.updateSelectedOverlay(change)
    }

    private func slider(_ label: String, _ value: Double, _ range: ClosedRange<Double>, reset: Double,
                        display: @escaping (Double) -> String,
                        _ set: @escaping (inout PhotoOverlay, Double) -> Void) -> some View {
        MacVideoSliderRow(label: label, labelWidth: M.volumeLabel,
                          value: Binding(get: { value }, set: { new in model.updateSelectedOverlay { set(&$0, new) } }),
                          range: range, reset: reset, display: display,
                          begin: model.beginUndoGroup, end: model.endUndoGroup,
                          parse: { Double($0).map { $0 / 100 } }, height: M.row, isQuiet: true)
    }

    /// Font (168) and Weight (92), pop-ups on the panel's fill.
    private var fontRow: some View {
        let family = overlay.fontFamilyName.isEmpty ? MacMarkupWords.systemFamily : overlay.fontFamilyName
        let weights = MacMarkupWords.weights(in: overlay.fontFamilyName)
        let weight = MacMarkupWords.weight(of: overlay)
        let weightName = weights.first { $0.value == weight }?.name ?? weights.first?.name ?? ""
        return HStack(spacing: 8) {
            MacVideoPopUp(title: family, label: String(localized: "Font: \(family)", comment: "Mac Video Studio text inspector: the font pop-up")) {
                ForEach(MacMarkupWords.families, id: \.self) { name in
                    Button {
                        model.pushUndo()
                        update { layer in
                            let kept = MacMarkupWords.weight(of: layer)
                            layer.fontFamilyName = name == MacMarkupWords.systemFamily ? "" : name
                            MacMarkupWords.setWeight(kept, of: &layer)
                        }
                    } label: { MacVideoPopUpItem(name, isOn: name == family) }
                }
            }
            .frame(width: 168)
            MacVideoPopUp(title: weightName, label: String(localized: "Weight: \(weightName)", comment: "Mac Video Studio text inspector: the weight pop-up")) {
                ForEach(weights, id: \.value) { entry in
                    Button {
                        model.pushUndo()
                        update { MacMarkupWords.setWeight(entry.value, of: &$0) }
                    } label: { MacVideoPopUpItem(entry.name, isOn: entry.value == weight) }
                }
            }
        }
    }

    private var alignment: some View {
        MacVideoIconSegments(
            options: OverlayTextAlignment.allCases.map { option in
                (id: option.rawValue, symbol: option.systemImage, label: Self.alignmentName(option), isOn: overlay.alignment == option)
            },
            label: String(localized: "Alignment", comment: "Mac Video Studio text inspector")
        ) { id in
            guard let option = OverlayTextAlignment(rawValue: id), option != overlay.alignment else { return }
            model.pushUndo()
            update { $0.alignment = option }
        }
    }

    static func alignmentName(_ alignment: OverlayTextAlignment) -> String {
        switch alignment {
        case .leading: String(localized: "Align Left", comment: "Mac Video Studio text inspector")
        case .center: String(localized: "Align Center", comment: "Mac Video Studio text inspector")
        case .trailing: String(localized: "Align Right", comment: "Mac Video Studio text inspector")
        }
    }

    /// Bold is the face's weight (Regular ↔ Bold), as in the photo editor.
    private var style: some View {
        let isBold = MacMarkupWords.weight(of: overlay) >= 0.4
        return MacVideoIconSegments(
            options: [
                (id: "bold", symbol: "bold", label: String(localized: "Bold", comment: "Mac editor markup"), isOn: isBold),
                (id: "italic", symbol: "italic", label: String(localized: "Italic", comment: "Mac editor markup"), isOn: overlay.isItalic),
            ],
            label: String(localized: "Style", comment: "Mac Video Studio text inspector: Bold and Italic")
        ) { id in
            model.pushUndo()
            if id == "bold" {
                update { MacMarkupWords.setWeight(isBold ? 0 : 0.4, of: &$0) }
            } else {
                update { $0.isItalic.toggle() }
            }
        }
    }

    private static let swatches: [(name: String, color: OverlayColor)] = [
        (String(localized: "Black", comment: "Mac editor markup colour"), OverlayColor(red: 0x11 / 255, green: 0x11 / 255, blue: 0x11 / 255)),
        (String(localized: "Yellow", comment: "Mac Video Studio text color"), OverlayColor(red: 0xF4 / 255, green: 0xD3 / 255, blue: 0x5E / 255)),
        (String(localized: "Coral", comment: "Mac Video Studio text color"), OverlayColor(red: 0xE0 / 255, green: 0x7A / 255, blue: 0x5F / 255)),
        (String(localized: "Sage", comment: "Mac Video Studio text color"), OverlayColor(red: 0x81 / 255, green: 0xB2 / 255, blue: 0x9A / 255)),
    ]

    private var colors: some View {
        HStack(spacing: 8) {
            ColorPicker("", selection: Binding(
                get: { Color(cgColor: TextOverlayLayout.cgColor(overlay.fill)) },
                set: { color in
                    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                    let picked = OverlayColor(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent))
                    // The panel echoes the colour back: not a change.
                    guard abs(picked.red - overlay.fill.red) > 0.004 || abs(picked.green - overlay.fill.green) > 0.004
                        || abs(picked.blue - overlay.fill.blue) > 0.004 else { return }
                    // The Colors panel streams changes: one undo step per
                    // pause of a second, not one per tick.
                    let now = Date()
                    if now.timeIntervalSince(lastColorChange) > 1 { model.pushUndo() }
                    lastColorChange = now
                    update { $0.fill = OverlayColor(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent)) }
                }), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 44, height: 24)
                .accessibilityLabel(String(localized: "Text Color", comment: "Mac Video Studio text inspector: the color well"))
            Rectangle().fill(MacTheme.Editor.hairline).frame(width: 1, height: 18).padding(.horizontal, 4)
            ForEach(Self.swatches, id: \.name) { swatch in
                let isOn = swatch.color == overlay.fill
                Button {
                    guard !isOn else { return }
                    model.pushUndo()
                    lastColorChange = .distantPast
                    update { $0.fill = swatch.color }
                } label: {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(cgColor: TextOverlayLayout.cgColor(swatch.color)))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.white.opacity(0.25)))
                        .frame(width: 20, height: 20)
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isOn ? Color.white : .clear, lineWidth: 1.5).padding(-3))
                }
                .buttonStyle(.plain)
                .help(swatch.name)
                .accessibilityLabel(String(localized: "Color, \(swatch.name)", comment: "Mac Video Studio text inspector: a color swatch"))
                .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 30)
    }

    private func animation(isIn: Bool) -> some View {
        let current = isIn ? timed.animateIn : timed.animateOut
        let prefix = isIn ? String(localized: "In", comment: "Mac Video Studio text inspector: the enter animation")
                          : String(localized: "Out", comment: "Mac Video Studio text inspector: the leave animation")
        let title = "\(prefix): \(current.displayName)"
        return MacVideoPopUp(title: title,
                             label: isIn ? String(localized: "Animate In: \(current.displayName)", comment: "Mac Video Studio text inspector")
                                         : String(localized: "Animate Out: \(current.displayName)", comment: "Mac Video Studio text inspector")) {
            ForEach(OverlayAnimation.allCases) { option in
                Button {
                    guard option != current else { return }
                    model.pushUndo()
                    model.updateSelectedTimedOverlay { if isIn { $0.animateIn = option } else { $0.animateOut = option } }
                } label: { MacVideoPopUpItem(option.displayName, isOn: option == current) }
            }
        }
    }
}

/// The title's words: typed live onto the frame, one undo step for the
/// whole time the field has the keys.
private struct MacVideoTitleWordsField: View {
    @Bindable var model: VideoStudioModel
    let text: String
    @State private var draft = ""
    @State private var isGrouping = false
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(String(localized: "Text", comment: "Mac Video Studio text inspector: the title's words"), text: $draft, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(2, reservesSpace: true)
            .font(.system(size: 13))
            .foregroundStyle(MacTheme.Editor.label)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(height: 44, alignment: .topLeading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.12)))
            .focused($isFocused)
            // A title is a few words: no rewrite button floating over the
            // header's Delete, no corrections changing a name.
            .writingToolsBehavior(.disabled)
            .autocorrectionDisabled()
            .accessibilityLabel(String(localized: "Text", comment: "Mac Video Studio text inspector: the title's words"))
            .onAppear { draft = text }
            // An undo while typing puts the words back here too.
            .onChange(of: text) { _, new in if !isFocused || (!isGrouping && new != draft) { draft = new } }
            .onReceive(NotificationCenter.default.publisher(for: .macVideoEditTitleWords)) { note in
                guard note.object as? UUID == model.selectedOverlayID else { return }
                isFocused = true
                DispatchQueue.main.async { (NSApp.keyWindow?.firstResponder as? NSText)?.selectAll(nil) }
            }
            .onChange(of: draft) { _, new in
                guard new != text else { return }
                if !isGrouping { model.beginUndoGroup(); isGrouping = true }
                model.updateSelectedOverlay { $0.text = new }
            }
            .onChange(of: isFocused) { _, focused in if !focused { close() } }
            .onDisappear { close() }
    }

    private func close() {
        guard isGrouping else { return }
        isGrouping = false
        model.endUndoGroup()
    }
}

/// A pop-up on the panel's fill: label white, ⌃⌄ in `label2` (board).
struct MacVideoPopUp<Items: View>: View {
    let title: String
    let label: String
    /// A glyph before the title (Export's Preset, Ratio).
    var leadingSymbol: String?
    let items: () -> Items

    init(title: String, label: String, leadingSymbol: String? = nil, @ViewBuilder items: @escaping () -> Items) {
        self.title = title
        self.label = label
        self.leadingSymbol = leadingSymbol
        self.items = items
    }

    var body: some View {
        Menu { items() } label: {
            HStack(spacing: 6) {
                if let leadingSymbol {
                    Image(systemName: leadingSymbol).font(.system(size: 12)).padding(.trailing, 2)
                }
                Text(verbatim: title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MacTheme.Editor.secondaryText)
            }
            .foregroundStyle(MacTheme.Editor.label)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(maxWidth: .infinity, minHeight: MacVideoInspectorMetrics.buttonHeight)
            .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
    }

}

/// A pop-up's row: the chosen one ticked.
struct MacVideoPopUpItem: View {
    let name: String
    let isOn: Bool

    init(_ name: String, isOn: Bool) {
        self.name = name
        self.isOn = isOn
    }

    var body: some View {
        if isOn { Label(name, systemImage: "checkmark") } else { Text(verbatim: name) }
    }
}

/// Icon segments (120×28 on the board): Alignment, and Bold · Italic.
struct MacVideoIconSegments: View {
    let options: [(id: String, symbol: String, label: String, isOn: Bool)]
    let label: String
    let choose: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.id) { option in
                Button { choose(option.id) } label: {
                    Image(systemName: option.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: MacVideoInspectorMetrics.segmentHeight - 4)
                        .background(option.isOn ? MacTheme.Editor.segmentOn : .clear,
                                    in: RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(MacTheme.Editor.label)
                .help(option.label)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(option.isOn ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .frame(width: 120)
        .background(MacTheme.Editor.segmentTrack, in: RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius + 2, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
