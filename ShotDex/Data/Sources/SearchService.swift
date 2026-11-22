import Foundation

/// Turns what the user typed into something the grid can run.
///
/// One door, so the two search surfaces (`SearchTab` on iOS 26, `SearchSheet`
/// before it) cannot drift apart, and so the order of attempts lives in one place:
///
/// 1. **The parser**, always. It is instant and exact, and it covers the
///    shorthands people actually type — `85mm`, `f > 1.2`, `iso trên 3200`,
///    `fukuoka`. If it understood the whole query there is nothing to gain from
///    asking a model.
/// 2. **The model**, only when the parser came back with nothing or left words
///    over, and only on a device that has one. It handles sentences.
/// 3. **Free text**, if neither produced a rule — the behaviour the app has always
///    had, so nothing that used to work stops working.
@MainActor
@Observable
final class SearchService {
    /// The interpretation of a query, ready to apply.
    struct Resolution: Equatable, Sendable {
        /// Conditions to install as the grid's advanced query. Empty means none.
        var query = SmartAlbumQuery.empty
        /// Text to search the old way, when there is no rule for it.
        var searchText: String?
        /// The model that produced this, for "Read by …"; nil when the
        /// parser answered alone.
        var modelName: String?
        var usedModel: Bool { modelName != nil }

        var hasRules: Bool { !query.isEmpty }
    }

    private let filterSuggestions: FilterSuggestionCache

    /// The queries the user ran before. Lives here because this is the one place
    /// every surface goes through to run a search, so nothing can search without
    /// being remembered, and both surfaces read one list.
    let recentSearches: RecentSearchStore

    /// The model the AI Search row names (FS-08.07 §5), asked fresh each
    /// time so a change in Settings applies to the next search. nil: Off,
    /// or nothing on the device or at home can do it.
    private let model: @MainActor () -> (any SearchModel)?

    /// Whether a sentence can be read now.
    var supportsNaturalLanguage: Bool { model() != nil }

    init(
        filterSuggestions: FilterSuggestionCache,
        recentSearches: RecentSearchStore,
        model: @escaping @MainActor () -> (any SearchModel)? = { nil }
    ) {
        self.filterSuggestions = filterSuggestions
        self.recentSearches = recentSearches
        self.model = model
    }

    /// Loads the model in the background when the search screen opens, so the first
    /// query does not pay for it.
    func prepare() {
        guard let model = model() else { return }
        Task {
            let vocabulary = await filterSuggestions.load()
            await model.prewarm(vocabulary: vocabulary)
        }
    }

