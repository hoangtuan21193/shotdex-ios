import SwiftUI

/// Advanced search: the same rule builder used to create a smart album
/// (`RuleBuilderSections`), applied as a transient query over a grid instead
/// of a saved album.
///
/// Library applies it to the whole library (mutually exclusive with its quick
/// filters) and offers "Save as Smart Album". An album applies it inside the
/// album only (FS-06.09): the confirm button says Apply, the live count is the
/// album's, and there is no Save — a smart album saved from here would match
/// the whole library, not the album.
struct AdvancedSearchSheet: View {
    let dependencies: AppDependencies
    var confirmTitle: LocalizedStringKey = "Search"
    var allowsSaveAsSmartAlbum = true
    /// How many photos a query would show where it is being applied.
    var countMatches: @MainActor (SmartAlbumQuery) async -> Int
    var onApply: (SmartAlbumQuery) -> Void
    /// Library refreshes its own suggestion lists when the sheet opens.
    var onPresent: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var query: SmartAlbumQuery
    /// What the sheet opened with: anything else is a draft (FS-01.05b §4).
    private let opened: SmartAlbumQuery
    @State private var isDiscardAlertPresented = false
    @State private var folderPicker = SourceFolderPicker()
    @State private var matchCount: Int?
    @State private var isSaveAsAlbumPresented = false
    @State private var suggestions = FilterSuggestionCatalog(brands: [], bodies: [], lenses: [], places: [])
    @State private var width: CGFloat = 0

    init(
        initialQuery: SmartAlbumQuery?,
        dependencies: AppDependencies,
        confirmTitle: LocalizedStringKey = "Search",
        allowsSaveAsSmartAlbum: Bool = true,
        countMatches: @escaping @MainActor (SmartAlbumQuery) async -> Int,
        onApply: @escaping (SmartAlbumQuery) -> Void,
        onPresent: (() -> Void)? = nil
    ) {
        self.dependencies = dependencies
        self.onPresent = onPresent
        self.confirmTitle = confirmTitle
        self.allowsSaveAsSmartAlbum = allowsSaveAsSmartAlbum
        self.countMatches = countMatches
        self.onApply = onApply
        // Resume the active query if there is one, else open on a single
        // blank condition to fill (matching the album editor).
        var initial = initialQuery ?? .empty
        if initial.rules.isEmpty {
            initial.rules = [SmartAlbumRule()]
        }
        _query = State(initialValue: initial)
        opened = initial
    }

    /// Library's sheet: applies to `LibraryModel.advancedQuery`, then calls
    /// `onApplied` so the caller can switch to the Library tab.
    init(model: LibraryModel, dependencies: AppDependencies, onApplied: @escaping () -> Void) {
        let queries = dependencies.libraryQueries
        self.init(
            initialQuery: model.advancedQuery,
            dependencies: dependencies,
            countMatches: { query in (try? await queries.count(matching: query)) ?? 0 },
            onApply: { query in
                model.advancedQuery = query
                onApplied()
            },
            onPresent: { model.refreshFilterOptions() }
        )
    }

    /// Rules complete enough to compile — the query actually applied/saved.
    private var cleaned: SmartAlbumQuery {
        query.cleaned
    }

    private var canApply: Bool { !query.isEmpty }

    /// Unapplied changes: a swipe, a tap outside or Cancel asks first.
    private var hasDraft: Bool { AdvancedSearchDraft.hasChanges(opened: opened, current: query) }

    private func cancel() {
        if hasDraft {
            isDiscardAlertPresented = true
        } else {
            dismiss()
        }
    }

    var body: some View {
        NavigationStack {
            // Wide: scope and Save on a 320pt leading column, the
            // conditions beside them (board `DI_AdvancedSearch`). Narrow, the
            // order is scope, conditions, Save.
            AdaptiveFormColumns(leadingWidth: 320) {
                rules(.scope)
                if isWide { saveAsAlbumSection }
            } trailing: {
                rules(.conditions)
                if !isWide { saveAsAlbumSection }
            }
            .measureWidth(into: $width)
            .navigationTitle("Advanced Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton("Cancel", action: cancel)
                }
                .prefersVerticalBar()
                ToolbarItem(placement: .confirmationAction) {
                    ToolbarConfirmButton(confirmTitle, action: apply)
                        .fontWeight(.semibold)
                        .disabled(!canApply)
                }
                .prefersVerticalBar()
            }
            .formSheet(isPresented: $isSaveAsAlbumPresented) {
                SmartAlbumEditorSheet(
                    existing: nil,
                    dependencies: dependencies,
                    initialQuery: cleaned,
                    onSaved: { isSaveAsAlbumPresented = false }
                )
            }
        }
        .sourceFolderPicker(folderPicker, query: $query)
        // A draft keeps the sheet up: the swipe (or a tap outside the form
        // sheet on an iPad) bounces it and asks at once (FS-01.05b §4, FS-21
        // AC-41). Search never asks.
        .dismissAttemptGuard(hasDraft) { isDiscardAlertPresented = true }
        .alert(String(localized: "Discard Changes?", comment: "Advanced Search: closing with conditions not applied"),
               isPresented: $isDiscardAlertPresented) {
            Button(String(localized: "Discard", comment: "Advanced Search: close and drop the unapplied conditions"), role: .destructive) {
                dismiss()
            }
            Button(String(localized: "Keep Editing", comment: "Advanced Search: stay in the sheet"), role: .cancel) {}
        }
        .task {
            onPresent?()
            // Shared actor cache: the DISTINCT scans never block the sheet,
            // and every presentation after the first reuses the catalog.
            suggestions = await dependencies.filterSuggestions.load()
        }
        .task(id: query) { await recomputeCount(for: query) }
    }

    private var isWide: Bool { width >= WideLayout.minimumWidth }

    private func rules(_ parts: RuleBuilderSections.Parts) -> some View {
        RuleBuilderSections(
            query: $query,
            brands: suggestions.brands,
            bodies: suggestions.bodies,
            lenses: suggestions.lenses,
            places: suggestions.places,
            matchCount: matchCount,
            parts: parts
        )
    }

    @ViewBuilder
    private var saveAsAlbumSection: some View {
        if allowsSaveAsSmartAlbum {
            Section {
                Button {
                    isSaveAsAlbumPresented = true
                } label: {
                    Label("Save as Smart Album", systemImage: "plus.rectangle.on.rectangle")
                }
                .disabled(!canApply)
            }
        }
    }

    private func apply() {
        guard canApply else { return }
        onApply(cleaned)
        dismiss()
    }

    /// Live match count off the main thread; skipped when no rule compiles.
    @MainActor
    private func recomputeCount(for snapshot: SmartAlbumQuery) async {
        let cleanedSnapshot = snapshot.cleaned
        guard !cleanedSnapshot.isEmpty else {
            matchCount = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let count = await countMatches(cleanedSnapshot)
        guard !Task.isCancelled, query == snapshot else { return }
        matchCount = count
    }
}

