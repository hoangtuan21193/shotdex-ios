// iOS only: the Duo is an iPhone.
#if os(iOS)
import SwiftUI

/// The Duo inner display's right strip — the one iOS 27.1 keeps for its
/// vertical status bar, where the app's own tab bar sits. Tier-D screens that
/// meet it (the Create tools) put their buttons there the same way the tab bar
/// does: one round button under the clock and Wi-Fi, the tools in a capsule
/// at thumb height (user 2026-12-12). The content beside it gets the rest of
/// the 951pt instead of leaving the strip black.
///
/// Three groups at most, by function (HIG Toolbars › Item groupings): the
/// commit action alone on top; under it one cell per setting, each opening
/// its own narrow panel beside the rail — a list for a choice, a vertical
/// slider for a value (`panels`); at thumb height the modes and tools that
/// act on the picture, and Frames, which a tool screen's frame tools sit
/// beside (`tools`). Where a screen has no settings, Frames is its one panel
/// and takes the middle group. Wrap each group in `DuoRailGroup`.
///
/// Placed by the screen in an `HStack` that ignores the trailing safe area,
/// at `DuoRail.width(trailingInset:)` wide, starting under the screen's top bar.
struct DuoToolRail<Top: View, Panels: View, Tools: View>: View {
    @ViewBuilder var top: Top
    @ViewBuilder var panels: Panels
    @ViewBuilder var tools: Tools

    var body: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            top
            panels
            Spacer(minLength: AppTheme.Spacing.lg)
            tools
        }
        .padding(.top, DuoRail.topInset)
        .padding(.bottom, AppTheme.Spacing.lg)
        .frame(maxWidth: .infinity)
    }
}

/// One group of rail cells in its own glass capsule.
struct DuoRailGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: AppTheme.Spacing.xs) {
            content
        }
        .padding(AppTheme.Spacing.xs)
        .editorGlass(Capsule())
    }
}

enum DuoRail {
    /// At least as wide as the tab bar's strip; wider if iOS makes it so.
    /// Read the inset where the safe area still applies: a view that
    /// extends into the strip sees an inset of zero.
    static func width(trailingInset: CGFloat) -> CGFloat { max(84, trailingInset) }
    /// The clock and Wi-Fi end ~26pt under a create screen's top bar; the
    /// round button starts below them, where the tab bar's Settings sits.
    static let topInset: CGFloat = 44
    /// A card that holds a whole panel's worth of controls (Frames, the
    /// collage's Style and Text).
    static let panelWidth: CGFloat = 280
    /// A list of choices — one column, a name and a line under it.
    static let listWidth: CGFloat = 208
    /// A list of short choices: a count, a ratio.
    static let shortListWidth: CGFloat = 112
    /// One vertical slider.
    static let sliderWidth: CGFloat = 84
    /// The vertical slider's track: long enough for a fine drag, short
    /// enough that the card ends above the rail's lower capsule.
    static let sliderTrackHeight: CGFloat = 240
}

/// A panel opened from a rail cell: a card as tall as what it holds, beside
/// the rail and level with its round button — not a full-height column. The
/// column left half the display's 669pt as an empty dark slab under a
/// one-screen panel (user 2026-12-12). Tapping its cell again, or a tap on
/// the picture, closes it. Taller content scrolls inside the card. It sits
/// flush against the picture: the Duo is short of picture area.
struct DuoRailPanel<Content: View>: View {
    @Environment(\.theme) private var theme
    /// Nil when the content brings its own header (the Frames list).
    let title: String?
    var width: CGFloat = DuoRail.panelWidth
    /// VoiceOver's two-finger scrub closes it, as a tap on the picture does.
    var onDismiss: () -> Void = {}
    @ViewBuilder var content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                // The panel's name, small: a narrow panel opened from an
                // icon has to say what it is (user 2026-12-12: a bare "3" on
                // the rail read as nothing).
                Text(title)
                    .font(EditorTheme.font(.body, weight: .semibold))
                    .foregroundStyle(theme.tools.secondaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, AppTheme.Spacing.xs)
                    .frame(maxWidth: .infinity, alignment: width < DuoRail.listWidth ? .center : .leading)
                    .padding(.leading, width < DuoRail.listWidth ? 0 : AppTheme.Spacing.sm)
                    .frame(minHeight: AppTheme.Spacing.xxl + AppTheme.Spacing.sm)
            }
            // One copy of the content (a `ViewThatFits` would build two, and
            // a slider mid-drag or a typed field would lose its state when
            // the card crossed the height it fits in): the scroller is capped
            // at the content's own height, so a short panel hugs it.
            ScrollView {
                content
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight > 0 ? contentHeight : nil)
            .padding(.bottom, AppTheme.Spacing.sm)
        }
        .padding(.top, title == nil ? 0 : AppTheme.Spacing.xs)
        .frame(width: width, alignment: .leading)
        .background(theme.tools.panelSolid, in: RoundedRectangle.app(AppTheme.Radius.lg))
        .clipShape(RoundedRectangle.app(AppTheme.Radius.lg))
        // Level with the rail's round button; the bottom gap matches the
        // rail's, so a long panel ends where the capsule does.
        .padding(.top, DuoRail.topInset)
        .padding(.bottom, AppTheme.Spacing.lg)
        .frame(maxHeight: .infinity, alignment: .top)
        .transition(.move(edge: .trailing).combined(with: .opacity))
        .accessibilityAction(.escape, onDismiss)
    }
}