    /// The model's rules, or nil once its time is up — the parser's answer
    /// then stands and nothing says a model was tried (§5).
    static func ask(_ model: any SearchModel, _ query: String, vocabulary: FilterSuggestionCatalog) async -> [SmartAlbumRule]? {
        await withTaskGroup(of: [SmartAlbumRule]?.self) { group in
            group.addTask { await model.translate(query, vocabulary: vocabulary) }
            group.addTask {
                try? await Task.sleep(for: model.timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// How the parser reads a query, as chip-sized fragments, for the suggestion
    /// popup over the search field.
    ///
    /// Parser only — never the model. This runs on every keystroke, so it has to be
    /// instant and free; the model runs once, when the query is applied.
    func preview(_ rawQuery: String, now: Date = Date()) async -> [String] {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 1 else { return [] }
        let vocabulary = await filterSuggestions.load()
        return SearchIntentParser.parse(trimmed, vocabulary: vocabulary, now: now)
            .query.validRules
            .map(\.compactDisplaySummary)
    }

    /// The rules the parser reads in a query, for the suggestion list's
    /// interpretation row (FS-01.03c §2). Parser only, like `preview`.
    func interpretationRules(_ rawQuery: String, now: Date = Date()) async -> [SmartAlbumRule] {
        await reading(rawQuery, now: now).rules
    }

    /// Resolves a query with the parser alone.
    ///
    /// For callers that must not pay for the model: the recents strip resolves
    /// three queries every time the search screen opens, and a 2-second model call
    /// each would be paid before anything is on screen.
    func resolveLocally(_ rawQuery: String, now: Date = Date()) async -> Resolution {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Resolution() }
        let vocabulary = await filterSuggestions.load()
        let parsed = SearchIntentParser.parse(trimmed, vocabulary: vocabulary, now: now)
        guard parsed.isConfident else { return Resolution(searchText: trimmed) }
        var query = parsed.query
        query.rules.append(contentsOf: Self.leftoverRules(parsed.leftoverText))
        return Resolution(query: query, searchText: nil)
    }

    /// The tokens in the field and what the parser reads in the rest, as one
    /// rule query (FS-01.03c §3) — parser only, so it can run on every
    /// keystroke. Words nothing understood search like free text, each its own
    /// `anyText` rule.
    func query(tokens: [SearchToken], text rawText: String) async -> SmartAlbumQuery {
        var query = SmartAlbumQuery(matchMode: .all, rules: tokens.flatMap(\.rules))
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return query }
        let resolution = await resolveLocally(text)
        if resolution.hasRules {
            query.rules += resolution.query.rules
            query.groups += resolution.query.groups
        } else if let searchText = resolution.searchText {
            query.rules += Self.leftoverRules(searchText)
        }
        return query
    }

    /// The field split in two (FS-01.03b §3): the conditions — the tokens and
    /// what the parser read — and the words nothing understood. `query(tokens:text:)`
    /// is the two joined, the leftover as `anyText` rules. A text the parser
    /// could not read at all is all leftover.
    func fieldParts(tokens: [SearchToken], text rawText: String) async -> (conditions: SmartAlbumQuery, leftover: [String]) {
        var conditions = SmartAlbumQuery(matchMode: .all, rules: tokens.flatMap(\.rules))
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return (conditions, []) }
        let vocabulary = await filterSuggestions.load()
        let parsed = SearchIntentParser.parse(text, vocabulary: vocabulary, now: Date())
        guard parsed.isConfident else {
            return (conditions, text.split(separator: " ").map(String.init))
        }
        conditions.rules += parsed.query.rules
        conditions.groups += parsed.query.groups
        return (conditions, parsed.leftoverText?.split(separator: " ").map(String.init) ?? [])
    }

    /// The invite rule (FS-01.03b §3), for a field whose search found no
    /// photo: when the words nothing understood find nothing on their own and
    /// the other conditions do find photos, those conditions are what the grid
    /// shows and the words become the invite. Nil when the rule does not
    /// apply — no leftover, no other condition, a leftover that matches
    /// photos elsewhere (`canon sunset`), or conditions that find nothing
    /// either. Shared by the Search screen, the Library condition bar and the
    /// Mac search field, so the three cannot disagree on when the chip shows.
    func setAside(tokens: [SearchToken], text: String, in library: LibraryQueries) async -> (conditions: SmartAlbumQuery, invite: SearchInvite)? {
        let parts = await fieldParts(tokens: tokens, text: text)
        guard !parts.leftover.isEmpty, !parts.conditions.isEmpty else { return nil }
        let alone = SmartAlbumQuery(matchMode: .all, rules: Self.leftoverRules(parts.leftover.joined(separator: " ")))
        guard (try? await library.count(matching: alone)) == 0 else { return nil }
        guard let found = try? await library.count(matching: parts.conditions), found > 0 else { return nil }
        return (parts.conditions, SearchInvite(words: parts.leftover))
    }

    /// The library values to offer under the field (FS-01.03c §2), and what
    /// the parser read. Values matching every typed word, narrowed after a
    /// comparison to the compared fields (`f > 1.2` offers no lens) — plus,
    /// once the text holds a comparison or words the parser left unread, the
    /// values matching each name part on its own: `iso > 3200 cano` (a partial
    /// camera name) or `iso > 3200 canon` still offers Canon, which no value
    /// matching all the words ever would.
    func suggestionGroups(for rawText: String, in index: SearchIndexQueries) async -> (groups: [SearchGroup], read: [SmartAlbumRule]) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return ([], []) }
        let reading = await reading(text)
        var groups = SearchSuggestionRanker.relevant((try? await index.groups(matching: text)) ?? [], read: reading.rules)
        for part in Self.nameParts(of: reading, typed: text) {
            let known = Set(groups.map(\.id))
            groups += ((try? await index.groups(matching: part)) ?? []).filter { !known.contains($0.id) }
        }
        return (groups, reading.rules)
    }

    /// The parts of a reading that name something — a camera, a place, the
    /// words left unread — each searched for values by itself. Only when the
    /// text mixes them with a comparison or with unread words; otherwise the
    /// whole text already matches the values it names.
    static func nameParts(of reading: (rules: [SmartAlbumRule], leftover: [String]), typed text: String) -> [String] {
        let comparisons = SearchSuggestionRanker.comparisonOperators
        let compares = reading.rules.contains { comparisons.contains($0.op) }
        let unread = reading.leftover.joined(separator: " ")
        guard !reading.rules.isEmpty, compares || !unread.isEmpty else { return [] }
        let named = reading.rules.filter { !comparisons.contains($0.op) }.map(\.text)
        var seen: Set<String> = [SearchFolding.fold(text)]
        return (named + [unread]).filter { part in
            let folded = SearchFolding.fold(part).trimmingCharacters(in: .whitespaces)
            return !folded.isEmpty && seen.insert(folded).inserted
        }
    }

    /// What the parser reads in a text and the words it leaves unread.
    func reading(_ rawQuery: String, now: Date = Date()) async -> (rules: [SmartAlbumRule], leftover: [String]) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 1 else { return ([], []) }
        let vocabulary = await filterSuggestions.load()
        let parsed = SearchIntentParser.parse(trimmed, vocabulary: vocabulary, now: now)
        return (parsed.query.validRules, parsed.leftoverText?.split(separator: " ").map(String.init) ?? [])
    }

    /// The words a partly understood search left over, one `anyText` rule
    /// each: they match what plain text search matches — camera, lens,
    /// filename, caption, keyword — not the filename alone (FS-02.07 §7,
    /// decided 2026-10-03), and each stays a chip the user can delete.
    static func leftoverRules(_ leftover: String?) -> [SmartAlbumRule] {
        guard let leftover else { return [] }
        return leftover.split(separator: " ").map {
            SmartAlbumRule(field: .anyText, op: .contains, text: String($0))
        }
    }

    /// Resolves a query. Never throws and never returns nothing: the worst case is
    /// the free-text path.
    func resolve(_ rawQuery: String, now: Date = Date()) async -> Resolution {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Resolution() }

        let vocabulary = await filterSuggestions.load()
        let parsed = SearchIntentParser.parse(trimmed, vocabulary: vocabulary, now: now)

        // Fully understood: apply it and stop. Asking a model to re-read "85mm"
        // would only add latency and a chance of a worse answer.
        if parsed.isConfident, parsed.leftoverText == nil {
            return Resolution(query: parsed.query, searchText: nil)
        }

        if let model = model(),
           let rules = await Self.ask(model, trimmed, vocabulary: vocabulary),
           !rules.isEmpty {
            return Resolution(
                query: SmartAlbumQuery(matchMode: .all, rules: rules),
                searchText: nil,
                modelName: model.name
            )
        }

        // A partial parse still beats plain text: "fukuoka wedding" keeps the
        // place condition and looks for the rest wherever free text looks —
        // camera, lens, filename, caption, keyword.
        //
        // The leftover becomes a rule rather than staying free text because the
        // grid takes one or the other — `LibraryModel.criteria` and
        // `advancedQuery` clear each other — and a chip the user can see and
        // delete beats a word that silently narrowed the results or was
        // silently dropped.
        if parsed.isConfident {
            var query = parsed.query
            query.rules.append(contentsOf: Self.leftoverRules(parsed.leftoverText))
            return Resolution(query: query, searchText: nil)
        }
        return Resolution(searchText: trimmed)
    }

}
