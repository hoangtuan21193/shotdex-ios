import SwiftUI
import ShotDexKit

/// Panel content for the collage editor's three groups. Built from the shared
/// editor pieces (`EditorPlainSliderRow`, `EditorChipButtonStyle`,
/// `EditorGroupHeader`) so the collage reads as the same tool family as the
/// photo editor. Sheets are raised by the screen; panels only call closures.

// MARK: - Layout

/// Layout tab, three fixed tiers summing to the 152pt content zone (§1):
/// the photo counter, the aspect chip row, the template strip.
struct CollageLayoutPanel: View {
    @Bindable var model: CollageEditorModel
    @Environment(\.usesRegularToolChrome) private var usesRegularToolChrome
    @Environment(\.collageInspectorTileSize) private var inspectorTileSize
    let onSavePreset: () -> Void
    let onRenamePreset: (CollagePreset) -> Void

    var body: some View {
        VStack(spacing: 0) {
            CollageCounterRow(model: model, onSavePreset: onSavePreset)
                .frame(height: CollageMetrics.counterRowHeight)
            CollageAspectRow(model: model)
                // The chips scroll out to the panel's edge instead of being
                // cut off at the margin mid-chip ("2:3" read as "2:").
                .contentMargins(.horizontal, AppTheme.Size.screenMargin, for: .scrollContent)
                .padding(.horizontal, -AppTheme.Size.screenMargin)
                .frame(height: CollageMetrics.aspectRowHeight)
            if usesRegularToolChrome {
                // FS-11 Z2: four columns of 66pt, scrolling with the inspector.
                // On the Duo's inner display the strip showed four tiles and
                // left ~360pt empty under them.
                templateGrid
                    .padding(.top, AppTheme.Spacing.sm)
            } else {
                templateStrip
                    .frame(height: CollageMetrics.templateRowHeight)
            }
        }
        .padding(.horizontal, AppTheme.Size.screenMargin)
    }

    private var templateStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.sm) {
                templateTiles
            }
        }
    }

    private var templateGrid: some View {
        let column = GridItem(.fixed(inspectorTileSize), spacing: AppTheme.Spacing.sm)
        return LazyVGrid(
            columns: Array(repeating: column, count: CollageMetrics.inspectorTemplateColumns),
            alignment: .leading,
            spacing: AppTheme.Spacing.sm
        ) {
            templateTiles
        }
    }

    private var templateTiles: some View {
        CollageTemplateTiles(model: model, onRenamePreset: onRenamePreset)
    }
}

/// The presets, then every template for the photo count — the tiles of the
/// strip, the grid and the Duo's Layout list.
struct CollageTemplateTiles: View {
    @Bindable var model: CollageEditorModel
    let onRenamePreset: (CollagePreset) -> Void

    var body: some View {
        // User presets lead the strip (§8), always neutral — yellow is
        // reserved for the template actually applied.
        ForEach(model.presets) { preset in
            CollagePresetChip(preset: preset)
                .onTapGesture { model.applyPreset(preset) }
                .contextMenu {
                    Button {
                        onRenamePreset(preset)
                    } label: {
                        Label(String(localized: "Rename"), systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        model.deletePreset(preset.id)
                    } label: {
                        Label(String(localized: "Delete"), systemImage: "trash")
                    }
                }
        }
        ForEach(model.availableTemplates) { template in
            Button {
                model.selectTemplate(template.id)
            } label: {
                CollageTemplateThumbnail(
                    template: template,
                    isSelected: model.recipe.templateID == template.id
                )
            }
            .buttonStyle(.plain)
        }
    }
}

/// A saved preset in the template strip (§8): a neutral tile with a star badge,
/// never the accent — the accent means "template currently applied", not "saved".
struct CollagePresetChip: View {
    @Environment(\.theme) private var theme
    let preset: CollagePreset

    @Environment(\.usesRegularToolChrome) private var usesRegularToolChrome
    @Environment(\.collageInspectorTileSize) private var inspectorTileSize
    private var side: CGFloat {
        usesRegularToolChrome ? inspectorTileSize : CollageMetrics.templateCellSize
    }

