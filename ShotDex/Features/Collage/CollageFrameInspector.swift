#if os(iOS)
import SwiftUI
import UIKit
import ShotDexKit

/// The collage's 360pt inspector in the iPad frame (FS-21.02b §2, boards
/// `IP_Collage` / `IPP21_Collage`): Layout, Style and Text one under the
/// other, at arm's-length sizes — rows 44, labels 17, values 15, a 28pt
/// slider thumb (DESIGN §10.1g). The same tools as the phone's three tabs
/// (`CollageLayoutPanel`, `CollageStylePanel`, `CollageTextPanel`); only the
/// controls' shape changes: a stepper, an Aspect Ratio pop-up instead of the
/// chip row, 52×36 swatches, a switch, and the title typed in place.
struct CollageFrameInspector: View {
    @Bindable var model: CollageEditorModel
    let onSavePreset: () -> Void
    let onRenamePreset: (CollagePreset) -> Void
    let onPickFont: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            CollageFrameLayoutSection(model: model, onSavePreset: onSavePreset, onRenamePreset: onRenamePreset)
            Hairline(.panelDivider).padding(.vertical, AppTheme.Spacing.sm)
            CollageFrameStyleSection(model: model)
            Hairline(.panelDivider).padding(.vertical, AppTheme.Spacing.sm)
            CollageFrameTextSection(model: model, onPickFont: onPickFont)
        }
        .padding(.horizontal, AppTheme.Size.screenMargin)
        .padding(.bottom, AppTheme.Spacing.xxl)
    }
}

// MARK: - Shared pieces

