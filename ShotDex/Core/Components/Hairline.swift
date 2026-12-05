// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// The one rule drawn between things: a 1pt line in the theme's hairline
/// colour, across (`.horizontal`, the default) or down (`.vertical`, inside
/// an `HStack`). Use it in place of `Divider()` — whose colour and
/// thickness are the system's, not the theme's — and of a hand-built
/// `Rectangle().fill(…).frame(height: 1)`.
///
/// Insets stay with the caller (`ThemeRowMetrics.titleInset` lines a rule
/// up with a `ThemeRow`'s title), and so does a fixed length on a vertical rule
/// (`.frame(height: 18)`). `Divider()` stays only inside a `Menu`, a
/// context menu or a `Picker`, where the system draws the separator.
struct Hairline: View {
    /// Which of the theme's rule colours. Browsing screens use `.rule`;
    /// the tools (editor, collage, Video Studio) draw on black and keep
    /// their own three weights.
    enum Role {
        /// Between rows and sections on a browsing screen.
        case rule
        /// Between groups inside a tool panel — the faintest.
        case panelDivider
        /// The edge where a tool panel meets the picture.
        case panelEdge
        /// Between controls on a tool's own surface.
        case toolRule
    }

    @Environment(\.theme) private var theme
    var role: Role
    var axis: Axis

    init(_ role: Role = .rule, axis: Axis = .horizontal) {
        self.role = role
        self.axis = axis
    }

    var body: some View {
        color
            .frame(width: axis == .vertical ? theme.hairlineWidth : nil,
                   height: axis == .horizontal ? theme.hairlineWidth : nil)
            .accessibilityHidden(true)
    }

    private var color: Color {
        switch role {
        case .rule: theme.hairline
        case .panelDivider: theme.tools.panelDivider
        case .panelEdge: theme.tools.panelTopHairline
        case .toolRule: theme.tools.hairline
        }
    }
}
#endif
