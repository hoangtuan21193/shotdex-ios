import SwiftUI

/// Which side of the window the editor's tool sidebar sits on.
///
/// A preference, not a layout detail: which hand holds the iPad decides whether
/// the panel is in the way, and Lightroom, Capture One and Photoshop all let the
/// user move it. Default `.trailing`, like Lightroom Classic's develop panels.
enum EditorSidebarEdge: String, CaseIterable, Identifiable {
    case leading
    case trailing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leading: "Left"
        case .trailing: "Right"
        }
    }

    /// The glyph for "collapse towards this edge".
    var collapseIcon: String {
        switch self {
        case .leading: "sidebar.leading"
        case .trailing: "sidebar.trailing"
        }
    }

    /// And the glyph for bringing it back — the same sidebar symbol filled in,
    /// so the rail button reads as a toggle rather than two unrelated controls.
    var expandIcon: String {
        switch self {
        case .leading: "sidebar.squares.leading"
        case .trailing: "sidebar.squares.trailing"
        }
    }

    static func resolved(_ rawValue: String) -> EditorSidebarEdge {
        EditorSidebarEdge(rawValue: rawValue) ?? .trailing
    }
}

/// One stop on the wide editor's tool rail — the vertical icon column on the
/// window's outer edge.
///
/// Lightroom's arrangement on an iPad, and taken for its reasons rather than its
/// looks: the five are mutually exclusive, so they are a radio control and not
/// five disclosures; they are the first decision of an edit, so they sit where
/// nothing scrolls them away; and a column costs width — the dimension a
/// landscape canvas has to spare — instead of the panel's height, which is what
/// the parameter list is always short of. `edit` is the whole adjustment stack;
/// the other four each take the photo over.
enum EditorRailMode: String, CaseIterable, Identifiable {
    case edit
    case presets
    case crop
    case heal
    case mask
    case markup

    var id: String { rawValue }

    /// The group this rail stop puts the editor into. `edit` lands on Light,
    /// which is where an edit starts and what the accordion opens on.
    var group: EditorGroup {
        switch self {
        case .edit: .light
        case .presets: .presets
        case .crop: .cropGeometry
        case .heal: .heal
        case .mask: .mask
        case .markup: .markup
        }
    }

    var title: String {
        switch self {
        case .edit: "Edit"
        default: group.wideTitle
        }
    }

    /// Icon-only in the rail, so the glyph carries the whole name. `edit` gets
    /// the sliders that every photo app uses for "adjust".
    var icon: String {
        switch self {
        case .edit: "slider.horizontal.3"
        default: group.icon
        }
    }

    /// Which stop a group belongs to. Everything that is not one of the four
    /// stage tools is part of the adjustment stack.
    static func containing(_ group: EditorGroup) -> EditorRailMode {
        allCases.first { $0 != .edit && $0.group == group } ?? .edit
    }
}

/// The rail itself: five modes at the top, History and the panel toggle at the
/// bottom. It never collapses — with the panel away it is the only thing left
/// that can bring a tool back, which is exactly the job Lightroom's rail does.
struct EditorToolRail: View {
    @Environment(\.theme) private var theme
    let selected: EditorRailMode
    /// Marks the modes holding an edit on this photo, the way the section
    /// headers mark theirs.
    let editedModes: Set<EditorRailMode>
    let isPanelHidden: Bool
    /// History is a panel here, not a sheet, so its rail stop is a selectable
    /// mode like the five above it rather than a button that opens something.
    let isHistoryActive: Bool
    let edge: EditorSidebarEdge
    var select: (EditorRailMode) -> Void
    var showHistory: () -> Void

    var body: some View {
        VStack(spacing: AppTheme.Spacing.xs) {
            ForEach(EditorRailMode.allCases) { mode in
                railButton(
                    icon: mode.icon,
                    title: mode.title,
                    identifier: "rail.\(mode.rawValue)",
                    // Lit means "this mode's panel is open" — not "this mode is
                    // selected". With the panel folded away nothing is lit, so
                    // the rail never claims to be showing something it is not.
                    isActive: mode == selected && !isHistoryActive && !isPanelHidden,
                    hasEdits: editedModes.contains(mode)
                ) {
                    select(mode)
                }
            }

            Spacer(minLength: AppTheme.Spacing.md)

            railButton(
                icon: "clock.arrow.circlepath",
                title: "History",
                identifier: "rail.history",
                isActive: isHistoryActive,
                hasEdits: false,
                action: showHistory
            )
        }
        .padding(.vertical, AppTheme.Spacing.sm)
        .frame(width: EditorLayoutMetrics.sidebarRailWidth)
        .background(theme.tools.panelSolid)
    }

