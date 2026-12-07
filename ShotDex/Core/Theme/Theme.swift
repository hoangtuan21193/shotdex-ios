// iOS only: the Mac app has its own look (docs/design/mac/MAC_STYLE.md),
// and this file reads the iOS accent and UIKit system colours.
#if os(iOS)
import SwiftUI
import UIKit

/// The app's look as one value (user 2026-12-05, `.planboard/ui-refactor` D6):
/// every colour a screen draws is named here by the job it does — the page,
/// a box on it, a rule, secondary text — and never by its value. A screen
/// reads the current theme from `@Environment(\.theme)`; switching themes is
/// swapping this value at the root, and nothing below it changes.
///
/// Two families:
/// - the browsing screens' roles (tiers A–C, DESIGN.md §2a "Darkroom");
/// - `tools`, the editor, collage and video studio chrome (tier D, §9).
///
/// Colours that are *data*, not chrome — a histogram channel, clipping, a
/// music beat — do not change with the theme and live in `DataColors`.
/// Geometry (spacing, radii, sizes) and motion stay in `AppTheme`.
struct Theme: Identifiable, Equatable, Sendable {
    enum ID: String, CaseIterable, Sendable {
        /// The shipping look: always dark, hairlines, mono readouts.
        case darkroom
        /// DEBUG only: a light theme that exists to prove every screen draws
        /// through the theme — anything still dark under it is hard-coded.
        case debugLight
    }

    let id: ID
    /// Which system appearance the theme runs the app in.
    let colorScheme: ColorScheme

    // MARK: Surfaces

    /// The page every screen sits on.
    let page: Color
    /// A box on the page: a panel, a card, a grouped list row.
    let surface: Color
    /// Something raised over the page — a popover, a sheet over the grid.
    let raised: Color
    /// The rule under a section label, between rows, around a box.
    let hairline: Color
    /// How thick `hairline` is drawn: a point, not a pixel — a pixel rule at
    /// 10 % white disappears on a 3x display.
    let hairlineWidth: CGFloat

    // MARK: Text and fills

    /// Body text. The three text roles are the system label colours — what
    /// `.primary` / `.secondary` / `.tertiary` draw on the default foreground —
    /// so a role and a hierarchical style give the same pixel.
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    /// The quiet fill behind a status badge or a small round button.
    let fill: Color
    /// One step stronger than `fill`: a text field, a token chip, a picker
    /// well — something the user types into or taps, not a label.
    let fillStrong: Color
    /// A label set straight on a photo (a duration, a file type): dark
    /// enough to read on a bright sky.
    let overlayPill: Color
    /// The one dimming layer behind a popup, a progress card or a sheet
    /// drawn in-app (Darkroom 18i, D3): black at half. Text-over-photo
    /// gradients measure their own darkness and are not this.
    let scrim: Color

    // MARK: Accent

    /// The one primary action and the one current selection — never decoration.
    let accent: Color
    /// A filled control with words on it.
    let accentFill: Color
    /// Text and glyphs on `accentFill`.
    let onAccentFill: Color

    // MARK: Status

    /// A finished or healthy state: a check after a test, a source that is
    /// up to date. Muted so a status never outshouts the one accent
    /// (user 2026-12-06, `.planboard/darkroom-18i` D1).
    let success: Color
    /// Needs a look but nothing is lost: a server out of reach, a shortfall,
    /// a copy that would be permanent.
    let warning: Color
    /// Failed, or about to delete: an error line, a destructive button's tint.
    let danger: Color
    /// The ring around a selected card or tile.
    let selection: Color
    let selectionWidth: CGFloat

    // MARK: Type

    /// The face of readouts — counts, EXIF, dates, sizes — and section labels.
    let readoutDesign: Font.Design
    /// Letter spacing of a section label.
    let labelTracking: CGFloat
    /// Letter spacing of a label over photos or in a tight row.
    let labelTrackingTight: CGFloat

    /// Tier D chrome: editor, collage, video studio.
    let tools: ToolsPalette

    /// A section label or a readout caption: small, in the readout face,
    /// scaled with Dynamic Type through its text style.
    func label(_ style: Font.TextStyle = .caption) -> Font {
        .system(style, design: readoutDesign).weight(.medium)
    }

    /// A readout figure — the count of photos, cameras, lenses.
    func figure(_ style: Font.TextStyle = .title) -> Font {
        .system(style, design: readoutDesign).weight(.semibold)
    }

