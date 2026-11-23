#if os(iOS)
import SwiftUI

/// The Library's inspector in the iPad frame (FS-21.01 §4, board
/// `IP_LibrarySelect`): what the selected photos are — how many, when, how
/// big. The rest of the board's summary (where they live, gear, keywords,
/// rating and flags) comes with the selection toolbar (FS-21 plan task 32).
struct LibraryInspector: View {
    /// The selected photos, in pick order; empty when nothing is selected.
    let selectedIds: [String]

    @Environment(AppDependencies.self) private var dependencies
    @State private var summary: SelectionSummaryQueries.Summary?

    var body: some View {
        Group {
            if selectedIds.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "No Selection", comment: "iPad Library inspector with no photo selected"), systemImage: "sidebar.right")
                } description: {
                    Text("Select photos to see when they were taken and how much space they take.", comment: "iPad Library inspector with no photo selected")
                }
            } else {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                            Text(Self.title(count: selectedIds.count, summary: summary))
                                .font(.title3.weight(.semibold))
                            // The dates and size of this selection, not the last one.
                            if let summary, summary.count == selectedIds.count {
                                Text(Self.subtitle(summary))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .frame(minHeight: AppTheme.Size.minTouch, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .task(id: selectedIds) { await load() }
    }

    /// Off the main actor: one read per 900 ids.
    private func load() async {
        guard !selectedIds.isEmpty else { summary = nil; return }
        // A beat first: every tap during a selection changes the ids.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let queries = SelectionSummaryQueries(database: dependencies.database)
        let ids = selectedIds
        let read = try? await queries.summary(ids: ids)
        guard !Task.isCancelled else { return }
        summary = read
    }

    /// "5 Photos", "2 Videos", "7 Items" — the count is the selection's even
    /// before the summary is read.
    static func title(count: Int, summary: SelectionSummaryQueries.Summary?) -> String {
        guard let summary, summary.count == count else { return inflected(AttributedString(localized: "^[\(count) Item](inflect: true)", comment: "iPad Library inspector: selection title before its kinds are read")) }
        let photos = summary.count - summary.videoCount
        if summary.videoCount == 0 {
            return inflected(AttributedString(localized: "^[\(photos) Photo](inflect: true)", comment: "iPad Library inspector: selection title"))
        }
        if photos == 0 {
            return inflected(AttributedString(localized: "^[\(summary.videoCount) Video](inflect: true)", comment: "iPad Library inspector: selection title, videos only"))
        }
        return inflected(AttributedString(localized: "^[\(summary.count) Item](inflect: true)", comment: "iPad Library inspector: selection title before its kinds are read"))
    }

    /// "1 Photo", "5 Photos": Foundation's grammar agreement, done as the
    /// localized markdown is read.
    private static func inflected(_ attributed: AttributedString) -> String {
        String(attributed.characters)
    }

    /// "Sep 27 – 28, 2026 · 214.8 MB".
    static func subtitle(_ summary: SelectionSummaryQueries.Summary) -> String {
        let size = ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file)
        guard let first = summary.firstDate, let last = summary.lastDate else { return size }
        let dates = first == last
            ? first.formatted(date: .abbreviated, time: .omitted)
            : (first..<max(last, first.addingTimeInterval(1))).formatted(.interval.month(.abbreviated).day().year())
        return dates + " · " + size
    }
}
#endif
