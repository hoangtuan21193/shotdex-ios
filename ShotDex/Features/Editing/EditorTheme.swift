import SwiftUI
import ShotDexKit

/// Design tokens for the photo editor. One accent colour, one panel colour, one
/// animation curve — every editor view reads them from here so the chrome stays
/// consistent between the panel, the on-image glass and the sheets.
enum EditorTheme {
    /// Follows the accent picked in Settings. Read from `UserDefaults` rather
    /// than the environment because these are static tokens; the editor is only
    /// ever built after Settings closes, so there is nothing to refresh.
    static var accent: Color { AppAccent.color }
    static let background = Color.black
    static let panel = Color(white: 0.055)
    /// The opaque "28c" panel slab (`#0f1012`) — no blur, no glass. The whole edit
    /// panel sits on this and the image never shows through it.
    static let panelSolid = Color(red: 15 / 255, green: 16 / 255, blue: 18 / 255)
    /// The 28c panel's 1pt top edge and its inner tier dividers.
    static let panelTopHairline = Color.white.opacity(0.10)
    static let panelDivider = Color.white.opacity(0.07)
    static let stickyHeader = Color(white: 0.078)
    static let control = Color(white: 0.11)
    static let sliderTrack = Color(white: 0.165)
    static let hairline = Color.white.opacity(0.09)
    /// The timeline's own faint white family, named so the same value stops
    /// being retyped. Three jobs, three names, one place to change them.
    ///
    /// `trackBorder` outlines an unselected clip and rules the line under the
    /// timeline's ruler; `trackChip` fills a neutral chip on the dark chrome
    /// (the timecode, an unselected inspector pill); `emptyLane` is the rail
    /// of a lane with nothing in it yet — quieter than a divider, because it
    /// is a place rather than an edge.
    static let trackBorder = Color.white.opacity(0.12)
    static let trackChip = Color.white.opacity(0.08)
    static let emptyLane = Color.white.opacity(0.04)
    /// One clip in the project-overview strip. Brighter than `trackChip`
    /// because the strip is 22pt tall and read at a glance, where a fill
    /// tuned for an 88pt clip cell disappears.
    static let overviewClip = Color.white.opacity(0.22)
    /// The rectangle on the overview marking what the zoomed timeline shows.
    static let overviewWindow = Color.white.opacity(0.5)
    /// The peak-hold tick on the level meter, below the hot threshold.
    static let meterPeak = Color.white.opacity(0.75)
    /// The Transform ruler (FS-03.17 §5 D11, board PH07): its black plate
    /// over the photo, the 5° and 1° ticks, and the crop frame's grids
    /// (thirds while dragging, 8×8 while turning).
    static let rulerPlate = Color.black.opacity(0.55)
    static let rulerMajorTick = Color.white.opacity(0.75)
    static let rulerMinorTick = Color.white.opacity(0.4)
    static let cropGridLine = Color.white.opacity(0.28)
    /// Photo outside the crop frame (board PH07).
    static let cropDim = Color.black.opacity(0.58)
    /// Under the ruler's reading, so it holds on a bright sky.
    static let rulerValueShadow = Color.black.opacity(0.8)
    static let secondaryText = Color.white.opacity(0.55)
    static let dimText = Color.white.opacity(0.35)
    /// A whole slider row waiting on the slider above it — midpoint before
    /// there is a vignette, grain size before there is grain. Its own name
    /// because it is not the glyph opacity (0.28, where a 2pt track disappears)
    /// and not text (`dimText` happens to share the number, not the meaning).
    static let rowDisabled = 0.35
    /// A tier-D glyph that cannot be used right now (DESIGN.md §9: disabled =
    /// white 28%) — the Duo cover's tool cells while another tool is open.
    static let glyphDisabled = Color.white.opacity(0.28)
    /// A tier-D tool cell that is not the open one (the phone's tool bar and
    /// the Duo cover's column).
    static let glyphIdle = Color.white.opacity(0.38)
    /// The phone panel's white family (FS-03.12). Accent is spent on Save alone, so
    /// every "selected / on / filled" state in the panel is one of these whites.
    ///
    /// `panelText` is a row's label and number; `panelHint` a hint row and an
    /// unselected wheel chip; `sliderFill` the trail from the rest point to the
    /// value; `sliderNotch` the rest-point tick; `chipSelected` / `chipIdle` a
    /// panel chip's fill; `swatchIdle` an unselected swatch's opacity.
    static let panelText = Color.white.opacity(0.6)
    static let panelHint = Color.white.opacity(0.32)
    static let sliderFill = Color.white.opacity(0.5)
    static let sliderNotch = Color.white.opacity(0.22)
    static let sliderNeutralTrack = Color.white.opacity(0.14)
    static let chipSelected = Color.white.opacity(0.2)
    /// Behind a sidebar floating over the photo (DESIGN.md `scrim`, dark:
    /// black 35%); a tap on it puts the sidebar away.
    static let sidebarScrim = Color.black.opacity(0.35)
    static let chipIdle = Color.white.opacity(0.06)
    static let swatchIdle = 0.7
    static let chipLabel = Font.system(size: 13, weight: .medium)
    static let chipLabelSelected = Font.system(size: 13, weight: .semibold)
    static let clipping = Color(red: 1, green: 0.271, blue: 0.227)
    /// Shadow clipping's mark and layer (FS-03.18 §4).
    static let shadowClipping = Color(red: 0.039, green: 0.518, blue: 1)
    static let maskRow = Color(white: 0.102)
    static var activeRow: Color { accent.opacity(0.1) }
    /// Video Studio selection colour, `#57BFD1` (DESIGN.md §3.1): a selected
    /// clip, band or overlay, its edge handles and the on-canvas selection.
    /// Deliberately not the accent, so "selected" (blue) never reads as "on"
    /// (amber) — and accent stays Export's.
    static let timelineSelection = Color(red: 0x57 / 255, green: 0xBF / 255, blue: 0xD1 / 255)
    /// Text and glyphs drawn *on* `timelineSelection` (`#0B2A30`) — the
    /// multi-select pill and the ✓ badge of a clip in the group (FS-12.11).
    static let timelineSelectionInk = Color(red: 0x0B / 255, green: 0x2A / 255, blue: 0x30 / 255)
    /// A beat of the music (FS-12.12 §3) — `#FFD60A`, the system yellow of
    /// the dark appearance: tick marks, the snap pill, the slider's knob,
    /// Cut to Beat's arrows. Video Studio only, beats only.
    static let timelineBeat = Color(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255)
    /// Text on `timelineBeat` (`#1A1500`).
    static let timelineBeatInk = Color(red: 0x1A / 255, green: 0x15 / 255, blue: 0x00 / 255)
    /// Speech in a clip's sound (FS-12.13 §3, FS-12.14) — `#5E9CFF`: the
    /// ducking graph's voiced stretches, the Voice labels, captions.
    static let timelineSpeech = Color(red: 0x5E / 255, green: 0x9C / 255, blue: 0xFF / 255)
    /// Text on `timelineSpeech` (`#06142E`).
    static let timelineSpeechInk = Color(red: 0x06 / 255, green: 0x14 / 255, blue: 0x2E / 255)
    /// Destructive glyph in the Video Studio inspector (`#FF6B5E`) — a warmer
    /// coral than the `clipping` red, matching the timeline spec.
    static let timelineDestructive = Color(red: 1, green: 0.42, blue: 0.369)
    static let glass = Color(white: 0.07).opacity(0.6)
    /// A floating panel that holds content of its own — the iPad Video
    /// Studio's media pool — rather than a few buttons over the picture:
    /// nearly opaque, so a grid stays legible over the frame it floats on.
    static let sidebarGlass = Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255).opacity(0.92)
    /// A popover or sheet raised over tier D on the iPad — Video Settings,
    /// Export Video: `#2A2A2D`, lighter than the panels it stands on.
    static let sheet = Color(red: 42 / 255, green: 42 / 255, blue: 45 / 255)
    /// For glass that sits over the photo permanently — the histogram card —
    /// where the image underneath still has to stay legible.
    static let glassLight = Color(white: 0.05).opacity(0.12)
    static let glassStroke = Color.white.opacity(0.16)
    static let histogramRed = Color(red: 1, green: 0.271, blue: 0.227)
    static let histogramGreen = Color(red: 0.204, green: 0.78, blue: 0.349)
    /// Spelled out instead of tracking `accent`: the blue channel of an RGB
    /// histogram has to stay blue whatever the app's accent is.
    static let histogramBlue = Color(red: 0.039, green: 0.518, blue: 1)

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