    /// `label` for a UIKit label, scaled with Dynamic Type. The base is the
    /// style's size at the default category, so a label with
    /// `adjustsFontForContentSizeCategory` scales it once, not twice.
    func uiLabel(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.preferredFont(
            forTextStyle: style,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
        ).pointSize
        let font: UIFont = readoutDesign == .monospaced
            ? .monospacedSystemFont(ofSize: base, weight: weight)
            : .systemFont(ofSize: base, weight: weight)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
    }

    /// A theme colour for a UIKit layer, resolved in this theme's appearance.
    func uiColor(_ color: Color) -> UIColor {
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light))
    }
}

/// Tier D's chrome (DESIGN.md §9): the panel slabs, glass, chips and the
/// white family the editor uses instead of the accent. Every value the
/// editor, collage and video studio draw that is not data.
struct ToolsPalette: Equatable, Sendable {
    /// The appearance tier D runs in — its alerts, menus, keyboard and
    /// system controls. Apply it with `.toolsColorScheme()`, never
    /// `.preferredColorScheme(.dark)` by hand.
    let colorScheme: ColorScheme
    let background: Color
    let panel: Color
    /// The opaque phone panel slab — no blur; the image never shows through.
    let panelSolid: Color
    let panelDivider: Color
    let stickyHeader: Color
    let control: Color
    let sliderTrack: Color
    let hairline: Color
    let trackBorder: Color
    let trackChip: Color
    let emptyLane: Color
    let overviewClip: Color
    let overviewWindow: Color
    let meterPeak: Color
    let rulerPlate: Color
    let rulerMajorTick: Color
    let rulerMinorTick: Color
    let cropGridLine: Color
    let cropDim: Color
    let rulerValueShadow: Color
    let secondaryText: Color
    let dimText: Color
    let glyphDisabled: Color
    let glyphIdle: Color
    let panelText: Color
    let panelHint: Color
    let sliderFill: Color
    let sliderNotch: Color
    let sliderNeutralTrack: Color
    let chipSelected: Color
    /// The tile behind the open tool in every tier-D tool bar — editor,
    /// Video Studio, collage (`ToolCellLabel`, tierd-unify D1).
    let openCell: Color
    let chipIdle: Color
    let maskRow: Color
    /// The open row of a list in the panel: a wash of the accent.
    let activeRow: Color
    let glass: Color
    let sidebarGlass: Color
    let sheet: Color
    let glassLight: Color
    let glassStroke: Color
    /// A dark plate floating over the video or the timeline: the play
    /// button's disc, the trim readout, the shortcut card.
    let floatingPlate: Color
    /// The empty cell under a thumbnail still loading.
    let thumbnailWell: Color
}

/// Colours that carry meaning in the picture or the timeline, so they stay
/// the same whatever the theme: an RGB histogram's blue has to stay blue.
/// (The colour sliders' trough gradients are data too; they move here with
/// the rest of `EditorTheme`.)
enum DataColors {
    static let clipping = Color(red: 1, green: 0.271, blue: 0.227)
    static let shadowClipping = Color(red: 0.039, green: 0.518, blue: 1)
    static let histogramRed = Color(red: 1, green: 0.271, blue: 0.227)
    static let histogramGreen = Color(red: 0.204, green: 0.78, blue: 0.349)
    static let histogramBlue = Color(red: 0.039, green: 0.518, blue: 1)
    /// Video Studio selection (`#57BFD1`): deliberately not the accent, so
    /// "selected" never reads as "on".
    static let timelineSelection = Color(red: 0x57 / 255, green: 0xBF / 255, blue: 0xD1 / 255)
    static let timelineSelectionInk = Color(red: 0x0B / 255, green: 0x2A / 255, blue: 0x30 / 255)
    static let timelineBeat = Color(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255)
    static let timelineBeatInk = Color(red: 0x1A / 255, green: 0x15 / 255, blue: 0x00 / 255)
    static let timelineSpeech = Color(red: 0x5E / 255, green: 0x9C / 255, blue: 0xFF / 255)
    static let timelineSpeechInk = Color(red: 0x06 / 255, green: 0x14 / 255, blue: 0x2E / 255)
    static let timelineDestructive = Color(red: 1, green: 0.42, blue: 0.369)
    /// A selected clip's title: a pale tint of `timelineSelection`.
    static let timelineSelectionText = Color(red: 0.804, green: 0.937, blue: 0.965)
    /// The colour sliders' troughs (FS-03): grey running to full colour for
    /// Saturation and Vibrance, the two directions of a white-balance move.
    static let saturationTrough: [Color] = [
        Color(white: 0.45),
        Color(red: 0.95, green: 0.45, blue: 0.35),
        Color(red: 0.98, green: 0.82, blue: 0.25),
        Color(red: 0.3, green: 0.78, blue: 0.5),
        Color(red: 0.25, green: 0.55, blue: 0.98),
    ]
    static let temperatureTrough: [Color] = [Color(red: 0.24, green: 0.55, blue: 1), Color(red: 1, green: 0.6, blue: 0.2)]
    static let tintTrough: [Color] = [Color(red: 0.2, green: 0.8, blue: 0.4), Color(red: 0.72, green: 0.36, blue: 1)]
    /// Color grading: the Luminance trough (dark to light) and the Balance
    /// trough (toward shadows / toward highlights).
    static let luminanceTrough: [Color] = [Color(white: 0.1), Color(white: 0.95)]
    static let balanceTrough: [Color] = [Color(white: 0.25), Color(white: 0.9)]
    /// A grading wheel's tint while it sits at the centre: neutral grey.
    static let neutralWheel = Color(white: 0.4)
    /// The soft grey glow at a colour wheel's centre.
    static let wheelCentre = Color(white: 0.5)
    /// The RGB curve's strip dot: the composite channel, near white.
    static let compositeChannel = Color(white: 0.91)
    /// The colour picker loupe's ring before it has read a pixel.
    static let unreadSample = Color(white: 0.2)
}

