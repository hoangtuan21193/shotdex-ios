#if os(iOS)
import SwiftUI

/// Search in the iPad frame (FS-21.02 §2, FS-01.03c §8 — the Mac's way): a
/// field on the toolbar with its suggestions dropping under it, and the
/// matching photos in the content area in place of the grid. The words, the
/// tokens and the results are the iPhone's (`SearchSession`); only where they
/// are drawn differs.
///
/// Built empty with the screen; `prepare` hands it the dependencies on first
/// appearance, so `.searchable` is attached from the first frame and the
/// screen's structure never changes under it.
@MainActor
@Observable
final class FrameSearchModel {
    private(set) var session: SearchSession?
    private(set) var recents: SearchRecentsModel?
    private(set) var results: SearchResultsModel?
    /// The field is presented — focused, or holding a search.
    var isActive = false

    /// FS-21.02 §2 (user 2026-11-23): a row of six Recents cards, like the
    /// search screen of FS-01.03c on a wide screen.
    nonisolated static let recentCardCount = 6
    /// Suggestion rows under the field: eight, five once photos are showing
    /// (FS-21 AC-64).
    static let rowLimit = SearchSession.suggestionLimit
    static let rowLimitWithResults = 5
    /// AC-51: a Recents card is 150–200pt wide.
    nonisolated static let recentCardWidths: ClosedRange<CGFloat> = 150...200

    /// How many cards one row holds: six when 1000pt are free, fewer in a
    /// narrower content area (inspector open, portrait) rather than cards
    /// under 150pt or a row running past the edges.
    nonisolated static func recentCardCount(contentWidth: CGFloat, margin: CGFloat, spacing: CGFloat) -> Int {
        let fits = Int(((contentWidth - 2 * margin + spacing) / (recentCardWidths.lowerBound + spacing)).rounded(.down))
        return min(recentCardCount, max(1, fits))
    }

    /// The width of each of `recentCardCount(…)` cards across `contentWidth`
    /// less its margins and gaps, kept between 150 and 200 (AC-51).
    nonisolated static func recentCardWidth(contentWidth: CGFloat, margin: CGFloat, spacing: CGFloat) -> CGFloat {
        let count = CGFloat(recentCardCount(contentWidth: contentWidth, margin: margin, spacing: spacing))
        let room = (contentWidth - 2 * margin - (count - 1) * spacing) / count
        return min(recentCardWidths.upperBound, max(recentCardWidths.lowerBound, room))
    }

    func prepare(dependencies: AppDependencies) {
        guard session == nil else { return }
        let session = SearchSession(
            index: dependencies.searchIndex,
            indexer: dependencies.searchIndexer,
            library: dependencies.libraryQueries,
            service: dependencies.searchService
        )
        self.session = session
        recents = SearchRecentsModel(
            store: session.service.recentSearches,
            service: session.service,
            libraryQueries: dependencies.libraryQueries
        )
        results = SearchResultsModel(dependencies: dependencies)
    }

    /// Words or tokens in the field: the content shows the results.
    var showsResults: Bool { session?.hasInput ?? false }

    /// The field is open and empty: the Recents row sits over the grid.
    var showsRecents: Bool {
        isActive && !showsResults && !(recents?.isEmpty ?? true)
    }

    /// How many suggestion rows fit under the field just now.
    var rowLimit: Int {
        (session?.resultCount ?? 0) > 0 ? Self.rowLimitWithResults : Self.rowLimit
    }

    /// The field's text, for `.searchable` before `prepare` has run.
    var text: Binding<String> {
        Binding(get: { self.session?.text ?? "" }, set: { self.session?.text = $0 })
    }

    var tokens: Binding<[SearchToken]> {
        Binding(get: { self.session?.tokens ?? [] }, set: { self.session?.tokens = $0 })
    }

    /// A Recents card: its words go back in the field.
    func run(recent card: RecentSearchCard) {
        session?.text = card.query
    }

    /// Back to the grid: the field empties and closes.
    func end() {
        session?.reset()
        isActive = false
    }
}

extension View {
    /// The toolbar's search field in the iPad frame; nothing on the phone
    /// layout (`isEnabled` false), which keeps its Search tab or sheet.
    func frameSearch(
        _ search: FrameSearchModel,
        isEnabled: Bool,
        libraryModel: LibraryModel?,
        onAdvanced: @escaping () -> Void
    ) -> some View {
        modifier(FrameSearchField(search: search, isEnabled: isEnabled, libraryModel: libraryModel, onAdvanced: onAdvanced))
    }
}

private struct FrameSearchField: ViewModifier {
    let search: FrameSearchModel
    let isEnabled: Bool
    let libraryModel: LibraryModel?
    let onAdvanced: () -> Void