    private func railButton(
        icon: String,
        title: String,
        identifier: String,
        isActive: Bool,
        hasEdits: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(EditorTheme.commandGlyph)
                .foregroundStyle(isActive ? theme.accent : theme.tools.secondaryText)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .background {
                    if isActive {
                        RoundedRectangle.app(AppTheme.Radius.sm)
                            .fill(Color.white.opacity(0.08))
                    }
                }
                // The dot sits on the glyph rather than beside it: the rail is
                // 48pt wide and has no room for a second column.
                .overlay(alignment: .topTrailing) {
                    if hasEdits {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 5, height: 5)
                            .padding(AppTheme.Spacing.sm)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        // The label is what a person hears; the identifier is what a script
        // aims at. Both matter here because the photo underneath the editor has
        // an "Edit" button of its own, and a test that taps by name has hit it.
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? [.isSelected, .isButton] : .isButton)
    }
}

/// One collapsible group in the wide-screen sidebar: a header that toggles, and
/// the group's own panel underneath when it is open.
///
/// Lightroom's model, deliberately: every group is listed at once and any number
/// of them can be open, so a light edit and a colour edit are one scroll apart
/// instead of two taps through a picker. The phone keeps the wheel — there the
/// screen only has room for one group anyway.
struct EditorSidebarSection<Content: View>: View {
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .body)
    private var headerHeight = EditorLayoutMetrics.sidebarSectionHeaderHeight
    let group: EditorGroup
    let isExpanded: Bool
    /// True when this is the group the photo's stage is currently in (crop
    /// handles up, mask overlay live). Only one group can hold the stage, so
    /// this is not the same thing as being open.
    let isActive: Bool
    /// This group has been touched on this photo. With a stack of collapsible
    /// sections there is otherwise no way to tell which ones hold an edit
    /// without opening every one of them — the same job Lightroom's per-panel
    /// switch does.
    var hasEdits = false
    /// The photo is Black & White: the mixer section is the B&W mix.
    var blackAndWhite = false
    var toggle: () -> Void
    /// Puts this group — and only this group — back to its defaults. Absent
    /// when the group has nothing to reset, which is also when the button
    /// would be a lie.
    var reset: (() -> Void)?
    /// Light's Auto (board `IP1_Edit`): a chip before Reset that sets the tone
    /// sliders from the photo. Absent on every other group.
    var auto: (() -> Void)?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: AppTheme.Spacing.sm) {
                    // The disclosure leads the row, the way every desktop
                    // develop panel writes it: the triangle is what the row is
                    // *for*, and reading it before the name is one saccade
                    // rather than a jump to the far margin and back. The group
                    // icon went with the move — the rail carries the icons now,
                    // and a glyph per header made eight rows of decoration.
                    Image(systemName: "chevron.down")
                        .font(EditorTheme.font(.caption, weight: .semibold))
                        .foregroundStyle(isActive ? theme.accent : theme.tools.dimText)
                        .frame(width: AppTheme.Spacing.md)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    Text(group.sidebarTitle(blackAndWhite: blackAndWhite))
                        .font(EditorTheme.sidebarGroupLabel)
                        .foregroundStyle(isActive || isExpanded ? Color.white : theme.tools.secondaryText)
                    if hasEdits {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 5, height: 5)
                    }
                    Spacer(minLength: AppTheme.Spacing.sm)
                }
                .padding(.leading, AppTheme.Spacing.md)
                .padding(.trailing, AppTheme.Spacing.md)
                .frame(height: headerHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel(group.sidebarTitle(blackAndWhite: blackAndWhite))
            .accessibilityValue(
                [isExpanded ? "Expanded" : "Collapsed", hasEdits ? "Edited" : nil]
                    .compactMap { $0 }
                    .joined(separator: ", ")
            )
            .accessibilityAddTraits(isExpanded ? [.isSelected, .isButton] : .isButton)
            .overlay(alignment: .trailing) {
                HStack(spacing: AppTheme.Spacing.xs) {
                    if let auto {
                        Button("Auto", action: auto)
                            .buttonStyle(EditorChipButtonStyle(isSelected: false))
                            .hoverEffect(.highlight)
                            .accessibilityLabel("Auto \(group.sidebarTitle(blackAndWhite: blackAndWhite))")
                    }
                    // Reset belongs to the group it resets, next to the name that
                    // says what it will undo — not to a button at the foot of the
                    // panel that wipes the whole photo. It only appears once there
                    // is something to put back.
                    if hasEdits, let reset {
                        Button(action: reset) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(EditorTheme.font(.footnote, weight: .semibold))
                                .foregroundStyle(theme.tools.secondaryText)
                                .frame(
                                    width: EditorLayoutMetrics.sidebarSectionResetSize,
                                    height: EditorLayoutMetrics.sidebarSectionResetSize
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .minimumHitTarget(drawnSide: EditorLayoutMetrics.sidebarSectionResetSize)
                        .hoverEffect(.highlight)
                        .accessibilityLabel("Reset \(group.sidebarTitle(blackAndWhite: blackAndWhite))")
                    }
                }
                // Ends where the sliders end, not at the column's edge: the
                // margin less the 4pt Reset's 44pt hit area grows by on each side.
                .padding(.trailing, AppTheme.Spacing.md - AppTheme.Spacing.xs)
            }

            if isExpanded {
                content()
                    .padding(.bottom, AppTheme.Spacing.sm)
            }
        }
        // One long list with a hairline under each group, the way Video
        // Studio's inspector and the iPad board draw it (editor-look D5): a
        // stack of grey cards read as boxes to open rather than a panel of
        // controls.
        .overlay(alignment: .bottom) { Hairline(.panelDivider) }
    }
}

