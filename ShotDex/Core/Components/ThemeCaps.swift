// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// The theme's caps label: the readout face, tracked out, in capitals —
/// a section heading, a card's name, the key over a readout, a grid date.
/// Colour stays with the caller (most are `theme.textSecondary`).
private struct ThemeCaps: ViewModifier {
    @Environment(\.theme) private var theme
    let style: Font.TextStyle
    let tight: Bool

    func body(content: Content) -> some View {
        content
            .font(theme.label(style))
            .tracking(tight ? theme.labelTrackingTight : theme.labelTracking)
            .textCase(.uppercase)
    }
}

/// The tools' caps heading (editor, collage, Video Studio, merges): a small
/// bold sans heading over a group of controls, tracked out, secondary on
/// black. Tier D keeps its own face — the readout face is for figures there,
/// not headings. One style for every tool panel (D3): the editor's group
/// label, which Video Studio's 11pt dim headings and 11pt bold titles now
/// follow too.
private struct ToolCaps: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .font(EditorTheme.font(.caption, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(theme.tools.secondaryText)
            .textCase(.uppercase)
    }
}

extension View {
    /// A caps label in the theme's readout face. `tight` halves the
    /// tracking, for keys and dates where full tracking runs the line past
    /// its room.
    func themeCaps(_ style: Font.TextStyle = .caption, tight: Bool = false) -> some View {
        modifier(ThemeCaps(style: style, tight: tight))
    }

    /// A caps heading over a group of controls in a tool panel, in the
    /// tools' secondary colour.
    func toolCaps() -> some View {
        modifier(ToolCaps())
    }
}
#endif
