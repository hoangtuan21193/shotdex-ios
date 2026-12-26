import PencilKit
import ShotDexKit
import SwiftUI

/// A drawing layer's rows (FS-05.01 §4): Draw and Erase, the pen, its
/// colours, Select and Ruler, and Rotate.
struct MarkupDrawRows: View {
    @Environment(\.theme) private var theme
    let model: MarkupModel
    let chrome: MarkupChrome
    let metrics: MarkupMetrics

    private var pen: EditorDrawSession { chrome.pen }

    var body: some View {
        VStack(spacing: 0) {
            if metrics.layout == .inspector {
                inspector
            } else {
                panel
            }
        }
    }

    // MARK: iPhone and Duo

    @ViewBuilder
    private var panel: some View {
        HStack(spacing: 0) {
            modes(width: MarkupDrawMetrics.modeWidth, height: metrics.chipHeight, showsTitle: false)
            Spacer(minLength: AppTheme.Spacing.lg)
            penSizeButton
            Spacer(minLength: metrics.layout == .rail ? AppTheme.Spacing.md : 0)
                .frame(maxWidth: AppTheme.Spacing.md + 2)
            inkButton
        }
        .padding(.horizontal, metrics.row.inset)
        .frame(height: MarkupPanelMetrics.headerHeight)
        .padding(.top, metrics.layout == .rail ? AppTheme.Spacing.xs / 2 : 0)

        if chrome.showsPenSize {
            sizeSlider
            if metrics.layout != .rail, pen.mode == .draw { opacitySlider }
        }
        if pen.mode == .erase { eraserKinds }
        colorRow(title: nil)
            .padding(.top, metrics.layout == .rail ? AppTheme.Spacing.xs : AppTheme.Spacing.xs + 2)
        HStack(spacing: AppTheme.Spacing.sm) {
            toggles(width: MarkupDrawMetrics.toggleWidth)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, metrics.row.inset)
        .frame(height: MarkupPanelMetrics.rowHeight)
        .padding(.top, AppTheme.Spacing.xs + 2)
        .padding(.bottom, metrics.layout == .rail ? AppTheme.Spacing.xs + 1 : AppTheme.Spacing.xs)
        rotateSlider
        if metrics.layout == .rail { opacitySlider }
    }