/// The grab strip on the sidebar's inner edge.
struct EditorSidebarResizeHandle: View {
    @Environment(\.theme) private var theme
    let edge: EditorSidebarEdge
    /// Points the sidebar should grow by (negative shrinks), as the finger moves.
    var onDrag: (CGFloat) -> Void
    var onEnd: () -> Void

    var body: some View {
        Rectangle()
            .fill(theme.tools.panelSolid)
            .overlay {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 3, height: 34)
            }
            .frame(width: EditorLayoutMetrics.sidebarResizeHandleWidth)
            // Drawn 10pt (its fill is the seam — no line), grabbed at 24 so a finger can
            // actually find it.
            .contentShape(
                Rectangle()
                    .size(
                        width: EditorLayoutMetrics.sidebarResizeGrabWidth,
                        height: 10_000
                    )
                    .offset(
                        x: -(EditorLayoutMetrics.sidebarResizeGrabWidth
                            - EditorLayoutMetrics.sidebarResizeHandleWidth) / 2,
                        y: -5_000
                    )
            )
            .hoverEffect(.highlight)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        // Dragging *away* from the sidebar's own edge widens it,
                        // whichever side it is parked on.
                        let delta = edge == .trailing
                            ? -value.translation.width
                            : value.translation.width
                        onDrag(delta)
                    }
                    .onEnded { _ in onEnd() }
            )
            // Not hidden from assistive technology: the width is a real
            // setting, and a drag is not a route VoiceOver or Switch Control
            // can take — so the handle is an adjustable element, and the
            // action below moves it 40pt at a time.
            //
            // (This comment used to promise "the ⋯ menu carries the same
            // three widths". There is no such menu and never was; the
            // adjustable action is the whole answer.)
            .accessibilityLabel("Tools panel width")
            .accessibilityHint("Adjust to resize the panel")
            .accessibilityAdjustableAction { direction in
                onDrag(direction == .increment ? 40 : -40)
                onEnd()
            }
    }
}

