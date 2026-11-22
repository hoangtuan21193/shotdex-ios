import Foundation
import Observation

/// What the search screen shows while the user types — suggestions with counts
/// and the matching photos right under them (FS-01.03c §2–§4) — shared by the
/// iOS 26 search tab, the pre-26 sheet and the Mac window.
///
/// Every keystroke cancels the previous update and starts a new one after
/// `debounce`; all reads run on GRDB's reader pool, never on the main actor
/// (A2). The language model is never asked while typing — only on the Search
/// key, as before (FS-01.03 §4).
@MainActor
@Observable
final class SearchSession {
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            if modelReading?.text != trimmedText { modelReading = nil }
            scheduleUpdate()
        }
    }

    var tokens: [SearchToken] = [] {
        didSet {
            guard tokens != oldValue else { return }
            scheduleUpdate()
        }
    }

    private(set) var suggestions: [SearchSuggestion] = []
    private(set) var results: [LibraryGridItem] = []
    private(set) var resultCount = 0
    /// Whether `results` belongs to the current input, so an empty grid can
    /// say No Results instead of flashing it while the first read runs.
    private(set) var hasResults = false
    /// The empty field's *In Your Library* rows (FS-01.03c §5).
    private(set) var highlights: [SearchGroup] = []
    /// Set when the Search key had a model read the sentence; the results then
    /// come from its rules until the text changes.
    private(set) var modelReading: (text: String, query: SmartAlbumQuery)? {
        didSet { if modelReading == nil { modelReader = nil } }
    }
    /// The model behind `modelReading`, for "Read by …" (FS-01.03c §4).
    private(set) var modelReader: String?
    /// Words the parser did not understand that would have left nothing:
    /// they are set aside, the photos come from the other conditions, and
    /// the invite chip offers them as a filename search (FS-01.03b §3).
    private(set) var invite: SearchInvite?
    /// The filename tokens the invite chip made, so Remove Filename Search
    /// takes back exactly those and nothing the user picked.
    private(set) var inviteTokenIds: Set<UUID> = []
    var hasInviteTokens: Bool { tokens.contains { inviteTokenIds.contains($0.id) } }

    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var hasInput: Bool { !tokens.isEmpty || !trimmedText.isEmpty }
    /// The tokens and the text as words — what Recents remembers.
    var displayText: String {
        (tokens.map(\.name) + (trimmedText.isEmpty ? [] : [trimmedText])).joined(separator: " ")
    }

    static let debounce = Duration.milliseconds(150)
    /// The first page of results, drawn before the rest is read (A5).
    static let firstBatch = 300
    static let suggestionLimit = 8

    private let index: SearchIndexQueries
    /// Rebuilt lazily (it never runs while the library scrolls or indexes);
    /// opening search is one of the moments it catches up.
    private let indexer: SearchIndexer?
    private let library: LibraryQueries
    let service: SearchService
    private var updateTask: Task<Void, Never>?
    private var spellingCandidates: [SearchGroup]?

    init(index: SearchIndexQueries, indexer: SearchIndexer? = nil, library: LibraryQueries, service: SearchService) {
        self.index = index
        self.indexer = indexer
        self.library = library
        self.service = service
    }

    // MARK: Input

    /// Picks a suggestion: it becomes a token and the typed text goes, the way
    /// Photos turns a suggestion into a token (FS-01.03c §3).
    func choose(_ suggestion: SearchSuggestion) {
        switch suggestion {
        case .group(let group), .didYouMean(let group):
            tokens.append(SearchToken(group: group))
        case .interpretation(let label, let rules):
            tokens.append(SearchToken(name: label, symbol: "text.magnifyingglass", rules: rules))
        }
        text = ""
    }

    func choose(_ group: SearchGroup) { choose(.group(group)) }

    /// Clears everything, as leaving the tab does.
    func reset() {
        updateTask?.cancel()
        text = ""
        tokens = []
        suggestions = []
        results = []
        resultCount = 0
        hasResults = false
        invite = nil
        modelReading = nil
    }

    // MARK: Invite chip (FS-01.03b §3)

    /// Tapping the invite chip: the words become `Filename contains …`
    /// tokens and leave the text, so what the parser read stays in the
    /// field exactly as it was — rules and groups (`sunset` is a group)
    /// alike — and the grid searches filenames for the words on top of it.
    func acceptInvite() {
        guard let invite else { return }
        let added = invite.words.map { word in
            SearchToken(
                name: String(localized: "Filename contains \(word)", comment: "Search: token made from a word the search did not understand"),
                symbol: "doc.text",
                rules: [SmartAlbumRule(field: .filename, op: .contains, text: word)]
            )
        }
        self.invite = nil
        inviteTokenIds.formUnion(added.map(\.id))
        tokens += added
        text = Self.removing(invite.words, from: text, orLast: true)
    }

    /// The invite chip's x: the words leave the field; the photos stay as
    /// they are, since they already came from the other conditions.
    func dismissInvite() {
        guard let invite else { return }
        self.invite = nil
        text = Self.removing(invite.words, from: text, orLast: true)
    }

    /// Removes the filename tokens the invite made — the way back from an
    /// empty grid to the photos the other conditions find.
    func removeFilenameTokens() {
        tokens.removeAll { inviteTokenIds.contains($0.id) }
        inviteTokenIds = []
    }

    /// The text without the given words, each removed once from the end,
    /// compared without case — the parser hands its leftovers back as typed,
    /// but a word missed would leave the chip gone and the text unchanged.
    /// `orLast`: a word not found (the parser trimmed it) takes the last
    /// word instead — leftovers come from the end of what was typed, and a
    /// word left in the text would keep emptying the grid.
    static func removing(_ words: [String], from text: String, orLast: Bool = false) -> String {
        var remaining = text.split(separator: " ").map(String.init)
        for word in words.reversed() {
            if let index = remaining.lastIndex(where: { $0.compare(word, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
                remaining.remove(at: index)
            } else if orLast, !remaining.isEmpty {
                remaining.removeLast()
            }
        }
        return remaining.joined(separator: " ")
    }

    /// What Recents keeps: the field without the words set aside, so a recent
    /// search runs the search the photos came from.
    var rememberedText: String {
        guard let invite else { return displayText }
        return (tokens.map(\.name) + [Self.removing(invite.words, from: trimmedText)])
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The Search key: keep the results, remember the search, and let a model
    /// read a sentence the parser only half understood (FS-01.03c §4).
    func submit() async {
        guard hasInput else { return }
        service.recentSearches.remember(rememberedText)
        let typed = trimmedText
        guard !typed.isEmpty, service.supportsNaturalLanguage else { return }
        let local = await service.resolveLocally(typed)
        if local.hasRules, local.query.validRules.allSatisfy({ $0.field != .anyText }) { return }
        let resolution = await service.resolve(typed)
        guard let name = resolution.modelName, typed == trimmedText else { return }
        modelReading = (typed, resolution.query)
        modelReader = name
        invite = nil
        scheduleUpdate(immediately: true)
    }

    /// Remembers the current search — when a result is opened, or the search is
    /// taken to Library.
    func remember() {
        guard hasInput else { return }
        service.recentSearches.remember(rememberedText)
    }

    /// Everything the field holds as one rule query: the tokens, then what the
    /// parser (or the model, after Search) read from the text. Words nothing
    /// understood search like free text, each its own `anyText` rule.
    func currentQuery() async -> SmartAlbumQuery {
        if let shown, shown.input == inputKey { return shown.query }
        return await Self.query(tokens: tokens, text: trimmedText, modelReading: modelReading, service: service)
    }

    /// The query the results on screen came from, with the input it was for —
    /// so Open in Library takes exactly what the user is looking at.
    @ObservationIgnored private var shown: (input: String, query: SmartAlbumQuery)?

    private var inputKey: String {
        tokens.map(\.id.uuidString).joined(separator: ",") + "|" + trimmedText
    }

    private static func query(
        tokens: [SearchToken], text: String,
        modelReading: (text: String, query: SmartAlbumQuery)?, service: SearchService
    ) async -> SmartAlbumQuery {
        if let modelReading, !text.isEmpty, modelReading.text == text {
            var query = SmartAlbumQuery(matchMode: .all, rules: tokens.flatMap(\.rules))
            query.rules += modelReading.query.rules
            query.groups += modelReading.query.groups
            return query
        }
        return await service.query(tokens: tokens, text: text)
    }

    // MARK: Empty field

    /// The empty field's rows from the index as it is, then again once a
    /// stale index has caught up — the screen never waits on a rebuild.
    func loadHighlights() async {
        await readHighlights()
        guard let indexer else { return }
        await indexer.refreshed()
        guard !Task.isCancelled else { return }
        spellingCandidates = nil
        await readHighlights()
        if hasInput { scheduleUpdate(immediately: true) }
    }

    private func readHighlights() async {
        let groups = (try? await index.groups(in: [.camera, .lens, .place, .year])) ?? []
        highlights = SearchSuggestionRanker.libraryHighlights(groups)
    }

    // MARK: Updates

    private func scheduleUpdate(immediately: Bool = false) {
        updateTask?.cancel()
        guard hasInput else {
            suggestions = []
            results = []
            resultCount = 0
            hasResults = false
            invite = nil
            return
        }
        let text = trimmedText
        let tokens = tokens
        let modelReading = modelReading
        updateTask = Task { [weak self] in
            if !immediately { try? await Task.sleep(for: Self.debounce) }
            guard !Task.isCancelled else { return }
            await self?.refresh(text: text, tokens: tokens, modelReading: modelReading)
        }
    }

    private func refresh(text: String, tokens: [SearchToken], modelReading: (text: String, query: SmartAlbumQuery)?) async {
        let rows = await suggestionRows(text: text, tokens: tokens)
        guard !Task.isCancelled else { return }
        var query = await Self.query(tokens: tokens, text: text, modelReading: modelReading, service: service)
        if modelReading == nil, !text.isEmpty {
            query = await widened(query, tokens: tokens, text: text, rows: rows)
        }
        guard !Task.isCancelled else { return }
        var (first, count) = await read(query)
        guard !Task.isCancelled else { return }
        // Words nobody understood emptied the grid: set them aside when the
        // other conditions find something, and offer them instead (FS-01.03b
        // §3). Words that do match something — a caption, a filename — keep
        // narrowing, as decided for partial reads on 2026-10-03 (FS-02.07 §7).
        var invite: SearchInvite?
        if count == 0, modelReading == nil, !text.isEmpty {
            let parts = await service.fieldParts(tokens: tokens, text: text)
            // Only words that find nothing on their own are "not understood":
            // `canon sunset` with sunset a keyword on other photos stays 0.
            let alone = parts.leftover.isEmpty ? 0
                : ((try? await library.count(matching: SmartAlbumQuery(matchMode: .all, rules: SearchService.leftoverRules(parts.leftover.joined(separator: " "))))) ?? 0)
            if !parts.leftover.isEmpty, !parts.conditions.isEmpty, alone == 0 {
                let narrowed = await read(parts.conditions)
                if narrowed.count > 0 {
                    (first, count) = narrowed
                    query = parts.conditions
                    invite = SearchInvite(words: parts.leftover)
                }
            }
        }
        guard !Task.isCancelled else { return }
        var shown = rows
        if shown.isEmpty, count == 0, !text.isEmpty, let near = await spellingSuggestion(for: text) {
            shown = [.didYouMean(near)]
        }
        guard !Task.isCancelled else { return }
        self.invite = invite
        suggestions = shown
        self.shown = (tokens.map(\.id.uuidString).joined(separator: ",") + "|" + text, query)
        results = first
        resultCount = count
        hasResults = true
        if count > first.count {
            let all = (try? await library.gridItems(matching: query, sort: .dateTakenNewest)) ?? first
            guard !Task.isCancelled else { return }
            results = all
        }
    }

    /// The first page of photos for a query and how many there are in all.
    private func read(_ query: SmartAlbumQuery) async -> (first: [LibraryGridItem], count: Int) {
        let first = (try? await library.gridItems(matching: query, sort: .dateTakenNewest, limit: Self.firstBatch)) ?? []
        guard !Task.isCancelled else { return (first, first.count) }
        let count = first.count < Self.firstBatch
            ? first.count
            : ((try? await library.count(matching: query)) ?? first.count)
        return (first, count)
    }

    /// Half a word (`iso`, `can`) is free text to the parser and matches
    /// almost nothing as such. Like Photos, the photos shown are those of the
    /// text **or** of any suggestion on screen — so `iso` shows every photo of
    /// the ISO values listed above it (FS-01.03c §4).
    private func widened(_ query: SmartAlbumQuery, tokens: [SearchToken], text: String, rows: [SearchSuggestion]) async -> SmartAlbumQuery {
        let local = await service.resolveLocally(text)
        guard !local.hasRules else { return query }
        let matched = rows.compactMap { row -> SmartAlbumRule? in
            if case .group(let group) = row { return group.rule }
            return nil
        }
        guard !matched.isEmpty else { return query }
        var widened = SmartAlbumQuery(matchMode: .all, rules: tokens.flatMap(\.rules))
        let typed = SmartAlbumRule(field: .anyText, op: .contains, text: local.searchText ?? text)
        widened.groups = [SmartAlbumRuleGroup(matchMode: .any, rules: [typed] + matched)]
        return widened
    }

    private func suggestionRows(text: String, tokens: [SearchToken]) async -> [SearchSuggestion] {
        guard !text.isEmpty else { return [] }
        var groups = (try? await index.groups(matching: text)) ?? []
        let read = await service.interpretationRules(text)
        groups = SearchSuggestionRanker.relevant(groups, read: read)
        let chosen = Set(tokens.flatMap(\.rules).map(Self.ruleKey))
        groups.removeAll { chosen.contains(Self.ruleKey($0.rule)) }
        if !tokens.isEmpty, !groups.isEmpty {
            let scope = SmartAlbumQuery(matchMode: .all, rules: tokens.flatMap(\.rules))
            if let counts = try? await index.counts(of: groups, within: scope) {
                groups = groups.map { group in
                    var scoped = group
                    scoped.count = counts[group.id] ?? 0
                    return scoped
                }
            }
        }
        var rows: [SearchSuggestion] = []
        if Self.showsInterpretation(read, groupKeys: Set(groups.map { Self.ruleKey($0.rule) })) {
            rows.append(.interpretation(text: read.map(\.compactDisplaySummary).joined(separator: " · "), rules: read))
        }
        rows += SearchSuggestionRanker.rank(groups, typed: text, limit: Self.suggestionLimit - rows.count).map(SearchSuggestion.group)
        return rows
    }

    /// A row for what the parser read only when no single value already says
    /// it (FS-01.03c §2): two conditions or more (`85mm night`), or one that no
    /// group is — a comparison, a named period, a partial name.
    static func showsInterpretation(_ rules: [SmartAlbumRule], groupKeys: Set<String>) -> Bool {
        guard let first = rules.first else { return false }
        if rules.count >= 2 { return true }
        if groupKeys.contains(ruleKey(first)) { return false }
        // One exact value is what the matching rows already offer.
        let exact: Set<RuleOperator> = [.isExactly, .equalTo, .hasKeyword, .inMonth, .contains]
        return !exact.contains(first.op)
    }

    private static func ruleKey(_ rule: SmartAlbumRule) -> String {
        "\(rule.field.rawValue)|\(rule.op.rawValue)|\(rule.text)|\(rule.number ?? -1)|\(rule.numberUpper ?? -1)"
    }

    private func spellingSuggestion(for text: String) async -> SearchGroup? {
        if spellingCandidates == nil {
            spellingCandidates = (try? await index.groups(in: SearchSpelling.candidateCategories)) ?? []
        }
        return SearchSpelling.suggestion(for: text, in: spellingCandidates ?? [])
    }
}
