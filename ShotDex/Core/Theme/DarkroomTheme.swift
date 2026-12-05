import SwiftUI

/// The browsing tabs' look (DESIGN.md §2a, "Darkroom", user 2026-12-05):
/// always dark, sections ruled off by hairlines instead of boxed in cards,
/// and the numbers a camera would show — counts, EXIF, dates — set in a
/// monospaced face, like the readout on the back of a camera.
///
/// Colours only. Geometry stays in `AppTheme`; tier D keeps `EditorTheme`.
enum DarkroomTheme {
    /// Page background: near-black, a step off pure black so the photos'
    /// own blacks still read as the darkest thing on screen.
    static let background = Color(red: 11 / 255, green: 11 / 255, blue: 12 / 255)
    /// A readout panel or a row that is a box (the Statistics card, the
    /// Collections list rows): one step up from the page. The same grey a
    /// grouped `List` row draws in dark, so a Form screen and a hand-built
    /// box sit on one surface.
    static let panel = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    /// The rule under a section label, between rows, and around a panel.
    static let hairline = Color.white.opacity(0.1)
    /// How thick a hairline is drawn: one point, not one pixel — a pixel
    /// rule at 10 % white disappears on a 3x display.
    static let hairlineWidth: CGFloat = 1

    /// A section label or a readout caption: small, monospaced, uppercase,
    /// letter-spaced. Scales with Dynamic Type through its text style.
    static func label(_ style: Font.TextStyle = .caption) -> Font {
        .system(style, design: .monospaced).weight(.medium)
    }

    /// A readout figure — the count of photos, cameras, lenses.
    static func figure(_ style: Font.TextStyle = .title) -> Font {
        .system(style, design: .monospaced).weight(.semibold)
    }

    /// Letter spacing of `label`.
    static let labelTracking: CGFloat = 1.2
    /// Letter spacing of a label set over photos or in a tight row — the
    /// grid's date capsule and count footer, the list view's column titles —
    /// where full tracking runs the line past its room.
    static let labelTrackingTight: CGFloat = 0.6

    #if canImport(UIKit)
    /// `background` for UIKit surfaces (the photo grid, the list view).
    static let uiBackground = UIColor(red: 11 / 255, green: 11 / 255, blue: 12 / 255, alpha: 1)

    /// `label` for a UIKit label: monospaced, scaled with Dynamic Type.
    /// The base is the style's size at the default category, so a label with
    /// `adjustsFontForContentSizeCategory` scales it once, not twice.
    static func uiLabel(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.preferredFont(
            forTextStyle: style,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
        ).pointSize
        return UIFontMetrics(forTextStyle: style).scaledFont(for: .monospacedSystemFont(ofSize: base, weight: weight))
    }
    #endif
}

/// A section's heading on a Darkroom page: the name in small monospaced
/// capitals, how many it holds at the trailing edge, and a hairline under
/// both. Replaces the bold `.title2` headings that made every section shout
/// as loud as the page title.
struct DarkroomSectionHeader<Trailing: View>: View {
    let title: Text
    var count: Int?
    /// VoiceOver reads the count — for a count no tile below repeats, such
    /// as how many photos a search found.
    var speaksCount = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            // Centred, not on the baseline: a trailing button (Sources' +) has
            // no baseline, and the label would sit on its bottom edge.
            HStack(alignment: .center, spacing: AppTheme.Spacing.sm) {
                title
                    .font(DarkroomTheme.label())
                    .tracking(DarkroomTheme.labelTracking)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: AppTheme.Spacing.sm)
                if let count {
                    Text(count, format: .number)
                        .font(DarkroomTheme.label())
                        .foregroundStyle(.tertiary)
                        // The heading already says what it is; the count is
                        // on every tile's own label.
                        .accessibilityHidden(!speaksCount)
                }
                trailing()
            }
            DarkroomTheme.hairline.frame(height: DarkroomTheme.hairlineWidth)
        }
    }
}

extension DarkroomSectionHeader where Trailing == EmptyView {
    init(_ title: Text, count: Int? = nil) {
        self.init(title: title, count: count) { EmptyView() }
    }
}

/// A section header inside a Darkroom `List` or `Form`: the same small
/// monospaced capitals as `DarkroomSectionHeader`, without the hairline —
/// the grouped row below is the rule.
struct DarkroomListHeader: View {
    let title: Text
    var count: Int?

    init(_ title: Text, count: Int? = nil) {
        self.title = title
        self.count = count
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm) {
            title
                .tracking(DarkroomTheme.labelTracking)
                .lineLimit(2)
            Spacer(minLength: AppTheme.Spacing.sm)
            if let count {
                Text(count, format: .number)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .font(DarkroomTheme.label())
        .textCase(.uppercase)
        .foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
    }
}

/// `Section("Title") { … }` with its header in `DarkroomListHeader`'s face:
/// the titled-section initialiser, for a List or Form (not a Menu, whose
/// section titles the system draws).
struct DarkroomSection<Content: View>: View {
    let title: Text
    @ViewBuilder var content: () -> Content

    init(_ titleKey: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = Text(titleKey)
        self.content = content
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, @ViewBuilder content: @escaping () -> Content) {
        self.title = Text(title)
        self.content = content
    }

    var body: some View {
        Section {
            content()
        } header: {
            DarkroomListHeader(title)
        }
    }
}

extension View {
    /// A `List` or `Form` on the Darkroom page: the near-black ground
    /// instead of the system's grouped black, rows keep the system's dark
    /// grouped grey (= `DarkroomTheme.panel`).
    func darkroomList() -> some View {
        scrollContentBackground(.hidden)
            .background(DarkroomTheme.background)
    }

    /// A readout value in a row — a count, a size, an EXIF field.
    func darkroomValue(_ style: Font.TextStyle = .body) -> some View {
        font(DarkroomTheme.label(style)).foregroundStyle(.secondary)
    }

    /// The Darkroom box: `panel` fill, a hairline edge, small corners.
    func darkroomPanel(cornerRadius: CGFloat = AppTheme.Radius.sm) -> some View {
        background(DarkroomTheme.panel, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(DarkroomTheme.hairline, lineWidth: DarkroomTheme.hairlineWidth)
            }
    }
}
