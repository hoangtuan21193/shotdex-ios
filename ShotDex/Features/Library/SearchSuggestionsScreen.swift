import Photos
import SwiftUI

/// The search screen, the way Photos does it (FS-01.03c): with an empty field,
/// the recent searches and what the library holds; while typing, suggestion
/// rows with a picture, a kind and a photo count, and the matching photos
/// right under them. Picking a suggestion makes it a token in the field;
/// typing more narrows inside it.
///
/// One screen for the iOS 26 search tab and the pre-26 sheet. The state lives
/// in `SearchSession`, which both surfaces bind the field to.
struct SearchSuggestionsScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(SettingsKeys.gridColumns) private var storedColumns = 3

    let session: SearchSession
    let model: LibraryModel
    /// Called once the search has been taken to Library (switch tab, dismiss).
    var onApplied: () -> Void
    /// Opens advanced search from the title row. Nil where the surface has a free
    /// navigation bar to put it in instead (the pre-26 sheet).
    var onAdvanced: (() -> Void)?

    /// Built on first appearance, because the dependencies come from the
    /// environment and are not available at init.
    @State private var recentsModel: SearchRecentsModel?
    @State private var results: SearchResultsModel?
    @State private var viewerTarget: PhotoViewerTarget?
    /// Zoom from and back to the tapped tile (FS-02 §8 D5).
    @State private var viewerLink = PhotoViewerLink()
    /// The Duo's inner display, or anything at least `WideLayout.minimumWidth`
    /// across: suggestions in a column beside the results instead of above.
    @State private var isWide = false
    /// Width of the Recents row, for how many cards it shows.
    @State private var recentsWidth: CGFloat = 0
    /// The words the VoiceOver announcement last named.
    @State private var announcedInvite: String?

    /// Field placeholder.
    static let prompt = "Search your library…"
    /// Suggestion rows above the results on a phone: the keyboard takes half
    /// the screen, and the photos are what the search is for (board PH_Search).
    private static let compactRowsWithResults = 3
    /// Width of the suggestion column on a wide screen (board DI_Search).
    private static let wideColumnWidth: CGFloat = 400

    var body: some View {
        content
        .onGeometryChange(for: Bool.self) { proxy in
            let insets = proxy.safeAreaInsets
            let window = VideoStudioWindowClass.windowSize(
                content: proxy.size,
                top: insets.top,
                bottom: insets.bottom,
                leading: insets.leading,
                trailing: insets.trailing
            )
            return proxy.size.width >= WideLayout.minimumWidth
                || VideoStudioWindowClass.resolve(window: window, trailingInset: insets.trailing) == .duoInner
        } action: { isWide = $0 }
        .onAppear {
            model.refreshFilterOptions()
            session.service.prepare()
            if recentsModel == nil {
                recentsModel = SearchRecentsModel(
                    store: session.service.recentSearches,
                    service: session.service,
                    libraryQueries: dependencies.libraryQueries
                )
            }
            if results == nil { results = SearchResultsModel(dependencies: dependencies) }
            recentsModel?.reload()
        }
        .task { await session.loadHighlights() }
        // The screen is not rebuilt between visits, so this is what picks up a query
        // that was just run — and drops one whose photos are gone.
        .onChange(of: session.service.recentSearches.queries) {
            recentsModel?.reload()
        }
        .onChange(of: session.results) { _, rows in
            results?.update(rows)
        }
        // Once per set of words set aside, not each time the chip is redrawn
        // while typing (FS-01.03b §3).
        .onChange(of: session.invite?.quoted) { _, quoted in
            guard let quoted, quoted != announcedInvite else { return }
            announcedInvite = quoted
            var message = AttributedString(String(
                localized: "\u{201C}\(quoted)\u{201D} not understood. Showing photos without it.",
                comment: "VoiceOver: announced when the search sets words aside"
            ))
            message.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(message).post()
        }
        .photoViewerCover(item: $viewerTarget, link: viewerLink) { target in
            if let results {
                PhotoDetailScreen(
                    model: results,
                    currentIndex: results.index(of: target.id) ?? target.startIndex
                )
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.hasInput {
            typingContent
        } else {
            emptyContent
        }
    }

    // MARK: Empty field (FS-01.03c §5)

    private var emptyContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                indexingBanner
                recents
                libraryHighlights
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, isFieldAtTop ? 4 : AppTheme.Spacing.xs)
            .padding(.bottom, isFieldAtTop ? 16 : 72)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.never)
    }

    /// Drawn here rather than left to `navigationTitle` because both tiers hide the
    /// navigation bar's contents while the search field is active — iOS 26 drops the
    /// title, and before it the whole bar collapses into the field.
    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Search")
                .font(.largeTitle.bold())
            Spacer(minLength: 12)
            if let onAdvanced {
                AdvancedSearchButton(action: onAdvanced)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }

    /// iOS 26 puts the field at the bottom on a phone and draws it over the
    /// content; elsewhere it sits at the top.
    private var isFieldAtTop: Bool {
        if #available(iOS 26.0, *) { horizontalSizeClass == .regular } else { true }
    }

    /// While the library is still being read, results can be missing photos —
    /// say so rather than let the search look wrong (FS-01.03c §7, A7).
    @ViewBuilder
    private var indexingBanner: some View {
        if let remaining = indexingRemaining, remaining > 0 {
            Label {
                Text("Reading \(remaining.formatted()) photos — results may be incomplete.")
            } icon: {
                ProgressView().controlSize(.small)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    private var indexingRemaining: Int? {
        #if DEBUG
        if let fake = Self.fakeIndexingRemaining { return fake }
        #endif
        return Self.remainingToIndex(model.indexProgress)
    }

    #if DEBUG
    /// DEBUG launch argument `-ShotDexFakeIndexing <n>`: the indexing line
    /// says `n` photos are left, so FS-01.03c AC-20 can be photographed — a
    /// simulator library is read faster than a screenshot can be taken.
    static let fakeIndexingRemaining: Int? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-ShotDexFakeIndexing"), flag + 1 < arguments.count else { return nil }
        return Int(arguments[flag + 1])
    }()
    #endif

    static func remainingToIndex(_ progress: IndexProgress?) -> Int? {
        guard let progress, progress.total > 0 else { return nil }
        return max(0, progress.total - progress.processed)
    }

    /// Recent queries as picture cards, the way Photos does it: the query written
    /// over the newest photo it finds. A query that no longer finds anything is not
    /// shown at all — see SearchRecentsModel.
    @ViewBuilder
    private var recents: some View {
        if let recentsModel, !recentsModel.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Recents")
                        .font(.title3.weight(.semibold))
                    Spacer(minLength: 12)
                    Button("Clear") { recentsModel.clear() }
                        .font(.subheadline)
                }

                // A fixed-column grid rather than an `HStack`: with one or two
                // recents the cards keep their share of the row instead of
                // stretching to fill it.
                let columns = SearchRecentsModel.cardCount(width: recentsWidth, spacing: 12)
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns),
                    spacing: 12
                ) {
                    ForEach(recentsModel.cards.prefix(columns)) { card in
                        RecentSearchCardView(
                            card: card,
                            photoLibrary: photoLibrary,
                            aspectRatio: columns > SearchRecentsModel.minimumCards ? 3.0 / 2.0 : 1
                        ) {
                            session.text = card.query
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { recentsWidth = $0 }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    /// The biggest cameras, lenses and places and the newest year, as rows
    /// (board PH_Search, state empty). An empty library gets the example line.
    @ViewBuilder
    private var libraryHighlights: some View {
        if session.highlights.isEmpty {
            if recentsModel?.isEmpty != false {
                Text("Try: Fukuoka · f > 1.2 · ISO trên 3200 · trước 2020 · 85mm")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("In Your Library")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 20)
                let columns = isWide ? 2 : 1
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .leading), count: columns),
                    alignment: .leading,
                    spacing: 0
                ) {
                    ForEach(session.highlights) { group in
                        SearchSuggestionRow(suggestion: .group(group), typed: "", photoLibrary: photoLibrary) {
                            session.choose(group)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: Typing (FS-01.03c §2–§4)

    @ViewBuilder
    private var typingContent: some View {
        if isWide {
            HStack(alignment: .top, spacing: 24) {
                ScrollView {
                    suggestionRows(limit: SearchSession.suggestionLimit)
                    inviteChip
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: Self.wideColumnWidth)
                resultsSection
            }
            .padding(.leading, 16)
            .padding(.trailing, 20)
            .padding(.top, 8)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                let limit = session.resultCount > 0 ? Self.compactRowsWithResults : SearchSession.suggestionLimit
                suggestionRows(limit: limit)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                inviteChip
                    .padding(.horizontal, 20)
                resultsSection
            }
        }
    }

    private func suggestionRows(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(session.suggestions.prefix(limit)) { suggestion in
                SearchSuggestionRow(suggestion: suggestion, typed: session.trimmedText, photoLibrary: photoLibrary) {
                    session.choose(suggestion)
                }
            }
        }
    }

    /// Words the search set aside because they found nothing (FS-01.03b §3).
    @ViewBuilder
    private var inviteChip: some View {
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
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.hasResults, session.resultCount > 0 {
                HStack(alignment: .firstTextBaseline) {
                    Text("Photos")
                        .font(.title3.weight(.semibold))
                    + Text(" · \(session.resultCount.formatted())")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Button("Open in Library") { openInLibrary() }
                        .font(.subheadline)
                }
                .padding(.horizontal, isWide ? 0 : 20)
                .padding(.top, 8)
                // The Search key had a model read the sentence (FS-01.03c §4).
                if session.modelReading != nil, let reader = session.modelReader {
                    Label(String(localized: "Read by \(reader)", comment: "Search: the AI Search model turned the words into conditions"),
                          systemImage: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, isWide ? 0 : 20)
                        .padding(.top, -4)
                        .accessibilityIdentifier("search-read-by")
                }
                resultsGrid
            } else if session.hasResults {
                // The spec's words, not the system's "Check the spelling or try a
                // new search." (FS-01.03c §4).
                ContentUnavailableView {
                    Label(String(localized: "No Results", comment: "Search: nothing matches"), systemImage: "magnifyingglass")
                } description: {
                    Text(String(localized: "Try a different search.", comment: "Search: under No Results"))
                } actions: {
                    // The invite led here: one tap back to the photos the
                    // other conditions find (FS-01.03b §3).
                    if session.hasInviteTokens {
                        Button(String(localized: "Remove Filename Search", comment: "Search: under No Results after the invite chip was taken up")) {
                            session.removeFilenameTokens()
                            AccessibilityNotification.LayoutChanged().post()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var resultsGrid: some View {
        if let results {
            PhotoGridCollectionView(
                photos: results.items,
                assetProvider: { _, item in results.asset(for: item.assetId) },
                sectionMode: .flat,
                anchorsBottom: false,
                contentVersion: results.contentGeneration,
                contentRefreshVersion: results.contentGeneration,
                jumpToNewestToken: 0,
                columnCount: Binding(
                    get: { GridDensity.clamped(storedColumns) + (isWide ? 1 : 0) },
                    set: { storedColumns = $0 - (isWide ? 1 : 0) }
                ),
                isSelecting: false,
                selectedIds: [],
                // Clears the floating field iOS 26 draws over a phone's content.
                bottomInset: isFieldAtTop ? 0 : 72,
                photoLibrary: photoLibrary,
                onTap: { flatIndex, item in
                    session.remember()
                    viewerTarget = PhotoViewerTarget(id: item.assetId, startIndex: flatIndex)
                },
                onLongPress: { _ in },
                onSwipeEvent: { _ in },
                onNearEnd: {},
                onUserScroll: { Self.dismissKeyboard() },
                removal: results.lastRemoval,
                viewerLink: viewerLink
            )
            .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Takes the search to Library, where the condition bar, sort and filter
    /// work on it as before (FS-01.03c §4).
    private func openInLibrary() {
        Task {
            let query = await session.currentQuery()
            model.applySearchQuery(query, remembering: session.rememberedText, using: session.service)
            onApplied()
        }
    }

    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// One suggestion: the value's newest photo (or a symbol), its name with the
/// typed part bold, its kind, and how many photos (FS-01.03c §2, board PH_Search).
struct SearchSuggestionRow: View {
    let suggestion: SearchSuggestion
    let typed: String
    let photoLibrary: PhotoLibraryService
    var onTap: () -> Void

    private static let thumbnailSide: CGFloat = 40
    private static let thumbnailPixels: CGFloat = 120

    @State private var image: UIImage?
    @State private var requestId: PHImageRequestID?

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                thumbnail
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.body)
                        .lineLimit(1)
                        .foregroundStyle(Color(.label))
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let count {
                    Text(count.formatted())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .task(id: keyAssetId) { await load() }
        .onDisappear(perform: cancel)
    }

    private var group: SearchGroup? {
        switch suggestion {
        case .group(let group), .didYouMean(let group): group
        case .interpretation: nil
        }
    }

    private var keyAssetId: String? { group?.keyAssetId }
    private var count: Int? { group?.count }

    private var title: AttributedString {
        switch suggestion {
        case .interpretation(let text, _):
            return AttributedString(text)
        case .didYouMean(let group):
            return AttributedString(String(localized: "Did you mean \u{201C}\(group.name)\u{201D}?",
                                           comment: "Search: the nearest library name when nothing matched"))
        case .group(let group):
            return Self.highlighted(group.name, typed: typed)
        }
    }

    private var subtitle: String {
        switch suggestion {
        case .interpretation: String(localized: "Search for these conditions", comment: "Search: the row that runs what the parser read")
        case .group(let group), .didYouMean(let group): group.category.label
        }
    }

    private var accessibilityText: String {
        Self.accessibilityText(name: String(title.characters), kind: subtitle, count: count)
    }

    /// `Fujifilm, Camera Brand, 1 photo` — the count through the String
    /// Catalog's plural, so one photo is never `1 photos`.
    static func accessibilityText(name: String, kind: String, count: Int?) -> String {
        guard let count else { return name }
        return String(localized: "\(name), \(kind), \(count) photos",
                      comment: "VoiceOver: a search suggestion — its name, kind and how many photos (plural)")
    }

    @ViewBuilder
    private var thumbnail: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color(.secondarySystemFill))
            .frame(width: Self.thumbnailSide, height: Self.thumbnailSide)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var symbol: String {
        switch suggestion {
        case .interpretation: "text.magnifyingglass"
        case .group(let group), .didYouMean(let group): group.category.symbol
        }
    }

    /// Bolds the start of every word the typed words begin, the way Photos
    /// marks what matched.
    static func highlighted(_ name: String, typed: String) -> AttributedString {
        var result = AttributedString(name)
        let typedWords = SearchFolding.words(typed)
        guard !typedWords.isEmpty else { return result }
        var searchStart = name.startIndex
        while searchStart < name.endIndex {
            guard let wordStart = name[searchStart...].firstIndex(where: { $0.isLetter || $0.isNumber }) else { break }
            let wordEnd = name[wordStart...].firstIndex(where: { !($0.isLetter || $0.isNumber) }) ?? name.endIndex
            let word = SearchFolding.fold(String(name[wordStart..<wordEnd]))
            if let match = typedWords.first(where: { word.hasPrefix($0) }) {
                let boldEnd = name.index(wordStart, offsetBy: min(match.count, name.distance(from: wordStart, to: wordEnd)))
                if let lower = AttributedString.Index(wordStart, within: result),
                   let upper = AttributedString.Index(boldEnd, within: result) {
                    result[lower..<upper].font = .body.weight(.semibold)
                }
            }
            searchStart = wordEnd
        }
        return result
    }

    private func load() async {
        cancel()
        image = nil
        guard let keyAssetId else { return }
        let asset = await Task.detached(priority: .userInitiated) {
            PhotoLibraryService.fetchAssets(ids: [keyAssetId]).first
        }.value
        guard let asset, !Task.isCancelled else { return }
        requestId = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: Self.thumbnailPixels, height: Self.thumbnailPixels),
            allowNetwork: false
        ) { result in
            if let result { image = result }
        }
    }

    private func cancel() {
        if let requestId { photoLibrary.cancelThumbnailRequest(requestId) }
        requestId = nil
    }
}

/// `"sunsett" not understood · Search filenames?` (FS-01.03b §3): a quiet
/// capsule that narrows nothing. Tapping it searches filenames for the
/// words; its x drops them.
struct SearchInviteChip: View {
    let invite: SearchInvite
    var onAccept: () -> Void
    var onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A chip pill's drawn height (DESIGN.md §6); the buttons keep 44pt.
    private static let capsuleHeight: CGFloat = 32

    var body: some View {
        HStack(spacing: 0) {
            // VoiceOver reads the words on the chip: what was not understood
            // and what tapping does.
            Button(action: onAccept) {
                Text(String(localized: "\u{201C}\(invite.quoted)\u{201D} not understood · Search filenames?",
                            comment: "Search: invite chip for words the search did not understand"))
                    .font(.footnote)
                    .foregroundStyle(Color(.secondaryLabel))
                    // The action is the end of the line: a long quote gives
                    // way at its start, never "Search filenames?".
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .truncationMode(.head)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 12)
                    .padding(.trailing, 4)
                    .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 0)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 8)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Ignore \u{201C}\(invite.quoted)\u{201D}", comment: "VoiceOver: the invite chip's x"))
        }
        // The capsule is drawn at a chip's height; the two buttons keep 44pt
        // targets around it, like `ActiveConditionChip`. At accessibility
        // sizes the text wraps and the capsule grows with it.
        .background {
            if dynamicTypeSize.isAccessibilitySize {
                Color.clear.glassBackground(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Color.clear
                    .frame(height: Self.capsuleHeight)
                    .glassBackground(Capsule())
            }
        }
        .accessibilityIdentifier("search-invite")
    }
}

/// One recent query as a picture card: the newest photo it finds, with the query
/// written over it.
private struct RecentSearchCardView: View {
    let card: RecentSearchCard
    let photoLibrary: PhotoLibraryService
    /// Width over height. Square on a phone; 3:2 once the row holds more
    /// than three — on the Duo's inner display the field rides the keyboard
    /// up to y 350, and square 156pt cards ran under it, captions and all.
    var aspectRatio: CGFloat = 1
    var onTap: () -> Void

    /// Square, and as wide as a third of the row allows — a fixed side would have
    /// overflowed the narrowest phones once margins and gaps were counted.
    private static let corner: CGFloat = 12
    /// Requested rendition, in pixels: a third of the widest phone at 2×, which is
    /// sharp everywhere and one cache entry rather than one per screen width.
    private static let thumbnailPixels: CGFloat = 320

    @State private var image: UIImage?
    @State private var requestId: PHImageRequestID?

    var body: some View {
        Button(action: onTap) {
            RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                .fill(Color(.secondarySystemFill))
                .overlay {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text("\u{201C}\(card.query)\u{201D}")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        // The photo underneath can be any brightness, so the label
                        // carries its own shadow rather than trusting the picture.
                        .shadow(color: .black.opacity(0.7), radius: 3, y: 1)
                        .padding(8)
                }
                .contentShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Search again for \(card.query)")
        .task(id: card.assetId) { await load() }
        .onDisappear(perform: cancel)
    }

    /// The PhotoKit fetch runs off the main actor (FS-01.03c §7, A4): eight
    /// cards each fetching on the main thread was a visible hitch on open.
    private func load() async {
        cancel()
        image = nil
        let assetId = card.assetId
        let asset = await Task.detached(priority: .userInitiated) {
            PhotoLibraryService.fetchAssets(ids: [assetId]).first
        }.value
        guard let asset, !Task.isCancelled else { return }
        requestId = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: Self.thumbnailPixels, height: Self.thumbnailPixels),
            allowNetwork: false
        ) { result in
            if let result { image = result }
        }
    }

    private func cancel() {
        if let requestId { photoLibrary.cancelThumbnailRequest(requestId) }
        requestId = nil
    }
}

/// The Advanced Search entry point.
///
/// Worded, not an icon: as a lone slider glyph it was both easy to miss and easy to
/// misread, and a bordered capsule is a bigger target than a bare glyph.
struct AdvancedSearchButton: View {
    var action: () -> Void

    var body: some View {
        Button("Advanced", action: action)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .accessibilityLabel("Advanced Search")
    }
}
