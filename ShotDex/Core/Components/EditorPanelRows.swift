import SwiftUI

// iOS only: tier-D panel rows.
#if os(iOS)

/// A plain section label. It carries no Auto / Reset — those are gone from every
/// panel (reset lives in the action bar) — so it exists only to name a section
/// when a scroll holds more than one. An empty title collapses it to zero height,
/// which is how a single-group 28c tab shows no header at all.
struct EditorGroupHeader: View {
    @Environment(\.theme) private var theme
    let title: String
    var isFirst = false
    @Environment(\.editorUsesPanelStyle) private var usesPanelStyle
    @Environment(\.editorSliderStacked) private var isStacked

    /// On the phone panel a header is one 40pt grid row (FS-03.12), so the rows
    /// under it stay on the grid.
    private var isGridRow: Bool { usesPanelStyle && !isStacked }

    var body: some View {
        if title.isEmpty {
            Color.clear.frame(height: 0)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            Text(title)
                .toolCaps()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, isGridRow ? AppTheme.Spacing.lg : 14)
        .frame(maxWidth: .infinity)
        .frame(height: isGridRow ? EditorLayoutMetrics.editorPanelRowHeight : 36)
        .background(
            isGridRow
                ? theme.tools.panelSolid
                : (isFirst ? theme.tools.panel : theme.tools.stickyHeader)
        )
        .overlay(alignment: .top) {
            if !isFirst {
                Hairline(.panelDivider)
            }
        }
        .overlay(alignment: .bottom) {
            if !isFirst {
                Hairline(.panelDivider)
            }
        }
        // A pinned header keeps its slot in the `LazyVStack`'s draw order, which
        // is *below* the rows that come after it — so it stays put but the rows
        // scroll over the top of it, and an opaque slider track passing across it
        // reads as the header having scrolled away. It has to be lifted out of
        // that order to be the thing rows disappear behind.
        .zIndex(1)
    }
}

/// Lens Correction is on/off, not a range, so it gets a switch row rather than a
/// track that only has two useful positions.
struct EditorToggleRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let isOn: Bool
    let onChange: (Bool) -> Void
    @Environment(\.editorUsesPanelStyle) private var usesPanelStyle
    @Environment(\.editorSliderStacked) private var isStacked

    var body: some View {
        if usesPanelStyle {
            Toggle(isOn: Binding(get: { isOn }, set: onChange)) {
                Text(title)
                    .font(EditorTheme.rowLabel)
                    .foregroundStyle(theme.tools.panelText)
            }
            .toggleStyle(EditorSwitchToggleStyle())
            .padding(.horizontal, AppTheme.Spacing.lg)
            .frame(height: isStacked ? EditorLayoutMetrics.sidebarSliderHitHeight : EditorLayoutMetrics.editorPanelRowHeight)
        } else {
            Toggle(
                title,
                isOn: Binding(get: { isOn }, set: onChange)
            )
            .font(EditorTheme.rowLabel)
            .tint(theme.accent)
            .padding(.horizontal, AppTheme.Size.toolPanelMargin)
            .frame(height: EditorLayoutMetrics.sliderRowTotalHeight)
        }
    }
}

/// The photo editor's switch (FS-03.12): on is a solid white track with a dark
/// knob, off a faint track with a white knob — "on" reads without accent. The
/// whole row toggles, so the target is the row, not the 44×26 switch.
struct EditorSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        ThemeReader { theme in
            Button {
                withAnimation(EditorTheme.animation) { configuration.isOn.toggle() }
            } label: {
                HStack(spacing: AppTheme.Spacing.sm) {
                    configuration.label
                    Spacer(minLength: 0)
                    ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                        Capsule()
                            .fill(configuration.isOn ? Color.white : theme.tools.sliderNeutralTrack)
                            .frame(width: 44, height: 26)
                        Circle()
                            .fill(configuration.isOn ? theme.tools.panelSolid : Color.white)
                            .frame(width: 22, height: 22)
                            .padding(2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
        }
    }
}

/// A text-only action in a panel row ("Choose Lens", "Delete Point"). White inside
/// the photo editor (accent is Save's alone, FS-03.12); accent in the other tools.
struct EditorTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EditorTextButtonBody(configuration: configuration)
    }
}

private struct EditorTextButtonBody: View {
    @Environment(\.theme) private var theme
    let configuration: ButtonStyleConfiguration
    @Environment(\.editorUsesPanelStyle) private var usesPanelStyle

    var body: some View {
        configuration.label
            .font(EditorTheme.font(.body, weight: .semibold))
            .foregroundStyle(
                (usesPanelStyle ? Color.white : theme.accent)
                    .opacity(configuration.isPressed ? 0.6 : 1)
            )
            .padding(.horizontal, AppTheme.Spacing.xs)
            .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
            .contentShape(Rectangle())
    }
}

/// Slider row for values that are not `PhotoAdjustmentKind` (filter intensity,
/// straighten, mask shape parameters). Uses the same pan arbitration as the
/// adjustment rows.
struct EditorPlainSliderRow: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let isBipolar: Bool
    let valueText: String
    let isActive: Bool
    /// Value the knob snaps onto while passing it, if this slider has a natural
    /// resting point (0° straighten, 100% filter intensity).
    var detent: Double?
    /// Full-width trough gradient (color mixer / grading rows). When set, the
    /// gradient carries the meaning and the accent progress fill is suppressed —
    /// the knob alone shows the value, mirroring `EditorSliderRow`'s trough
    /// gradients for warmth/tint.
    var trackGradient: LinearGradient?
    let onBeginDrag: () -> Void
    let onDrag: (Double) -> Void
    let onEndDrag: () -> Void
    let onReset: () -> Void

    var body: some View {
        EditorValueSlider(
            label: title,
            value: value,
            range: range,
            valueText: valueText,
            isActive: isActive,
            anchor: isBipolar ? (range.lowerBound + range.upperBound) / 2 : range.lowerBound,
            showsAnchorNotch: isBipolar,
            detent: detent,
            trackGradient: trackGradient,
            onBeginDrag: onBeginDrag,
            onDrag: onDrag,
            onEndDrag: { _, _, _ in onEndDrag() },
            onReset: onReset,
            onEditValue: nil
        )
    }
}

#endif
