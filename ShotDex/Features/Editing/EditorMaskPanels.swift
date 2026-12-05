import SwiftUI
import ShotDexKit

/// Masks tab, list level. One primary action — New Mask — and one row per mask
/// with its real shape and a summary of what it changes. Everything else lives a
/// level down, inside the mask.
struct EditorMaskListPanel: View {
    @Environment(\.theme) private var theme
    @Environment(\.editorPanelShowsTitle) private var panelShowsTitle
    @Environment(\.editorPanelScrolls) private var panelScrolls
    @Bindable var controller: PhotoEditorController
    @Bindable var chrome: EditorChromeModel
    let rename: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if panelShowsTitle {
                        Text("Masks")
                            .font(EditorTheme.panelTitle)
                            .foregroundStyle(.white)
                    }
                    Text("Tap a mask to adjust that area on its own")
                        .font(EditorTheme.maskSubtitle)
                        .foregroundStyle(theme.tools.secondaryText)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Button {
                    chrome.isNewMaskSheetPresented = true
                } label: {
                    Label("New Mask", systemImage: "plus")
                        .font(EditorTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
                        .minimumHitTarget(drawnHeight: 28)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if controller.recipe.masks.isEmpty {
                emptyState
            } else {
                list
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "circle.dashed")
                .font(EditorTheme.font(size: 26))
                .foregroundStyle(theme.tools.dimText)
            Text("No masks yet")
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.secondaryText)
            Text("A mask limits Light, Color, Detail and Effects to one area.")
                .font(EditorTheme.maskSubtitle)
                .foregroundStyle(theme.tools.dimText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        // Squeezed by the group rows under it (the Duo's 669pt panel), the
        // block slid up until its icon sat 3pt under New Mask.
        .padding(.vertical, AppTheme.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List {
            ForEach(controller.recipe.masks) { mask in
                EditorMaskRow(
                    mask: mask,
                    thumbnail: controller.maskThumbnails[mask.id],
                    isSelected: controller.selectedMaskID == mask.id,
                    onOpen: { open(mask) },
                    onToggleVisibility: {
                        controller.selectMask(mask.id)
                        controller.toggleSelectedMaskVisibility()
                    },
                    onDuplicate: {
                        controller.selectMask(mask.id)
                        controller.duplicateSelectedMask()
                    },
                    onRename: {
                        controller.selectMask(mask.id)
                        rename()
                    },
                    onInvert: {
                        controller.selectMask(mask.id)
                        controller.invertSelectedMask()
                    },
                    onDelete: {
                        controller.selectMask(mask.id)
                        controller.deleteSelectedMask()
                    }
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 3, leading: 14, bottom: 3, trailing: 14))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 56)
        // 56pt row plus its 3pt insets above and below.
        .editorListSizedToRows(controller.recipe.masks.count, rowHeight: 62, scrolls: panelScrolls)
    }

    private func open(_ mask: PhotoMask) {
        controller.selectMask(mask.id)
        controller.editSelectedMaskAdjustments()
    }
}

struct EditorMaskRow: View {
    @Environment(\.theme) private var theme
    let mask: PhotoMask
    let thumbnail: UIImage?
    let isSelected: Bool
    let onOpen: () -> Void
    let onToggleVisibility: () -> Void
    let onDuplicate: () -> Void
    let onRename: () -> Void
    let onInvert: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            thumbnailView
            VStack(alignment: .leading, spacing: 2) {
                Text(mask.name)
                    .font(EditorTheme.maskTitle)
                    .foregroundStyle(isSelected ? theme.accent : .white)
                    .lineLimit(1)
                Text(
                    EditorAdjustmentSummary.text(for: mask.adjustments)
                        ?? "No adjustments yet"
                )
                .font(EditorTheme.maskSubtitle)
                .foregroundStyle(theme.tools.secondaryText)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(action: onToggleVisibility) {
                Image(systemName: mask.isVisible ? "eye" : "eye.slash")
                    .font(EditorTheme.font(size: 15))
                    .foregroundStyle(
                        mask.isVisible ? theme.accent : theme.tools.dimText
                    )
                    .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mask effect")
            .accessibilityValue(mask.isVisible ? "On" : "Off")

            DisclosureChevron(.tool)
        }
        .padding(.horizontal, AppTheme.Spacing.sm)
        .frame(height: 56)
        .background(
            isSelected ? theme.accent.opacity(0.13) : theme.tools.maskRow,
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.lg, style: .continuous)
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: AppTheme.Radius.lg, style: .continuous)
                    .stroke(theme.accent.opacity(0.4), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            Button(action: onDuplicate) {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            Button(action: onRename) {
                Label("Rename", systemImage: "pencil")
            }
            Button(action: onInvert) {
                Label(
                    mask.isInverted ? "Remove Invert" : "Invert",
                    systemImage: "circle.righthalf.filled"
                )
            }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var thumbnailView: some View {
        RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .frame(width: 42, height: 42)
            .overlay {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        // The frame must come before the clip: `.fill` sizes the
                        // view to the aspect-filled rect, so without it a
                        // portrait matte grew to the row's full height and sat
                        // flush against the card's edges.
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
                } else {
                    Image(systemName: mask.components.first?.kind.systemImage ?? "circle.dashed")
                        .font(EditorTheme.font(size: 15))
                        .foregroundStyle(theme.tools.dimText)
                }
            }
            .accessibilityHidden(true)
    }
}


/// Mask housekeeping in the panel's nav row: rename and duplicate, plus dropping
/// one shape of a multi-shape mask. Delete-the-mask lives on the action row as a
/// flat button, so it is not repeated here.
struct EditorMaskActionsMenu: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: PhotoEditorController
    let rename: () -> Void
    /// Removes the whole mask and returns to the list. Turn 31 moved this off the
    /// (now gone) command row and into here.
    var deleteMask: (() -> Void)?
    /// The phone's top row draws it as a 30pt chip like `+` beside it.
    var isChip = false

    var body: some View {
        Menu {
            // The effect switch: on the phone it moved here from the gone nav row's
            // eye (FS-03.05 §3); the strip dims the thumbnail while it is off.
            Button {
                controller.toggleSelectedMaskVisibility()
            } label: {
                if controller.selectedMask?.isVisible == false {
                    Label("Show", systemImage: "eye")
                } else {
                    Label("Hide", systemImage: "eye.slash")
                }
            }
            Button(action: rename) {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                controller.invertSelectedMask()
            } label: {
                Label(
                    controller.selectedMask?.isInverted == true ? "Remove Invert" : "Invert",
                    systemImage: "circle.righthalf.filled"
                )
            }
            Button {
                controller.duplicateSelectedMask()
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            // "Shape", not "Region": a mask is built out of shapes (a brush, a
            // gradient…) combined with +/−. "Region" next to "Mask" read as two
            // names for the same thing.
            if (controller.selectedMask?.components.count ?? 0) > 1 {
                Button(role: .destructive) {
                    controller.deleteSelectedComponent()
                } label: {
                    Label("Delete This Shape", systemImage: "minus.circle")
                }
            }
            if let deleteMask {
                Divider()
                Button(role: .destructive, action: deleteMask) {
                    Label("Delete Mask", systemImage: "trash")
                }
            }
        } label: {
            if isChip {
                Image(systemName: "ellipsis")
                    .font(EditorTheme.font(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(theme.tools.chipIdle, in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
                    .frame(width: 38, height: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            } else {
                Image(systemName: "ellipsis")
                    .font(EditorTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(theme.tools.secondaryText)
                    .frame(width: 40, height: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            }
        }
        .accessibilityLabel("Mask actions")
    }
}

struct EditorMaskDetailPanel: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: PhotoEditorController
    @Bindable var chrome: EditorChromeModel
    let rename: () -> Void

    private var maskIndexLabel: String {
        guard let id = controller.selectedMaskID,
              let index = controller.recipe.masks.firstIndex(where: { $0.id == id })
        else { return "" }
        return "\(index + 1)/\(controller.recipe.masks.count)"
    }

    /// Phone: the thumbnail strip above is the navigation, so there is no nav row
    /// and no accent edge — the first row is the shape row.
    private var isPhone: Bool { !chrome.isWideLayout }

    var body: some View {
        VStack(spacing: 0) {
            if isPhone {
                // Pinned: the brush row stays put while the sliders scroll
                // (FS-03.13c §3). Areas, Add / Subtract and Undo are in the
                // list and the band now.
                if controller.selectedComponent?.kind == .brush {
                    EditorBrushPinnedRow(controller: controller, chrome: chrome)
                }
            } else {
                navigationRow
            }
            EditorAdjustmentGroupsView(
                controller: controller,
                chrome: chrome,
                groups: EditorAdjustmentCatalog.groups(
                    isRAWSource: controller.isRAWSource,
                    scope: .mask
                ),
                footer: { maskShapeSection }
            )
            // Nothing to adjust until the shape is found (FS-03.05 §2).
            .disabled(controller.isDetectingSelectedMask)
            .opacity(controller.isDetectingSelectedMask ? EditorTheme.rowDisabled : 1)
        }
        .overlay(alignment: .top) {
            if !isPhone {
                Rectangle()
                    .fill(theme.accent.opacity(0.6))
                    .frame(height: 2)
            }
        }
    }

    /// Second level of the Masks tab: back to the list, which mask this is, its
    /// effect switch and its own menu. The action row above carries the *shape*
    /// controls instead.
    private var navigationRow: some View {
        // No spacers: at the 320pt sidebar every point of spacing came out of
        // the mask's name, which was left as "B…". The name takes what the
        // fixed-width controls leave.
        HStack(spacing: 4) {
            Button {
                chrome.resetZoom()
                controller.closeSelectedMaskAdjustments()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.left")
                        .font(EditorTheme.font(size: 14, weight: .semibold))
                    Text("Masks")
                        .font(EditorTheme.font(size: 15))
                }
                .foregroundStyle(theme.accent)
                .padding(.trailing, AppTheme.Spacing.xs)
                .frame(height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The way back keeps its word; the name gives way, not this.
            .fixedSize()

            Button {
                chrome.isMaskPickerPresented = true
            } label: {
                HStack(spacing: 4) {
                    if let id = controller.selectedMaskID,
                       let thumbnail = controller.maskThumbnails[id] {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
                    }
                    Text(controller.selectedMask?.name ?? "Mask")
                        .font(EditorTheme.font(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    // "1/1" says nothing; the count only earns its width once
                    // there is something to count.
                    if controller.recipe.masks.count > 1 {
                        Text(maskIndexLabel)
                            .font(EditorTheme.font(size: 12))
                            .foregroundStyle(theme.tools.secondaryText)
                            .fixedSize()
                    }
                    Image(systemName: "chevron.down")
                        .font(EditorTheme.font(size: 9, weight: .semibold))
                        .foregroundStyle(theme.tools.secondaryText)
                }
                .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch, maxHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .layoutPriority(1)

            // No Undo here: the band's Undo is one tap away (E2), and at the
            // sidebar's width its 34pt came out of the mask's name — "Mask 1"
            // read as "…".

            // The mask's *effect* on and off, and it is the eye on purpose:
            // Lightroom and every layers panel taught that instinct, and a
            // checkmark here got read as some kind of selection state. The red
            // overlay in the action row is the one with its own glyph — a red
            // dot, the literal colour it switches.
            Button {
                controller.toggleSelectedMaskVisibility()
            } label: {
                let isEnabled = controller.selectedMask?.isVisible != false
                Image(systemName: isEnabled ? "eye" : "eye.slash")
                    .font(EditorTheme.font(size: 15))
                    .foregroundStyle(isEnabled ? theme.accent : theme.tools.dimText)
                    .frame(width: 40, height: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mask effect")
            .accessibilityValue(
                controller.selectedMask?.isVisible == false ? "Off" : "On"
            )

            EditorMaskActionsMenu(controller: controller, rename: rename) {
                controller.deleteSelectedMask()
                chrome.resetZoom()
                controller.closeSelectedMaskAdjustments()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: EditorLayoutMetrics.maskNavigationRowHeight)
        .overlay(alignment: .bottom) {
            Hairline(.panelDivider)
        }
    }

    @ViewBuilder
    private var maskShapeSection: some View {
        if let component = controller.selectedComponent {
            EditorGroupHeader(title: "Mask · Shape")

            // Add / Subtract for new strokes and shapes. Turn 31 moved it off the
            // command row into the shape section, where it is in reach while
            // painting. On the phone both sit in the first row instead.
            if !isPhone {
                addSubtractRow

                if (controller.selectedMask?.components.count ?? 0) > 1 {
                    componentPicker
                }
            }

            switch component.kind {
            case .brush:
                brushRows(component)
            case .linearGradient:
                hint("Drag the photo to move the gradient, the dots to reshape it")
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .radialGradient:
                hint("Drag the photo to move, the dots to resize")
                shapeFeatherRow(component)
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .subject:
                hint("Every subject in the photo, found on device")
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .people:
                hint("People found on device")
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .object:
                hint("Tap an object on the photo. Add Area › Object picks another")
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .sky:
                hint("Sky detected on device")
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .luminanceRange:
                hint("Pick the range with the Min and Max sliders")
                componentSlider("Min", keyPath: \.luminanceMinimum, range: 0...1)
                componentSlider("Max", keyPath: \.luminanceMaximum, range: 0...1)
                shapeFeatherRow(component)
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .colorRange:
                hint("Tap a colour on the photo")
                componentSlider("Range", keyPath: \.colorTolerance, range: 0.01...1)
                shapeFeatherRow(component)
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .faceSkin, .eyes, .lips:
                hint("Every face in the photo, found on device")
                shapeFeatherRow(component)
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            case .depthRange:
                // Disparity runs 1 at the lens to 0 at the horizon, so "Near"
                // is the top of the band and "Far" the bottom.
                hint("Pick how near and how far the mask reaches")
                componentSlider("Near", keyPath: \.depthMaximum, range: 0...1)
                componentSlider("Far", keyPath: \.depthMinimum, range: 0...1)
                shapeFeatherRow(component)
                componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
            }
        }
    }

    /// Add / Subtract for the next stroke or shape, mirroring `maskOperation`.
    private var addSubtractRow: some View {
        HStack(spacing: 8) {
            ForEach(MaskBlendOperation.allCases) { operation in
                Button {
                    controller.maskOperation = operation
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: operation.symbolName)
                        Text(operation.displayName)
                    }
                }
                .buttonStyle(
                    EditorChipButtonStyle(isSelected: controller.maskOperation == operation)
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppTheme.Size.toolPanelMargin)
        .padding(.top, 2)
    }

    private var componentPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(controller.selectedMask?.components ?? []) { component in
                    Button {
                        controller.selectComponent(component.id)
                    } label: {
                        HStack(spacing: 4) {
                            Image(
                                systemName: component.operation == .add
                                    ? "plus.circle"
                                    : "minus.circle"
                            )
                            Text(component.kind.displayName)
                        }
                    }
                    .buttonStyle(
                        EditorChipButtonStyle(
                            isSelected: component.id == controller.selectedComponentID
                        )
                    )
                }
            }
            .padding(.horizontal, AppTheme.Size.toolPanelMargin)
        }
        .scrollIndicators(.hidden)
        .frame(height: 52)
    }

    /// Size / Feather / Flow are all rows now (28c): the whole panel is one row
    /// language, and the shape controls left the floating pod for the action bar.
    @ViewBuilder
    private func brushRows(_ component: PhotoMaskComponent) -> some View {
        // On the phone Size · Feather · Flow are the pinned row's pills.
        if !isPhone {
            brushSlider("Size", value: controller.brushSize, range: EditorLayoutMetrics.brushSizeRange, resetTo: 0.25) {
                controller.brushSize = $0
            }
            brushSlider("Feather", value: controller.brushFeather, range: 0...1, resetTo: 0.45) {
                controller.brushFeather = $0
            }
            brushSlider("Flow", value: controller.brushFlow, range: 0.05...1, resetTo: 0.8) {
                controller.brushFlow = $0
            }
        }
        componentSlider("Opacity", keyPath: \.opacity, range: 0.01...1)
        Button("Clear Strokes") {
            controller.updateSelectedComponent { $0.brushStrokes = [] }
        }
        .buttonStyle(EditorTextButtonStyle())
        .padding(.horizontal, AppTheme.Size.toolPanelMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(component.brushStrokes.isEmpty)
    }

    private func componentSlider(
        _ title: String,
        keyPath: WritableKeyPath<PhotoMaskComponent, Double>,
        range: ClosedRange<Double>
    ) -> some View {
        EditorPlainSliderRow(
            title: title,
            value: controller.selectedComponent?[keyPath: keyPath] ?? 0,
            range: range,
            isBipolar: false,
            valueText: percent(
                (controller.selectedComponent?[keyPath: keyPath] ?? 0)
                    / max(0.0001, range.upperBound)
            ),
            isActive: false,
            onBeginDrag: { controller.beginContinuousChange() },
            onDrag: { value in
                controller.updateSelectedComponent { $0[keyPath: keyPath] = value }
            },
            onEndDrag: { controller.endContinuousChange() },
            onReset: {}
        )
    }

    /// Brush parameters (Size / Feather / Flow) live on the controller, not the
    /// recipe: no history entry and no continuous-change bracket, so their rows
    /// skip the `beginContinuousChange` plumbing the recipe-backed rows use.
    private func brushSlider(
        _ title: String,
        value: Double,
        range: ClosedRange<Double>,
        resetTo: Double,
        write: @escaping (Double) -> Void
    ) -> some View {
        EditorPlainSliderRow(
            title: title,
            value: value,
            range: range,
            isBipolar: false,
            valueText: EditorLayoutMetrics.brushAmountText(value, in: range),
            isActive: false,
            onBeginDrag: {},
            onDrag: write,
            onEndDrag: {},
            onReset: { write(resetTo) }
        )
    }

    /// A radial / luminance / colour-range shape's own feather, as a row (it used
    /// to be a popup dialog off the floating shape controls).
    private func shapeFeatherRow(_ component: PhotoMaskComponent) -> some View {
        EditorPlainSliderRow(
            title: "Feather",
            value: component.feather,
            range: 0...1,
            isBipolar: false,
            valueText: EditorLayoutMetrics.brushAmountText(component.feather, in: 0...1),
            isActive: false,
            onBeginDrag: { controller.beginContinuousChange() },
            onDrag: { value in
                controller.updateSelectedComponent { $0.feather = value }
            },
            onEndDrag: { controller.endContinuousChange() },
            onReset: { controller.updateSelectedComponent { $0.feather = 0 } }
        )
    }

    @ViewBuilder
    private func hint(_ text: String) -> some View {
        if isPhone {
            Text(text)
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.panelHint)
                .lineLimit(2)
                .minimumScaleFactor(EditorLayoutMetrics.editorPanelRowMinimumScale)
                .padding(.horizontal, AppTheme.Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: EditorLayoutMetrics.editorPanelRowHeight)
        } else {
            Text(text)
                .font(EditorTheme.maskSubtitle)
                .foregroundStyle(theme.tools.dimText)
                .padding(.horizontal, AppTheme.Size.toolPanelMargin)
                .frame(height: 32, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func percent(_ value: Double) -> String {
        "\(Int((min(1, max(0, value)) * 100).rounded()))%"
    }
}

/// Sheet for creating a mask. Each kind says what it does, because `Luminance
/// Range` means nothing to someone who has not used it before.
struct EditorNewMaskSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    /// The photo being edited. The explainer card draws on **this** frame rather
    /// than a stock one: Lightroom illustrates its mask kinds with a stranger's
    /// landscape, which tells you what the tool did to someone else's picture.
    var previewImage: UIImage?
    /// Whether the photo carries a depth map. Depth Range is listed either way,
    /// greyed out with the reason when there is nothing to read.
    var hasDepth = false
    /// Whether a face was found; nil while the check runs.
    var hasFaces: Bool?
    let onSelect: (EditorNewMaskOption) -> Void

    /// The option the user has tapped but not yet created.
    @State private var pending: EditorNewMaskOption?

    var body: some View {
        NavigationStack {
            if let pending {
                explainer(for: pending)
            } else {
                chooser
            }
        }
        .toolsColorScheme()
    }

    /// What this kind will do, on the photo in hand, before it is made.
    private func explainer(for option: EditorNewMaskOption) -> some View {
        VStack(spacing: 16) {
            ZStack {
                if let previewImage {
                    Image(uiImage: previewImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    theme.tools.control
                }
                EditorMaskKindSketch(option: option)
            }
            .frame(height: 200)
            .clipShape(RoundedRectangle.app(AppTheme.Radius.lg))
            .overlay {
                RoundedRectangle.app(AppTheme.Radius.lg)
                    .strokeBorder(theme.tools.hairline, lineWidth: 1)
            }

            Text(option.description)
                .font(EditorTheme.font(size: 13))
                .foregroundStyle(theme.tools.secondaryText)
                .multilineTextAlignment(.center)

            Spacer(minLength: 0)

            Button {
                onSelect(option)
                dismiss()
            } label: {
                Text("Create")
                    .font(EditorTheme.pillLabel)
                    .foregroundStyle(.black)
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .frame(height: EditorLayoutMetrics.editorPrimaryButtonHeight)
                    .background(theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.tools.panel)
        .navigationTitle(option.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Back") { pending = nil }
            }
            .prefersVerticalBar()
        }
    }

    private var chooser: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Choose how to select the area. You can add and subtract several kinds inside one mask.")
                        .font(EditorTheme.font(size: 13))
                        .foregroundStyle(theme.tools.secondaryText)
                        .padding(.horizontal, 4)

                    // One flat column of same-height rows, icon on the left —
                    // the two-column tile grid wrapped its blurbs to different
                    // line counts, so every card was a different size and the
                    // sheet ate the screen.
                    VStack(spacing: 8) {
                        ForEach(EditorNewMaskOption.allCases) { option in
                            row(option)
                        }
                    }
                }
                .padding(16)
            }
            .background(theme.tools.panel)
            .navigationTitle("New Mask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton("Cancel") { dismiss() }
                }
                .prefersVerticalBar()
            }
    }

    private func row(_ option: EditorNewMaskOption) -> some View {
        let reason = option.unavailableReason(hasDepth: hasDepth, hasFaces: hasFaces)
        return Button {
            pending = option
        } label: {
            HStack(spacing: 12) {
                Image(systemName: option.systemImage)
                    .font(EditorTheme.font(size: 18))
                    .foregroundStyle(theme.accent)
                    // Fixed slot so the text column lines up across rows no
                    // matter how wide the glyph is.
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                        .font(EditorTheme.font(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(reason ?? option.description)
                        .font(EditorTheme.maskSubtitle)
                        .foregroundStyle(theme.tools.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            // The height is the row's, not the text's: every card identical.
            .frame(height: 54)
            .background(theme.tools.maskRow, in: RoundedRectangle.app(AppTheme.Radius.md))
            .opacity(reason == nil ? 1 : EditorTheme.rowDisabled)
        }
        .buttonStyle(.plain)
        .disabled(reason != nil)
    }
}

/// Quick jump between masks from the `n/m` control in the mask editor.
struct EditorMaskPickerSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let masks: [PhotoMask]
    let selectedID: UUID?
    let thumbnails: [UUID: UIImage]
    let onSelect: (UUID) -> Void

    var body: some View {
        NavigationStack {
            List(masks) { mask in
                Button {
                    onSelect(mask.id)
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        if let image = thumbnails[mask.id] {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mask.name)
                                .foregroundStyle(.white)
                            if let summary = EditorAdjustmentSummary.text(
                                for: mask.adjustments,
                                limit: 2
                            ) {
                                Text(summary)
                                    .font(EditorTheme.maskSubtitle)
                                    .foregroundStyle(theme.tools.secondaryText)
                            }
                        }
                        Spacer()
                        if mask.id == selectedID {
                            Image(systemName: "checkmark")
                                .foregroundStyle(theme.accent)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Masks")
            .navigationBarTitleDisplayMode(.inline)
        }
        .toolsColorScheme()
    }
}

/// The shape a mask kind makes, drawn over the photo in the explainer card.
///
/// A sketch, not a computed mask: running subject detection to illustrate a
/// button the user has not pressed yet would spend a Vision pass — and the ~2s
/// it takes on a 48MP frame — on a picture they may be about to back out of.
/// The sketch says *where* the kind works; pressing Create says what it finds.
struct EditorMaskKindSketch: View {
    @Environment(\.theme) private var theme
    let option: EditorNewMaskOption

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            ZStack {
                switch option {
                case .sky:
                    tint.frame(height: rect.height * 0.42)
                        .frame(maxHeight: .infinity, alignment: .top)
                case .subject:
                    Capsule()
                        .fill(theme.accent.opacity(0.35))
                        .frame(width: rect.width * 0.3, height: rect.height * 0.66)
                case .people:
                    HStack(spacing: rect.width * 0.08) {
                        Capsule().fill(theme.accent.opacity(0.35))
                        Capsule().fill(theme.accent.opacity(0.35))
                    }
                    .frame(width: rect.width * 0.4, height: rect.height * 0.6)
                case .object:
                    // One thing of several: a single rounded block tinted,
                    // its neighbour left as an outline.
                    HStack(spacing: rect.width * 0.12) {
                        RoundedRectangle(cornerRadius: 6) // design-lint: allow raw-radius,radius-style — mask illustration tile (DESIGN.md §5)
                            .fill(theme.accent.opacity(0.35))
                        RoundedRectangle(cornerRadius: 6) // design-lint: allow raw-radius,radius-style — mask illustration tile (DESIGN.md §5)
                            .stroke(theme.accent.opacity(0.35), lineWidth: 1)
                    }
                    .frame(width: rect.width * 0.5, height: rect.height * 0.4)
                case .background:
                    // The Subject sketch's capsule punched out of a full tint,
                    // drawn even-odd so the hole is exactly that shape.
                    let hole = CGRect(
                        x: rect.midX - rect.width * 0.15,
                        y: rect.midY - rect.height * 0.33,
                        width: rect.width * 0.3,
                        height: rect.height * 0.66
                    )
                    Path { path in
                        path.addRect(rect)
                        path.addRoundedRect(
                            in: hole,
                            cornerSize: CGSize(width: hole.width / 2, height: hole.width / 2)
                        )
                    }
                    .fill(theme.accent.opacity(0.35), style: FillStyle(eoFill: true))
                case .brush:
                    Capsule()
                        .fill(theme.accent.opacity(0.35))
                        .frame(width: rect.width * 0.55, height: rect.height * 0.22)
                        .rotationEffect(.degrees(-18))
                case .radialGradient:
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [theme.accent.opacity(0.5), .clear],
                                center: .center,
                                startRadius: 0,
                                endRadius: rect.width * 0.28
                            )
                        )
                        .frame(width: rect.width * 0.55, height: rect.height * 0.62)
                case .linearGradient:
                    LinearGradient(
                        colors: [theme.accent.opacity(0.5), .clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                case .colorRange:
                    tint.mask {
                        LinearGradient(
                            colors: [.clear, .white, .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
                case .luminanceRange:
                    tint.mask {
                        LinearGradient(
                            colors: [.white, .clear],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    }
                case .faceSkin:
                    Ellipse()
                        .fill(theme.accent.opacity(0.35))
                        .frame(width: rect.width * 0.18, height: rect.height * 0.5)
                case .eyes:
                    HStack(spacing: rect.width * 0.04) {
                        Ellipse().fill(theme.accent.opacity(0.5))
                        Ellipse().fill(theme.accent.opacity(0.5))
                    }
                    .frame(width: rect.width * 0.12, height: rect.height * 0.05)
                    .offset(y: -rect.height * 0.06)
                case .lips:
                    Ellipse()
                        .fill(theme.accent.opacity(0.5))
                        .frame(width: rect.width * 0.07, height: rect.height * 0.06)
                        .offset(y: rect.height * 0.12)
                case .depthRange:
                    // Near things sit low in most frames: a band that fades as
                    // it climbs toward the horizon.
                    tint.mask {
                        LinearGradient(
                            colors: [.white, .white, .clear],
                            startPoint: .bottom,
                            endPoint: .center
                        )
                    }
                }
            }
            .frame(width: rect.width, height: rect.height)
        }
        .allowsHitTesting(false)
    }

    private var tint: some View {
        theme.accent.opacity(0.35)
    }
}
