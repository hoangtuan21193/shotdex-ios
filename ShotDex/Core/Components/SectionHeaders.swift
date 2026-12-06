// iOS only, like `Theme` (the Mac app has its own look).
#if os(iOS)
import SwiftUI

/// A section's heading on a page: the name in small readout capitals, how
/// many it holds at the trailing edge — no rule under it (option B,
/// 2026-12-06: the box or row below is the boundary). Replaces
/// the bold `.title2` headings that made every section shout as loud as the
/// page title. (DESIGN.md §2a; component catalogue in DESIGN.md.)
struct SectionHeader<Trailing: View>: View {
    @Environment(\.theme) private var theme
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
                    .themeCaps()
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: AppTheme.Spacing.sm)
                if let count {
                    Text(count, format: .number)
                        .font(theme.label())
                        .foregroundStyle(theme.textTertiary)
                        // The heading already says what it is; the count is
                        // on every tile's own label.
                        .accessibilityHidden(!speaksCount)
                }
                trailing()
            }
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: Text, count: Int? = nil) {
        self.init(title: title, count: count) { EmptyView() }
    }
}

/// A section header inside a `List` or `Form`: the same small readout
/// capitals as `SectionHeader` — the grouped row below is the boundary.
struct ListSectionHeader: View {
    @Environment(\.theme) private var theme
    let title: Text
    var count: Int?
    /// A small spinner right after the title, for a section still filling in
    /// (servers being discovered).
    var isBusy: Bool

    init(_ title: Text, count: Int? = nil, isBusy: Bool = false) {
        self.title = title
        self.count = count
        self.isBusy = isBusy
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm) {
            title
                .themeCaps()
                .lineLimit(2)
            if isBusy {
                ProgressView().progressTint().controlSize(.mini)
                    .accessibilityLabel(Text("Searching", comment: "VoiceOver: spinner beside a section header while its rows are still being found"))
            }
            Spacer(minLength: AppTheme.Spacing.sm)
            if let count {
                Text(count, format: .number)
                    .font(theme.label())
                    .foregroundStyle(theme.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(theme.textSecondary)
        .accessibilityAddTraits(.isHeader)
    }
}

/// `Section("Title") { … }` with its header in `ListSectionHeader`'s face:
/// the titled-section initialiser, for a List or Form (not a Menu, whose
/// section titles the system draws).
struct TitledSection<Content: View>: View {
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
            ListSectionHeader(title)
        }
    }
}
#endif
