// iOS only, like `Theme` (the Mac app has its own look).
#if os(iOS)
import Observation
import SwiftUI

/// Which theme the app is drawn in. Owned by `AppDependencies`; the root
/// puts `current` into the environment, so changing it redraws every screen
/// that reads `@Environment(\.theme)` — nothing else needs to know.
///
/// There is no Settings switch yet (`.planboard/ui-refactor`, out of scope):
/// the shipping app is always `.darkroom`, and DEBUG runs can start in
/// another with `-ShotDexTheme <id>`.
@MainActor
@Observable
final class ThemeStore {
    var current: Theme

    init(current: Theme = .darkroom) {
        self.current = current
    }

    /// The theme a launch asks for: `-ShotDexTheme debugLight` in DEBUG,
    /// otherwise Darkroom.
    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> ThemeStore {
        #if DEBUG
        if let flag = arguments.firstIndex(of: "-ShotDexTheme"),
           arguments.indices.contains(flag + 1),
           let id = Theme.ID(rawValue: arguments[flag + 1]) {
            return ThemeStore(current: .named(id))
        }
        #endif
        return ThemeStore()
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.darkroom
}

extension EnvironmentValues {
    /// The theme every screen draws in. Read it with
    /// `@Environment(\.theme) private var theme`; never name a colour value
    /// in a view.
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

extension View {
    /// Puts `theme` into the environment below and runs it in the theme's
    /// appearance. The app root does this once; a separately hosted view
    /// (a UIKit-presented controller, another scene) does it again.
    func theme(_ theme: Theme) -> some View {
        environment(\.theme, theme)
            .preferredColorScheme(theme.colorScheme)
    }

    /// Runs a tier-D screen (editor, collage, video studio, viewers) in the
    /// theme's tools appearance, so its alerts, menus and keyboard match
    /// its chrome.
    func toolsColorScheme() -> some View {
        modifier(ToolsColorScheme())
    }
}

private struct ToolsColorScheme: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.preferredColorScheme(theme.tools.colorScheme)
    }
}
#endif