/// A section title: 15 semibold, secondary, on a 28pt line with the words at
/// its foot (board).
private struct CollageFrameHeading: View {
    @Environment(\.theme) private var theme
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(theme.tools.secondaryText)
            .frame(maxWidth: .infinity, minHeight: CollageFrameMetrics.headingHeight, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct CollageFrameNote: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(theme.tools.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

enum CollageFrameMetrics {
    static let headingHeight: CGFloat = 28
    /// The count between − and + in the Number of Photos stepper.
    static let stepperValueWidth: CGFloat = 28
    static let aspectPopupWidth: CGFloat = 160
    static let sliderLabelWidth: CGFloat = 80
    static let sliderValueWidth: CGFloat = 48
    static let swatchSize = CGSize(width: 52, height: 36)
    /// The selected swatch's ring: 1.5pt of white 2pt out (DESIGN §10.2).
    static let swatchRingGap: CGFloat = 2
    static let swatchRingWidth: CGFloat = 1.5
    static let swatchHitOutset: CGFloat = (AppTheme.Size.minTouch - swatchSize.height) / 2
    /// The cells of a layout wireframe and the Blurred Photo swatch's blur.
    static let wireframeCellRadius: CGFloat = 1.5
    static let swatchBlurRadius: CGFloat = 4
    /// The wireframe inside a 76pt layout tile.
    static let layoutWireframeSide: CGFloat = 52
}

/// `3%`, `1.5%` — the style values as the share of the collage's short edge
/// they are, which is what the renderer does with them.
private func percentText(_ value: Double) -> String {
    value.formatted(.percent.precision(.fractionLength(0...1)))
}

/// Label 80 · slider · value 48 on one 44pt row; from xxLarge type up the
/// label and value sit over a full-width slider, where neither truncates.
private struct CollageFrameSliderRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    /// One undo step per drag, dropped again if the drag changed nothing.
    let model: CollageEditorModel
    let onChange: (Double) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize >= .xxLarge {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                    HStack {
                        label
                        Spacer(minLength: AppTheme.Spacing.sm)
                        valueText
                    }
                    slider
                }
            } else {
                HStack(spacing: AppTheme.Spacing.md) {
                    label.frame(width: CollageFrameMetrics.sliderLabelWidth, alignment: .leading)
                    slider
                    valueText.frame(width: CollageFrameMetrics.sliderValueWidth, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: AppTheme.Size.minTouch)
    }

    private var label: some View {
        Text(title)
            .font(.body)
            .foregroundStyle(theme.tools.secondaryText)
            .lineLimit(1)
            .accessibilityHidden(true)
    }

    private var valueText: some View {
        Text(percentText(value))
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(theme.tools.secondaryText)
            .lineLimit(1)
            .accessibilityHidden(true)
    }

    private var slider: some View {
        Slider(
            value: Binding(get: { value }, set: { onChange($0) }),
            in: range,
            onEditingChanged: { isEditing in
                if isEditing {
                    model.recordUndoPoint()
                } else {
                    model.dropUndoPointIfUnchanged()
                }
            }
        )
        .tint(theme.tools.sliderFill)
        .accessibilityLabel(title)
        .accessibilityValue(percentText(value))
    }
}

// MARK: - Layout

private struct CollageFrameLayoutSection: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let onSavePreset: () -> Void
    let onRenamePreset: (CollagePreset) -> Void

    @State private var isCustomAspectPresented = false
    @State private var customWidth = "3"
    @State private var customHeight = "4"

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            CollageFrameHeading(title: String(localized: "Layout", comment: "Collage, iPad inspector heading"))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppTheme.Spacing.md) {
                    stepper
                    Spacer(minLength: 0)
                    savePresetButton
                }
                VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                    stepper
                    savePresetButton
                }
            }
            aspectRow
            Text("Layouts for \(model.slotCount) Photos", comment: "Collage, iPad inspector: over the layout tiles for this many photos")
                .font(.footnote)
                .foregroundStyle(theme.tools.secondaryText)
            layoutGrid
            CollageFrameNote(text: String(
                localized: "\(CollageTemplateCatalog.all.count) layouts for \(CollageTemplateCatalog.supportedCounts.lowerBound)–\(CollageTemplateCatalog.supportedCounts.upperBound) photos. Saved presets come first.",
                comment: "Collage, iPad inspector: under the layout tiles — how many layouts exist in all, and where saved presets go"
            ))
        }
    }

    // Number of Photos: − N + in one 44pt pill (board 116×44).
    private var stepper: some View {
        HStack(spacing: 0) {
            stepButton(
                symbol: "minus",
                title: String(localized: "Decrease", comment: "Collage, iPad inspector: one photo fewer in the collage (inside Number of Photos)"),
                isEnabled: model.canRemoveSlot
            ) { model.removeSlot() }
            Text("\(model.slotCount)")
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: CollageFrameMetrics.stepperValueWidth)
                .accessibilityLabel(String(localized: "\(model.slotCount) photos", comment: "Collage, iPad inspector: the Number of Photos value read by VoiceOver"))
            stepButton(
                symbol: "plus",
                title: String(localized: "Increase", comment: "Collage, iPad inspector: one photo more in the collage (inside Number of Photos)"),
                isEnabled: model.canAddSlot
            ) { model.addSlot() }
        }
        .background(theme.tools.trackChip, in: RoundedRectangle.app(AppTheme.Radius.md))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Number of Photos", comment: "Collage, iPad inspector: the − N + stepper"))
    }

    private func stepButton(symbol: String, title: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(EditorTheme.animation) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(isEnabled ? .white : theme.tools.dimText)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(!isEnabled)
        .accessibilityLabel(title)
    }

    private var savePresetButton: some View {
        Button(action: onSavePreset) {
            Label(String(localized: "Save Preset", comment: "Collage, iPad inspector: save this layout and style as a preset"), systemImage: "star")
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, AppTheme.Spacing.lg)
                .frame(minHeight: AppTheme.Size.minTouch)
                .background(theme.tools.trackChip, in: RoundedRectangle.app(AppTheme.Radius.md))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }

    // Aspect Ratio  [ 1:1  ⌃⌄ ] — a pop-up, not the phone's chip row.
    private var aspectRow: some View {
        // Title over the pop-up when large type will not fit beside it.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppTheme.Spacing.md) {
                aspectTitle.fixedSize()
                Spacer(minLength: 0)
                aspectMenu
            }
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                aspectTitle
                aspectMenu
            }
        }
        .frame(minHeight: AppTheme.Size.minTouch)
    }

    private var aspectTitle: some View {
        Text("Aspect Ratio", comment: "Collage, iPad inspector: row title beside the aspect ratio pop-up")
            .font(.body)
            .foregroundStyle(.white)
            .accessibilityHidden(true)
    }

    private var aspectMenu: some View {
        Menu {
            Picker(
                String(localized: "Aspect Ratio"),
                selection: Binding<CollageAspect?>(
                    get: { model.recipe.aspectPreset },
                    set: { aspect in
                        if let aspect { model.selectAspect(aspect) }
                    }
                )
            ) {
                ForEach(CollageAspect.allCases) { aspect in
                    Text(aspect.displayName).tag(Optional(aspect))
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button {
                isCustomAspectPresented = true
            } label: {
                Label(String(localized: "Custom…", comment: "Collage, iPad inspector: aspect ratio pop-up row that opens the W:H fields"), systemImage: "aspectratio")
            }
        } label: {
            HStack(spacing: AppTheme.Spacing.xs) {
                Text(model.aspectLabel)
                    .font(.body)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.tools.secondaryText)
            }
            .padding(.leading, AppTheme.Spacing.md)
            .padding(.trailing, AppTheme.Spacing.sm)
            .frame(width: CollageFrameMetrics.aspectPopupWidth)
            .frame(minHeight: AppTheme.Size.minTouch)
            .background(theme.tools.trackChip, in: RoundedRectangle.app(AppTheme.Radius.md))
            .contentShape(RoundedRectangle.app(AppTheme.Radius.md))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(String(localized: "Aspect Ratio", comment: "Collage, iPad inspector: the aspect ratio pop-up"))
        .accessibilityValue(model.aspectLabel)
        .popover(isPresented: $isCustomAspectPresented, arrowEdge: .leading) {
            CollageCustomAspectPopover(
                model: model,
                width: $customWidth,
                height: $customHeight,
                dismiss: { isCustomAspectPresented = false }
            )
            .presentationCompactAdaptation(.popover)
        }
    }

    // Four 76pt tiles a row: saved presets first, then this count's layouts.
    private var layoutGrid: some View {
        let column = GridItem(.fixed(CollageMetrics.frameTemplateCellSize), spacing: AppTheme.Spacing.sm)
        let templates = model.availableTemplates
        return LazyVGrid(
            columns: Array(repeating: column, count: CollageMetrics.inspectorTemplateColumns),
            alignment: .leading,
            spacing: AppTheme.Spacing.sm
        ) {
            ForEach(model.presets) { preset in
                Button {
                    model.applyPreset(preset)
                } label: {
                    CollagePresetChip(preset: preset)
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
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
            ForEach(Array(templates.enumerated()), id: \.element.id) { offset, template in
                let isSelected = model.recipe.templateID == template.id
                Button {
                    model.selectTemplate(template.id)
                } label: {
                    CollageFrameLayoutTile(template: template, isSelected: isSelected)
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityLabel(String(
                    localized: "Layout \(offset + 1) of \(templates.count)",
                    comment: "Collage, iPad inspector: a layout tile, read by VoiceOver"
                ))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// A 76pt layout tile: the template's cells as a 52pt wireframe on the
/// control fill; amber cells and a 2pt amber edge when it is the one in use.
private struct CollageFrameLayoutTile: View {
    @Environment(\.theme) private var theme
    let template: CollageTemplate
    let isSelected: Bool

    /// A cell in the wireframe, 1pt in from its neighbours.
    private static func wireframe(_ cell: NormalizedRect, side: CGFloat) -> CGRect {
        let inset: CGFloat = 1
        let width: CGFloat = max(2, CGFloat(cell.width) * side - inset * 2)
        let height: CGFloat = max(2, CGFloat(cell.height) * side - inset * 2)
        let x: CGFloat = CGFloat(cell.x) * side + inset
        let y: CGFloat = CGFloat(cell.y) * side + inset
        return CGRect(x: x, y: y, width: width, height: height)
    }

    var body: some View {
        let side = CollageFrameMetrics.layoutWireframeSide
        ZStack(alignment: .topLeading) {
            ForEach(Array(template.cells.enumerated()), id: \.offset) { _, cell in
                let frame = Self.wireframe(cell, side: side)
                RoundedRectangle(cornerRadius: CollageFrameMetrics.wireframeCellRadius)
                    .fill(isSelected ? theme.accent : theme.tools.glyphIdle)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .frame(width: CollageMetrics.frameTemplateCellSize, height: CollageMetrics.frameTemplateCellSize)
        .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.sm))
        .overlay(RoundedRectangle.app(AppTheme.Radius.sm).strokeBorder(theme.tools.hairline, lineWidth: 1))
        .selectionRing(isSelected, radius: AppTheme.Radius.sm)
        .contentShape(RoundedRectangle.app(AppTheme.Radius.sm))
    }
}

// MARK: - Style

private struct CollageFrameStyleSection: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel

    @State private var isColorPickerPresented = false

    private static let gray = OverlayColor(red: 0.5, green: 0.5, blue: 0.5)
    private static let presetColors: [OverlayColor] = [.white, .black, gray]

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            CollageFrameHeading(title: String(localized: "Style", comment: "Collage, iPad inspector heading"))
            CollageFrameSliderRow(
                title: String(localized: "Border"),
                value: model.recipe.borderWidth,
                range: CollageRecipe.borderWidthRange,
                model: model,
                onChange: { model.setBorderWidth($0) }
            )
            CollageFrameSliderRow(
                title: String(localized: "Gap"),
                value: model.recipe.gutter,
                range: CollageRecipe.gutterRange,
                model: model,
                onChange: { model.setGutter($0) }
            )
            CollageFrameSliderRow(
                title: String(localized: "Corner", comment: "Collage, iPad inspector: slider for the cells' corner radius"),
                value: model.recipe.cornerRadius,
                range: CollageRecipe.cornerRadiusRange,
                model: model,
                onChange: { model.setCornerRadius($0) }
            )
            Text("Background", comment: "Collage, iPad inspector: title over the background swatches")
                .font(.body)
                .foregroundStyle(.white)
                .accessibilityHidden(true)
            swatches
            if model.recipe.backgroundMode == .blurredPhoto {
                CollageFrameSliderRow(
                    title: String(localized: "Blur"),
                    value: model.recipe.backgroundBlur,
                    range: CollageRecipe.backgroundBlurRange,
                    model: model,
                    onChange: { model.setBackgroundBlur($0) }
                )
                CollageFrameSliderRow(
                    title: String(localized: "Darken"),
                    value: model.recipe.backgroundDarken,
                    range: CollageRecipe.backgroundDarkenRange,
                    model: model,
                    onChange: { model.setBackgroundDarken($0) }
                )
            } else {
                CollageFrameNote(text: String(
                    localized: "Blurred Photo adds Blur and Darken sliders.",
                    comment: "Collage, iPad inspector: under the background swatches"
                ))
            }
            HStack(spacing: AppTheme.Spacing.md) {
                Text("Polaroid")
                    .font(.body)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Toggle(
                    String(localized: "Polaroid"),
                    isOn: Binding(get: { model.recipe.isPolaroid }, set: { model.setPolaroid($0) })
                )
                .labelsHidden()
                .tint(theme.accent)
            }
            .frame(minHeight: AppTheme.Size.minTouch)
        }
    }

    private var isCustomColor: Bool {
        model.recipe.backgroundMode == .color && !Self.presetColors.contains(model.recipe.background)
    }

    private var swatches: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            colorSwatch(.white, name: String(localized: "White"))
            colorSwatch(.black, name: String(localized: "Black"))
            colorSwatch(Self.gray, name: String(localized: "Gray", comment: "Collage background swatch, US spelling"))
            customSwatch
            blurredSwatch
        }
        .padding(AppTheme.Spacing.xs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Background", comment: "Collage, iPad inspector: the background swatch group"))
    }

    private func swatchButton(
        name: String,
        isSelected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder fill: () -> some View
    ) -> some View {
        Button(action: action) {
            fill()
                .frame(width: CollageFrameMetrics.swatchSize.width, height: CollageFrameMetrics.swatchSize.height)
                .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
                .overlay(RoundedRectangle.app(AppTheme.Radius.sm).strokeBorder(theme.tools.glassStroke, lineWidth: 1))
                .opacity(isSelected ? 1 : EditorTheme.swatchIdle)
                .overlay {
                    if isSelected {
                        let outset = CollageFrameMetrics.swatchRingGap + CollageFrameMetrics.swatchRingWidth
                        RoundedRectangle.app(AppTheme.Radius.sm + outset)
                            .strokeBorder(.white, lineWidth: CollageFrameMetrics.swatchRingWidth)
                            .padding(-outset)
                    }
                }
                // Drawn 36 tall, touched 44 (DESIGN §10.1g): the 4pt above
                // and below reach into the row's padding, not the layout.
                .padding(.vertical, CollageFrameMetrics.swatchHitOutset)
                .contentShape(Rectangle())
                .padding(.vertical, -CollageFrameMetrics.swatchHitOutset)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        // The group already says "Background".
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func colorSwatch(_ color: OverlayColor, name: String) -> some View {
        let isSelected = model.recipe.backgroundMode == .color && model.recipe.background == color
        return swatchButton(name: name, isSelected: isSelected) {
            guard !isSelected else { return }
            model.recordUndoPoint()
            model.setBackground(color)
        } fill: {
            Color(red: color.red, green: color.green, blue: color.blue)
        }
    }

    private var customSwatch: some View {
        swatchButton(
            name: String(localized: "Custom Color", comment: "Collage background swatch that opens the color picker"),
            isSelected: isCustomColor
        ) {
            guard !isColorPickerPresented else { return }
            model.recordUndoPoint()
            isColorPickerPresented = true
        } fill: {
            ZStack {
                AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center)
                if isCustomColor {
                    let color = model.recipe.background
                    RoundedRectangle.app(AppTheme.Radius.sm)
                        .fill(Color(red: color.red, green: color.green, blue: color.blue))
                        .padding(AppTheme.Spacing.sm)
                }
            }
        }
        .background {
            CollageColorPickerPresenter(
                isPresented: $isColorPickerPresented,
                color: UIColor(
                    red: model.recipe.background.red,
                    green: model.recipe.background.green,
                    blue: model.recipe.background.blue,
                    alpha: 1
                ),
                onChange: { color in
                    var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
                    color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                    model.setBackground(OverlayColor(red: Double(red), green: Double(green), blue: Double(blue)))
                },
                onFinish: { model.dropUndoPointIfUnchanged() }
            )
            .accessibilityHidden(true)
        }
    }

    /// The first photo in a cell, blurred — what the background will look
    /// like — or the filter glyph before any photo is placed.
    private var blurredSwatch: some View {
        swatchButton(
            name: String(localized: "Blurred Photo", comment: "Collage background swatch: the photo itself, blurred"),
            isSelected: model.recipe.backgroundMode == .blurredPhoto
        ) {
            guard model.recipe.backgroundMode != .blurredPhoto else { return }
            model.enableBlurredBackground()
        } fill: {
            if let index = model.recipe.cells.firstIndex(where: { !$0.isEmpty }),
               let image = model.image(for: index) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: CollageFrameMetrics.swatchBlurRadius)
            } else {
                ZStack {
                    theme.tools.trackChip
                    Image(systemName: "camera.filters")
                        .font(.subheadline)
                        .foregroundStyle(.white)
                }
            }
        }
    }
}

/// The system colour picker as a popover pointing at the Custom Color
/// swatch; every change goes straight to the canvas.
private struct CollageColorPickerPresenter: UIViewRepresentable {
    @Binding var isPresented: Bool
    let color: UIColor
    let onChange: (UIColor) -> Void
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onChange = onChange
        coordinator.onFinish = {
            isPresented = false
            onFinish()
        }
        guard isPresented, coordinator.picker == nil else { return }
        let picker = UIColorPickerViewController()
        picker.selectedColor = color
        picker.supportsAlpha = false
        picker.delegate = coordinator
        picker.modalPresentationStyle = .popover
        picker.popoverPresentationController?.sourceView = view
        picker.popoverPresentationController?.delegate = coordinator
        coordinator.picker = picker
        // Not inside SwiftUI's update pass; the swatch has its size by then.
        DispatchQueue.main.async {
            picker.popoverPresentationController?.sourceRect = view.bounds
            guard var host = view.window?.rootViewController else {
                coordinator.finish()
                return
            }
            while let presented = host.presentedViewController { host = presented }
            host.present(picker, animated: true)
        }
    }

    /// The swatch went away (the collage closed, the window went compact)
    /// with the picker up: take it down rather than leave it pointing at
    /// nothing.
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        guard let picker = coordinator.picker else { return }
        picker.presentingViewController?.dismiss(animated: false)
        coordinator.finish()
    }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate, UIPopoverPresentationControllerDelegate {
        var picker: UIColorPickerViewController?
        var onChange: (UIColor) -> Void = { _ in }
        var onFinish: () -> Void = {}

        func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            onChange(color)
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            finish()
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            finish()
        }

        func finish() {
            // Did Finish and Did Dismiss can both arrive.
            guard picker != nil else { return }
            picker = nil
            onFinish()
        }
    }
}