    @Environment(AppDependencies.self) private var dependencies
    @Environment(AppNavigation.self) private var navigation
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            @Bindable var search = search
            content
                .searchable(
                    text: search.text,
                    tokens: search.tokens,
                    isPresented: $search.isActive,
                    placement: .toolbar,
                    prompt: Text(SearchSuggestionsScreen.prompt)
                ) { token in
                    Label(token.name, systemImage: token.symbol)
                }
                .searchSuggestions {
                    FrameSearchSuggestions(search: search, libraryModel: libraryModel)
                }
                .searchFieldTrailingButton(
                    systemImage: "slider.horizontal.3",
                    accessibilityLabel: "Advanced Search",
                    action: onAdvanced
                )
                .modifier(FrameSearchFocus(isFocused: $isFocused))
                // Search keeps the results and lets a model read the words
                // (FS-01.03c §4); the field stays.
                .onSubmit(of: .search) {
                    guard let session = search.session else { return }
                    Task { await session.submit() }
                }
                .onAppear { search.prepare(dependencies: dependencies) }
                .onChange(of: search.isActive) { _, isActive in
                    // Closed (Esc, Cancel): back to the grid, nothing left
                    // behind — the iPhone empties its field leaving the tab.
                    guard isActive else {
                        // Only a real close: Cancel and Esc have emptied the
                        // text by now. Focus leaving for a result's viewer or
                        // Advanced Search keeps the search and its photos.
                        if search.session?.trimmedText.isEmpty ?? true { search.end() }
                        return
                    }
                    guard let session = search.session else { return }
                    libraryModel?.refreshFilterOptions()
                    session.service.prepare()
                    search.recents?.reload()
                    Task { await session.loadHighlights() }
                }
                .onChange(of: search.session?.results ?? []) { _, rows in
                    search.results?.update(rows)
                }
                // A search just run comes back as a card, and one whose photos
                // are gone leaves.
                .onChange(of: search.session?.service.recentSearches.queries ?? []) {
                    search.recents?.reload()
                }
                // Edit › Search (⌘F) in the menu bar puts the caret in the
                // field, the keyboard's way in (AC-12) — also from another
                // row, once All Photos has mounted.
                .onChange(of: navigation.pendingFrameSearchFocus, initial: true) { _, pending in
                    guard pending else { return }
                    navigation.pendingFrameSearchFocus = false
                    search.isActive = true
                    isFocused = true
                }
        } else {
            content
        }
    }
}

/// Focuses the field where the API exists (iOS 18+); before that,
/// presenting it is what puts the caret in it.
private struct FrameSearchFocus: ViewModifier {
    var isFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.searchFocused(isFocused)
        } else {
            content
        }
    }
}

/// What drops under the field (FS-21.02 §2, FS-01.03c §2/§5/§6): empty,
/// the index's reading line and *In Your Library*; typing, the reading row,
/// the values with their counts and Did you mean. A row becomes a token.
private struct FrameSearchSuggestions: View {
    let search: FrameSearchModel
    let libraryModel: LibraryModel?

    @Environment(PhotoLibraryService.self) private var photoLibrary