extension ToolsPalette {
    /// The tier-D chrome as it shipped before the refactor — pixel for pixel.
    static let dark = ToolsPalette(
        colorScheme: .dark,
        background: .black,
        panel: Color(white: 0.055),
        panelSolid: Color(red: 15 / 255, green: 16 / 255, blue: 18 / 255),
        panelDivider: .white.opacity(0.07),
        stickyHeader: Color(white: 0.078),
        control: Color(white: 0.11),
        sliderTrack: Color(white: 0.165),
        hairline: .white.opacity(0.09),
        trackBorder: .white.opacity(0.12),
        trackChip: .white.opacity(0.08),
        emptyLane: .white.opacity(0.04),
        overviewClip: .white.opacity(0.22),
        overviewWindow: .white.opacity(0.5),
        meterPeak: .white.opacity(0.75),
        rulerPlate: .black.opacity(0.55),
        rulerMajorTick: .white.opacity(0.75),
        rulerMinorTick: .white.opacity(0.4),
        cropGridLine: .white.opacity(0.28),
        cropDim: .black.opacity(0.58),
        rulerValueShadow: .black.opacity(0.8),
        secondaryText: .white.opacity(0.55),
        dimText: .white.opacity(0.35),
        glyphDisabled: .white.opacity(0.28),
        glyphIdle: .white.opacity(0.38),
        panelText: .white.opacity(0.6),
        panelHint: .white.opacity(0.32),
        sliderFill: .white.opacity(0.5),
        sliderNotch: .white.opacity(0.22),
        sliderNeutralTrack: .white.opacity(0.14),
        chipSelected: .white.opacity(0.2),
        openCell: ToolTile.openFill,
        chipIdle: .white.opacity(0.06),
        maskRow: Color(white: 0.102),
        activeRow: AppAccent.color.opacity(0.1),
        glass: Color(white: 0.07).opacity(0.6),
        sidebarGlass: Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255).opacity(0.92),
        sheet: Color(red: 42 / 255, green: 42 / 255, blue: 45 / 255),
        glassLight: Color(white: 0.05).opacity(0.12),
        glassStroke: .white.opacity(0.16),
        floatingPlate: Color(red: 24 / 255, green: 24 / 255, blue: 26 / 255).opacity(0.92),
        thumbnailWell: .white.opacity(0.06)
    )
}

