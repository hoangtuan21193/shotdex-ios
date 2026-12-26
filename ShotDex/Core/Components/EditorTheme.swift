import SwiftUI
import ShotDexKit

// iOS only: the Mac has its own tier-D tokens.
#if os(iOS)

/// Type, motion and fixed values for tier D (the photo editor, collage,
/// video studio). **No colours**: chrome colours are the theme's
/// (`@Environment(\.theme)` → `theme.tools.*`, `theme.accent`) and data
/// colours are `DataColors` (`.planboard/ui-refactor` 3.2), so a theme is the
/// one place a tier-D colour is set.
enum EditorTheme {
    /// A whole slider row waiting on the slider above it — midpoint before
    /// there is a vignette, grain size before there is grain. Its own name
    /// because it is not the glyph opacity (0.28, where a 2pt track disappears)
    /// and not text (`dimText` happens to share the number, not the meaning).
    static let rowDisabled = 0.35
    static let swatchIdle = 0.7
    /// Every tier-D font goes through here (ui-refactor 3.3d): the editor,
    /// Collage, Video Studio and Watermark write `EditorTheme.font(.step)` (or
    /// `font(size:)` for a computed size), never `.system(size:)`, so there is one choke point the design lint can
    /// hold the line at. Tier D is fixed-size by design (DESIGN.md §7.2). It is
    /// static, so it cannot read the environment theme: an app-wide design or
    /// scale can be set here, a per-theme font cannot. Text drawn *into* a
    /// photo or video is content, not chrome, and does not come here; nor does
    /// a glyph sized from its disc (`glyph(size:)`).
    ///
    /// Sizes from 9 to 22 snap **down** to the `Step` ramp (Darkroom 18i, D11;
    /// DESIGN.md §7.2): 11.5 draws at 11, 18 at 17, 20 at 19. Sizes outside
    /// that band — a 32pt empty-state glyph, a 7pt badge digit — are drawn as
    /// given. New code names the step: `EditorTheme.font(.body)`.
    static func font(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        let drawn = Step.snapping(size)?.rawValue ?? size
        return .system(size: drawn, weight: weight, design: design) // design-lint: allow system-font — the tier-D funnel itself
    }