    /// "6 pt · 100%"; the Duo's narrow panel has Opacity in a row of its own.
    private var penSizeButton: some View {
        Button {
            withAnimation(EditorTheme.animation) { chrome.showsPenSize.toggle() }
        } label: {
            Text(verbatim: metrics.layout == .rail ? sizeText : "\(sizeText) · \(Int((pen.opacity * 100).rounded()))%")
                .font(EditorTheme.font(.callout, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: metrics.layout == .rail ? MarkupDrawMetrics.railSizeWidth : .infinity)
                .frame(height: MarkupDrawMetrics.bandHeight)
                .markupBox(isOn: chrome.showsPenSize)
                .minimumHitTarget(drawnHeight: MarkupDrawMetrics.bandHeight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Size and Opacity", comment: "Markup, VoiceOver: opens the pen's size and opacity"))
        .accessibilityValue(Text(verbatim: "\(sizeText), \(Int((pen.opacity * 100).rounded()))%"))
    }

    /// The pen's colour; opens the inks and the palette on one page.
    private var inkButton: some View {
        Button {
            openPalette(withInks: true)
        } label: {
            Circle()
                .fill(MarkupPalette.color(pen.color))
                .padding(MarkupDrawMetrics.inkInset)
                .overlay { Circle().strokeBorder(theme.tools.trackBorder, lineWidth: 1) }
                .frame(width: MarkupPanelMetrics.stepButtonWidth, height: MarkupPanelMetrics.stepButtonWidth)
                .minimumHitTarget(drawnHeight: MarkupPanelMetrics.stepButtonWidth)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Ink and color, \(pen.ink.title)", comment: "Markup, VoiceOver: opens the pen's inks and colors"))
    }

    // MARK: iPad

    @ViewBuilder
    private var inspector: some View {
        VStack(spacing: AppTheme.Spacing.sm + 2) {
            modes(width: nil, height: MarkupPanelMetrics.rowHeight, showsTitle: true)
            Menu {
                Picker(selection: Binding(get: { pen.ink }, set: { pen.ink = $0 })) {
                    ForEach(EditorDrawInk.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                } label: { EmptyView() }
            } label: {
                HStack {
                    Text(pen.ink.title).font(EditorTheme.font(.button)).foregroundStyle(.white)
                    Spacer(minLength: 0)
                    MenuChevron(.tool, compact: true)
                }
                .padding(.horizontal, AppTheme.Spacing.md + 2)
                .frame(height: metrics.chipHeight)
                .markupBox()
            }
            .accessibilityLabel(Text("Ink, \(pen.ink.title)", comment: "Markup, VoiceOver: which ink the pen draws with"))
        }
        .padding(.horizontal, metrics.row.inset)
        if pen.mode == .erase { eraserKinds.padding(.top, AppTheme.Spacing.sm) }
        colorRow(title: String(localized: "Color", comment: "Markup: a row of colors"))
            .padding(.top, AppTheme.Spacing.sm + 3)
            .padding(.bottom, AppTheme.Spacing.xs + 2)
        sizeSlider
        opacitySlider
        rotateSlider
        HStack(spacing: AppTheme.Spacing.sm) { toggles(width: nil) }
            .padding(.horizontal, metrics.row.inset)
            .padding(.top, AppTheme.Spacing.xs + 1)
    }

    // MARK: Pieces

    private func modes(width: CGFloat?, height: CGFloat, showsTitle: Bool) -> some View {
        HStack(spacing: showsTitle ? 2 : 0) {
            ForEach([EditorDrawSession.Mode.draw, .erase]) { mode in
                let isOn = pen.mode == mode
                Button {
                    pen.mode = mode
                } label: {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        Image(systemName: mode.systemImage).font(EditorTheme.font(.subhead))
                        if showsTitle { Text(mode.title).font(EditorTheme.font(.subhead, weight: .semibold)) }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: width ?? .infinity)
                    .frame(height: height)
                    .markupBox(isOn: isOn, idle: .clear)
                    .minimumHitTarget(drawnHeight: height)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .markupBox()
    }

    private var eraserKinds: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            ForEach(EditorDrawSession.EraserKind.allCases) { kind in
                chip(kind == .strokes
                    ? String(localized: "Whole Strokes", comment: "Markup: the eraser takes a whole stroke at a time")
                    : String(localized: "Part of a Stroke", comment: "Markup: the eraser takes only what it touches"),
                    isOn: pen.eraserKind == kind, width: nil) { pen.eraserKind = kind }
            }
        }
        .padding(.horizontal, metrics.row.inset)
        .frame(height: MarkupPanelMetrics.rowHeight)
    }

    @ViewBuilder
    private func toggles(width: CGFloat?) -> some View {
        chip(EditorDrawSession.Mode.select.title, isOn: pen.mode == .select, width: width) {
            pen.mode = pen.mode == .select ? .draw : .select
        }
        chip(String(localized: "Ruler", comment: "Markup: a ruler to draw along"), isOn: pen.isRulerActive, width: width) {
            pen.isRulerActive.toggle()
        }
    }

    private func chip(_ title: String, isOn: Bool, width: CGFloat?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(EditorTheme.font(metrics.layout == .inspector ? .subhead : .callout, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: width ?? .infinity)
                .frame(height: metrics.chipHeight)
                .markupBox(isOn: isOn)
                .minimumHitTarget(drawnHeight: metrics.chipHeight)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func colorRow(title: String?) -> some View {
        MarkupColorRow(title: title, colors: MarkupPalette.pen, color: pen.color, metrics: metrics,
                       pick: { pen.color = $0 }, openPalette: { openPalette(withInks: false) })
    }

    private func openPalette(withInks: Bool) {
        let pen = pen
        chrome.colorPalette = EditorColorPaletteRequest(
            id: "markup.pen", color: { pen.color }, onBegin: {}, onChange: { pen.color = $0 }, onEnd: {},
            ink: withInks ? EditorInkChoice(current: { pen.ink }, choose: { pen.ink = $0 }) : nil
        )
    }

    private var sizeText: String { "\(Int(pen.width.rounded())) pt" }

    private var sizeSlider: some View {
        MarkupSlider(
            id: "pen.size", title: String(localized: "Size", comment: "Markup: a slider, how wide the pen is"),
            value: Double(pen.width), range: Double(pen.widthRange.lowerBound)...Double(pen.widthRange.upperBound),
            text: sizeText, model: model, chrome: chrome,
            change: { pen.width = CGFloat($0) }, reset: { pen.width = min(max(MarkupChrome.penWidth, pen.widthRange.lowerBound), pen.widthRange.upperBound) }
        )
    }

    private var opacitySlider: some View {
        MarkupSlider(
            id: "pen.opacity", title: MarkupValue.opacity.title, value: pen.opacity * 100, range: 5...100,
            text: String(Int((pen.opacity * 100).rounded())), detent: 100, model: model, chrome: chrome,
            change: { pen.opacity = $0 / 100 }, reset: { pen.opacity = 1 }
        )
    }

    private var rotateSlider: some View {
        let degrees = model.selectedLayer?.rotationDegrees ?? 0
        return MarkupSlider(
            id: "pen.rotate", title: MarkupValue.rotate.title, value: degrees, range: -180...180,
            text: String(format: "%.0f°", degrees), isBipolar: true, detent: 0, model: model, chrome: chrome,
            change: { model.rotateSelectedLayer(to: $0) }, reset: { model.rotateSelectedLayer(to: 0) }
        )
    }
}

private enum MarkupDrawMetrics {
    static let modeWidth: CGFloat = 64
    static let bandHeight: CGFloat = 36
    static let railSizeWidth: CGFloat = 60
    static let toggleWidth: CGFloat = 84
    static let inkInset: CGFloat = 6
}