extension Theme {
    /// DESIGN.md §2a — the shipping look. Surfaces, hairline, type and the
    /// tools palette are what `DarkroomTheme` and `EditorTheme` drew before the
    /// refactor; text, fill, pill and accent roles are the system colours and
    /// `AppAccent` values the screens named by hand (`ThemeTests` pins them).
    static let darkroom = Theme(
        id: .darkroom,
        colorScheme: .dark,
        page: Color(red: 11 / 255, green: 11 / 255, blue: 12 / 255),
        surface: Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255),
        raised: Color(red: 42 / 255, green: 42 / 255, blue: 45 / 255),
        hairline: .white.opacity(0.1),
        hairlineWidth: 1,
        textPrimary: Color(.label),
        textSecondary: Color(.secondaryLabel),
        textTertiary: Color(.tertiaryLabel),
        fill: Color(.tertiarySystemFill),
        fillStrong: Color(.secondarySystemFill),
        overlayPill: .black.opacity(0.55),
        scrim: .black.opacity(0.5),
        accent: AppAccent.color,
        accentFill: AppAccent.fill,
        onAccentFill: AppAccent.onFill,
        success: Color(red: 0x7F / 255, green: 0xC7 / 255, blue: 0x8E / 255),
        warning: Color(red: 0xE8 / 255, green: 0xC2 / 255, blue: 0x5A / 255),
        danger: Color(red: 0xEF / 255, green: 0x6F / 255, blue: 0x63 / 255),
        selection: AppAccent.color,
        selectionWidth: 2,
        readoutDesign: .monospaced,
        labelTracking: 1.2,
        labelTrackingTight: 0.6,
        tools: .dark
    )

    /// A light theme for DEBUG runs (`-ShotDexTheme debugLight`): the
    /// browsing screens on paper. Its tools palette is the dark one with a
    /// blue-grey slab, so a tier-D screenshot shows at a glance whether a
    /// panel read the theme or a constant.
    static let debugLight = Theme(
        id: .debugLight,
        colorScheme: .light,
        page: Color(red: 0.96, green: 0.95, blue: 0.93),
        surface: .white,
        raised: .white,
        hairline: .black.opacity(0.12),
        hairlineWidth: 1,
        textPrimary: Color(.label),
        textSecondary: Color(.secondaryLabel),
        textTertiary: Color(.tertiaryLabel),
        fill: Color(.tertiarySystemFill),
        fillStrong: Color(.secondarySystemFill),
        overlayPill: .black.opacity(0.55),
        scrim: .black.opacity(0.5),
        accent: AppAccent.color,
        accentFill: AppAccent.fill,
        onAccentFill: AppAccent.onFill,
        success: Color(.systemGreen),
        warning: Color(.systemOrange),
        danger: Color(.systemRed),
        selection: AppAccent.color,
        selectionWidth: 2,
        readoutDesign: .monospaced,
        labelTracking: 1.2,
        labelTrackingTight: 0.6,
        tools: ToolsPalette.dark.with(panelSolid: Color(red: 0.12, green: 0.16, blue: 0.24))
    )

    static func named(_ id: ID) -> Theme {
        switch id {
        case .darkroom: .darkroom
        case .debugLight: .debugLight
        }
    }
}

extension ToolsPalette {
    /// A copy with a different phone panel slab (the DEBUG theme's tell).
    func with(panelSolid: Color) -> ToolsPalette {
        ToolsPalette(
            colorScheme: colorScheme, background: background, panel: panel, panelSolid: panelSolid,
            panelDivider: panelDivider, stickyHeader: stickyHeader, control: control, sliderTrack: sliderTrack,
            hairline: hairline, trackBorder: trackBorder, trackChip: trackChip, emptyLane: emptyLane,
            overviewClip: overviewClip, overviewWindow: overviewWindow, meterPeak: meterPeak, rulerPlate: rulerPlate,
            rulerMajorTick: rulerMajorTick, rulerMinorTick: rulerMinorTick, cropGridLine: cropGridLine, cropDim: cropDim,
            rulerValueShadow: rulerValueShadow, secondaryText: secondaryText, dimText: dimText,
            glyphDisabled: glyphDisabled, glyphIdle: glyphIdle, panelText: panelText, panelHint: panelHint,
            sliderFill: sliderFill, sliderNotch: sliderNotch, sliderNeutralTrack: sliderNeutralTrack,
            chipSelected: chipSelected, openCell: openCell, chipIdle: chipIdle, maskRow: maskRow, activeRow: activeRow,
            glass: glass, sidebarGlass: sidebarGlass, sheet: sheet, glassLight: glassLight, glassStroke: glassStroke,
            floatingPlate: floatingPlate, thumbnailWell: thumbnailWell
        )
    }
}
#endif

import SwiftUI

/// The one value of the tier-D open-tool tile — white 14 %, never accent.
/// Lives outside the iOS-only block because Video Studio's item commands
/// (VideoStudioTools.swift) also build for the Mac, which has no
/// `ToolsPalette`; `ToolsPalette.dark.openCell` reads it from here.
enum ToolTile {
    static let openFill = Color.white.opacity(0.14)
}
