// iOS only, like `Theme` (the Mac app has its own look).
#if os(iOS)
import SwiftUI

/// A `List` or `Form` on the theme's page: the page colour instead of the
/// system's grouped background; rows keep the system's grouped row colour
/// (= `theme.surface` in Darkroom).
private struct ThemedList: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(theme.page)
    }
}

/// A readout value in a row — a count, a size, an EXIF field — in the
/// readout face, secondary.
private struct ReadoutValue: ViewModifier {
    @Environment(\.theme) private var theme
    let style: Font.TextStyle

    func body(content: Content) -> some View {
        content
            .font(theme.label(style))
            .foregroundStyle(theme.textSecondary)
    }
}

/// The theme's box: `surface` fill on the page, no edge (user 2026-12-06,
/// "borders look tacky" — option B: blocks part by fill, like Settings).
private struct PanelBox: ViewModifier {
    @Environment(\.theme) private var theme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension View {
    /// A `List` or `Form` on the theme's page.
    func themedList() -> some View {
        modifier(ThemedList())
    }

    /// A readout value in a row — a count, a size, an EXIF field.
    func readoutValue(_ style: Font.TextStyle = .body) -> some View {
        modifier(ReadoutValue(style: style))
    }

    /// The theme's box: surface fill, no edge, `Radius.lg` corners.
    func panelBox(cornerRadius: CGFloat = AppTheme.Radius.lg) -> some View {
        modifier(PanelBox(cornerRadius: cornerRadius))
    }
}
#endif
