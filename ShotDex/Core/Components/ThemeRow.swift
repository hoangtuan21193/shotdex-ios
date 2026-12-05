// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// The one row that leads somewhere or names a thing: a glyph in a fixed
/// column, a title, an optional line of detail under it, whatever the row
/// shows on the right (a count, a checkmark), and the disclosure chevron.
/// At least 52pt tall (D3) so every list of tools, sources and connections
/// reads at one rhythm.
///
/// Side padding stays with the caller — a row in a `List` gets the list's
/// insets, a row in a card the card's — and so does the hairline between
/// rows, which starts at `ThemeRowMetrics.titleInset` from the row's leading edge.
/// A choice card with a paragraph under its title (Add Source) is a card,
/// not a row.
struct ThemeRow<Trailing: View>: View {
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .body) private var iconWidth = ThemeRowMetrics.iconColumn

    private let title: Text
    private let icon: String?
    private let iconTint: Color?
    private let detail: Text?
    private let detailTruncation: Text.TruncationMode
    private let showsChevron: Bool
    private let trailing: Trailing

    /// - Parameters:
    ///   - icon: an SF Symbol name, drawn secondary in the glyph column
    ///     (`iconTint` only for a row that is set apart, never for selection).
    ///   - detail: one line under the title, secondary. Build it as `Text`
    ///     so a readout can add `.monospacedDigit()`.
    ///   - showsChevron: off where the container draws its own (a
    ///     `NavigationLink` in a `List`) or the row does not lead anywhere.
    init(_ title: Text, icon: String? = nil, iconTint: Color? = nil,
         detail: Text? = nil, detailTruncation: Text.TruncationMode = .tail,
         showsChevron: Bool = true, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.icon = icon
        self.iconTint = iconTint
        self.detail = detail
        self.detailTruncation = detailTruncation
        self.showsChevron = showsChevron
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: AppTheme.Spacing.md) {
            if let icon {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(iconTint ?? theme.textSecondary)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
            }
            // 2, not a spacing step: the leading between a title and its
            // own detail line, not a gap between two things.
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(.body)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if let detail {
                    detail
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(detailTruncation)
                }
            }
            Spacer(minLength: AppTheme.Spacing.sm)
            trailing
            if showsChevron {
                DisclosureChevron()
            }
        }
        .padding(.vertical, AppTheme.Spacing.sm)
        .frame(minHeight: AppTheme.Size.rowMinHeight)
        .contentShape(Rectangle())
    }
}

/// `ThemeRow`'s fixed geometry, for the views laid out against it.
enum ThemeRowMetrics {
    /// The glyph column (scaled with `.body` inside the row).
    static let iconColumn: CGFloat = 28
    /// From the row's leading edge to its title — where a hairline between
    /// two rows begins.
    static let titleInset: CGFloat = iconColumn + AppTheme.Spacing.md
}

extension View {
    /// On a `ThemeRow` that is a `List` row (or on the button or link that
    /// wraps it): the list's own vertical insets come off, so the row is
    /// its 52pt in a list too, not 52 plus the list's padding. Put it on the
    /// row's outermost view — a list reads row insets there.
    func themeRowListInsets() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.lg,
                                 bottom: 0, trailing: AppTheme.Spacing.lg))
    }
}

extension ThemeRow where Trailing == EmptyView {
    init(_ title: Text, icon: String? = nil, iconTint: Color? = nil,
         detail: Text? = nil, detailTruncation: Text.TruncationMode = .tail,
         showsChevron: Bool = true) {
        self.init(title, icon: icon, iconTint: iconTint, detail: detail,
                  detailTruncation: detailTruncation, showsChevron: showsChevron) { EmptyView() }
    }
}

#endif