    var body: some View {
        if let session = search.session {
            if session.hasInput {
                ForEach(session.suggestions.prefix(search.rowLimit)) { suggestion in
                    SearchSuggestionRow(suggestion: suggestion, typed: session.trimmedText, photoLibrary: photoLibrary) {
                        session.choose(suggestion)
                    }
                }
            } else {
                if let remaining = IndexProgress.remaining(libraryModel?.indexProgress), remaining > 0 {
                    Label {
                        Text(IndexProgress.readingLine(remaining))
                    } icon: {
                        ProgressView().progressTint().controlSize(.small)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                if session.highlights.isEmpty {
                    if search.recents?.isEmpty != false {
                        Text("Try: Fukuoka · f > 1.2 · ISO trên 3200 · trước 2020 · 85mm")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    // The suggestion list drops a Section's header, any row
                    // that is not a button (a plain Text vanished, row 22c)
                    // and a button holding a stack (the title riding on the
                    // first row took the row with it, row 22c2): a button
                    // that does nothing carries the title.
                    Button {} label: {
                        Text("In Your Library")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityRemoveTraits(.isButton)
                    .accessibilityAddTraits(.isHeader)
                    ForEach(session.highlights) { group in
                        SearchSuggestionRow(suggestion: .group(group), typed: "", photoLibrary: photoLibrary) {
                            session.choose(group)
                        }
                    }
                }
            }
        }
    }
}

/// The field is open and empty: six recent searches as picture cards over the
/// grid (FS-21.02 §2, AC-51), each running its words again.
struct FrameSearchRecents: View {
    let search: FrameSearchModel

    @Environment(PhotoLibraryService.self) private var photoLibrary
    @State private var width: CGFloat = 0

    private static let spacing = AppTheme.Spacing.md

    var body: some View {
        if let recents = search.recents, !recents.isEmpty {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Recents")
                        .font(.title3.weight(.semibold))
                    Spacer(minLength: Self.spacing)
                    Button("Clear") { recents.clear() }
                        .font(.subheadline)
                        .frame(minHeight: AppTheme.Size.minTouch)
                        .hoverEffect(.highlight)
                }
                HStack(spacing: Self.spacing) {
                    ForEach(recents.cards.prefix(FrameSearchModel.recentCardCount(contentWidth: width, margin: AppTheme.Spacing.xl, spacing: Self.spacing))) { card in
                        RecentSearchCardView(card: card, photoLibrary: photoLibrary, aspectRatio: 3.0 / 2.0) {
                            search.run(recent: card)
                        }
                        .frame(width: cardWidth)
                        .hoverEffect(.lift)
                    }
                    Spacer(minLength: 0)
                }
                // Drawn once the row is measured: at width 0 it laid out one
                // card and jumped to six (round-2 review).
                .opacity(width > 0 ? 1 : 0)
            }
            .padding(.horizontal, AppTheme.Spacing.xl)
            .padding(.vertical, AppTheme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A floating panel over the grid, like the index card's.
            .glassBackground(RoundedRectangle(cornerRadius: AppTheme.Radius.xl, style: .continuous))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    private var cardWidth: CGFloat {
        FrameSearchModel.recentCardWidth(contentWidth: width, margin: AppTheme.Spacing.xl, spacing: Self.spacing)
    }
}

/// The content area while the field holds a search (FS-01.03c §4 in the
/// frame): `Photos · N` over the matching photos, the invite chip under it,
/// No Results when nothing matches. No Open in Library — the field is already
/// on the Library.
struct FrameSearchResults: View {
    let search: FrameSearchModel
    /// A result tile's long-press / right-click menu: the grid's own
    /// (`PhotoTileContextMenu`, FS-21.01b §6), from the screen that hosts it.
    var tileMenu: ((String) -> UIMenu?)? = nil

    @Environment(PhotoLibraryService.self) private var photoLibrary
    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3
    @State private var viewerTarget: PhotoViewerTarget?
    @State private var viewerLink = PhotoViewerLink()
    @State private var announcedInvite: String?

    var body: some View {
        if let session = search.session, let results = search.results {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                // The last results stay up while the next read runs, so a
                // keystroke never flashes a spinner over the photos.
                if session.resultCount > 0, !results.items.isEmpty || session.hasResults {
                    header(session)
                    grid(results, session: session)
                } else if session.hasResults {
                    ThemeEmptyState {
                        Label(String(localized: "No Results", comment: "Search: nothing matches"), systemImage: "magnifyingglass")
                    } description: {
                        Text(String(localized: "Try a different search.", comment: "Search: under No Results"))
                    } actions: {
                        if session.hasInviteTokens {
                            Button(String(localized: "Remove Filename Search", comment: "Search: under No Results after the invite chip was taken up")) {
                                session.removeFilenameTokens()
                                AccessibilityNotification.LayoutChanged().post()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onChange(of: session.invite?.quoted) { _, quoted in
                guard let quoted, quoted != announcedInvite else { return }
                announcedInvite = quoted
                SearchInviteChip.announce(quoted)
            }
            .photoViewerCover(item: $viewerTarget, link: viewerLink) { target in
                PhotoDetailScreen(model: results, currentIndex: results.index(of: target.id) ?? target.startIndex)
            }
        }
    }

    private func header(_ session: SearchSession) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.md) {
                Text("Photos")
                    .font(.title3.weight(.semibold))
                + Text(" · \(session.resultCount.formatted())")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                if session.modelReading != nil, let reader = session.modelReader {
                    Label(String(localized: "Read by \(reader)", comment: "Search: the AI Search model turned the words into conditions"),
                          systemImage: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("search-read-by")
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let invite = session.invite {
                SearchInviteChip(
                    invite: invite,
                    onAccept: {
                        session.acceptInvite()
                        AccessibilityNotification.LayoutChanged().post()
                    },
                    onDismiss: {
                        session.dismissInvite()
                        AccessibilityNotification.LayoutChanged().post()
                    }
                )
            }
        }
        .padding(.horizontal, AppTheme.Spacing.xl)
        .padding(.top, AppTheme.Spacing.sm)
    }

    private func grid(_ results: SearchResultsModel, session: SearchSession) -> some View {
        PhotoGridCollectionView(
            photos: results.items,
            assetProvider: { _, item in results.asset(for: item.assetId) },
            sectionMode: .flat,
            anchorsBottom: false,
            contentVersion: results.contentGeneration,
            contentRefreshVersion: results.contentGeneration,
            jumpToNewestToken: 0,
            columnCount: Binding(
                get: { GridDensity.clamped(storedColumns) },
                set: { storedColumns = $0 }
            ),
            isSelecting: false,
            selectedIds: [],
            bottomInset: 0,
            photoLibrary: photoLibrary,
            onTap: { flatIndex, item in
                session.remember()
                viewerTarget = PhotoViewerTarget(id: item.assetId, startIndex: flatIndex)
            },
            onLongPress: { _ in },
            onSwipeEvent: { _ in },
            onNearEnd: {},
            onUserScroll: {},
            removal: results.lastRemoval,
            contextMenuProvider: tileMenu.map { menu in { item in menu(item.assetId) } },
            viewerLink: viewerLink
        )
        .ignoresSafeArea(edges: .bottom)
    }
}
#endif
