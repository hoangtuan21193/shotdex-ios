import SwiftUI
import UIKit

/// The app's accent colour: the amber of the sun in the app icon. Fixed — there
/// is no accent setting.
///
/// It is also the app's tint (user, 2026-10-12): `ShotDexApp` sets it on the
/// root view and on every window, so standard buttons, links, switches and menus
/// use it instead of the iOS blue (and the switches' green); destructive actions keep red through their
/// role. Views that draw an accent themselves read `\.appAccent`, or
/// `AppAccent.color` / `.uiColor` where the environment cannot be read.
enum AppAccent {
    /// The icon's sun is `#EB9526`. That value on white is too pale to read as a
    /// control colour, so light mode gets a deeper mix of it and dark mode the
    /// icon's own.
    static let color = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.922, green: 0.584, blue: 0.149, alpha: 1)
            : UIColor(red: 0.776, green: 0.451, blue: 0.055, alpha: 1)
    })

    /// The same colour for the UIKit layers (the grid's cells are UIKit).
    static let uiColor = UIColor(color)

    /// A filled control with words on it (DESIGN.md §10 `accentFill`): deep
    /// enough under white text in light mode; the icon's own amber under
    /// black text in dark mode (`onFill`).
    static let fill = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.922, green: 0.584, blue: 0.149, alpha: 1)
            : UIColor(red: 0.639, green: 0.369, blue: 0.039, alpha: 1)
    })

    /// The app icon's amber, light at the top to deep at the bottom — only
    /// for the app's own mark (the Unlock sheet, FS-27 boards `*_Unlock`),
    /// never for a control. The same in light and dark, like the icon.
    static let iconGradient = LinearGradient(
        colors: [Color(red: 0.949, green: 0.706, blue: 0.353), Color(red: 0.776, green: 0.451, blue: 0.055)],
        startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.6, y: 1)
    )

    /// Text and glyphs on `fill` (DESIGN.md §10 `onAccentFill`).
    static let onFill = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : .white
    })
}

private struct AppAccentKey: EnvironmentKey {
    static let defaultValue = AppAccent.color
}

extension EnvironmentValues {
    /// The app accent, for views that draw an accent themselves rather than
    /// inheriting a tint. Same value everywhere; the environment entry stays so
    /// views keep reading it the SwiftUI way.
    var appAccent: Color {
        get { self[AppAccentKey.self] }
        set { self[AppAccentKey.self] = newValue }
    }
}

extension UIAlertController {
    /// An alert or action sheet in the app's tint. UIKit alerts take neither
    /// the SwiftUI `.tint` nor, reliably, the window's appearance tint — the
    /// Create Video question came up with its button in the iOS blue — so
    /// every one the app builds by hand comes from here.
    static func accented(title: String?, message: String?, preferredStyle: Style) -> UIAlertController {
        let alert = UIAlertController(title: title, message: message, preferredStyle: preferredStyle)
        alert.view.tintColor = AppAccent.uiColor
        return alert
    }
}
