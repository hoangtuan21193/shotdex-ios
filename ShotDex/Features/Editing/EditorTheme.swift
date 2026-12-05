import SwiftUI
import ShotDexKit

/// Design tokens for the photo editor. One accent colour, one panel colour, one
/// animation curve — every editor view reads them from here so the chrome stays
/// consistent between the panel, the on-image glass and the sheets.
///
/// Being replaced (`.planboard/ui-refactor` 1.3): the chrome colours are read
/// from `Theme.darkroom.tools` and the data colours from `DataColors`, so the
/// theme is the one place a colour is set. New code reads
/// `@Environment(\.theme).tools`; these names go when the last call site moves.
enum EditorTheme {
    /// Follows the accent picked in Settings. Read from `UserDefaults` rather
    /// than the environment because these are static tokens; the editor is only
    /// ever built after Settings closes, so there is nothing to refresh.
    static var accent: Color { AppAccent.color }
    static var background: Color { Theme.darkroom.tools.background }
    static var panel: Color { Theme.darkroom.tools.panel }
    /// The opaque "28c" panel slab (`#0f1012`) — no blur, no glass. The whole edit
    /// panel sits on this and the image never shows through it.
    static var panelSolid: Color { Theme.darkroom.tools.panelSolid }
    /// The 28c panel's 1pt top edge and its inner tier dividers.
    static var panelTopHairline: Color { Theme.darkroom.tools.panelTopHairline }
    static var panelDivider: Color { Theme.darkroom.tools.panelDivider }
    static var stickyHeader: Color { Theme.darkroom.tools.stickyHeader }
    static var control: Color { Theme.darkroom.tools.control }
    static var sliderTrack: Color { Theme.darkroom.tools.sliderTrack }
    static var hairline: Color { Theme.darkroom.tools.hairline }
    /// The timeline's own faint white family, named so the same value stops
    /// being retyped. Three jobs, three names, one place to change them.
    ///
    /// `trackBorder` outlines an unselected clip and rules the line under the
    /// timeline's ruler; `trackChip` fills a neutral chip on the dark chrome
    /// (the timecode, an unselected inspector pill); `emptyLane` is the rail
    /// of a lane with nothing in it yet — quieter than a divider, because it
    /// is a place rather than an edge.
    static var trackBorder: Color { Theme.darkroom.tools.trackBorder }
    static var trackChip: Color { Theme.darkroom.tools.trackChip }
    static var emptyLane: Color { Theme.darkroom.tools.emptyLane }
    /// One clip in the project-overview strip. Brighter than `trackChip`
    /// because the strip is 22pt tall and read at a glance, where a fill
    /// tuned for an 88pt clip cell disappears.
    static var overviewClip: Color { Theme.darkroom.tools.overviewClip }
    /// The rectangle on the overview marking what the zoomed timeline shows.
    static var overviewWindow: Color { Theme.darkroom.tools.overviewWindow }
    /// The peak-hold tick on the level meter, below the hot threshold.
    static var meterPeak: Color { Theme.darkroom.tools.meterPeak }
    /// The Transform ruler (FS-03.17 §5 D11, board PH07): its black plate
    /// over the photo, the 5° and 1° ticks, and the crop frame's grids
    /// (thirds while dragging, 8×8 while turning).
    static var rulerPlate: Color { Theme.darkroom.tools.rulerPlate }
    static var rulerMajorTick: Color { Theme.darkroom.tools.rulerMajorTick }
    static var rulerMinorTick: Color { Theme.darkroom.tools.rulerMinorTick }
    static var cropGridLine: Color { Theme.darkroom.tools.cropGridLine }
    /// Photo outside the crop frame (board PH07).
    static var cropDim: Color { Theme.darkroom.tools.cropDim }
    /// Under the ruler's reading, so it holds on a bright sky.
    static var rulerValueShadow: Color { Theme.darkroom.tools.rulerValueShadow }
    static var secondaryText: Color { Theme.darkroom.tools.secondaryText }
    static var dimText: Color { Theme.darkroom.tools.dimText }
    /// A whole slider row waiting on the slider above it — midpoint before
    /// there is a vignette, grain size before there is grain. Its own name
    /// because it is not the glyph opacity (0.28, where a 2pt track disappears)
    /// and not text (`dimText` happens to share the number, not the meaning).
    static let rowDisabled = 0.35
    /// A tier-D glyph that cannot be used right now (DESIGN.md §9: disabled =
    /// white 28%) — the Duo cover's tool cells while another tool is open.
    static var glyphDisabled: Color { Theme.darkroom.tools.glyphDisabled }
    /// A tier-D tool cell that is not the open one (the phone's tool bar and
    /// the Duo cover's column).
    static var glyphIdle: Color { Theme.darkroom.tools.glyphIdle }
    /// The phone panel's white family (FS-03.12). Accent is spent on Save alone, so
    /// every "selected / on / filled" state in the panel is one of these whites.
    ///
    /// `panelText` is a row's label and number; `panelHint` a hint row and an
    /// unselected wheel chip; `sliderFill` the trail from the rest point to the
    /// value; `sliderNotch` the rest-point tick; `chipSelected` / `chipIdle` a
    /// panel chip's fill; `swatchIdle` an unselected swatch's opacity.
    static var panelText: Color { Theme.darkroom.tools.panelText }
    static var panelHint: Color { Theme.darkroom.tools.panelHint }
    static var sliderFill: Color { Theme.darkroom.tools.sliderFill }
    static var sliderNotch: Color { Theme.darkroom.tools.sliderNotch }
    static var sliderNeutralTrack: Color { Theme.darkroom.tools.sliderNeutralTrack }
    static var chipSelected: Color { Theme.darkroom.tools.chipSelected }
    /// Behind a sidebar floating over the photo (DESIGN.md `scrim`, dark:
    /// black 35%); a tap on it puts the sidebar away.
    static var sidebarScrim: Color { Theme.darkroom.tools.sidebarScrim }
    static var chipIdle: Color { Theme.darkroom.tools.chipIdle }
    static let swatchIdle = 0.7
    static let chipLabel = Font.system(size: 13, weight: .medium)
    static let chipLabelSelected = Font.system(size: 13, weight: .semibold)
    static var clipping: Color { DataColors.clipping }
    /// Shadow clipping's mark and layer (FS-03.18 §4).
    static var shadowClipping: Color { DataColors.shadowClipping }
    static var maskRow: Color { Theme.darkroom.tools.maskRow }
    static var activeRow: Color { Theme.darkroom.tools.activeRow }
    /// Video Studio selection colour, `#57BFD1` (DESIGN.md §3.1): a selected
    /// clip, band or overlay, its edge handles and the on-canvas selection.
    /// Deliberately not the accent, so "selected" (blue) never reads as "on"
    /// (amber) — and accent stays Export's.
    static var timelineSelection: Color { DataColors.timelineSelection }
    /// Text and glyphs drawn *on* `timelineSelection` (`#0B2A30`) — the
    /// multi-select pill and the ✓ badge of a clip in the group (FS-12.11).
    static var timelineSelectionInk: Color { DataColors.timelineSelectionInk }
    /// A beat of the music (FS-12.12 §3) — `#FFD60A`, the system yellow of
    /// the dark appearance: tick marks, the snap pill, the slider's knob,
    /// Cut to Beat's arrows. Video Studio only, beats only.
    static var timelineBeat: Color { DataColors.timelineBeat }
    /// Text on `timelineBeat` (`#1A1500`).
    static var timelineBeatInk: Color { DataColors.timelineBeatInk }
    /// Speech in a clip's sound (FS-12.13 §3, FS-12.14) — `#5E9CFF`: the
    /// ducking graph's voiced stretches, the Voice labels, captions.
    static var timelineSpeech: Color { DataColors.timelineSpeech }
    /// Text on `timelineSpeech` (`#06142E`).
    static var timelineSpeechInk: Color { DataColors.timelineSpeechInk }
    /// Destructive glyph in the Video Studio inspector (`#FF6B5E`) — a warmer
    /// coral than the `clipping` red, matching the timeline spec.
    static var timelineDestructive: Color { DataColors.timelineDestructive }
    static var glass: Color { Theme.darkroom.tools.glass }
    /// A floating panel that holds content of its own — the iPad Video
    /// Studio's media pool — rather than a few buttons over the picture:
    /// nearly opaque, so a grid stays legible over the frame it floats on.
    static var sidebarGlass: Color { Theme.darkroom.tools.sidebarGlass }
    /// A popover or sheet raised over tier D on the iPad — Video Settings,
    /// Export Video: `#2A2A2D`, lighter than the panels it stands on.
    static var sheet: Color { Theme.darkroom.tools.sheet }
    /// For glass that sits over the photo permanently — the histogram card —
    /// where the image underneath still has to stay legible.
    static var glassLight: Color { Theme.darkroom.tools.glassLight }
    static var glassStroke: Color { Theme.darkroom.tools.glassStroke }
    static var histogramRed: Color { DataColors.histogramRed }
    static var histogramGreen: Color { DataColors.histogramGreen }
    /// Spelled out instead of tracking `accent`: the blue channel of an RGB
    /// histogram has to stay blue whatever the app's accent is.
    static var histogramBlue: Color { DataColors.histogramBlue }

