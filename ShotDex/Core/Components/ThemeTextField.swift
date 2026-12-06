import SwiftUI

/// A text field on the theme: a `fillStrong` well (the role for "something
/// the user types into", DESIGN §2b.1), `r-sm` corners, the minimum touch
/// height — or the compact control height inside a dense rule row.
///
/// `.roundedBorder` drew the system's own white or black box, which on the
/// Darkroom page read as a hole in the panel. Built on the Mac too (shared
/// rule rows), where the system's rounded field is the native look.
struct ThemeTextFieldStyle: ViewModifier {
    #if os(iOS)
    @Environment(\.theme) private var theme
    /// A plain field takes taps on its text line only; the whole well
    /// focuses it, as the rounded border did. Callers do not add their own
    /// `.focused` to a themed field — two on one view have no defined
    /// winner; add a binding parameter here the day one is needed.
    @FocusState private var isFocused: Bool
    #endif
    var isCompact = false

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, AppTheme.Spacing.md)
            .focused($isFocused)
            .frame(minHeight: isCompact ? AppTheme.Size.compactButton : AppTheme.Size.minTouch)
            .background(theme.fillStrong, in: RoundedRectangle.app(AppTheme.Radius.sm))
            .contentShape(RoundedRectangle.app(AppTheme.Radius.sm))
            .onTapGesture { isFocused = true }
        #else
        content.textFieldStyle(.roundedBorder)
        #endif
    }
}

extension View {
    /// The themed text field (`ThemeTextFieldStyle`); `compact` in a rule row.
    func themedTextField(compact: Bool = false) -> some View {
        modifier(ThemeTextFieldStyle(isCompact: compact))
    }
}
