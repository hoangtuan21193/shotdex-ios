import SwiftUI

/// The colour of a progress bar or ring: the primary text colour, never
/// the accent. Darkroom keeps accent for the primary action and the current
/// selection (DESIGN §3.1); a bar tinted by the app-wide accent tint put a
/// second orange spot on the screen to fight the button (Darkroom 18i, D2).
///
/// `.list` on the browsing screens follows the theme; `.tool` inside a tool
/// panel (editor, Video Studio, collage, compression), which is dark on
/// every theme, is white. Built on the Mac too (shared run views), where it
/// leaves the system tint alone.
struct ProgressTint: ViewModifier {
    enum Style { case list, tool }

    #if os(iOS)
    @Environment(\.theme) private var theme
    #endif
    var style: Style = .list

    func body(content: Content) -> some View {
        #if os(iOS)
        // The tools palette is dark on every theme; its text is white.
        content.tint(style == .list ? theme.textPrimary : Color.white)
        #else
        content
        #endif
    }
}

extension View {
    /// Tints a `ProgressView` (bar or spinner) with `ProgressTint`.
    func progressTint(_ style: ProgressTint.Style = .list) -> some View {
        modifier(ProgressTint(style: style))
    }
}