    var body: some View {
        RoundedRectangle.app(AppTheme.Radius.md)
            .fill(Color.white.opacity(0.08))
            .frame(width: side, height: side)
            .overlay {
                Text(preset.name)
                    .font(EditorTheme.font(.micro, weight: .semibold))
                    .foregroundStyle(theme.tools.secondaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(4)
            }
            .overlay(
                RoundedRectangle.app(AppTheme.Radius.md).strokeBorder(theme.tools.glassStroke, lineWidth: 1)
            )
            .overlay(alignment: .topTrailing) {
                Image(systemName: "star.fill")
                    .font(EditorTheme.font(.micro))
                    .foregroundStyle(theme.accent)
                    .padding(3)
            }
            .accessibilityLabel(String(localized: "Preset \(preset.name)"))
    }
}

/// `[ − ] N [ + ]` on the leading edge, `☆ Save preset` on the trailing (§4).
/// − dims at the floor of the supported range; + at the ceiling. Decrement sets
/// the last photo aside rather than deleting it (the model does the move; the
/// fly-into-tray animation lands in a later phase).
private struct CollageCounterRow: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let onSavePreset: () -> Void

    @Environment(\.usesRegularToolChrome) private var usesRegularToolChrome
    private var rowHeight: CGFloat {
        CollageMetrics.counterHeight(isRegularWidth: usesRegularToolChrome)
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: AppTheme.Spacing.md) {
                stepButton("minus", enabled: model.canRemoveSlot) {
                    withAnimation(EditorTheme.animation) { model.removeSlot() }
                }
                Text("\(model.slotCount)")
                    .font(EditorTheme.font(.button, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 20)
                stepButton("plus", enabled: model.canAddSlot) {
                    withAnimation(EditorTheme.animation) { model.addSlot() }
                }
            }
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(height: rowHeight)
            .background(RoundedRectangle.app(AppTheme.Radius.sm + 1).fill(Color.white.opacity(0.07)))

            Spacer(minLength: AppTheme.Spacing.sm)

            savePresetChip
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(EditorTheme.font(.body, weight: .semibold))
                .foregroundStyle(enabled ? .white : theme.tools.dimText)
                .frame(width: AppTheme.Size.minTouch, height: rowHeight)
                // 32pt tall on a phone, so the shape reaches past the row to
                // make the target square.
                .contentShape(Rectangle().inset(by: CollageMetrics.counterStepHitInset))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(symbol == "plus"
            ? String(localized: "Add photo slot")
            : String(localized: "Remove photo slot"))
    }