    // Geometry and motion live in `AppTheme`; tier D re-exports the two motion
    // curves under their editor names so existing call sites stay unchanged.
    static let animation = AppTheme.Motion.standard
    static let panelSpring = AppTheme.Motion.panelSpring

    static let panelTitle = Font.system(size: 19, weight: .semibold)
    static let groupLabel = Font.system(size: 11.5, weight: .bold)
    static let rowLabel = Font.system(size: 12)
    static let rowValue = Font.system(size: 11.5).monospacedDigit()
    static let tabLabel = Font.system(size: 10.5)
    static let pillLabel = Font.system(size: 11, weight: .semibold)
    static let maskTitle = Font.system(size: 14.5, weight: .semibold)
    static let maskSubtitle = Font.system(size: 11.5)

    // MARK: Scaling type (wide sidebar)
    //
    // Tier D is fixed-size by design (DESIGN.md §7.2): the phone's 264pt slab has
    // no room to grow, and a relative font there pushes rows out of it. The wide
    // sidebar has no fixed heights left, so its own labels scale with the user's
    // text size instead of ignoring it — which is the rule §13 asks for wherever
    // a fixed box holds real text.
    static let sidebarTitle = Font.system(.headline, design: .default).weight(.semibold)
    static let sidebarGroupLabel = Font.system(.subheadline, design: .default).weight(.semibold)
    static let sidebarActionLabel = Font.system(.subheadline, design: .default).weight(.semibold)
    /// The glyph in a 34pt band/sidebar disc. Matched to the icon, not to text,
    /// so it stays inside its circle (DESIGN.md §7.1 allows this exception).
    static let commandGlyph = Font.system(size: 15, weight: .medium)

