// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// The full-width button a sheet or a panel ends on: Import, Keep on This
/// iPhone, Choose Folder…, Delete from Sources. One capsule,
/// `Size.primaryActionHeight` tall, headline type (D3) — so every screen's
/// last word looks the same and a theme recolours them all at once.
///
/// - `.prominent`: the one primary action of the screen — the theme's accent
///   fill with `onAccentFill` words. Never more than one on a screen.
/// - `.secondary`: a second choice beside it (Pause, Done): primary text on
///   the quiet fill.
/// - `.destructive`: red words on the quiet fill — never a red fill
///   (DESIGN.md §3.1).
///
/// The label sets its own width: it fills the row unless the caller pins it
/// with `.fixedSize()` (a frame footer where the button sits at the end).
struct PrimaryActionButtonStyle: ButtonStyle {
    enum Kind {
        case prominent, secondary, destructive
    }

    var kind: Kind = .prominent
    /// `Size.primaryActionHeight`; the iPad's Mac-style sheets pass
    /// `Size.minTouch` (the Unlock sheet's two-column layout).
    var height: CGFloat = AppTheme.Size.primaryActionHeight

    func makeBody(configuration: Configuration) -> some View {
        PrimaryActionLabel(configuration: configuration, kind: kind, height: height)
    }
}

private struct PrimaryActionLabel: View {
    let configuration: ButtonStyleConfiguration
    let kind: PrimaryActionButtonStyle.Kind
    let height: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(foreground)
            .padding(.horizontal, AppTheme.Spacing.xl)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(background, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }

    private var foreground: Color {
        guard isEnabled else { return theme.textTertiary }
        switch kind {
        case .prominent: return theme.onAccentFill
        case .secondary: return theme.textPrimary
        case .destructive: return Color(.systemRed)
        }
    }

    private var background: Color {
        kind == .prominent && isEnabled ? theme.accentFill : theme.fill
    }
}

extension ButtonStyle where Self == PrimaryActionButtonStyle {
    /// The screen's one primary action.
    static var primaryAction: PrimaryActionButtonStyle { PrimaryActionButtonStyle() }
    /// A full-width button of another kind (`.secondary`, `.destructive`).
    static func primaryAction(
        _ kind: PrimaryActionButtonStyle.Kind,
        height: CGFloat = AppTheme.Size.primaryActionHeight
    ) -> PrimaryActionButtonStyle {
        PrimaryActionButtonStyle(kind: kind, height: height)
    }
}

/// The bar a screen or a sheet ends on: a hairline on top, then the caller's
/// line of status and its button, on the page colour, inset by the screen
/// margin. Put it in `.safeAreaInset(edge: .bottom, spacing: 0)` (or use
/// `.themeActionBar { }`) so the list scrolls under the rule, not the button.
struct ThemeActionBar<Content: View>: View {
    @Environment(\.theme) private var theme
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            content
                .padding(.horizontal, AppTheme.Size.screenMargin)
                .padding(.vertical, AppTheme.Spacing.md)
        }
        .background(theme.page)
    }
}

extension View {
    /// `ThemeActionBar` pinned under the content.
    func themeActionBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { ThemeActionBar(content: bar) }
    }
}
#endif
