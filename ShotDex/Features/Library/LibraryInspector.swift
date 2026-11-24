#if os(iOS)
import Photos
import SwiftUI

/// What the selected photos hold (`SelectionSummaryQueries`), read off the
/// main actor a beat after the selection settles — every tap while
/// selecting changes the ids, and a swipe across the grid reads once at its
/// end. Shared by the iPad frame's inspector and its toolbar line
/// ("5 selected · 68.4 MB"), the way the Mac's `MacSelectionModel` serves
/// its inspector.
@MainActor
@Observable
final class LibrarySelectionSummary {
    private(set) var summary: SelectionSummaryQueries.Summary?
    /// The summary shown is for an earlier selection or older marks.
    private(set) var isStale = false
    /// A star, flag or favorite is being written to the selection.
    var isApplying = false
    /// Bumped when the inspector's keyword field wrote: the summary reads again.
    private(set) var keywordsVersion = 0

    func keywordsChanged() { keywordsVersion &+= 1 }
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    /// The summary of exactly `ids`, or nil while it is read.
    func summary(of ids: [String]) -> SelectionSummaryQueries.Summary? {
        guard let summary, summary.count == ids.count, !isStale else { return nil }
        return summary
    }

    /// Reads `ids` again — a new selection, or marks that changed.
    func load(_ ids: [String], database: AppDatabase) {
        loadTask?.cancel()
        guard !ids.isEmpty else {
            summary = nil
            isStale = false
            return
        }
        // The last summary stays (dimmed) until the new one lands: no flicker
        // while a selection grows tile by tile.
        isStale = summary != nil
        let queries = SelectionSummaryQueries(database: database)
        loadTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let read = try? await queries.summary(ids: ids)
            guard !Task.isCancelled else { return }
            summary = read
            isStale = false
        }
    }

    func cancel() {
        loadTask?.cancel()
        loadTask = nil
    }
}