/// Active-advanced-query header for the Library grid: the match count and each
/// condition as a token, with Edit (reopen the builder) and Clear actions. The
/// advanced-search counterpart to `FilterTokenBar`.
struct AdvancedSearchBar: View {
    @Environment(AppDependencies.self) private var dependencies: AppDependencies?
    @State private var sourceNames: [String: String] = [:]
    let query: SmartAlbumQuery
    var onEdit: () -> Void
    var onRemoveRule: (UUID) -> Void
    var onClear: () -> Void
    /// Flips the query between "match all" and "match any" and re-runs it.
    var onToggleMatchMode: () -> Void
    /// Words the search set aside (FS-01.03b §3): the bar ends with the
    /// invite chip, which narrows nothing until it is tapped.
    var invite: SearchInvite? = nil
    var onAcceptInvite: () -> Void = {}
    var onDismissInvite: () -> Void = {}
    /// Where VoiceOver lands once the invite chip goes: the bar's Edit.
    @AccessibilityFocusState private var isEditFocused: Bool

    private var rules: [SmartAlbumRule] { query.validRules }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            conditionsRow
            // Its own row, not the end of the chips: a chip scrolled past the
            // fade is one nobody sees, and this one says why the grid shows
            // fewer conditions than were typed.
            if let invite {
                SearchInviteChip(invite: invite, onAccept: {
                    onAcceptInvite()
                    isEditFocused = true
                }, onDismiss: {
                    onDismissInvite()
                    isEditFocused = true
                })
                .padding(.horizontal)
                .padding(.bottom, 4)
            }
        }
    }

    private var conditionsRow: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if rules.count + query.validGroups.count > 1 {
                        // A control, not a caption. It used to be dead text that
                        // said "Match all" and did nothing, while being the one
                        // thing on the bar that changes what every condition
                        // below it means — tapping it now switches all/any.
                        ActiveConditionChip(
                            label: "Match \(query.matchMode.word)",
                            onTap: onToggleMatchMode,
                            isEmphasised: false
                        )
                        .accessibilityLabel("Match \(query.matchMode.word) of the conditions")
                        .accessibilityHint("Switches between matching all and any")
                    }

                    ForEach(rules) { rule in
                        ActiveConditionChip(
                            label: rule.compactDisplaySummary(naming: sourceNames),
                            removalAccessibilityLabel: "Remove condition: \(rule.displaySummary(naming: sourceNames))",
                            onRemove: { onRemoveRule(rule.id) }
                        )
                    }
                    // A nested group is one chip; × takes the whole group.
                    ForEach(query.validGroups) { group in
                        ActiveConditionChip(
                            label: group.displaySummary(naming: sourceNames, compact: true),
                            removalAccessibilityLabel: "Remove condition: \(group.displaySummary(naming: sourceNames))",
                            onRemove: { onRemoveRule(group.id) }
                        )
                    }
                }
                .padding(.leading)
                .padding(.trailing, ActiveConditionChip.scrollFadeWidth)
                .padding(.vertical, AppTheme.Spacing.xs)
            }
            .fadingTrailingEdge()

            HStack(spacing: 16) {
                Button("Edit", action: onEdit)
                    .font(.footnote.weight(.medium))
                    .accessibilityFocused($isEditFocused)
                Button("Clear", action: onClear)
                    .font(.footnote.weight(.medium))
            }
            .tint(.primary)
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(minHeight: 34)
            .glassBackground(Capsule())
            .padding(.trailing, AppTheme.Size.floatingChromeMargin)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
        // Floating chrome, no band — same reasoning as `FilterTokenBar`.
        .task(id: rules.contains { $0.field == .source }) {
            guard rules.contains(where: { $0.field == .source }), let database = dependencies?.database else { return }
            let sources = (try? SourceStore(database: database).sources()) ?? []
            sourceNames = Dictionary(sources.map { ($0.id, $0.name) }) { first, _ in first }
        }
    }
}
