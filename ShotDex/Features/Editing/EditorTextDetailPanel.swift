import SwiftUI
import UIKit
import ShotDexKit

/// Controls for the selected overlay layer.
///
/// Grouped the way the work goes: what it says, what it looks like, how it sits on
/// the photo. Outline and shadow share a section because they exist for the same
/// reason — a white caption over a bright sky is unreadable without one of them.
struct EditorTextDetailPanel: View {
    @Environment(\.theme) private var theme
    @Environment(\.editorPanelScrolls) private var panelScrolls
    @Bindable var controller: PhotoEditorController
    @Bindable var chrome: EditorChromeModel
    let editText: () -> Void
    let pickFont: () -> Void
    let replaceImage: () -> Void
    let saveSignature: () -> Void

    /// Phone (FS-05.01 §6): the layer strip above already names the layer and
    /// carries delete / save preset / order in its `⋯`, so there is no header, no
    /// section titles, and the rows sit on the 40pt grid.
    private var isPhone: Bool { !chrome.isWideLayout }

    var body: some View {
        VStack(spacing: 0) {
            if !isPhone { header }
            if let overlay = controller.selectedOverlay {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        switch overlay.kind {
                        case .text where isPhone:
                            phoneTextRows(overlay)
                        case .text:
                            textSections(overlay)
                        case .image:
                            imageSections(overlay)
                        case .shape:
                            shapeSections(overlay)
                        case .magnifier:
                            magnifierSections(overlay)
                        case .drawing:
                            EmptyView()
                        }
                        if overlay.kind != .drawing {
                            Section {
                                placementRows(overlay)
                            } header: {
                                EditorGroupHeader(title: isPhone ? "" : "Placement")
                            }
                        }
                    Color.clear.frame(height: 16)
                }
                .editorPanelScroll(panelScrolls)
                .scrollDisabled(chrome.activePlainSliderID != nil)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button {
                // Back to the list, but the layer stays selected so its box and
                // move / resize gestures remain live on the photo.
                controller.closeOverlayDetail()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(EditorTheme.font(size: 12, weight: .semibold))
                    Text("Layers")
                        .font(EditorTheme.font(size: 13, weight: .semibold))
                }
                .foregroundStyle(theme.accent)
                .frame(height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button("Save Preset", action: saveSignature)
                .buttonStyle(EditorTextButtonStyle())

            Button {
                controller.deleteSelectedOverlay()
            } label: {
                Image(systemName: "trash")
                    .font(EditorTheme.font(size: 13, weight: .medium))
                    .foregroundStyle(theme.tools.secondaryText)
                    .frame(width: 40, height: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete layer")
        }
        .padding(.horizontal, AppTheme.Spacing.sm)
    }

    // MARK: Text layer

    @ViewBuilder
    private func textSections(_ overlay: PhotoOverlay) -> some View {
        Section {
            contentRow(overlay)
            fontRow(overlay)
            styleAlignmentRow(overlay)
        } header: {
            EditorGroupHeader(title: "Text", isFirst: true)
        }

        Section {
            colorControl(
                idPrefix: "overlay.fill",
                color: overlay.fill,
                keyPath: \.fill
            )
            slider(
                overlay,
                "Opacity",
                id: "overlay.opacity",
                keyPath: \.opacity,
                range: 0...100,
                detent: 100,
                defaultValue: 1,
                text: percent
            )
        } header: {
            EditorGroupHeader(title: "Fill")
        }

        Section {
            slider(
                overlay,
                "Outline",
                id: "overlay.outline",
                keyPath: \.outlineWidth,
                range: 0...12,
                defaultValue: 0,
                text: { String(format: "%.1f", $0 * 100) }
            )
            if overlay.hasOutline {
                colorControl(
                    idPrefix: "overlay.outlineColor",
                    color: overlay.outlineColor,
                    keyPath: \.outlineColor
                )
            }
            slider(
                overlay,
                "Shadow",
                id: "overlay.shadow",
                keyPath: \.shadowOpacity,
                range: 0...100,
                defaultValue: 0,
                text: percent,
                after: { layer in
                    // A shadow at zero blur and zero offset is invisible, so
                    // turning the control up has to hand over something to see.
                    guard layer.shadowOpacity > 0.001 else { return }
                    if layer.shadowRadius == 0, layer.shadowOffsetY == 0 {
                        layer.shadowRadius = 0.12
                        layer.shadowOffsetY = 0.06
                    }
                }
            )
            if overlay.hasShadow {
                slider(
                    overlay,
                    "Blur",
                    id: "overlay.shadowRadius",
                    keyPath: \.shadowRadius,
                    range: 0...50,
                    defaultValue: 0.12,
                    text: { String(format: "%.0f", $0 * 100) }
                )
                slider(
                    overlay,
                    "Offset",
                    id: "overlay.shadowOffset",
                    keyPath: \.shadowOffsetY,
                    range: -40...40,
                    isBipolar: true,
                    detent: 0,
                    defaultValue: 0.06,
                    text: { String(format: "%.0f", $0 * 100) }
                )
            }
        } header: {
            EditorGroupHeader(title: "Outline & Shadow")
        }

        Section {
            slider(
                overlay,
                "Width",
                id: "overlay.width",
                keyPath: \.maximumWidth,
                range: 10...100,
                defaultValue: 0.9,
                text: percent
            )
            slider(
                overlay,
                "Leading",
                id: "overlay.lineSpacing",
                keyPath: \.lineSpacing,
                range: 0...100,
                defaultValue: 0.15,
                text: { String(format: "%.0f", $0 * 100) }
            )
            slider(
                overlay,
                "Tracking",
                id: "overlay.tracking",
                keyPath: \.tracking,
                range: -10...40,
                isBipolar: true,
                detent: 0,
                defaultValue: 0,
                text: { String(format: "%.0f", $0 * 100) }
            )
        } header: {
            EditorGroupHeader(title: "Layout")
        }
    }

    /// The text layer on the phone in the order of `PH15_MarkupText`: face,
    /// colour, what it says, then the B · I · U | alignment | Size row; then the
    /// finer controls. Every control of the stacked layout is here.
    @ViewBuilder
    private func phoneTextRows(_ overlay: PhotoOverlay) -> some View {
        fontRow(overlay)
        colorControl(idPrefix: "overlay.fill", color: overlay.fill, keyPath: \.fill)
        contentRow(overlay)
        styleAlignmentRow(overlay)
        slider(
            overlay, "Opacity", id: "overlay.opacity", keyPath: \.opacity, range: 0...100,
            detent: 100, defaultValue: 1, text: percent
        )
        slider(
            overlay, "Outline", id: "overlay.outline", keyPath: \.outlineWidth, range: 0...12,
            defaultValue: 0, text: { String(format: "%.1f", $0 * 100) }
        )
        if overlay.hasOutline {
            colorControl(idPrefix: "overlay.outlineColor", color: overlay.outlineColor, keyPath: \.outlineColor)
        }
        slider(
            overlay, "Shadow", id: "overlay.shadow", keyPath: \.shadowOpacity, range: 0...100,
            defaultValue: 0, text: percent,
            after: { layer in
                guard layer.shadowOpacity > 0.001 else { return }
                if layer.shadowRadius == 0, layer.shadowOffsetY == 0 {
                    layer.shadowRadius = 0.12
                    layer.shadowOffsetY = 0.06
                }
            }
        )
        if overlay.hasShadow {
            slider(
                overlay, "Blur", id: "overlay.shadowRadius", keyPath: \.shadowRadius, range: 0...50,
                defaultValue: 0.12, text: { String(format: "%.0f", $0 * 100) }
            )
            slider(
                overlay, "Offset", id: "overlay.shadowOffset", keyPath: \.shadowOffsetY, range: -40...40,
                isBipolar: true, detent: 0, defaultValue: 0.06, text: { String(format: "%.0f", $0 * 100) }
            )
        }
        slider(
            overlay, "Width", id: "overlay.width", keyPath: \.maximumWidth, range: 10...100,
            defaultValue: 0.9, text: percent
        )
        slider(
            overlay, "Leading", id: "overlay.lineSpacing", keyPath: \.lineSpacing, range: 0...100,
            defaultValue: 0.15, text: { String(format: "%.0f", $0 * 100) }
        )
        slider(
            overlay, "Tracking", id: "overlay.tracking", keyPath: \.tracking, range: -10...40,
            isBipolar: true, detent: 0, defaultValue: 0, text: { String(format: "%.0f", $0 * 100) }
        )
    }

    private func contentRow(_ overlay: PhotoOverlay) -> some View {
        Button(action: editText) {
            HStack(spacing: 8) {
                Text("Content")
                    .font(EditorTheme.rowLabel)
                    .foregroundStyle(theme.tools.secondaryText)
                    .frame(width: EditorLayoutMetrics.sliderLabelWidth, alignment: .leading)
                Text(preview(of: overlay))
                    .font(EditorTheme.rowLabel)
                    .foregroundStyle(overlay.text.isEmpty ? theme.tools.dimText : .white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                DisclosureChevron(.tool)
            }
            .padding(.horizontal, isPhone ? AppTheme.Spacing.lg : AppTheme.Size.toolPanelMargin)
            .frame(height: isPhone ? EditorLayoutMetrics.editorPanelRowHeight : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func fontRow(_ overlay: PhotoOverlay) -> some View {
        let resolved = TextOverlayLayout.resolvedFont(for: overlay, pointSize: 20)
        return Button(action: pickFont) {
            HStack(spacing: 8) {
                Text("Font")
                    .font(EditorTheme.rowLabel)
                    .foregroundStyle(theme.tools.secondaryText)
                    .frame(width: EditorLayoutMetrics.sliderLabelWidth, alignment: .leading)
                // Phone: the name is set in the face it names (FS-05.02).
                Text(fontName(overlay))
                    .font(isPhone ? Font(TextOverlayLayout.resolvedFont(for: overlay, pointSize: 16).font) : EditorTheme.rowLabel)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if resolved.didSubstitute {
                    // Never silent: the caption is being laid out in a different
                    // typeface than the one this recipe asked for.
                    Text("Unavailable")
                        .font(EditorTheme.font(size: 9, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(DataColors.clipping)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(DataColors.clipping.opacity(0.18), in: Capsule())
                }
                Spacer(minLength: 0)
                DisclosureChevron(.tool)
            }
            .padding(.horizontal, isPhone ? AppTheme.Spacing.lg : AppTheme.Size.toolPanelMargin)
            .frame(height: isPhone ? EditorLayoutMetrics.editorPanelRowHeight : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// B · I · U | alignment | Size − N px + (FS-03.17 §5 D13, `PH15_MarkupText`).
    /// Shared by every layout; the Size slider is gone in favour of the stepper.
    private func styleAlignmentRow(_ overlay: PhotoOverlay) -> some View {
        EditorTextStyleRow(
            overlay: overlay,
            shortEdge: controller.overlayShortEdgePixels,
            update: { controller.updateSelectedOverlay($0) }
        )
    }

    // MARK: Image layer

    @ViewBuilder
    private func imageSections(_ overlay: PhotoOverlay) -> some View {
        Section {
            if isMissing(overlay) {
                Text("This signature's image is no longer stored on this device. "
                    + "Pick it again to bring the layer back.")
                    .font(EditorTheme.maskSubtitle)
                    .foregroundStyle(DataColors.clipping)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, AppTheme.Size.toolPanelMargin)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Choose Image", action: replaceImage)
                    .buttonStyle(EditorChipButtonStyle(isSelected: false))
                Spacer(minLength: 0)
            }
            .font(EditorTheme.font(size: 13, weight: .medium))
            .padding(.horizontal, AppTheme.Size.toolPanelMargin)
            .padding(.vertical, 2)
            slider(
                overlay,
                "Size",
                id: "overlay.size",
                keyPath: \.size,
                range: 2...100,
                defaultValue: PhotoOverlay(kind: .image).size,
                text: percent
            )
            slider(
                overlay,
                "Opacity",
                id: "overlay.opacity",
                keyPath: \.opacity,
                range: 0...100,
                detent: 100,
                defaultValue: 1,
                text: percent
            )
        } header: {
            EditorGroupHeader(title: isPhone ? "" : "Image", isFirst: true)
        }
    }

    // MARK: Shape

    @ViewBuilder
    private func shapeSections(_ overlay: PhotoOverlay) -> some View {
        Section {
            styleRow(overlay)
            colorControl(idPrefix: "overlay.fill", color: overlay.fill, keyPath: \.fill)
            if overlay.shapeStyle.supportsFill {
                EditorToggleRow(title: "Filled", isOn: overlay.isFilled) { filled in
                    controller.updateSelectedOverlay { $0.isFilled = filled }
                }
            }
            if !overlay.isFilled || !overlay.shapeStyle.supportsFill {
                slider(
                    overlay,
                    "Thickness",
                    id: "overlay.strokeWidth",
                    keyPath: \.strokeWidth,
                    range: 0.1...4,
                    defaultValue: PhotoOverlay(kind: .shape).strokeWidth,
                    text: { String(format: "%.2f%%", $0 * 100) }
                )
            }
            slider(
                overlay,
                "Width",
                id: "overlay.size",
                keyPath: \.size,
                range: 2...150,
                defaultValue: PhotoOverlay(kind: .shape).size,
                text: percent
            )
            slider(
                overlay,
                "Height",
                id: "overlay.heightRatio",
                keyPath: \.heightRatio,
                range: 5...200,
                defaultValue: PhotoOverlay(kind: .shape).heightRatio,
                text: percent
            )
            slider(
                overlay,
                "Opacity",
                id: "overlay.opacity",
                keyPath: \.opacity,
                range: 0...100,
                detent: 100,
                defaultValue: 1,
                text: percent
            )
        } header: {
            EditorGroupHeader(title: isPhone ? "" : "Shape", isFirst: true)
        }
    }

    /// The five styles as one row of chips. A shape's style is changeable after
    /// the fact rather than fixed at creation: someone who wanted a circle and
    /// drew a box should not have to delete the layer and place a new one.
    private func styleRow(_ overlay: PhotoOverlay) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(OverlayShapeStyle.allCases) { style in
                    Button {
                        controller.updateSelectedOverlay { $0.shapeStyle = style }
                    } label: {
                        Label(style.displayName, systemImage: style.systemImage)
                            .labelStyle(.iconOnly)
                            .font(EditorTheme.font(size: 14, weight: .medium))
                            .frame(width: 34, height: 28)
                    }
                    .buttonStyle(EditorChipButtonStyle(isSelected: overlay.shapeStyle == style))
                    .accessibilityLabel(style.displayName)
                }
            }
            .padding(.horizontal, AppTheme.Size.toolPanelMargin)
            .padding(.vertical, 4)
        }
    }

    // MARK: Magnifier

    @ViewBuilder
    private func magnifierSections(_ overlay: PhotoOverlay) -> some View {
        Section {
            slider(
                overlay,
                "Zoom",
                id: "overlay.magnification",
                keyPath: \.magnification,
                range: 1...6,
                scale: 1,
                defaultValue: PhotoOverlay.magnifier().magnification,
                text: { String(format: "%.1f\u{00D7}", $0) }
            )
            slider(
                overlay,
                "Size",
                id: "overlay.size",
                keyPath: \.size,
                range: 5...100,
                defaultValue: PhotoOverlay.magnifier().size,
                text: percent
            )
            colorControl(idPrefix: "overlay.fill", color: overlay.fill, keyPath: \.fill)
            slider(
                overlay,
                "Rim",
                id: "overlay.strokeWidth",
                keyPath: \.strokeWidth,
                range: 0...4,
                defaultValue: PhotoOverlay(kind: .magnifier).strokeWidth,
                text: { String(format: "%.2f%%", $0 * 100) }
            )
            slider(
                overlay,
                "Opacity",
                id: "overlay.opacity",
                keyPath: \.opacity,
                range: 0...100,
                detent: 100,
                defaultValue: 1,
                text: percent
            )
        } header: {
            EditorGroupHeader(title: isPhone ? "" : "Magnifier", isFirst: true)
        }
    }

    // MARK: Placement

    @ViewBuilder
    private func placementRows(_ overlay: PhotoOverlay) -> some View {
        // Degrees, not a fraction, so this row's slider works in stored units.
        slider(
            overlay,
            "Rotate",
            id: "overlay.rotation",
            keyPath: \.rotationDegrees,
            range: -180...180,
            scale: 1,
            isBipolar: true,
            detent: 0,
            defaultValue: 0,
            text: { String(format: "%.0f\u{00B0}", $0) }
        )
        slider(
            overlay,
            "Across",
            id: "overlay.centerX",
            keyPath: \.center.x,
            range: 0...100,
            detent: 50,
            defaultValue: 0.5,
            text: percent
        )
        slider(
            overlay,
            "Down",
            id: "overlay.centerY",
            keyPath: \.center.y,
            range: 0...100,
            detent: 50,
            defaultValue: overlay.kind == .text ? 0.9 : 0.88,
            text: percent
        )
        // On the phone these live in the layer strip's `⋯`.
        if !isPhone {
            HStack(spacing: 8) {
                Button("Send Backward") { controller.moveSelectedOverlayBackward() }
                    .buttonStyle(EditorChipButtonStyle(isSelected: false))
                Button("Bring Forward") { controller.moveSelectedOverlayForward() }
                    .buttonStyle(EditorChipButtonStyle(isSelected: false))
                Spacer(minLength: 0)
            }
            .font(EditorTheme.font(size: 13, weight: .medium))
            .padding(.horizontal, AppTheme.Size.toolPanelMargin)
            .padding(.vertical, 4)
        }
    }

    // MARK: Helpers

    /// One row per editable number.
    ///
    /// `scale` is the bridge between the two units in play: the recipe stores
    /// fractions, and a panel showing "0.05" where it means "5%" is unreadable. The
    /// slider works in display units and divides on the way back in.
    ///
    /// Every drag opens and closes a continuous change, so a gesture is one undo
    /// step rather than one per frame.
    private func slider(
        _ overlay: PhotoOverlay,
        _ title: String,
        id: String,
        keyPath: WritableKeyPath<PhotoOverlay, Double>,
        range: ClosedRange<Double>,
        scale: Double = 100,
        isBipolar: Bool = false,
        detent: Double? = nil,
        defaultValue: Double,
        text: (Double) -> String,
        after: ((inout PhotoOverlay) -> Void)? = nil
    ) -> some View {
        let stored = overlay[keyPath: keyPath]
        return EditorPlainSliderRow(
            title: title,
            value: stored * scale,
            range: range,
            isBipolar: isBipolar,
            valueText: text(stored),
            isActive: chrome.activePlainSliderID == id,
            detent: detent,
            onBeginDrag: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                chrome.activePlainSliderID = id
                // `beginOverlayGesture`, not `beginContinuousChange`: the preview
                // leaves the overlays out while a layer is selected, so a sweep
                // needs the undo grouping but no render at all.
                controller.beginOverlayGesture()
            },
            onDrag: { value in
                controller.updateSelectedOverlay { layer in
                    layer[keyPath: keyPath] = value / scale
                    after?(&layer)
                }
            },
            onEndDrag: {
                chrome.activePlainSliderID = nil
                controller.endOverlayGesture()
            },
            onReset: {
                controller.updateSelectedOverlay { layer in
                    layer[keyPath: keyPath] = defaultValue
                    after?(&layer)
                }
            }
        )
    }

    private func colorControl(
        idPrefix: String,
        color: OverlayColor,
        keyPath: WritableKeyPath<PhotoOverlay, OverlayColor>
    ) -> some View {
        EditorOverlayColorControl(
            chrome: chrome,
            idPrefix: idPrefix,
            color: color,
            onBegin: { controller.beginOverlayGesture() },
            onChange: { picked in
                controller.updateSelectedOverlay { $0[keyPath: keyPath] = picked }
                // A colour chosen here is what the next layer starts from, the same
                // way the brush keeps its last size.
                if keyPath == \PhotoOverlay.fill { controller.lastFill = picked }
            },
            onEnd: { controller.endOverlayGesture() }
        )
    }

    private func preview(of overlay: PhotoOverlay) -> String {
        guard !overlay.text.isEmpty else { return "Tap to write" }
        return controller.resolvedText(for: overlay)
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func fontName(_ overlay: PhotoOverlay) -> String {
        if overlay.fontPostScriptName.isEmpty { return OverlayFontChoice.system.displayName }
        return overlay.fontFamilyName.isEmpty
            ? overlay.fontPostScriptName
            : overlay.fontFamilyName
    }

    private func isMissing(_ overlay: PhotoOverlay) -> Bool {
        guard let id = overlay.imageID else { return true }
        return !OverlayImageStore().imageExists(id: id)
    }

    private func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value * 100)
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

/// The text layer's style line (FS-03.17 §5 D13): Bold · Italic · Underline,
/// the three alignments, and the Size stepper that reads in photo pixels.
/// One line on the phone (`PH15_MarkupText`); where a column is too narrow for
/// that, the stepper drops to a second line rather than squeezing the chips.
struct EditorTextStyleRow: View {
    @Environment(\.theme) private var theme
    let overlay: PhotoOverlay
    /// Cropped short edge in pixels; zero when unknown (the stepper shows %).
    let shortEdge: Double
    let update: ((inout PhotoOverlay) -> Void) -> Void

    @State private var isTypingPixels = false
    @State private var typedPixels = ""

    private static let chipWidth = EditorStripLayout.styleChipWidth

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                styleChips
                alignment
                    .padding(.leading, AppTheme.Spacing.md)
                Spacer(minLength: AppTheme.Spacing.md)
                stepper
            }
            VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                HStack(spacing: AppTheme.Spacing.md) {
                    styleChips
                    alignment
                }
                stepper
            }
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(minHeight: EditorLayoutMetrics.editorPanelRowHeight)
        .alert("Text Size", isPresented: $isTypingPixels) {
            TextField("Pixels", text: $typedPixels)
                .keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Set") { applyTypedPixels() }
        } message: {
            Text("Size in pixels of this photo, \(pixelRange.lowerBound) to \(pixelRange.upperBound).")
        }
    }

    private var styleChips: some View {
        HStack(spacing: EditorStripLayout.styleChipGap) {
            toggle("Bold", isOn: overlay.isBold, key: \.isBold) {
                Text(verbatim: "B").fontWeight(.bold)
            }
            toggle("Italic", isOn: overlay.isItalic, key: \.isItalic) {
                Text(verbatim: "I").font(EditorTheme.font(size: 13, design: .serif).italic())
            }
            toggle("Underline", isOn: overlay.isUnderlined, key: \.isUnderlined) {
                Text(verbatim: "U").underline()
            }
        }
    }

    private func toggle(
        _ name: LocalizedStringKey,
        isOn: Bool,
        key: WritableKeyPath<PhotoOverlay, Bool>,
        @ViewBuilder label: () -> Text
    ) -> some View {
        Button {
            update { $0[keyPath: key].toggle() }
        } label: {
            label()
                .font(EditorTheme.font(size: 13))
                .foregroundStyle(.white)
                .frame(width: Self.chipWidth, height: EditorStripLayout.chipHeight)
                .background(
                    isOn ? theme.tools.chipSelected : theme.tools.chipIdle,
                    in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                )
                .minimumHitTarget(drawnHeight: EditorStripLayout.chipHeight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var alignment: some View {
        HStack(spacing: 0) {
            ForEach(OverlayTextAlignment.allCases) { alignment in
                let isSelected = overlay.alignment == alignment
                Button {
                    update { $0.alignment = alignment }
                } label: {
                    Image(systemName: alignment.systemImage)
                        .font(EditorTheme.font(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: Self.chipWidth, height: EditorStripLayout.chipHeight)
                        .background(
                            isSelected ? theme.tools.chipSelected : .clear,
                            in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                        )
                        .minimumHitTarget(drawnHeight: EditorStripLayout.chipHeight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(alignment.accessibilityName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background(
            theme.tools.chipIdle,
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
        )
        // One control of three, exactly one lit (FS-03.13c §5).
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Alignment")
    }

    private var stepper: some View {
        HStack(spacing: 0) {
            stepButton("Smaller", glyph: "\u{2212}", direction: -1)
            Button {
                beginTypingPixels()
            } label: {
                Text(verbatim: TextOverlaySizeStep.label(for: overlay.size, shortEdge: shortEdge))
                    .font(EditorTheme.font(size: 12).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(EditorLayoutMetrics.editorPanelRowMinimumScale)
                    .frame(maxWidth: .infinity)
                    .frame(height: EditorStripLayout.chipHeight)
                    .contentShape(Rectangle())
                    .minimumHitTarget(drawnHeight: EditorStripLayout.chipHeight)
            }
            .buttonStyle(.plain)
            .disabled(shortEdge <= 0)
            stepButton("Larger", glyph: "+", direction: 1)
        }
        .frame(width: EditorStripLayout.sizeStepperWidth)
        .background(
            theme.tools.chipIdle,
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
        )
        // One adjustable element for VoiceOver: swipe up / down steps the size,
        // and "Type Pixels" opens the same entry a tap on the number does.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Size")
        .accessibilityValue(Text(verbatim: TextOverlaySizeStep.label(for: overlay.size, shortEdge: shortEdge)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
        .accessibilityActions {
            if shortEdge > 0 {
                Button("Type Pixels") { beginTypingPixels() }
            }
        }
    }

    /// The size range in this photo's pixels, for the entry alert's message.
    private var pixelRange: ClosedRange<Int> {
        TextOverlaySizeStep.pixels(for: TextOverlaySizeStep.range.lowerBound, shortEdge: shortEdge)
            ... TextOverlaySizeStep.pixels(for: TextOverlaySizeStep.range.upperBound, shortEdge: shortEdge)
    }

    private func step(_ direction: Int) {
        guard TextOverlaySizeStep.canStep(overlay.size, direction: direction) else { return }
        update { $0.size = TextOverlaySizeStep.stepped($0.size, direction: direction) }
    }

    private func beginTypingPixels() {
        typedPixels = shortEdge > 0
            ? String(TextOverlaySizeStep.pixels(for: overlay.size, shortEdge: shortEdge))
            : ""
        isTypingPixels = true
    }

    private func stepButton(_ name: LocalizedStringKey, glyph: String, direction: Int) -> some View {
        let isEnabled = TextOverlaySizeStep.canStep(overlay.size, direction: direction)
        return Button {
            step(direction)
        } label: {
            Text(verbatim: glyph)
                .font(EditorTheme.font(size: 16))
                .foregroundStyle(isEnabled ? Color.white : theme.tools.dimText)
                .frame(width: EditorStripLayout.chipHeight, height: EditorStripLayout.chipHeight)
                .contentShape(Rectangle())
                .minimumHitTarget(drawnHeight: EditorStripLayout.chipHeight)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(name)
    }

    private func applyTypedPixels() {
        guard let pixels = Int(typedPixels.trimmingCharacters(in: .whitespaces)),
              let size = TextOverlaySizeStep.size(forPixels: pixels, shortEdge: shortEdge)
        else { return }
        update { $0.size = size }
    }
}
