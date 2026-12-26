import SwiftUI

// iOS only: read by the tier-D panel pieces beside this file.
#if os(iOS)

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

/// The columns of a panel-style row: the name, the control, the number. The
/// photo editor's grid is the default; a panel of another width sets its own.
struct EditorPanelRowMetrics {
    var inset: CGFloat = AppTheme.Spacing.lg
    var labelWidth: CGFloat = EditorLayoutMetrics.editorPanelRowLabelWidth
    var valueWidth: CGFloat = EditorLayoutMetrics.editorPanelRowValueWidth
    var height: CGFloat = EditorLayoutMetrics.editorPanelRowHeight
    var labelFont: Font = EditorTheme.rowLabel
    var valueFont: Font = EditorTheme.rowValue
}

private struct EditorPanelRowMetricsKey: EnvironmentKey {
    static let defaultValue = EditorPanelRowMetrics()
}

extension EnvironmentValues {
    var editorPanelRowMetrics: EditorPanelRowMetrics {
        get { self[EditorPanelRowMetricsKey.self] }
        set { self[EditorPanelRowMetricsKey.self] = newValue }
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

#endif