/// The Library's inspector in the iPad frame (FS-21.01 §4–§5, board
/// `IP_LibrarySelect`): the selection's count, dates and size, where the
/// photos live, the gear, the keywords they share, and their stars, flags and
/// favorites — the last three set for the whole selection from here. The
/// words are the Mac inspector's (`SelectionSummaryText`).
struct LibraryInspector: View {
    /// The selected photos, in pick order; empty when nothing is selected.
    let selectedIds: [String]
    let summaryModel: LibrarySelectionSummary
    /// The Library's selection, for Show Selected (the phone's count button's
    /// sheet, `SelectedItemsSheet`); nil when not selecting.
    var selectionBar: SelectionBarModel? = nil

    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @State private var isSelectedItemsPresented = false
    /// "Add keyword to all 5" (board `IP_LibrarySelect`).
    @State private var keywordText = ""
    @State private var isWritingKeywords = false
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.assetActions) private var assetActions
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if selectedIds.isEmpty {
            ContentUnavailableView {
                Label(String(localized: "No Selection", comment: "iPad Library inspector with no photo selected"), systemImage: "sidebar.right")
            } description: {
                Text("Select photos to see when they were taken and how much space they take.", comment: "iPad Library inspector with no photo selected")
            }
        } else {
            List {
                Section {
                    header
                    // One photo is its own highlighted tile: nothing to show.
                    if selectionBar != nil, selectedIds.count > 1 {
                        Button {
                            isSelectedItemsPresented = true
                        } label: {
                            HStack {
                                Text(String(localized: "Show Selected", comment: "Selection inspector: shows every selected photo, each tap deselecting it"))
                                Spacer(minLength: AppTheme.Spacing.sm)
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .hoverEffect(.highlight)
                        .accessibilityHint(String(localized: "Shows the selected photos; tap one to deselect it", comment: "VoiceOver hint on the selection inspector's Show Selected"))
                    }
                }
                if let summary = summaryModel.summary {
                    Group {
                        selectionSection(summary)
                        gearSection(summary)
                        // Nothing to show and nothing to type: no empty section.
                        if !summary.keywords.isEmpty || canEditKeywords(summary) {
                            keywordsSection(summary)
                        }
                        marksSection(summary)
                    }
                    .opacity(summaryModel.isStale ? 0.5 : 1)
                }
            }
            .listStyle(.insetGrouped)
            // Inspector rows 44 (FS-21.01 §4), taller with the text.
            .environment(\.defaultMinListRowHeight, AppTheme.Size.minTouch)
            .sheet(isPresented: $isSelectedItemsPresented) {
                if let selectionBar {
                    SelectedItemsSheet(model: selectionBar)
                }
            }
            // A selection ended elsewhere (Done, a sidebar row) takes the sheet with it.
            .onChange(of: selectionBar == nil) { _, ended in
                if ended { isSelectedItemsPresented = false }
            }
        }
    }

    // MARK: Header

    /// "5 Photos" over "Sep 27 – 28, 2026 · 68.4 MB" — the count is the
    /// selection's at once, the rest once it is read.
    private var header: some View {
        let summary = summaryModel.summary(of: selectedIds)
        return HStack(spacing: AppTheme.Spacing.md) {
            SelectionStackThumbnails(ids: Array(selectedIds.prefix(3)), photoLibrary: photoLibrary)
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                Text(summary.map(SelectionSummaryText.title) ?? SelectionSummaryText.title(count: selectedIds.count, videoCount: nil))
                    .font(.title3.weight(.semibold))
                if let summary {
                    Text(SelectionSummaryText.subtitle(summary))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch, alignment: .leading)
        .padding(.vertical, AppTheme.Spacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Sections

    @ViewBuilder
    private func selectionSection(_ summary: SelectionSummaryQueries.Summary) -> some View {
        Section(String(localized: "Selection", comment: "Selection inspector: section")) {
            if let taken = SelectionSummaryText.taken(summary) {
                valueRow(String(localized: "Taken", comment: "Selection inspector: date range of the selection"), taken)
            }
            if let formats = SelectionSummaryText.formats(summary) {
                valueRow(String(localized: "Formats", comment: "Selection inspector: file formats of the selection"), formats)
            }
            ForEach(Array(summary.sources.enumerated()), id: \.offset) { _, source in
                countRow(source.name, symbol: Self.sourceSymbol(source.kind), count: source.count)
            }
        }
    }

    @ViewBuilder
    private func gearSection(_ summary: SelectionSummaryQueries.Summary) -> some View {
        let gear = summary.cameras.map { ($0, "camera") } + summary.lenses.map { ($0, "camera.aperture") }
        if !gear.isEmpty {
            Section(String(localized: "Gear", comment: "Selection inspector: section")) {
                ForEach(Array(gear.prefix(8).enumerated()), id: \.offset) { _, entry in
                    countRow(entry.0.name, symbol: entry.1, count: entry.0.count)
                }
            }
        }
    }

    /// Photos takes keywords from iOS 27 (FS-02.07 §6); before it the field
    /// and × show only for a selection of file photos, whose keywords are
    /// ShotDex's own — never a field that answers "didn't take the change".
    private func canEditKeywords(_ summary: SelectionSummaryQueries.Summary) -> Bool {
        ExtendedMetadataSupport.isAvailable || !summary.sources.contains { $0.kind == "photos" }
    }

    @ViewBuilder
    private func keywordsSection(_ summary: SelectionSummaryQueries.Summary) -> some View {
        let shared = SelectionSummaryText.sharedKeywords(summary)
        let isEditable = canEditKeywords(summary)
        Section {
            if !summary.keywords.isEmpty {
                KeywordFlowLayout {
                    ForEach(summary.keywords.prefix(24), id: \.name) { keyword in
                        keywordChip(keyword, total: summary.count, isEditable: isEditable)
                    }
                }
                .padding(.vertical, AppTheme.Spacing.xs)
            }
            if isEditable {
                keywordField(summary)
            }
        } header: {
            HStack {
                Text(String(localized: "Keywords", comment: "Selection inspector: section"))
                Spacer(minLength: AppTheme.Spacing.sm)
                if !shared.isEmpty {
                    Text(String(localized: "Shared by all \(summary.count)", comment: "Selection inspector: keywords every selected photo has"))
                        .textCase(nil)
                }
            }
        }
    }

    private func keywordField(_ summary: SelectionSummaryQueries.Summary) -> some View {
            // Board `IP_LibrarySelect`: typed here, the keyword goes on every
            // selected photo — the Mac inspector's field (`PhotoKeywordEditor`).
            // Caption & Keywords… stays in ⋯ for captions and longer edits.
            TextField(
                summary.count == 1
                    ? String(localized: "Add keyword", comment: "Selection inspector: keyword field for one photo")
                    : String(localized: "Add keyword to all \(summary.count)", comment: "Selection inspector: keyword field that adds to every selected photo (plural)"),
                text: $keywordText
            )
            .textInputAutocapitalization(.never)
            .submitLabel(.done)
            .onSubmit { addKeywords() }
            .disabled(isWritingKeywords)
    }

    /// Solid when every selected photo has the keyword; "temple · 3 of 5"
    /// when only some do. × takes it off every photo that has it.
    private func keywordChip(_ keyword: SelectionSummaryQueries.Count, total: Int, isEditable: Bool) -> some View {
        let isShared = keyword.count == total
        let text = isShared ? keyword.name : keyword.name + " · " + String(localized: "\(keyword.count) of \(total)", comment: "Selection inspector: a keyword on some of the selected photos")
        return HStack(spacing: AppTheme.Spacing.xs) {
            Text(text)
                .font(.subheadline)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            if isEditable {
            Button {
                removeKeyword(keyword.name)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    // Drawn small, answers in 44 (FS-21.01b §4: Remove Keyword).
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .disabled(isWritingKeywords)
            .accessibilityLabel(String(localized: "Remove \(keyword.name)", comment: "Selection inspector: take a keyword off the selected photos; the argument is the keyword"))
            }
        }
        .padding(.leading, AppTheme.Spacing.md)
        .padding(.trailing, isEditable ? AppTheme.Spacing.xs : AppTheme.Spacing.md)
        .padding(.vertical, AppTheme.Spacing.xs)
        .background {
            if isShared {
                Capsule().fill(Color(.tertiarySystemFill))
            } else {
                Capsule().strokeBorder(Color(.separator), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        // Its own stop for × (a combined chip swallowed Remove, R1 a11y).
        .accessibilityElement(children: .contain)
    }

    private var keywordEditor: PhotoKeywordEditor {
        PhotoKeywordEditor(database: dependencies.database, captionKeywords: dependencies.captionKeywords,
                           sidecarQueue: dependencies.sidecarQueue, filterSuggestions: dependencies.filterSuggestions)
    }

    /// Return in the field: each keyword typed (comma-separated), in the
    /// library's spelling when it has one, on every selected photo.
    private func addKeywords() {
        let text = keywordText
        guard !KeywordInput.split(text).isEmpty, !isWritingKeywords else { return }
        keywordText = ""
        let ids = selectedIds, editor = keywordEditor, suggestions = dependencies.filterSuggestions
        write {
            let catalog = await suggestions.load().keywords
            var outcome = PhotoKeywordEditor.Outcome.done
            for keyword in KeywordInput.keywords(from: text, existing: KeywordInput.spellings(catalog)) {
                outcome = outcome.combined(with: await editor.add(keyword, to: ids))
            }
            return outcome
        }
    }

    private func removeKeyword(_ keyword: String) {
        guard !isWritingKeywords else { return }
        let ids = selectedIds, editor = keywordEditor
        write { await editor.remove(keyword, from: ids) }
    }

    private func write(_ body: @escaping @MainActor () async -> PhotoKeywordEditor.Outcome) {
        isWritingKeywords = true
        Task {
            let outcome = await body()
            isWritingKeywords = false
            summaryModel.keywordsChanged()
            switch outcome {
            case .done: break
            case .skipped(let count):
                dependencies.banner.show(String(localized: "\(count) of these photos are in Photos and didn’t take the change — Photos may not allow changes to them.",
                                                comment: "Selection inspector keyword field: some Photos photos skipped (plural)"),
                                         readingTime: AddToCollectionSheet.toastReadingTime)
            case .failed:
                dependencies.banner.show(String(localized: "Some photos couldn’t be updated.", comment: "Selection inspector keyword field: a write failed"),
                                         readingTime: AddToCollectionSheet.toastReadingTime)
            }
        }
    }

    private func marksSection(_ summary: SelectionSummaryQueries.Summary) -> some View {
        let common = SelectionSummaryText.commonRating(summary)
        return Section {
            starsRow(summary, common: common)
            Picker(MarkCopy.flag, selection: Binding(
                get: { SelectionSummaryText.commonFlag(summary) },
                set: { apply(.flag($0.photoFlag)) }
            )) {
                Text(MarkCopy.pick).tag(SelectionFlagChoice.pick)
                Text(MarkCopy.reject).tag(SelectionFlagChoice.reject)
                Text(MarkCopy.clearFlag).tag(SelectionFlagChoice.none)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: AppTheme.Size.minTouch)
            Toggle(isOn: Binding(
                get: { summary.count > 0 && summary.favorites == summary.count },
                set: { isFavorite in assetActions?.setFavorite(isFavorite, ids: selectedIds) }
            )) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(String(localized: "Favorite", comment: "Selection inspector: favorite toggle"))
                    Text(SelectionSummaryText.marksLine(summary))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } header: {
            HStack {
                Text(String(localized: "Rating and Flags", comment: "Selection inspector: section"))
                if summaryModel.isApplying { ProgressView().controlSize(.mini) }
            }
        }
        // Written to the selection as it is now: never from the summary of
        // the one before (a tap during the re-read would clear the wrong stars).
        .disabled(summaryModel.isApplying || summaryModel.summary(of: selectedIds) == nil)
    }

    /// Five stars, then "Mixed · 2 to 4 stars" — under the stars at the
    /// accessibility text sizes, where the column has no room beside them.
    @ViewBuilder
    private func starsRow(_ summary: SelectionSummaryQueries.Summary, common: Int?) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        layout {
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { stars in
                    Button {
                        // The same stars again clears them, as in Photos.
                        apply(.rate(common == stars ? 0 : stars))
                    } label: {
                        Image(systemName: (common ?? 0) >= stars ? "star.fill" : "star")
                            .font(.body)
                            .foregroundStyle((common ?? 0) >= stars ? AnyShapeStyle(AppAccent.color) : AnyShapeStyle(.secondary))
                            .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .accessibilityLabel(MarkCopy.starsAccessibility(stars))
                    .accessibilityAddTraits(common == stars ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(MarkCopy.rating)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: AppTheme.Spacing.sm) }
            Text(SelectionSummaryText.ratingLine(summary))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.leading, dynamicTypeSize.isAccessibilitySize ? AppTheme.Spacing.sm : 0)
                .padding(.bottom, dynamicTypeSize.isAccessibilitySize ? AppTheme.Spacing.sm : 0)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.sm, bottom: 0, trailing: AppTheme.Spacing.lg))
    }

    /// "Taken  Sep 27 10:14 AM – Sep 28 5:42 PM": label 17, value 15
    /// (FS-21.01 §4).
    private func valueRow(_ title: String, _ value: String) -> some View {
        LabeledContent {
            Text(value)
                .font(.subheadline)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        } label: {
            Text(title)
        }
    }

    // MARK: Pieces

    private func countRow(_ name: String, symbol: String, count: Int) -> some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: AppTheme.Spacing.sm)
            Text(count.formatted())
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// One write at a time; the summary reads again when the marks change.
    private func apply(_ action: MarkKeyAction) {
        guard !summaryModel.isApplying else { return }
        summaryModel.isApplying = true
        let ids = selectedIds, marks = dependencies.photoMarks
        Task {
            _ = await marks.apply(action, to: ids)
            summaryModel.isApplying = false
        }
    }

    static func sourceSymbol(_ kind: String) -> String {
        switch kind {
        case "photos": "photo.stack"
        case "drive": "externaldrive"
        case "server": "server.rack"
        default: "folder"
        }
    }
}
/// Up to three of the selected photos stacked, the first on top (board
/// `IP_LibrarySelect`, the Mac inspector's header).
private struct SelectionStackThumbnails: View {
    let ids: [String]
    let photoLibrary: PhotoLibraryService

    @State private var images: [String: UIImage] = [:]

    private static let side: CGFloat = 48

    var body: some View {
        ZStack {
            ForEach(Array(ids.enumerated().reversed()), id: \.element) { index, id in
                RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
                    .overlay {
                        if let image = images[id] {
                            Image(uiImage: image).resizable().scaledToFill()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                            .strokeBorder(Color(.systemBackground), lineWidth: 1.5)
                    }
                    .frame(width: Self.side, height: Self.side)
                    .rotationEffect(.degrees(Double(index) * 6))
                    .offset(x: CGFloat(index) * 5)
            }
        }
        .frame(width: Self.side + 14, height: Self.side + 8)
        .accessibilityHidden(true)
        .task(id: ids) { await load() }
    }

    private func load() async {
        // Only the three on show are kept.
        images = images.filter { ids.contains($0.key) }
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        let pixels = Self.side * min(ActiveDisplay.scale, 2)
        for asset in assets {
            guard !Task.isCancelled else { return }
            let id = asset.localIdentifier
            guard images[id] == nil else { continue }
            let library = photoLibrary
            // The final delivery, not the first: the first may be a soft
            // Optimize-Storage proxy (photokit-guard R1). Local only, so it
            // answers at once; not cancelled, so it always answers.
            let image: UIImage? = await withCheckedContinuation { continuation in
                _ = library.requestThumbnail(for: asset, targetSize: CGSize(width: pixels, height: pixels),
                                             allowNetwork: false) { result, delivery in
                    guard delivery.isFinal else { return }
                    continuation.resume(returning: result)
                }
            }
            if let image, !Task.isCancelled { images[id] = image }
        }
    }
}
#endif
