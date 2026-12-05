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
    /// Collections list rows): one step up from the page.
    static let panel = Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255)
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
}

/// A section's heading on a Darkroom page: the name in small monospaced
/// capitals, how many it holds at the trailing edge, and a hairline under
/// both. Replaces the bold `.title2` headings that made every section shout
/// as loud as the page title.
struct DarkroomSectionHeader<Trailing: View>: View {
    let title: Text
    var count: Int?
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
                        .accessibilityHidden(true)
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

extension View {
    /// The Darkroom box: `panel` fill, a hairline edge, small corners.
    func darkroomPanel(cornerRadius: CGFloat = AppTheme.Radius.sm) -> some View {
        background(DarkroomTheme.panel, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(DarkroomTheme.hairline, lineWidth: DarkroomTheme.hairlineWidth)
            }
    }
}