/// Whether a tool panel may own a vertical scroll of its own.
///
/// True in the phone's fixed-height slab, where each panel has to scroll inside
/// 167pt. False in the wide sidebar, where the sidebar's own scroll runs the
/// whole stack: a panel that scrolls in there both traps the finger on the wrong
/// list and forces its section to a guessed fixed height, because a scroll view
/// has no intrinsic height to report.
private struct EditorPanelScrollsKey: EnvironmentKey {
    static let defaultValue = true
}

/// Whether a tool panel should draw its own title.
///
/// False in the wide sidebar, where the section header two rows up already says
/// "Mask" — the panel repeating it in a larger font, sometimes uppercased and
/// sometimes not, is the same name twice 44pt apart.
private struct EditorPanelShowsTitleKey: EnvironmentKey {
    static let defaultValue = true
}

/// Whether a slider row stacks its track under its label instead of sitting
/// beside it.
///
/// False on the phone, where 34pt rows are what let the 167pt parameter zone
/// hold six of them. True in the wide sidebar, which is a different trade: the
/// panel is 320pt wide and an inline row spends 88 of them on a name and 44 on
/// a number, leaving the track — the only part that is actually aimed at — a
/// third of the panel. Stacked, the same row gives the track the full width for
/// 12pt more height, which is how Lightroom, Capture One and Photos all draw a
/// develop slider on a tablet.
private struct EditorSliderStackedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var editorSliderStacked: Bool {
        get { self[EditorSliderStackedKey.self] }
        set { self[EditorSliderStackedKey.self] = newValue }
    }
}

/// True inside the photo editor's own panel (phone slab and wide sidebar): sliders,
/// chips and switches draw in the FS-03.12 style — white bar cursor, white fill, no
/// accent. Off everywhere else, so Collage, Video Studio and the other tier-D tools
/// keep the look they were built with.
private struct EditorUsesPanelStyleKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var editorUsesPanelStyle: Bool {
        get { self[EditorUsesPanelStyleKey.self] }
        set { self[EditorUsesPanelStyleKey.self] = newValue }
    }
}

/// True in Video Studio (user 2026-11-26, row 20d5): the shared tier-D controls
/// that light the accent in their older look — a slider's fill and its active
/// number, a selected chip — draw white the way the photo editor's panel does,
/// keeping their geometry. The accent is spent on Export alone.
private struct EditorUsesNeutralSelectionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var editorUsesNeutralSelection: Bool {
        get { self[EditorUsesNeutralSelectionKey.self] }
        set { self[EditorUsesNeutralSelectionKey.self] = newValue }
    }
}

extension EnvironmentValues {
    var editorPanelScrolls: Bool {
        get { self[EditorPanelScrollsKey.self] }
        set { self[EditorPanelScrollsKey.self] = newValue }
    }

    var editorPanelShowsTitle: Bool {
        get { self[EditorPanelShowsTitleKey.self] }
        set { self[EditorPanelShowsTitleKey.self] = newValue }
    }
}

extension View {
    /// Wraps this content in a vertical `ScrollView` only where panels are
    /// allowed to scroll. Where they are not, the content keeps its intrinsic
    /// height and the surrounding scroll takes the overflow.
    @ViewBuilder
    func editorPanelScroll(_ scrolls: Bool) -> some View {
        if scrolls {
            ScrollView(.vertical) { self }
        } else {
            self
        }
    }

    /// Gives a layer `List` (masks, markup layers) the height of its rows where
    /// panels may not scroll.
    ///
    /// A `List` is a scroll view and has no intrinsic height. The phone slab
    /// hands it a fixed height to fill; the wide sidebar's stack offers none,
    /// so the list drew as a 4pt sliver — "Layers · 3" over an empty panel,
    /// measured on the 13" iPad. There it takes exactly its rows and the
    /// sidebar's own scroll takes any overflow.
    @ViewBuilder
    func editorListSizedToRows(_ count: Int, rowHeight: CGFloat, scrolls: Bool) -> some View {
        if scrolls {
            self
        } else {
            frame(height: CGFloat(count) * rowHeight)
                .scrollDisabled(true)
        }
    }
}

extension EditorFrameLayout {
    /// The iPad frame's tool picker, in the board's order (FS-21.02 §4).
    /// Presets is the left sidebar's.
    static let tools: [EditorRailMode] = [.edit, .crop, .mask, .heal, .markup]
}
