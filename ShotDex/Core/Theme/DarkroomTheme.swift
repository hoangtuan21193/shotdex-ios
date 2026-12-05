// iOS only, like `Theme`, which it now reads from.
#if os(iOS)
import SwiftUI

/// The browsing tabs' look (DESIGN.md §2a, "Darkroom", user 2026-12-05):
/// always dark, sections ruled off by hairlines instead of boxed in cards,
/// and the numbers a camera would show — counts, EXIF, dates — set in a
/// monospaced face, like the readout on the back of a camera.
///
/// Colours only. Geometry stays in `AppTheme`; tier D keeps `EditorTheme`.
///
/// Being replaced (`.planboard/ui-refactor` 1.3): every value here is read
/// from `Theme.darkroom`, so the theme is the one place a colour is set.
/// New code reads `@Environment(\.theme)` instead; these names go when the
/// last call site has moved.
enum DarkroomTheme {
    /// Page background: near-black, a step off pure black so the photos'
    /// own blacks still read as the darkest thing on screen.
    static var background: Color { Theme.darkroom.page }
    /// A readout panel or a row that is a box (the Statistics card, the
    /// Collections list rows): one step up from the page. The same grey a
    /// grouped `List` row draws in dark, so a Form screen and a hand-built
    /// box sit on one surface.
    static var panel: Color { Theme.darkroom.surface }
    /// The rule under a section label, between rows, and around a panel.
    static var hairline: Color { Theme.darkroom.hairline }
    /// How thick a hairline is drawn: one point, not one pixel — a pixel
    /// rule at 10 % white disappears on a 3x display.
    static var hairlineWidth: CGFloat { Theme.darkroom.hairlineWidth }

    /// A section label or a readout caption: small, monospaced, uppercase,
    /// letter-spaced. Scales with Dynamic Type through its text style.
    static func label(_ style: Font.TextStyle = .caption) -> Font {
        Theme.darkroom.label(style)
    }

    /// A readout figure — the count of photos, cameras, lenses.
    static func figure(_ style: Font.TextStyle = .title) -> Font {
        Theme.darkroom.figure(style)
    }

    /// Letter spacing of `label`.
    static var labelTracking: CGFloat { Theme.darkroom.labelTracking }
    /// Letter spacing of a label set over photos or in a tight row — the
    /// grid's date capsule and count footer, the list view's column titles —
    /// where full tracking runs the line past its room.
    static var labelTrackingTight: CGFloat { Theme.darkroom.labelTrackingTight }

    /// `background` for UIKit surfaces (the photo grid, the list view).
    static var uiBackground: UIColor { Theme.darkroom.uiColor(Theme.darkroom.page) }

    /// `hairline` for a UIKit rule — the list view's row separator, which
    /// cannot host `Hairline`.
    static var uiHairline: UIColor { Theme.darkroom.uiColor(Theme.darkroom.hairline) }

    /// `label` for a UIKit label: monospaced, scaled with Dynamic Type.
    /// The base is the style's size at the default category, so a label with
    /// `adjustsFontForContentSizeCategory` scales it once, not twice.
    static func uiLabel(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        Theme.darkroom.uiLabel(style, weight: weight)
    }
}
#endif
