import SwiftUI

/// Geometry and motion tokens shared by all four surface tiers (DESIGN.md §3).
///
/// `AppTheme` holds no colour: tiers A/B/C get light/dark for free from system
/// colours, and tier D keeps its dark palette in `EditorTheme`. One source for
/// geometry, two tables for colour — never a second copy of either.
enum AppTheme {
    /// Corner-radius scale (DESIGN.md §5). Only these five values, always with
    /// `style: .continuous` — use `RoundedRectangle.app(_:)` to get both.
    enum Radius {
        /// 8 — chip, badge, small thumbnail, rule-row input.
        static let sm: CGFloat = 8
        /// 12 — card, preset chip, custom list row, large button.
        static let md: CGFloat = 12
        /// 16 — section/panel, preview frame, chart card.
        static let lg: CGFloat = 16
        /// 22 — floating glass bar (selection bar, action bar).
        static let xl: CGFloat = 22
        /// 28 — large glass panel (metadata panel, glass sheet).
        static let xxl: CGFloat = 28
    }

    /// Spacing scale (DESIGN.md §6): 4 / 8 / 12 / 16 / 20 / 24. Never 6/10/14/18.
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
    }

    /// Fixed sizes (DESIGN.md §6).
    enum Size {
        /// Clear space between a swatch or tile and its outset `.selectionRing`.
        static let selectionRingGap: CGFloat = 3.5
        /// Horizontal screen margin for tiers A/B.
        static let screenMargin: CGFloat = 16
        /// Horizontal inset of a row inside a tier-D tool panel (editor,
        /// Collage, Video Studio): 14, the user's call (Darkroom 18i, D10 —
        /// tool panels are tight). The one number to change.
        static let toolPanelMargin: CGFloat = 14
        /// Horizontal margin for floating tier-C chrome.
        static let floatingChromeMargin: CGFloat = 20
        /// Minimum hit target.
        static let minTouch: CGFloat = 44
        /// A list row with a glyph (`ThemeRow`, D3).
        static let rowMinHeight: CGFloat = 52
        /// Small round button on a browsing screen (`CompactIconButton`),
        /// touched at `minTouch`.
        static let compactButton: CGFloat = 32
        /// Round glass button (`GlassIconButton`).
        static let glassButton: CGFloat = 52
        /// Icon button inside a dark action bar (capsule padding 4 around it).
        static let darkActionIcon: CGFloat = 40
        /// Full-width action button height (`PrimaryActionButtonStyle`, a capsule).
        static let primaryActionHeight: CGFloat = 50
        /// Pill / token height in tier D (`EditorPillLabel`).
        static let pillHeightDark: CGFloat = 28
        /// A glass hint or HUD pill floating over content (pinch HUD, map hint).
        static let hudHeight: CGFloat = 36
        /// Pill / token height in tiers A/B.
        static let pillHeightLight: CGFloat = 32
        /// Segmented control height (container radius `Radius.sm` + 2).
        static let segmentedHeight: CGFloat = 32
        /// Sidebar of a settings-style `NavigationSplitView` (DESIGN.md §10.1f).
        /// Measured from Settings on iPadOS: 320 at both iPad 11" portrait
        /// (834pt wide) and iPad 13" landscape (1376pt).
        static let settingsSidebarWidth: CGFloat = 320
        /// Floor for the same sidebar. At the narrowest window that still
        /// reports regular width — iPad 13" in a half Split View, 688pt — the
        /// detail column keeps 368pt, above the 320pt phone-content floor.
        static let settingsSidebarWidthMin: CGFloat = 280
        /// Ceiling for the same sidebar.
        static let settingsSidebarWidthMax: CGFloat = 360
        /// How wide the rows inside a settings detail pane are allowed to get.
        /// Measured from Settings on iPadOS: a 1044pt pane there holds 844pt of
        /// content. Left to fill the pane, a row on a 13" iPad puts a label and
        /// its value 900pt apart, which is the phone layout stretched — the
        /// thing §10.1c forbids.
        static let settingsDetailContentMaxWidth: CGFloat = 840
        /// The iPad's widget editor (IP_WidgetSettings): one centred column
        /// narrower than the detail pane, because a preview and its rows read
        /// as one object.
        static let settingsEditorColumnWidth: CGFloat = 720
        /// The tinted icon tile on a Settings row — the compact root and every
        /// section page (FS-08.01b §2). Settings on iOS draws the same shape.
        static let settingsTile: CGFloat = 36
        /// The same tile in the regular-width sidebar, where rows are 44pt.
        static let settingsSidebarTile: CGFloat = 28
        /// Point size of the SF Symbol inside a `settingsTile` — draws a glyph
        /// about 20pt across, the list-row icon size of DESIGN.md §8.
        static let settingsTileGlyph: CGFloat = 17
        /// Point size of the SF Symbol inside a `settingsSidebarTile`.
        static let settingsSidebarTileGlyph: CGFloat = 14
        /// Corner radius of a `settingsTile`. A named exception to the radius
        /// scale, like the Video Studio's: 8 reads as a chip at 36pt and 12 as a
        /// button; 10 is the tile shape iOS Settings uses. The 28pt sidebar tile
        /// takes `Radius.sm`.
        static let settingsTileCornerRadius: CGFloat = 10
        /// Corner radius of the open-tool tile in a tier-D tool bar
        /// (`ToolCellLabel`) and of the Video Studio's command cells. A named
        /// exception like `settingsTileCornerRadius`: 10 is the shape the
        /// Video Studio boards drew before the editor and collage joined it.
        static let toolCellRadius: CGFloat = 10
        /// Fill of a tile: its system colour at this opacity in light mode…
        static let settingsTileFillOpacityLight: Double = 0.14
        /// …and at this one in dark mode, where 14% disappears into the card.
        static let settingsTileFillOpacityDark: Double = 0.24
        /// Minimum height of a Settings row with a tile and a value line.
        static let settingsRowMinHeight: CGFloat = 60
        /// Clearance a scrolling screen leaves under its content for the
        /// bottom chrome. Pre-iOS 26 the custom tab bar floats over the
        /// content and needs the room; on 26 the native bar reserves its own
        /// safe area and only a breathing gap is left. Five screens each had
        /// their own copy of this branch, two of them disagreeing on the
        /// number.
        static var bottomChromeClearance: CGFloat {
            if #available(iOS 26.0, *) { Spacing.sm } else { 100 }
        }
    }

    /// Motion tokens (DESIGN.md §11). No view writes its own duration.
    enum Motion {
        /// State changes.
        static let standard = Animation.easeOut(duration: 0.22)
        /// Sliding panels.
        static let panelSpring = Animation.spring(response: 0.32, dampingFraction: 0.85)
        /// How long a row stays highlighted after a search result sends the
        /// reader to it (DESIGN.md §11). Long enough for the eye to find the
        /// row in a long list, short enough not to read as a selection.
        static let searchFlashDuration: Duration = .milliseconds(1200)
        /// How long the automatic mask overlay stays after the finger lifts
        /// (DESIGN.md §11, FS-03.13c §3).
        static let maskOverlayFadeDelay: Duration = .milliseconds(1500)
        /// The iPad frame's sidebar comes back this long after the viewer
        /// closes: once the zoom has put the photo in its tile (≈ the system
        /// pop), so the grid narrows after it lands, not under it.
        static let sidebarAfterViewerDelay: Duration = .milliseconds(450)
        /// One photo to the next on the external screen (FS-26 §4): a
        /// dissolve, no travel, so the full 0.3 s reads well on a TV.
        static let externalCrossfadeDuration: Double = 0.3
    }
}

extension RoundedRectangle {
    /// Continuous rounded rectangle at an `AppTheme.Radius` value — the only way a
    /// rounded rect should be built in the app (DESIGN.md §5 requires `.continuous`).
    static func app(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}