/// The rail's round button — Save on a create screen, where the tab bar has
/// Settings.
struct DuoRailButton: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let accessibilityLabel: String
    /// Accent glyph: the one action the screen is for.
    var isProminent = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(EditorTheme.font(.headline, weight: .semibold))
                .foregroundStyle(!isEnabled ? theme.tools.glyphDisabled : isProminent ? theme.accent : .white)
                .frame(width: AppTheme.Size.glassButton, height: AppTheme.Size.glassButton)
                .editorGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// One tool in the rail's capsule: a glyph, filled behind when it is the
/// mode in use, its panel is open or its switch is on — as the tab bar marks
/// its tab.
struct DuoRailCell: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let systemImage: String
    let accessibilityLabel: String
    var isSelected = false
    /// A switch that is on: the glyph in accent, no fill — the fill means a
    /// panel is open or a mode is in use, and a switch is neither.
    var isOn = false
    /// The glyph's colour while the switch is on, where accent would say the
    /// wrong thing (red for a switch that deletes).
    var onTint: Color?
    /// A small dot: something in that panel wants a look.
    var hasBadge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(EditorTheme.font(.headline))
                .foregroundStyle(glyphColor)
                .frame(width: AppTheme.Size.glassButton, height: AppTheme.Size.glassButton)
                .background(isSelected ? theme.tools.openCell : .clear, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if hasBadge {
                        Circle().fill(theme.warning)
                            .frame(width: AppTheme.Spacing.sm, height: AppTheme.Spacing.sm)
                            .padding(AppTheme.Spacing.sm)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var glyphColor: Color {
        if !isEnabled { return theme.tools.glyphDisabled }
        if isOn { return onTint ?? theme.accent }
        return isSelected ? theme.accent : .white
    }
}

/// A line of small print at the foot of a rail panel: a caveat that belongs
/// to the choices above it.
struct DuoRailFootnote: View {
    @Environment(\.theme) private var theme
    let text: String
    var color: Color?

    var body: some View {
        Text(text)
            .font(EditorTheme.maskSubtitle)
            .foregroundStyle(color ?? theme.tools.dimText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AppTheme.Spacing.sm)
            .padding(.top, AppTheme.Spacing.xs)
    }
}

/// A row in a rail list: a choice, with an optional line under it saying what
/// it is for. The chosen one is filled and in accent, like the rail cell.
struct DuoRailListRow<Leading: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var subtitle: String?
    var isSelected = false
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder var leading: Leading
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppTheme.Spacing.sm) {
                leading
                VStack(alignment: alignment, spacing: 2) {
                    Text(title)
                        .font(EditorTheme.font(.subhead, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? theme.accent : .white)
                    if let subtitle {
                        Text(subtitle)
                            .font(EditorTheme.maskSubtitle)
                            .foregroundStyle(theme.tools.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            }
            .padding(.horizontal, AppTheme.Spacing.sm)
            .padding(.vertical, AppTheme.Spacing.sm)
            .frame(minHeight: AppTheme.Size.minTouch)
            .background(isSelected ? theme.tools.openCell : .clear, in: RoundedRectangle.app(AppTheme.Radius.md))
            .contentShape(RoundedRectangle.app(AppTheme.Radius.md))
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension DuoRailListRow where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, isSelected: Bool = false,
         alignment: HorizontalAlignment = .leading, action: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, isSelected: isSelected, alignment: alignment,
                  leading: { EmptyView() }, action: action)
    }
}

/// One value from a rail cell: the number over a vertical track the thumb
/// drags (user 2026-12-12). Double-tap resets, like every editor slider;
/// VoiceOver adjusts it by `step`, twentieths of the range by default.
struct DuoRailSlider: View {
    @Environment(\.theme) private var theme
    let value: Double
    let range: ClosedRange<Double>
    let valueText: String
    /// A line under the track: what the value means in the output.
    var detail: String?
    var detailColor: Color?
    /// Snaps here with a tick, as the editor's sliders do.
    var detent: Double?
    /// One VoiceOver adjustment. A control that rounds to whole numbers
    /// passes 1, or a twentieth of a 1…10 range rounds back to where it was.
    var step: Double?
    let accessibilityName: String
    let onDrag: (Double) -> Void
    let onReset: () -> Void
    @State private var isHoldingDetent = false

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    var body: some View {
        let height = DuoRail.sliderTrackHeight
        let thumb = AppTheme.Size.glassButton / 2
        VStack(spacing: AppTheme.Spacing.sm) {
            Text(valueText)
                .font(EditorTheme.font(.subhead, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText())
            ZStack(alignment: .bottom) {
                Capsule().fill(theme.tools.sliderNeutralTrack)
                    .frame(width: 4, height: height)
                Capsule().fill(theme.tools.sliderFill)
                    .frame(width: 4, height: height * fraction)
                Circle().fill(.white)
                    .frame(width: thumb, height: thumb)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .offset(y: -(height - thumb) * fraction)
            }
            .frame(width: AppTheme.Size.minTouch, height: height)
            .contentShape(Rectangle())
            .gesture(
                // Not zero: a double-tap to reset must not first move the
                // value to where the finger landed (and on Focus Stack, ask
                // to clear the retouch for a tap that changes nothing).
                DragGesture(minimumDistance: 4)
                    .onChanged { drag in
                        let f = 1 - min(1, max(0, (drag.location.y - thumb / 2) / (height - thumb)))
                        onDrag(snapped(range.lowerBound + f * (range.upperBound - range.lowerBound)))
                    }
                    .onEnded { _ in isHoldingDetent = false }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { onReset() })
            if let detail {
                // An estimate is "a · b · c": one fact a line in a column
                // this narrow, never a word broken across two.
                Text(detail.replacingOccurrences(of: " · ", with: "\n"))
                    .font(EditorTheme.maskSubtitle)
                    .foregroundStyle(detailColor ?? theme.tools.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, AppTheme.Spacing.xs)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(detail.map { "\(valueText), \($0)" } ?? valueText)
        .accessibilityAdjustableAction { direction in
            let step = step ?? (range.upperBound - range.lowerBound) / 20
            let next = direction == .increment ? value + step : value - step
            onDrag(min(range.upperBound, max(range.lowerBound, next)))
        }
    }

    private func snapped(_ raw: Double) -> Double {
        guard let detent else { return raw }
        let result = EditorLayoutMetrics.snapped(raw, detent: detent, range: range,
                                                 trackWidth: DuoRail.sliderTrackHeight)
        let isOnDetent = result == detent
        if isOnDetent, !isHoldingDetent { UISelectionFeedbackGenerator().selectionChanged() }
        isHoldingDetent = isOnDetent
        return result
    }
}

extension View {
    /// While a rail panel is open, a tap on the picture puts it away (user
    /// 2026-12-12). Alongside the picture's own gestures, never instead of
    /// them: the tap still picks the slot it lands on, and a drag (a brush
    /// stroke, an arranged frame) is not a tap. Screens turn it off while a
    /// tool paints or arranges, where every touch is the tool's.
    func duoRailDismissesOnTap(_ isPanelOpen: Bool, dismiss: @escaping () -> Void) -> some View {
        simultaneousGesture(TapGesture().onEnded { dismiss() }, including: isPanelOpen ? .all : .subviews)
    }
}
#endif