    /// One step of the tier-D type ramp.
    static func font(_ step: Step, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: step.rawValue, weight: weight, design: design) // design-lint: allow system-font — the tier-D funnel itself
    }

    /// The tier-D type ramp: eleven fixed sizes (tier D does not scale with
    /// Dynamic Type, DESIGN.md §7.2). Change a number here and every editor,
    /// Collage, Video Studio and Watermark label on that step follows.
    enum Step: CGFloat, CaseIterable {
        /// Badge text, timeline ticks.
        case micro = 9
        /// Tab labels, dense captions.
        case tiny = 10
        /// Group labels, values, pills.
        case caption = 11
        /// Panel rows.
        case footnote = 12
        /// Chips, list text.
        case body = 13
        /// Card titles, prominent rows.
        case callout = 14
        /// Band glyphs, desk rows.
        case subhead = 15
        /// Primary button labels.
        case button = 16
        /// Sheet headlines, large glyphs.
        case headline = 17
        /// Panel titles.
        case title = 19
        /// Hero numbers.
        case display = 22

        /// The step a size between 9 and 22 draws at — the largest step not
        /// above it; nil outside that band.
        static func snapping(_ size: CGFloat) -> Step? {
            guard size >= Step.micro.rawValue, size <= Step.display.rawValue else { return nil }
            return allCases.filter { $0.rawValue <= size }.max { $0.rawValue < $1.rawValue }
        }
    }

    /// A glyph sized from the disc or box it sits in (`disc * 0.38`): drawn at
    /// exactly that size, never snapped to the ramp, so the glyph keeps its
    /// ratio to the disc (DESIGN.md §7.1). Also the face of content previews
    /// (a caption typed onto the photo). Not for chrome text — that is a `Step`.
    static func glyph(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: size, weight: weight, design: design) // design-lint: allow system-font — the tier-D glyph funnel
    }

    static let chipLabel = EditorTheme.font(.body, weight: .medium)
    static let chipLabelSelected = EditorTheme.font(.body, weight: .semibold)

    // Geometry and motion live in `AppTheme`; tier D re-exports the two motion
    // curves under their editor names so existing call sites stay unchanged.
    static let animation = AppTheme.Motion.standard
    static let panelSpring = AppTheme.Motion.panelSpring

    static let panelTitle = EditorTheme.font(.title, weight: .semibold)
    static let groupLabel = EditorTheme.font(.caption, weight: .bold)
    static let rowLabel = EditorTheme.font(.footnote)
    static let rowValue = EditorTheme.font(.caption).monospacedDigit()
    /// A slider row off its rest value (D4 tierd-unify): same steps, semibold.
    static let rowLabelEdited = EditorTheme.font(.footnote, weight: .semibold)
    static let rowValueEdited = EditorTheme.font(.caption, weight: .semibold).monospacedDigit()
    static let tabLabel = EditorTheme.font(.tiny)
    static let pillLabel = EditorTheme.font(.caption, weight: .semibold)
    static let maskTitle = EditorTheme.font(.callout, weight: .semibold)
    static let maskSubtitle = EditorTheme.font(.caption)

    // MARK: Scaling type (wide sidebar)
    //
    // Tier D is fixed-size by design (DESIGN.md §7.2): the phone's 264pt slab has
    // no room to grow, and a relative font there pushes rows out of it. The wide
    // sidebar has no fixed heights left, so its own labels scale with the user's
    // text size instead of ignoring it — which is the rule §13 asks for wherever
    // a fixed box holds real text.
    static let sidebarTitle = Font.system(.headline, design: .default).weight(.semibold)
    static let sidebarGroupLabel = Font.system(.body, design: .default).weight(.semibold)
    static let sidebarActionLabel = Font.system(.subheadline, design: .default).weight(.semibold)
    /// The glyph in a 34pt band/sidebar disc. Matched to the icon, not to text,
    /// so it stays inside its circle (DESIGN.md §7.1 allows this exception).
    static let commandGlyph = EditorTheme.font(.subhead, weight: .medium)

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
                colors: DataColors.saturationTrough,
                startPoint: .leading,
                endPoint: .trailing
            )
        case .warmth, .rawTemperature:
            LinearGradient(
                colors: DataColors.temperatureTrough,
                startPoint: .leading,
                endPoint: .trailing
            )
        case .tint, .rawTint:
            LinearGradient(
                colors: DataColors.tintTrough,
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
    @Environment(\.theme) private var theme
    var cornerRadius: CGFloat = AppTheme.Radius.lg
    /// `nil` = the theme's tools glass.
    var tint: Color?
    /// How much of the blur to keep. The histogram card turns this down so the
    /// photo reads through it; chrome that carries text keeps it at full strength.
    var materialOpacity: Double = 1

    func body(content: Content) -> some View {
        content
            .background(
                .ultraThinMaterial.opacity(materialOpacity),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .background(tint ?? theme.tools.glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(theme.tools.glassStroke, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
    }
}

/// The same dark glass clipped to an arbitrary shape — the tier-D counterpart
/// to `.glassBackground(_:)`. Round and pill editor buttons use this so they
/// stay dark and legible instead of the bright tier-C chrome glass.
struct EditorGlassShapeBackground<S: InsettableShape>: ViewModifier {
    @Environment(\.theme) private var theme
    var shape: S
    /// `nil` = the theme's tools glass.
    var tint: Color?
    var materialOpacity: Double = 1

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial.opacity(materialOpacity), in: shape)
            .background(tint ?? theme.tools.glass, in: shape)
            .overlay { shape.strokeBorder(theme.tools.glassStroke, lineWidth: 1) }
            .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
    }
}

extension View {
    func editorGlass(
        cornerRadius: CGFloat = AppTheme.Radius.lg,
        tint: Color? = nil,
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
        tint: Color? = nil,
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
    @Environment(\.theme) private var theme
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
                    .font(EditorTheme.font(text == nil ? .body : .caption, weight: .semibold))
                    .foregroundStyle(
                        iconColor
                            ?? (isActive ? Color.white : theme.tools.secondaryText)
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
            .foregroundStyle(isActive ? Color.white : theme.tools.secondaryText)
            // Icon-only pills run seven abreast in the mask action row; two
            // points of padding each is what lets a 375pt screen seat them all.
            .padding(.horizontal, text == nil ? 8 : 10)
            .frame(height: 28)
            .background(
                isActive ? theme.accent : Color.clear,
                in: Capsule()
            )
            .editorGlass(cornerRadius: AppTheme.Radius.lg)
            .minimumHitTarget(drawnHeight: 28)
    }
}

#endif