    /// Whether a coloured trough is **neutral where the slider's anchor is**.
    ///
    /// Temp and Tint are: their ramps are grey in the middle, which is where the
    /// anchor sits, so "at rest" is legible from the track alone and the accent
    /// fill can go. Saturation and Vibrance are not — their ramp is grey only at
    /// the far left and brightest at the centre, exactly where the anchor is, so
    /// with the fill suppressed a row at 0 and a row at +40 look the same and a
    /// 4pt cursor is the whole readout. Those keep a thin white trail from the
    /// anchor to the cursor.
    static func troughIsNeutralAtAnchor(for kind: PhotoAdjustmentKind) -> Bool {
        switch kind {
        case .saturation, .vibrance: false
        default: true
        }
    }

    /// The colour rows get a coloured trough instead of the grey one, so what
    /// the slider does is readable without moving the knob — the same four
    /// tracks Lightroom tints in its Color panel. Temp and Tint show the two
    /// directions of a white-balance correction; Saturation and Vibrance show
    /// grey on the left running to full colour on the right, which is the whole
    /// definition of both.
    static func troughGradient(for kind: PhotoAdjustmentKind) -> LinearGradient? {
        switch kind {
        case .saturation, .vibrance:
            LinearGradient(
                colors: [
                    Color(white: 0.45),
                    Color(red: 0.95, green: 0.45, blue: 0.35),
                    Color(red: 0.98, green: 0.82, blue: 0.25),
                    Color(red: 0.3, green: 0.78, blue: 0.5),
                    Color(red: 0.25, green: 0.55, blue: 0.98),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .warmth, .rawTemperature:
            LinearGradient(
                colors: [Color(red: 0.24, green: 0.55, blue: 1), Color(red: 1, green: 0.6, blue: 0.2)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .tint, .rawTint:
            LinearGradient(
                colors: [Color(red: 0.2, green: 0.8, blue: 0.4), Color(red: 0.72, green: 0.36, blue: 1)],
                startPoint: .leading,
                endPoint: .trailing
            )
        default:
            nil
        }
    }
}

/// Blurred dark glass used by every on-image control.
struct EditorGlassBackground: ViewModifier {
    var cornerRadius: CGFloat = AppTheme.Radius.lg
    var tint: Color = EditorTheme.glass
    /// How much of the blur to keep. The histogram card turns this down so the
    /// photo reads through it; chrome that carries text keeps it at full strength.
    var materialOpacity: Double = 1

    func body(content: Content) -> some View {
        content
            .background(
                .ultraThinMaterial.opacity(materialOpacity),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .background(tint, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(EditorTheme.glassStroke, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
    }
}

/// The same dark glass clipped to an arbitrary shape — the tier-D counterpart
/// to `.glassBackground(_:)`. Round and pill editor buttons use this so they
/// stay dark and legible instead of the bright tier-C chrome glass.
struct EditorGlassShapeBackground<S: InsettableShape>: ViewModifier {
    var shape: S
    var tint: Color = EditorTheme.glass
    var materialOpacity: Double = 1

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial.opacity(materialOpacity), in: shape)
            .background(tint, in: shape)
            .overlay { shape.strokeBorder(EditorTheme.glassStroke, lineWidth: 1) }
            .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
    }
}

extension View {
    func editorGlass(
        cornerRadius: CGFloat = AppTheme.Radius.lg,
        tint: Color = EditorTheme.glass,
        materialOpacity: Double = 1
    ) -> some View {
        modifier(
            EditorGlassBackground(
                cornerRadius: cornerRadius,
                tint: tint,
                materialOpacity: materialOpacity
            )
        )
    }

    func editorGlass<S: InsettableShape>(
        _ shape: S,
        tint: Color = EditorTheme.glass,
        materialOpacity: Double = 1
    ) -> some View {
        modifier(
            EditorGlassShapeBackground(shape: shape, tint: tint, materialOpacity: materialOpacity)
        )
    }
}

/// Small pill used for on-image affordances (`HOLD · BEFORE`, `1:1`, mask
/// overlay). An optional symbol carries state the words alone would not: an eye
/// with a slash says the red mask overlay is hidden.
struct EditorPillLabel: View {
    /// Nil for an icon-only pill, used where the row would otherwise not fit.
    let text: String?
    var systemImage: String?
    var isActive = false
    /// Glyph colour override for icons that *are* a colour — the mask overlay
    /// pill shows the red it switches on. Nil keeps the active/secondary pair.
    var iconColor: Color?

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                // An icon standing alone is the whole label, so it gets the extra
                // point size a caption-height glyph next to text does not need.
                Image(systemName: systemImage)
                    .font(.system(size: text == nil ? 13 : 11, weight: .semibold))
                    .foregroundStyle(
                        iconColor
                            ?? (isActive ? Color.white : EditorTheme.secondaryText)
                    )
            }
            if let text {
                Text(text)
                    .font(EditorTheme.pillLabel)
                    .tracking(0.8)
                    .lineLimit(1)
            }
        }
            // A pill whose label truncates is worse than one that overflows: it
            // keeps its natural width and the row around it has to make room.
            .fixedSize()
            .foregroundStyle(isActive ? Color.white : EditorTheme.secondaryText)
            // Icon-only pills run seven abreast in the mask action row; two
            // points of padding each is what lets a 375pt screen seat them all.
            .padding(.horizontal, text == nil ? 8 : 10)
            .frame(height: 28)
            .background(
                isActive ? EditorTheme.accent : Color.clear,
                in: Capsule()
            )
            .editorGlass(cornerRadius: AppTheme.Radius.lg)
            .minimumHitTarget(drawnHeight: 28)
    }
}