// MARK: - Text

/// The title typed in place (board: one 44pt field), one mode: it always
/// edits a text layer. With one selected it edits that one; with none, the
/// first character typed adds a title to the collage and the rest edits it,
/// live on the canvas. A title left empty goes away. Each focus is one undo
/// step. More than one title is listed under the field to pick from.
private struct CollageFrameTextSection: View {
    @Environment(\.theme) private var theme
    @Bindable var model: CollageEditorModel
    let onPickFont: () -> Void

    @FocusState private var isTitleFocused: Bool
    @FocusState private var focusedCaption: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            CollageFrameHeading(title: String(localized: "Text", comment: "Collage, iPad inspector heading"))
            titleField
            if !model.recipe.overlays.isEmpty {
                overlayList
            }
            if let overlay = model.selectedOverlay {
                selectedControls(overlay)
            }
            if model.recipe.isPolaroid {
                captions
            } else {
                CollageFrameNote(text: String(
                    localized: "Captions under each photo come with Polaroid.",
                    comment: "Collage, iPad inspector: under the title field while Polaroid is off"
                ))
            }
        }
        .onChange(of: isTitleFocused) { _, isFocused in
            if isFocused {
                // Typing into a title, or adding one, is this one step.
                model.recordUndoPoint()
            } else {
                if let id = model.selectedOverlayID { model.removeOverlayIfEmpty(id) }
                model.dropUndoPointIfUnchanged()
            }
        }
        .onChange(of: model.selectedOverlayID) { old, _ in
            // Another title picked while typing: the one left blank goes.
            if isTitleFocused, let old { model.removeOverlayIfEmpty(old) }
        }
        .onChange(of: focusedCaption) { old, new in
            if old != nil { model.dropUndoPointIfUnchanged() }
            if new != nil { model.recordUndoPoint() }
        }
    }

    private var titleText: Binding<String> {
        Binding(
            get: { model.selectedOverlay?.text ?? "" },
            set: { newValue in
                if model.selectedOverlay != nil {
                    model.updateSelectedOverlay { $0.text = newValue }
                } else if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    model.addTextOverlay(newValue)
                    AccessibilityNotification.Announcement(
                        String(localized: "Title added", comment: "VoiceOver: typing in the collage's empty title field added a title")
                    ).post()
                }
            }
        )
    }

    private var titleField: some View {
        TextField(
            String(localized: "Title", comment: "Collage, iPad inspector: the title field's name for VoiceOver"),
            text: titleText,
            prompt: Text("Add a Title", comment: "Collage, iPad inspector: placeholder in the title field")
                .foregroundStyle(theme.tools.dimText)
        )
        .font(.body)
        .foregroundStyle(.white)
        .textFieldStyle(.plain)
        // Measured: without it the field reached VoiceOver and the driver
        // with an empty label.
        .accessibilityLabel(String(localized: "Title", comment: "Collage, iPad inspector: the title field's name for VoiceOver"))
        .accessibilityHint(model.selectedOverlay == nil
            ? String(localized: "Typing adds a title to the collage.", comment: "Collage, iPad inspector: hint on the empty title field")
            : String(localized: "Edits the selected title.", comment: "Collage, iPad inspector: hint on the title field while a title is selected"))
        .focused($isTitleFocused)
        .submitLabel(.done)
        // Esc leaves the field before it reaches the editor's Back.
        .onKeyPress(.escape) {
            isTitleFocused = false
            return .handled
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(minHeight: AppTheme.Size.minTouch)
        .background(theme.tools.chipIdle, in: RoundedRectangle.app(AppTheme.Radius.md))
        .overlay(RoundedRectangle.app(AppTheme.Radius.md).strokeBorder(theme.tools.hairline, lineWidth: 1))
    }

    private var overlayList: some View {
        VStack(spacing: 0) {
            ForEach(model.recipe.overlays) { overlay in
                let isSelected = model.selectedOverlayID == overlay.id
                Button {
                    model.selectedOverlayID = isSelected ? nil : overlay.id
                    if !isSelected { model.selectedCellIndex = nil }
                } label: {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        Image(systemName: "textformat")
                            .font(.subheadline)
                            .foregroundStyle(theme.tools.secondaryText)
                        Text(overlay.text.isEmpty ? String(localized: "Text") : overlay.text)
                            .font(.body)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .frame(minHeight: AppTheme.Size.minTouch)
                    .background(isSelected ? theme.tools.chipSelected : Color.clear, in: RoundedRectangle.app(AppTheme.Radius.sm))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .contextMenu {
                    Button(role: .destructive) {
                        model.selectedOverlayID = overlay.id
                        model.deleteSelectedOverlay()
                    } label: {
                        Label(String(localized: "Delete"), systemImage: "trash")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func selectedControls(_ overlay: PhotoOverlay) -> some View {
        CollageFrameSliderRow(
            title: String(localized: "Size"),
            value: overlay.size,
            range: 0.02...0.3,
            model: model,
            onChange: { newValue in model.updateSelectedOverlay { $0.size = newValue } }
        )
        CollageFrameSliderRow(
            title: String(localized: "Opacity"),
            value: overlay.opacity,
            range: 0.05...1,
            model: model,
            onChange: { newValue in model.updateSelectedOverlay { $0.opacity = newValue } }
        )
        HStack(spacing: AppTheme.Spacing.sm) {
            Button(action: onPickFont) {
                Label(String(localized: "Font"), systemImage: "textformat.alt")
                    .font(.body)
                    .foregroundStyle(.white)
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .frame(minHeight: AppTheme.Size.minTouch)
                    .background(theme.tools.trackChip, in: RoundedRectangle.app(AppTheme.Radius.md))
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            ColorPicker(
                String(localized: "Color"),
                selection: Binding(
                    get: { Color(red: overlay.fill.red, green: overlay.fill.green, blue: overlay.fill.blue) },
                    set: { newColor in
                        var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
                        UIColor(newColor).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                        let fill = OverlayColor(red: Double(red), green: Double(green), blue: Double(blue))
                        model.lastFill = fill
                        model.updateSelectedOverlay { $0.fill = fill }
                    }
                ),
                supportsOpacity: false
            )
            .font(.body)
            .foregroundStyle(.white)
            .frame(minHeight: AppTheme.Size.minTouch)
        }
        Button(role: .destructive) {
            model.deleteSelectedOverlay()
        } label: {
            Label(String(localized: "Delete Title", comment: "Collage, iPad inspector: remove the selected title from the collage"), systemImage: "trash")
                .font(.body)
                .frame(minHeight: AppTheme.Size.minTouch)
        }
        .buttonStyle(.plain)
        .foregroundStyle(DataColors.timelineDestructive)
        .hoverEffect(.highlight)
    }

    /// One caption per filled cell, only meaningful on Polaroid plates.
    private var captions: some View {
        ForEach(model.recipe.cells.indices, id: \.self) { index in
            if !model.recipe.cells[index].isEmpty {
                TextField(
                    String(localized: "Caption for Photo \(index + 1)", comment: "Collage, iPad inspector: a Polaroid caption field, read by VoiceOver"),
                    text: Binding(
                        get: { model.recipe.cells.indices.contains(index) ? model.recipe.cells[index].caption : "" },
                        set: { newValue in
                            guard model.recipe.cells.indices.contains(index) else { return }
                            model.recipe.cells[index].caption = newValue
                        }
                    ),
                    prompt: Text("Caption for Photo \(index + 1)", comment: "Collage, iPad inspector: a Polaroid caption field, read by VoiceOver")
                        .foregroundStyle(theme.tools.dimText)
                )
                .font(.body)
                .foregroundStyle(.white)
                .textFieldStyle(.plain)
                .focused($focusedCaption, equals: index)
                .onKeyPress(.escape) {
                    focusedCaption = nil
                    return .handled
                }
                .padding(.horizontal, AppTheme.Spacing.md)
                .frame(minHeight: AppTheme.Size.minTouch)
                .background(theme.tools.chipIdle, in: RoundedRectangle.app(AppTheme.Radius.md))
                .overlay(RoundedRectangle.app(AppTheme.Radius.md).strokeBorder(theme.tools.hairline, lineWidth: 1))
            }
        }
    }
}
#endif
