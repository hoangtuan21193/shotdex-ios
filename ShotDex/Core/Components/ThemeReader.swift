// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// Hands the current theme to a closure, for the places a view cannot hold
/// `@Environment(\.theme)` itself — a `ButtonStyle` or `ToggleStyle`'s
/// `makeBody` (DESIGN.md §3.1). Everywhere else, read the environment.
///
///     func makeBody(configuration: Configuration) -> some View {
///         ThemeReader { theme in
///             configuration.label.background(theme.tools.control)
///         }
///     }
struct ThemeReader<Content: View>: View {
    @Environment(\.theme) private var theme
    private let content: (Theme) -> Content

    init(@ViewBuilder content: @escaping (Theme) -> Content) {
        self.content = content
    }

    var body: some View {
        content(theme)
    }
}
#endif