    private var savePresetChip: some View {
        Button(action: onSavePreset) {
            Label(String(localized: "Save preset"), systemImage: "star")
                .font(EditorTheme.pillLabel)
                .foregroundStyle(theme.tools.secondaryText)
                .padding(.horizontal, AppTheme.Spacing.md)
                .frame(height: rowHeight)
                .overlay(
                    Capsule().strokeBorder(theme.tools.glassStroke, lineWidth: 1)
                )
                // Drawn 32 on a phone; the target still reaches 44.
                .minimumHitTarget(drawnHeight: rowHeight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Save preset"))
    }
}

/// Horizontal aspect chips (§5). `Custom` leads the row — an outlined chip with
/// a frame glyph, always visible without scrolling — then the named ratios.
private struct CollageAspectRow: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    @State private var isCustomPresented = false
    @State private var customWidth = "3"
    @State private var customHeight = "4"

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.sm) {
                customChip
                ForEach(CollageAspect.allCases) { aspect in
                    Button(aspect.displayName) {
                        model.selectAspect(aspect)
                    }
                    .buttonStyle(CollageAspectChipStyle(isSelected: model.recipe.aspectPreset == aspect))
                }
            }
        }
    }

    private var customChip: some View {
        Button {
            isCustomPresented = true
        } label: {
            HStack(spacing: AppTheme.Spacing.xs) {
                Image(systemName: "aspectratio")
                Text("Custom")
            }
            .font(EditorTheme.font(.tiny, weight: .semibold))
            .textCase(.uppercase)
            .foregroundStyle(model.recipe.aspectPreset == nil ? theme.accent : .white)
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(height: CollageMetrics.aspectChipHeight)
            // The chip stays 28pt — that is the band's look — and the target
            // grows around it without moving anything: pad out, claim the
            // shape, pad back in. The row is only 34pt tall, so a real 44pt
            // frame here would push the panel's three tiers apart.
            .padding(.vertical, CollageMetrics.aspectChipHitInset)
            .contentShape(Rectangle())
            .padding(.vertical, -CollageMetrics.aspectChipHitInset)
            .frame(minWidth: CollageMetrics.aspectChipMinWidth)
            .overlay(
                RoundedRectangle.app(AppTheme.Radius.sm).strokeBorder(
                    model.recipe.aspectPreset == nil ? theme.accent : theme.tools.glassStroke,
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isCustomPresented, arrowEdge: .bottom) {
            CollageCustomAspectPopover(
                model: model,
                width: $customWidth,
                height: $customHeight,
                dismiss: { isCustomPresented = false }
            )
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// Aspect chip: centred uppercase label, equal minimum width so a long name and
/// a short one sit the same size (§5).
struct CollageAspectChipStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(EditorTheme.font(.tiny, weight: .semibold))
            .textCase(.uppercase)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(height: CollageMetrics.aspectChipHeight)
            // The chip stays 28pt — that is the band's look — and the target
            // grows around it without moving anything: pad out, claim the
            // shape, pad back in. The row is only 34pt tall, so a real 44pt
            // frame here would push the panel's three tiers apart.
            .padding(.vertical, CollageMetrics.aspectChipHitInset)
            .contentShape(Rectangle())
            .padding(.vertical, -CollageMetrics.aspectChipHitInset)
            .frame(minWidth: CollageMetrics.aspectChipMinWidth)
            .background(
                RoundedRectangle.app(AppTheme.Radius.sm)
                    // Neutral when chosen: Export is the screen's one accent
                    // button (DESIGN.md §3.1).
                    .fill(isSelected ? Color.white.opacity(0.24) : Color.white.opacity(0.08))
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Custom-ratio popover (§5): W : H fields with a swap, four shortcuts, and a
/// yellow Apply. The frame previews on every keystroke; Apply is the one
/// undoable commit and inserts the ratio for next time via the preset match.
struct CollageCustomAspectPopover: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    @Binding var width: String
    @Binding var height: String
    let dismiss: () -> Void

    private var ratio: Double? {
        guard let w = Double(width), let h = Double(height), w > 0, h > 0 else { return nil }
        return w / h
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            HStack(spacing: AppTheme.Spacing.sm) {
                field($width, label: "W")
                Button {
                    swap(&width, &height)
                    previewCurrent()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(EditorTheme.font(.body, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle.app(AppTheme.Radius.sm).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                field($height, label: "H")
            }

            HStack(spacing: AppTheme.Spacing.sm) {
                ForEach(CollageRecipe.customShortcuts, id: \.label) { shortcut in
                    Button(shortcut.label) {
                        apply(shortcut.ratio ?? model.recipe.aspectRatio, keepFields: shortcut.ratio == nil)
                    }
                    .buttonStyle(CollageAspectChipStyle(isSelected: false))
                }
            }

            Button {
                if let ratio { model.applyCustomAspect(ratio: ratio) }
                dismiss()
            } label: {
                Text("Apply")
                    .font(EditorTheme.font(.callout, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: AppTheme.Size.pillHeightLight)
                    .background(theme.accent, in: RoundedRectangle.app(AppTheme.Radius.sm))
            }
            .buttonStyle(.plain)
            .disabled(ratio == nil)
            .opacity(ratio == nil ? 0.4 : 1)
        }
        .padding(AppTheme.Spacing.lg)
        .frame(width: 240)
        .background(theme.tools.panelSolid)
        .onChange(of: width) { _, _ in previewCurrent() }
        .onChange(of: height) { _, _ in previewCurrent() }
    }

    private func field(_ text: Binding<String>, label: String) -> some View {
        HStack(spacing: AppTheme.Spacing.xs) {
            Text(label)
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.dimText)
            TextField("", text: text)
                .keyboardType(.decimalPad)
                .font(EditorTheme.font(.subhead, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(height: 32)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle.app(AppTheme.Radius.sm).fill(Color.white.opacity(0.08)))
    }

    private func previewCurrent() {
        if let ratio { model.previewAspect(ratio: ratio) }
    }

    private func apply(_ ratio: Double, keepFields: Bool) {
        if !keepFields {
            // Reflect the shortcut back into the fields so W:H reads true.
            width = trimmed(ratio >= 1 ? ratio : 1)
            height = trimmed(ratio >= 1 ? 1 : 1 / ratio)
        }
        model.previewAspect(ratio: ratio)
    }

    private func trimmed(_ value: Double) -> String {
        String(format: value == value.rounded() ? "%.0f" : "%.2f", value)
    }
}

/// A wireframe of the template's cells — drawn straight from the same
/// `cellRects` the canvas uses, so the thumbnail is the layout.
struct CollageTemplateThumbnail: View {
    @Environment(\.theme) private var theme
    let template: CollageTemplate
    var isSelected: Bool

    @Environment(\.usesRegularToolChrome) private var usesRegularToolChrome
    @Environment(\.collageInspectorTileSize) private var inspectorTileSize
    /// A template tile is a picture of a layout, not a glyph — at 52pt on a
    /// 1032pt stage the layout it is offering cannot be read.
    private var side: CGFloat {
        usesRegularToolChrome ? inspectorTileSize : CollageMetrics.templateCellSize
    }
    private var inner: CGFloat { side - 10 }

    private func wireFrame(for cell: NormalizedRect) -> CGRect {
        let width: CGFloat = max(2, CGFloat(cell.width) * inner - 2)
        let height: CGFloat = max(2, CGFloat(cell.height) * inner - 2)
        let x: CGFloat = CGFloat(cell.x) * inner + 1
        let y: CGFloat = CGFloat(cell.y) * inner + 1
        return CGRect(x: x, y: y, width: width, height: height)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(template.cells.enumerated()), id: \.offset) { _, cell in
                let frame = wireFrame(for: cell)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isSelected ? theme.accent.opacity(0.75) : Color.white.opacity(0.35))
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: inner, height: inner, alignment: .topLeading)
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                .fill(isSelected ? theme.accent.opacity(0.12) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                .strokeBorder(Color.white.opacity(isSelected ? 0 : 0.2), lineWidth: 1)
        )
        .selectionRing(isSelected, radius: AppTheme.Radius.sm)
        .accessibilityLabel(String(localized: "Template \(template.id)"))
    }
}

// MARK: - Style

struct CollageStylePanel: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                EditorPlainSliderRow(
                    title: String(localized: "Border"),
                    value: model.recipe.borderWidth,
                    range: CollageRecipe.borderWidthRange,
                    isBipolar: false,
                    valueText: String(format: "%.1f", model.recipe.borderWidth * 100),
                    isActive: false,
                    onBeginDrag: { model.recordUndoPoint() },
                    onDrag: { model.setBorderWidth($0) },
                    onEndDrag: { model.dropUndoPointIfUnchanged() },
                    onReset: {
                    model.recordUndoPoint()
                    model.setBorderWidth(0)
                    model.dropUndoPointIfUnchanged()
                }
                )
                EditorPlainSliderRow(
                    title: String(localized: "Gap"),
                    value: model.recipe.gutter,
                    range: CollageRecipe.gutterRange,
                    isBipolar: false,
                    valueText: String(format: "%.1f", model.recipe.gutter * 100),
                    isActive: false,
                    onBeginDrag: { model.recordUndoPoint() },
                    onDrag: { model.setGutter($0) },
                    onEndDrag: { model.dropUndoPointIfUnchanged() },
                    onReset: {
                    model.recordUndoPoint()
                    model.setGutter(0.02)
                    model.dropUndoPointIfUnchanged()
                }
                )
                EditorPlainSliderRow(
                    title: String(localized: "Corners"),
                    value: model.recipe.cornerRadius,
                    range: CollageRecipe.cornerRadiusRange,
                    isBipolar: false,
                    valueText: String(format: "%.1f", model.recipe.cornerRadius * 100),
                    isActive: false,
                    onBeginDrag: { model.recordUndoPoint() },
                    onDrag: { model.setCornerRadius($0) },
                    onEndDrag: { model.dropUndoPointIfUnchanged() },
                    onReset: {
                    model.recordUndoPoint()
                    model.setCornerRadius(0)
                    model.dropUndoPointIfUnchanged()
                }
                )
                EditorGroupHeader(title: String(localized: "Background"))
                backgroundRow
                if model.recipe.backgroundMode == .blurredPhoto {
                    blurControls
                }
                EditorGroupHeader(title: String(localized: "Style"))
                polaroidToggle
            }
            .padding(.horizontal, AppTheme.Size.toolPanelMargin)
            .padding(.bottom, 8)
        }
    }

    // MARK: Background

    private var backgroundRow: some View {
        HStack(spacing: 8) {
            colorSwatch(.white, label: String(localized: "White"))
            colorSwatch(.black, label: String(localized: "Black"))
            colorSwatch(OverlayColor(red: 0.5, green: 0.5, blue: 0.5), label: String(localized: "Grey"))
            customColorSwatch
            blurPhotoSwatch
            Spacer(minLength: 0)
        }
    }

    private func colorSwatch(_ color: OverlayColor, label: String) -> some View {
        let isSelected = model.recipe.backgroundMode == .color && model.recipe.background == color
        return Button {
            if !isSelected { model.recordUndoPoint() }
            model.setBackground(color)
        } label: {
            RoundedRectangle.app(AppTheme.Radius.sm)
                .fill(Color(red: color.red, green: color.green, blue: color.blue))
                .frame(width: 34, height: 28)
                .overlay(RoundedRectangle.app(AppTheme.Radius.sm).strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                .selectionRing(isSelected, radius: AppTheme.Radius.sm)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var customColorSwatch: some View {
        ColorPicker(
            "",
            selection: Binding(
                get: {
                    Color(red: model.recipe.background.red,
                          green: model.recipe.background.green,
                          blue: model.recipe.background.blue)
                },
                set: { newColor in
                    let resolved = UIColor(newColor)
                    var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
                    resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
                    model.setBackground(OverlayColor(red: Double(r), green: Double(g), blue: Double(b)))
                }
            ),
            supportsOpacity: false
        )
        .labelsHidden()
        .frame(width: 34, height: 28)
        .accessibilityLabel(String(localized: "Custom background colour"))
    }

    private var blurPhotoSwatch: some View {
        let isSelected = model.recipe.backgroundMode == .blurredPhoto
        return Button {
            model.enableBlurredBackground()
        } label: {
            RoundedRectangle.app(AppTheme.Radius.sm)
                .fill(Color.white.opacity(0.08))
                .frame(width: 34, height: 28)
                .overlay(Image(systemName: "camera.filters").font(EditorTheme.font(.body)).foregroundStyle(.white))
                .overlay(RoundedRectangle.app(AppTheme.Radius.sm).strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                .selectionRing(isSelected, radius: AppTheme.Radius.sm)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Blurred photo background"))
    }

    private var blurControls: some View {
        VStack(spacing: 8) {
            EditorPlainSliderRow(
                title: String(localized: "Blur"),
                value: model.recipe.backgroundBlur,
                range: CollageRecipe.backgroundBlurRange,
                isBipolar: false,
                valueText: String(format: "%.0f", model.recipe.backgroundBlur * 100),
                isActive: false,
                onBeginDrag: { model.recordUndoPoint() },
                onDrag: { model.setBackgroundBlur($0) },
                onEndDrag: { model.dropUndoPointIfUnchanged() },
                onReset: {
                    model.recordUndoPoint()
                    model.setBackgroundBlur(0.5)
                    model.dropUndoPointIfUnchanged()
                }
            )
            EditorPlainSliderRow(
                title: String(localized: "Darken"),
                value: model.recipe.backgroundDarken,
                range: CollageRecipe.backgroundDarkenRange,
                isBipolar: false,
                valueText: String(format: "%.0f", model.recipe.backgroundDarken * 100),
                isActive: false,
                onBeginDrag: { model.recordUndoPoint() },
                onDrag: { model.setBackgroundDarken($0) },
                onEndDrag: { model.dropUndoPointIfUnchanged() },
                onReset: {
                    model.recordUndoPoint()
                    model.setBackgroundDarken(0.38)
                    model.dropUndoPointIfUnchanged()
                }
            )
        }
    }

    // MARK: Polaroid

    private var polaroidToggle: some View {
        Button {
            model.setPolaroid(!model.recipe.isPolaroid)
        } label: {
            HStack {
                Text("Polaroid")
                    .font(EditorTheme.rowLabel)
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: model.recipe.isPolaroid ? "checkmark.circle.fill" : "circle")
                    .font(EditorTheme.font(.headline))
                    .foregroundStyle(model.recipe.isPolaroid ? theme.accent : theme.tools.dimText)
            }
            .padding(.horizontal, 8)
            .frame(height: EditorLayoutMetrics.editorRowHeight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Polaroid style"))
        .accessibilityAddTraits(model.recipe.isPolaroid ? .isSelected : [])
    }
}

// MARK: - Text

struct CollageTextPanel: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let onAddText: () -> Void
    let onEditText: (PhotoOverlay) -> Void
    let onPickFont: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // Collage title — free text bands in the frame (§11).
                EditorGroupHeader(title: String(localized: "Title"), isFirst: true)

                Button(action: onAddText) {
                    Label(String(localized: "Add Title"), systemImage: "plus")
                        .font(EditorTheme.pillLabel)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                }
                .buttonStyle(EditorChipButtonStyle(isSelected: false))

                ForEach(model.recipe.overlays) { overlay in
                    overlayRow(overlay)
                }

                if let overlay = model.selectedOverlay {
                    selectedOverlayControls(overlay)
                }

                // Per-photo captions — only meaningful on Polaroid plates (§11).
                if model.recipe.isPolaroid {
                    EditorGroupHeader(title: String(localized: "Captions"))
                    captionsSection
                }
            }
            .padding(.horizontal, AppTheme.Size.toolPanelMargin)
            .padding(.bottom, 8)
        }
    }

    /// One editable caption per filled slot. Bound straight to the recipe so
    /// typing is live; captions are typed, never auto-filled from EXIF.
    private var captionsSection: some View {
        ForEach(model.recipe.cells.indices, id: \.self) { index in
            if !model.recipe.cells[index].isEmpty {
                HStack(spacing: 8) {
                    Text("\(index + 1)")
                        .font(EditorTheme.rowValue)
                        .foregroundStyle(theme.tools.dimText)
                        .frame(width: 18)
                    TextField(
                        String(localized: "Add caption"),
                        text: Binding(
                            get: { model.recipe.cells[index].caption },
                            set: { model.recipe.cells[index].caption = $0 }
                        )
                    )
                    .font(EditorTheme.rowLabel)
                    .foregroundStyle(.white)
                    .textFieldStyle(.plain)
                }
                .padding(.horizontal, 8)
                .frame(height: EditorLayoutMetrics.editorRowHeight)
                .background(RoundedRectangle.app(AppTheme.Radius.sm).fill(theme.tools.maskRow))
            }
        }
    }

    private func overlayRow(_ overlay: PhotoOverlay) -> some View {
        let isSelected = model.selectedOverlayID == overlay.id
        return Button {
            model.selectedOverlayID = isSelected ? nil : overlay.id
            if isSelected == false { model.selectedCellIndex = nil }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "textformat")
                    .font(EditorTheme.font(.footnote))
                Text(overlay.text.isEmpty ? String(localized: "Text") : overlay.text)
                    .font(EditorTheme.rowLabel)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected {
                    Button {
                        onEditText(overlay)
                    } label: {
                        Image(systemName: "pencil")
                            .font(EditorTheme.font(.footnote, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    Button {
                        model.deleteSelectedOverlay()
                    } label: {
                        Image(systemName: "trash")
                            .font(EditorTheme.font(.footnote, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: EditorLayoutMetrics.editorRowHeight)
            .background(
                RoundedRectangle.app(AppTheme.Radius.sm)
                    .fill(isSelected ? theme.tools.activeRow : Color.clear)
            )
            .foregroundStyle(isSelected ? .white : theme.tools.secondaryText)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func selectedOverlayControls(_ overlay: PhotoOverlay) -> some View {
        EditorPlainSliderRow(
            title: String(localized: "Size"),
            value: overlay.size,
            range: 0.02...0.3,
            isBipolar: false,
            valueText: String(format: "%.0f", overlay.size * 1000),
            isActive: false,
            onBeginDrag: {},
            onDrag: { newValue in
                model.updateSelectedOverlay { $0.size = newValue }
            },
            onEndDrag: {},
            onReset: {
                model.updateSelectedOverlay { $0.size = 0.06 }
            }
        )
        EditorPlainSliderRow(
            title: String(localized: "Opacity"),
            value: overlay.opacity,
            range: 0.05...1,
            isBipolar: false,
            valueText: String(format: "%.0f", overlay.opacity * 100),
            isActive: false,
            onBeginDrag: {},
            onDrag: { newValue in
                model.updateSelectedOverlay { $0.opacity = newValue }
            },
            onEndDrag: {},
            onReset: {
                model.updateSelectedOverlay { $0.opacity = 1 }
            }
        )
        HStack(spacing: 8) {
            Button {
                onPickFont()
            } label: {
                Label(String(localized: "Font"), systemImage: "textformat.alt")
                    .font(EditorTheme.pillLabel)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
            }
            .buttonStyle(EditorChipButtonStyle(isSelected: false))

            ColorPicker(
                String(localized: "Color"),
                selection: Binding(
                    get: {
                        Color(
                            red: overlay.fill.red,
                            green: overlay.fill.green,
                            blue: overlay.fill.blue
                        )
                    },
                    set: { newColor in
                        let resolved = UIColor(newColor)
                        var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
                        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                        let fill = OverlayColor(red: Double(red), green: Double(green), blue: Double(blue))
                        model.lastFill = fill
                        model.updateSelectedOverlay { $0.fill = fill }
                    }
                ),
                supportsOpacity: false
            )
            .font(EditorTheme.rowLabel)
            .foregroundStyle(theme.tools.secondaryText)
        }
        .padding(.top, 2)
    }
}

// MARK: - Duo rail lists (user 2026-12-12, board DI_Collage)

/// Layout on the Duo: the templates alone, one column by the rail. Saving
/// the current layout as a preset is the list's last row.
struct CollageDuoLayoutList: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let onSavePreset: () -> Void
    let onRenamePreset: (CollagePreset) -> Void

    var body: some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            CollageTemplateTiles(model: model, onRenamePreset: onRenamePreset)
            Button(action: onSavePreset) {
                Image(systemName: "star")
                    .font(EditorTheme.font(.headline))
                    .foregroundStyle(.white)
                    .frame(width: CollageMetrics.frameTemplateCellSize, height: AppTheme.Size.minTouch)
                    .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.md))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Save preset"))
        }
        .padding(.horizontal, AppTheme.Spacing.sm)
        .frame(maxWidth: .infinity)
    }
}

/// How many photos: 2 to 9, one tap each (the phone's stepper, laid out).
struct CollageDuoCountList: View {
    @Bindable var model: CollageEditorModel

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(CollageEditorModel.slotRange), id: \.self) { count in
                DuoRailListRow(title: "\(count)", isSelected: model.slotCount == count, alignment: .center) {
                    withAnimation(EditorTheme.animation) { model.setSlotCount(count) }
                }
                .accessibilityLabel(String(localized: "\(count) photos", comment: "Collage photo count list row, VoiceOver"))
            }
        }
        .padding(.horizontal, AppTheme.Spacing.xs)
    }
}

/// The canvas ratio: Custom, then every named ratio with its shape drawn.
struct CollageDuoRatioList: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    @State private var isCustomPresented = false
    @State private var customWidth = "3"
    @State private var customHeight = "4"

    var body: some View {
        VStack(spacing: 2) {
            DuoRailListRow(title: String(localized: "Custom"), isSelected: model.recipe.aspectPreset == nil) {
                ratioGlyph(nil, isSelected: model.recipe.aspectPreset == nil)
            } action: {
                isCustomPresented = true
            }
            .popover(isPresented: $isCustomPresented, arrowEdge: .trailing) {
                CollageCustomAspectPopover(model: model, width: $customWidth, height: $customHeight,
                                           dismiss: { isCustomPresented = false })
                    .presentationCompactAdaptation(.popover)
            }
            ForEach(CollageAspect.allCases) { aspect in
                let isSelected = model.recipe.aspectPreset == aspect
                DuoRailListRow(title: aspect.displayName, isSelected: isSelected) {
                    ratioGlyph(aspect.ratio, isSelected: isSelected)
                } action: {
                    model.selectAspect(aspect)
                }
            }
        }
        .padding(.horizontal, AppTheme.Spacing.xs)
    }

    /// The ratio's shape in an 18pt box; Custom gets the system glyph.
    @ViewBuilder
    private func ratioGlyph(_ ratio: Double?, isSelected: Bool) -> some View {
        let box: CGFloat = 18
        Group {
            if let ratio {
                let size = ratio >= 1 ? CGSize(width: box, height: box / ratio) : CGSize(width: box * ratio, height: box)
                Rectangle()
                    .strokeBorder(isSelected ? Color.white : theme.tools.secondaryText, lineWidth: 1.5)
                    .frame(width: size.width, height: size.height)
            } else {
                // Not the rail cell's own glyph: the list's free-form row.
                Image(systemName: "slider.horizontal.3")
                    .font(EditorTheme.font(.body))
                    .foregroundStyle(isSelected ? Color.white : theme.tools.secondaryText)
            }
        }
        .frame(width: box + 4, height: box)
        .accessibilityHidden(true)
    }
}
