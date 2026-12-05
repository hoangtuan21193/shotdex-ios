import ShotDexKit
import SwiftUI

/// The Watermark screen (FS-05.04 §4) — tier D, dark, pushed from a form's
/// Watermark row, Done top right. One configuration for every form.
///
/// - Phone 402×874 and the Duo's cover (382pt after its rail): preview on
///   top (320pt; 240 on the cover), controls scrolling underneath.
/// - Duo inner 951×669: preview left, a 320pt control column right.
/// - iPad: the Mac-style tool frame — one toolbar row over everything
///   (back, title, Before and After · Zoom · Hide Inspector, Done), preview
///   left, a 360pt inspector right, a filmstrip under a landscape preview.
/// - Every other layout has Before and After and Zoom on the preview's top
///   corners (FS-05.04 §4a).
struct WatermarkScreen: View {
    @Environment(\.theme) private var theme
    @Bindable var model: WatermarkModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var accent
    @Environment(\.isDuoInner) private var isDuoInner

    @State private var isTypingSize = false
    @State private var typedSize = ""
    /// Hide Inspector on the iPad (FS-05.04 §4a); not remembered.
    @State private var showsInspector = true

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Group {
                if UIDevice.current.userInterfaceIdiom == .pad, size.width >= 700 {
                    padLayout(size)
                } else if size.width >= 700 {
                    wideLayout(size)
                } else {
                    compactLayout(size)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .background(theme.tools.panelSolid.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // Dark here only: a preferred scheme travelled up to the Export
        // card on iPad and stayed after Back (FS-05.04 AC-21).
        .scopedDarkAppearance()
        .alert(WatermarkCopy.sizeInPixels(), isPresented: $isTypingSize) {
            TextField(WatermarkCopy.pixels(), text: $typedSize)
                .keyboardType(.numberPad)
            Button(WatermarkCopy.set()) {
                if let pixels = Int(typedSize.trimmingCharacters(in: .whitespaces)) { model.setSizePixels(pixels) }
            }
            Button(WatermarkCopy.cancel(), role: .cancel) {}
        }
    }

    // MARK: Layouts

    private func compactLayout(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            header
            WatermarkPreviewPager(model: model, pill: true, showsCornerTools: true)
                .frame(height: size.height < 700 ? 240 : 320)
                .background(Color.black)
            ScrollView {
                controls
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .padding(.vertical, AppTheme.Spacing.md)
            }
        }
    }

    private func wideLayout(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 0) {
                WatermarkPreviewPager(model: model, pill: true, showsCornerTools: true)
                    .background(Color.black)
                Hairline(.panelEdge, axis: .vertical)
                ScrollView {
                    controls
                        .padding(.horizontal, 20)
                        .padding(.vertical, AppTheme.Spacing.md)
                }
                .frame(width: 320)
            }
        }
    }

    /// The bar every phone layout shares: back to the form, the title, Done.
    private var header: some View {
        ZStack {
            Text(WatermarkCopy.watermark())
                .font(EditorTheme.font(size: 16, weight: .semibold))
                .foregroundStyle(.white)
            HStack {
                Button(action: { dismiss() }) {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left").font(EditorTheme.font(size: 16, weight: .semibold))
                        Text(model.formTitle).font(EditorTheme.font(size: 16))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .frame(height: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.formTitle)
                Spacer()
                doneButton(height: 36)
            }
            .padding(.horizontal, AppTheme.Spacing.md)
        }
        .frame(height: 52)
        // The Duo's inner display has no top safe area but ~66pt corner
        // curves; Back and Done sat at y 6. Their 40pt row now starts at the
        // shared inset.
        .padding(.top, isDuoInner ? CompareLayout.duoInnerTopInset - (52 - 40) / 2 : 0)
        .background(theme.tools.panelSolid)
        .overlay(alignment: .bottom) { Hairline(.panelDivider) }
    }

    private func doneButton(height: CGFloat) -> some View {
        Button { dismiss() } label: {
            Text(WatermarkCopy.done())
                .font(EditorTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, AppTheme.Spacing.lg)
                .frame(height: height)
                .background(accent, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Phone controls

    @ViewBuilder
    private var controls: some View {
        if model.hasPresets {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: Binding(get: { model.isEnabled }, set: { model.setEnabled($0) })) {
                    Text(WatermarkCopy.addWatermark())
                        .font(EditorTheme.font(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .tint(accent)
                .frame(minHeight: AppTheme.Size.minTouch)

                VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                    CompressionGroupLabel(text: WatermarkCopy.watermark())
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: AppTheme.Spacing.sm) {
                            ForEach(model.presets.presets) { preset in presetChip(preset) }
                        }
                    }
                }

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                        CompressionGroupLabel(text: WatermarkCopy.position()).frame(width: 120, alignment: .leading)
                        positionGrid(cell: CGSize(width: 36, height: 36), gap: 6, radius: AppTheme.Radius.sm)
                    }
                    .fixedSize()
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                        CompressionGroupLabel(text: WatermarkCopy.size())
                        sizeStepper
                        Text(WatermarkCopy.percentOfShortSide(model.sizeFraction))
                            .font(EditorTheme.font(size: 12))
                            .foregroundStyle(theme.tools.dimText.opacity(1.3))
                    }
                }

                slider(WatermarkCopy.margin(), value: model.placement.margin, range: WatermarkPlacement.marginRange, reset: 0.03, set: model.setMargin)
                slider(WatermarkCopy.opacity(), value: model.placement.opacity, range: WatermarkPlacement.opacityRange, reset: 1, set: model.setOpacity)
            }
            .disabled(false)
        } else {
            WatermarkEmptyState()
        }
    }

    private func presetChip(_ preset: SignaturePreset) -> some View {
        let selected = model.isEnabled && model.selectedPreset?.id == preset.id
        let availability = model.availability(of: preset)
        return Button {
            model.choose(preset)
        } label: {
            VStack(spacing: 2) {
                Text(preset.name)
                    .font(EditorTheme.font(size: 14, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? .white : .white.opacity(0.85))
                Text(WatermarkCopy.chipDetail(preset, availability: availability))
                    .font(EditorTheme.font(size: 11))
            }
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(minHeight: 48)
        }
        .buttonStyle(CompressionChoiceStyle(selected: selected))
        .disabled(!availability.isSelectable)
        .opacity(availability.isSelectable ? 1 : 0.45)
        .accessibilityLabel(WatermarkScreen.presetLabel(preset, availability))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// `Logo, Missing file` — the chip's name and why it is limited.
    static func presetLabel(_ preset: SignaturePreset, _ availability: WatermarkAvailability) -> String {
        switch availability {
        case .available: preset.name
        case .missingFile: "\(preset.name), \(WatermarkCopy.missingFile())"
        case .fontUnavailable: "\(preset.name), \(WatermarkCopy.unavailable())"
        }
    }

    private func positionGrid(cell: CGSize, gap: CGFloat, radius: CGFloat) -> some View {
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(WatermarkAnchor.allCases.filter { $0.row == row }) { anchor in
                        let selected = model.placement.anchor == anchor
                        Button {
                            model.setAnchor(anchor)
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: radius, style: .continuous)
                                    .fill(selected ? Color.white.opacity(0.18) : theme.tools.control)
                                RoundedRectangle(cornerRadius: selected ? 3 : 3, style: .continuous)
                                    .fill(selected ? Color.white : theme.tools.dimText)
                                    .frame(width: selected ? 12 : 6, height: selected ? 12 : 6)
                            }
                            .frame(width: cell.width, height: cell.height)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(WatermarkCopy.positionLabel(anchor))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WatermarkCopy.position())
    }

    private var sizeStepper: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            stepButton("−", label: WatermarkCopy.smaller()) { model.stepSize(by: -1) }
            Button {
                typedSize = "\(model.sizePixels)"
                isTypingSize = true
            } label: {
                Text(WatermarkCopy.pixelValue(model.sizePixels))
                    .font(EditorTheme.font(size: 16, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 74, minHeight: AppTheme.Size.minTouch)
                    .background(theme.tools.panel, in: RoundedRectangle.app(AppTheme.Radius.md))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(WatermarkCopy.size())
            .accessibilityValue(WatermarkCopy.pixelValue(model.sizePixels))
            .accessibilityAdjustableAction { direction in
                model.stepSize(by: direction == .increment ? 1 : -1)
            }
            stepButton("+", label: WatermarkCopy.larger()) { model.stepSize(by: 1) }
        }
        .disabled(!model.isEnabled)
    }

    private func stepButton(_ glyph: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph)
                .font(EditorTheme.font(size: 22))
                .foregroundStyle(.white)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.md))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func slider(
        _ label: String,
        value: Double,
        range: ClosedRange<Double>,
        reset: Double,
        set: @escaping (Double) -> Void
    ) -> some View {
        EditorValueSlider(
            label: label,
            value: value,
            range: range,
            valueText: "\(Int((value * 100).rounded()))%",
            accessibilityName: label,
            onBeginDrag: {},
            onDrag: set,
            onReset: { set(reset) }
        )
        .environment(\.editorSliderStacked, true)
        .padding(.horizontal, -AppTheme.Spacing.lg)
    }

    // MARK: iPad

    private func padLayout(_ size: CGSize) -> some View {
        let landscape = size.width >= 1100
        let inspectorWidth: CGFloat = 360
        return ZStack(alignment: .top) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: WatermarkPadMetrics.contentTop)
                    WatermarkPreviewPager(model: model, pill: false)
                        .padding(.horizontal, WatermarkPadMetrics.previewInset)
                    if model.pages.count > 1 {
                        if landscape {
                            WatermarkFilmstrip(model: model)
                                .frame(height: 100)
                        } else {
                            Text(WatermarkCopy.pageCounter(model.currentIndex + 1, of: model.pages.count))
                                .font(EditorTheme.font(size: 15).monospacedDigit())
                                .foregroundStyle(theme.tools.secondaryText)
                                .padding(.vertical, AppTheme.Spacing.lg)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .background(Color.black)
                if showsInspector {
                    WatermarkInspector(
                        model: model, accent: accent, isPortrait: !landscape,
                        isTypingSize: $isTypingSize, typedSize: $typedSize
                    )
                    .frame(width: inspectorWidth)
                    .transition(.move(edge: .trailing))
                }
            }
            padToolbar
        }
        // The boards measure from the screen's edges: the toolbar at y 32
        // clears the 24pt status bar, the inspector runs to both edges.
        .ignoresSafeArea()
    }

    /// The iPad's one toolbar row, over preview and inspector alike (boards
    /// `IP22_Watermark`, `IPP18_Watermark`): back, title, the preview tools'
    /// capsule, Done.
    private var padToolbar: some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Button(action: { dismiss() }) {
                Image(systemName: "chevron.left")
                    .font(EditorTheme.font(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                    .editorGlass(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(WatermarkCopy.backTo(model.formTitle))
            VStack(alignment: .leading, spacing: 2) {
                Text(WatermarkCopy.watermark())
                    .font(EditorTheme.font(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                Text(WatermarkCopy.padSubtitle(form: model.formTitle, count: model.pages.count, index: model.currentIndex + 1))
                    .font(EditorTheme.font(size: 13).monospacedDigit())
                    .foregroundStyle(theme.tools.secondaryText)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                WatermarkBeforeAfterButton(model: model)
                WatermarkZoomMenu(model: model)
                Hairline(.toolRule, axis: .vertical).frame(height: 22).padding(.horizontal, 4)
                Button {
                    withAnimation(EditorTheme.animation) { showsInspector.toggle() }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(EditorTheme.font(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: AppTheme.Size.minTouch, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsInspector ? WatermarkCopy.hideInspector() : WatermarkCopy.showInspector())
            }
            .padding(.horizontal, 2)
            .frame(height: AppTheme.Size.minTouch)
            .editorGlass(Capsule())
            Button { dismiss() } label: {
                Text(WatermarkCopy.done())
                    .font(EditorTheme.font(size: 17, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 20)
                    .frame(height: AppTheme.Size.minTouch)
                    .background(accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, WatermarkPadMetrics.toolbarInset)
        .padding(.top, WatermarkPadMetrics.toolbarTop)
        .frame(height: WatermarkPadMetrics.toolbarTop + 44, alignment: .bottom)
    }
}

/// The iPad frame's numbers, from `IP22_Watermark`: the toolbar 44 tall at
/// y 32, 16 from both edges; content starts under it.
enum WatermarkPadMetrics {
    static let toolbarTop: CGFloat = 32
    static let toolbarInset: CGFloat = 16
    static let contentTop: CGFloat = toolbarTop + 44 + 12
    /// The photo at 28 from the column's edges: 960 wide in landscape.
    static let previewInset: CGFloat = 28
}

/// The iPad inspector (board `IP22_Watermark`): under the toolbar, the
/// Watermark section — Add Watermark and the presets as rows — and the
/// Placement section — Position, Size, Margin, Opacity.
private struct WatermarkInspector: View {
    @Environment(\.theme) private var theme
    @Bindable var model: WatermarkModel
    let accent: Color
    /// Board `IPP18_Watermark`: the switch above the sections, and Position
    /// and Size as sections of their own; landscape (`IP22`) groups them
    /// under Placement.
    let isPortrait: Bool
    @Binding var isTypingSize: Bool
    @Binding var typedSize: String

    @State private var showsPresets = true
    @State private var showsPlacement = true
    @State private var showsPosition = true
    @State private var showsSize = true

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: WatermarkPadMetrics.contentTop)
            ScrollView {
                if model.hasPresets, isPortrait {
                    portraitSections
                } else if model.hasPresets {
                    VStack(spacing: 0) {
                        section(WatermarkCopy.watermark(), isOpen: $showsPresets) {
                            enabledSwitch
                            VStack(spacing: 0) {
                                ForEach(model.presets.presets) { presetRow($0) }
                            }
                            .padding(.horizontal, AppTheme.Spacing.sm)
                        }
                        Hairline(.panelDivider)
                        section(WatermarkCopy.placement(), isOpen: $showsPlacement) {
                            placement
                        }
                    }
                    .padding(.bottom, AppTheme.Spacing.xl)
                } else {
                    WatermarkEmptyState().padding(AppTheme.Spacing.lg)
                }
            }
        }
        .background(theme.tools.panel)
        .overlay(alignment: .leading) { Hairline(.panelEdge, axis: .vertical) }
    }

    private var enabledSwitch: some View {
        Toggle(isOn: Binding(get: { model.isEnabled }, set: { model.setEnabled($0) })) {
            Text(WatermarkCopy.addWatermark()).font(EditorTheme.font(size: 17, weight: .semibold)).foregroundStyle(.white)
        }
        .tint(accent)
        .frame(minHeight: AppTheme.Size.minTouch)
        .padding(.horizontal, AppTheme.Spacing.lg)
    }

    private var divider: some View {
        Hairline(.panelDivider)
    }

    private var portraitSections: some View {
        VStack(alignment: .leading, spacing: 0) {
            enabledSwitch.padding(.bottom, 12)
            divider
            section(WatermarkCopy.watermark(), isOpen: $showsPresets) {
                VStack(spacing: 2) {
                    ForEach(model.presets.presets) { presetRow($0) }
                }
                .padding(.leading, AppTheme.Spacing.sm)
                .padding(.trailing, AppTheme.Spacing.lg)
            }
            divider
            section(WatermarkCopy.position(), isOpen: $showsPosition) {
                anchorGrid(cell: CGSize(width: 64, height: 44), gap: 8)
                    .padding(.horizontal, AppTheme.Spacing.lg)
            }
            divider
            section(WatermarkCopy.size(), isOpen: $showsSize) {
                HStack(spacing: 12) {
                    HStack(spacing: 0) {
                        sizeField(width: 96)
                        chevronStep("chevron.down", label: WatermarkCopy.smaller()) { model.stepSize(by: -1) }
                        Hairline(.toolRule, axis: .vertical).frame(height: 44)
                        chevronStep("chevron.up", label: WatermarkCopy.larger()) { model.stepSize(by: 1) }
                    }
                    .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.md))
                    .clipShape(RoundedRectangle.app(AppTheme.Radius.md))
                    .disabled(!model.isEnabled)
                    Text(WatermarkCopy.percentOfShortSide(model.sizeFraction))
                        .font(EditorTheme.font(size: 15))
                        .foregroundStyle(theme.tools.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, AppTheme.Spacing.lg)
            }
            inlineSlider(WatermarkCopy.margin(), value: model.placement.margin, range: WatermarkPlacement.marginRange, set: model.setMargin)
            inlineSlider(WatermarkCopy.opacity(), value: model.placement.opacity, range: WatermarkPlacement.opacityRange, set: model.setOpacity)
        }
        .padding(.bottom, AppTheme.Spacing.xl)
    }

    private func sizeField(width: CGFloat) -> some View {
        Button {
            typedSize = "\(model.sizePixels)"
            isTypingSize = true
        } label: {
            Text(WatermarkCopy.pixelValue(model.sizePixels))
                .font(EditorTheme.font(size: 15).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: width - 20, alignment: .trailing)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .frame(height: AppTheme.Size.minTouch)
                .background(theme.tools.panel)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WatermarkCopy.size())
        .accessibilityValue(WatermarkCopy.pixelValue(model.sizePixels))
    }

    private func chevronStep(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(EditorTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func anchorGrid(cell: CGSize, gap: CGFloat) -> some View {
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(WatermarkAnchor.allCases.filter { $0.row == row }) { anchor in
                        anchorCell(anchor, size: cell)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WatermarkCopy.position())
    }

    private func section<Content: View>(
        _ title: String,
        isOpen: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(EditorTheme.animation) { isOpen.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.down")
                        .font(EditorTheme.font(size: 13, weight: .semibold))
                        .rotationEffect(.degrees(isOpen.wrappedValue ? 0 : -90))
                        .frame(width: 16, height: 48)
                        .foregroundStyle(theme.tools.secondaryText)
                    Text(title).font(EditorTheme.font(size: 17, weight: .semibold)).foregroundStyle(.white)
                    Spacer()
                }
                .frame(height: 48)
                .padding(.leading, 12)
                .padding(.trailing, AppTheme.Spacing.lg)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOpen.wrappedValue ? WatermarkCopy.collapse(title) : WatermarkCopy.expand(title))
            if isOpen.wrappedValue { content() }
        }
        .padding(.bottom, AppTheme.Spacing.sm)
    }

    private func presetRow(_ preset: SignaturePreset) -> some View {
        let selected = model.isEnabled && model.selectedPreset?.id == preset.id
        let availability = model.availability(of: preset)
        return Button {
            model.choose(preset)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(EditorTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(preset.name).font(EditorTheme.font(size: 17)).foregroundStyle(.white)
                    Text(WatermarkCopy.chipDetail(preset, availability: availability))
                        .font(EditorTheme.font(size: 13))
                        .foregroundStyle(theme.tools.secondaryText)
                }
                Spacer(minLength: 0)
                if !availability.isSelectable {
                    Image(systemName: "exclamationmark.triangle")
                        .font(EditorTheme.font(size: 15))
                        .foregroundStyle(.yellow)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, AppTheme.Spacing.sm)
            .frame(height: 52)
            .background(selected ? theme.tools.chipSelected.opacity(0.6) : .clear, in: RoundedRectangle.app(AppTheme.Radius.md))
            .contentShape(Rectangle())
            .opacity(availability.isSelectable ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!availability.isSelectable)
        .accessibilityLabel(WatermarkScreen.presetLabel(preset, availability))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var placement: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: AppTheme.Spacing.lg) {
                anchorGrid(cell: CGSize(width: 52, height: 44), gap: 6)
                VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                    Text(WatermarkCopy.size()).font(EditorTheme.font(size: 17)).foregroundStyle(.white)
                    Button {
                        typedSize = "\(model.sizePixels)"
                        isTypingSize = true
                    } label: {
                        Text(WatermarkCopy.pixelValue(model.sizePixels))
                            .font(EditorTheme.font(size: 17).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.horizontal, 12)
                            .frame(height: AppTheme.Size.minTouch)
                            .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.md))
                            .overlay(RoundedRectangle.app(AppTheme.Radius.md).stroke(theme.tools.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(WatermarkCopy.size())
                    .accessibilityValue(WatermarkCopy.pixelValue(model.sizePixels))
                    HStack(spacing: 0) {
                        stepButton("minus", label: WatermarkCopy.smaller()) { model.stepSize(by: -1) }
                        Hairline(.toolRule, axis: .vertical).frame(height: 20)
                        stepButton("plus", label: WatermarkCopy.larger()) { model.stepSize(by: 1) }
                        Spacer(minLength: 0)
                    }
                    .frame(height: AppTheme.Size.minTouch)
                    .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.md))
                }
                .disabled(!model.isEnabled)
            }
            .padding(.horizontal, AppTheme.Spacing.lg)
            Text(WatermarkCopy.percentOfShortSide(model.sizeFraction))
                .font(EditorTheme.font(size: 13))
                .foregroundStyle(theme.tools.secondaryText)
                .padding(.horizontal, AppTheme.Spacing.lg)
            inlineSlider(WatermarkCopy.margin(), value: model.placement.margin, range: WatermarkPlacement.marginRange, set: model.setMargin)
            inlineSlider(WatermarkCopy.opacity(), value: model.placement.opacity, range: WatermarkPlacement.opacityRange, set: model.setOpacity)
        }
    }

    private func anchorCell(_ anchor: WatermarkAnchor, size: CGSize) -> some View {
        let selected = model.placement.anchor == anchor
        return Button {
            model.setAnchor(anchor)
        } label: {
            ZStack {
                RoundedRectangle.app(AppTheme.Radius.md)
                    .fill(selected ? Color.white.opacity(0.18) : theme.tools.control)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(selected ? Color.white : theme.tools.dimText)
                    .frame(width: selected ? 14 : 6, height: selected ? 14 : 6)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WatermarkCopy.positionLabel(anchor))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(EditorTheme.font(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 56, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Label, slider, value — the inspector row of IPAD_STYLE (row 44,
    /// label 17, value 15, the system knob).
    private func inlineSlider(
        _ label: String,
        value: Double,
        range: ClosedRange<Double>,
        set: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(EditorTheme.font(size: 17))
                .foregroundStyle(.white)
                .frame(width: 88, alignment: .leading)
            Slider(value: Binding(get: { value }, set: set), in: range)
                .tint(Color.white.opacity(0.62))
                .accessibilityLabel(label)
                .accessibilityValue("\(Int((value * 100).rounded()))%")
            Text("\(Int((value * 100).rounded()))%")
                .font(EditorTheme.font(size: 15).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 60, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(height: AppTheme.Size.minTouch)
        .padding(.horizontal, AppTheme.Spacing.lg)
    }
}

/// "No watermarks yet", and where to make one (FS-05.04 §5).
struct WatermarkEmptyState: View {
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            Image(systemName: "signature")
                .font(EditorTheme.font(size: 28, weight: .medium))
                .foregroundStyle(theme.tools.secondaryText)
                .accessibilityHidden(true)
            Text(WatermarkCopy.noWatermarksYet())
                .font(.headline)
                .foregroundStyle(.white)
            Text(WatermarkCopy.howToMakeOne())
                .font(.subheadline)
                .foregroundStyle(theme.tools.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppTheme.Spacing.xl)
    }
}
