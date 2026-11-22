import Foundation
import GRDB
import os
import Testing
@testable import ShotDex

/// FS-01.03c — what `SearchSession` puts on screen while the user types:
/// the reading row (§2), one update per pause off the main thread (§7, A2),
/// *Did you mean* (§6), and Recents in one background pass (§7, A4).
@MainActor
struct SearchSessionTests {

    /// Every SQL statement the database runs, and whether it ran on the main
    /// thread. `DatabaseQueue` has one connection, so a trace set once sees
    /// every read — and a synchronous read from the main actor runs *on* the
    /// main thread, which is what this is here to catch.
    final class StatementLog: Sendable {
        private let entries = OSAllocatedUnfairLock<[(sql: String, onMain: Bool)]>(initialState: [])

        init(_ database: AppDatabase) {
            database.writer.writeWithoutTransaction { db in
                db.trace { [entries] event in
                    let sql = "\(event)"
                    let onMain = Thread.isMainThread
                    entries.withLock { $0.append((sql, onMain)) }
                }
            }
        }

        var all: [(sql: String, onMain: Bool)] { entries.withLock { $0 } }
        func reset() { entries.withLock { $0.removeAll() } }
    }

    static func session(_ database: AppDatabase) -> SearchSession {
        let library = LibraryQueries(database: database)
        let defaults = UserDefaults(suiteName: "search-session-\(UUID().uuidString)")!
        let service = SearchService(
            filterSuggestions: FilterSuggestionCache(libraryQueries: library),
            recentSearches: RecentSearchStore(defaults: defaults)
        )
        return SearchSession(index: SearchIndexQueries(database: database), library: library, service: service)
    }

    /// Waits until the session has drawn results for what is in the field.
    static func settle(_ session: SearchSession) async {
        for _ in 0..<250 where !session.hasResults {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    static func photo(_ id: String, aperture: Double, camera: String = "EOS R6", brand: String = "Canon") -> PhotoMetadata {
        var row = SearchIndexTests.photo(id, camera: camera, brand: brand)
        row.aperture = aperture
        return row
    }

    // MARK: AC-6

    /// `f > 1.2` is a comparison no single value is: the reading row comes
    /// first; choosing it makes a token, clears the text, and the grid holds
    /// exactly the photos with an f-number above 1.2.
    @Test func interpretationRowFirst() async throws {
        let database = try SearchIndexTests.library([
            Self.photo("a", aperture: 1.2),
            Self.photo("b", aperture: 1.8),
            Self.photo("c", aperture: 2.8),
            Self.photo("d", aperture: 1.2),
        ])
        let session = Self.session(database)
        session.text = "f > 1.2"
        await Self.settle(session)

        guard case .interpretation(let label, let rules)? = session.suggestions.first else {
            Issue.record("first row is \(String(describing: session.suggestions.first))")
            return
        }
        #expect(rules.map(\.field) == [.aperture])
        #expect(!label.isEmpty)
        #expect(Set(session.results.map(\.assetId)) == ["b", "c"])

        session.choose(session.suggestions[0])
        #expect(session.text.isEmpty)
        #expect(session.tokens.count == 1)
        #expect(session.tokens.first?.rules == rules)
        #expect(session.tokens.first?.symbol == "text.magnifyingglass")
        try? await Task.sleep(for: .milliseconds(10))
        // The token alone runs the same query: the grid is the same two photos.
        for _ in 0..<250 where Set(session.results.map(\.assetId)) != ["b", "c"] || !session.hasResults {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(Set(session.results.map(\.assetId)) == ["b", "c"])
        #expect(session.resultCount == 2)
    }

    // MARK: AC-11

    /// `canon` typed a key at a time, faster than the 0.15 s pause: the grid
    /// is read once, for the last text, and no statement — suggestions,
    /// counts, the vocabulary, the grid — runs on the main thread.
    @Test func typingFastUpdatesOnceOffMain() async throws {
        let database = try SearchIndexTests.library([
            Self.photo("a", aperture: 2.8),
            Self.photo("b", aperture: 2.8),
            Self.photo("x", aperture: 2.8, camera: "X-T5", brand: "Fujifilm"),
        ], places: ["x": "Cannes"])
        let log = StatementLog(database)
        let session = Self.session(database)

        for prefix in ["c", "ca", "can", "cano", "canon"] {
            session.text = prefix
            try? await Task.sleep(for: .milliseconds(40))
        }
        await Self.settle(session)
        try? await Task.sleep(for: .milliseconds(300))

        let gridReads = log.all.filter { $0.sql.contains("LIMIT \(SearchSession.firstBatch)") }
        #expect(gridReads.count == 1, "\(gridReads.map(\.sql))")
        #expect(Set(session.results.map(\.assetId)) == ["a", "b"])
        let onMain = log.all.filter(\.onMain).map(\.sql)
        #expect(onMain.isEmpty, "\(onMain)")
        #expect(!log.all.isEmpty)
    }

    // MARK: AC-20

    /// The empty field's indexing line counts what the indexer still has to
    /// read, and goes once it is done or when nothing is known yet.
    @Test func indexingLineCountsWhatIsLeft() {
        #expect(IndexProgress.remaining(IndexProgress(processed: 766, total: 2_000)) == 1_234)
        #expect(IndexProgress.remaining(IndexProgress(processed: 2_000, total: 2_000)) == 0)
        #expect(IndexProgress.remaining(IndexProgress(processed: 0, total: 0)) == nil)
        #expect(IndexProgress.remaining(nil) == nil)
        #expect(1_234.formatted(.number.locale(Locale(identifier: "en_US"))) == "1,234")
        #expect(IndexProgress.readingLine(1) == "Reading 1 photo — results may be incomplete.")
    }

    // MARK: AC-16

    /// `fujiflim`: no suggestion, no photo, one *Did you mean “Fujifilm”?*
    /// row carrying the brand's count.
    @Test func didYouMeanRowWhenNothingMatches() async throws {
        let rows = (0..<3).map { Self.photo("f\($0)", aperture: 2, camera: "X-T5", brand: "Fujifilm") }
            + [Self.photo("c", aperture: 2)]
        let database = try SearchIndexTests.library(rows)
        let session = Self.session(database)
        session.text = "fujiflim"
        await Self.settle(session)

        #expect(session.resultCount == 0)
        #expect(session.results.isEmpty)
        guard session.suggestions.count == 1, case .didYouMean(let group) = session.suggestions[0] else {
            Issue.record("rows: \(session.suggestions)")
            return
        }
        #expect(group.name == "Fujifilm")
        #expect(group.count == 3)
    }

    // MARK: FS-01.03b AC-12/13 — invite chip

    static func exposure(_ id: String, iso: Int, focal: Double, filename: String? = nil) -> PhotoMetadata {
        var row = SearchIndexTests.photo(id, focal: focal)
        row.iso = iso
        row.originalFilename = filename
        return row
    }

    /// `ISO 200 24mm sunsett`: the word nobody understood would leave no
    /// photo, so it is set aside — the grid holds the ISO 200 · 24mm photos
    /// and the invite offers `sunsett`. Taking it up makes a filename token
    /// and the grid empties; there is no such filename.
    @Test func leftoverThatFindsNothingBecomesInvite() async throws {
        let database = try SearchIndexTests.library([
            Self.exposure("a", iso: 200, focal: 24),
            Self.exposure("b", iso: 200, focal: 24),
            Self.exposure("c", iso: 400, focal: 24),
        ])
        let session = Self.session(database)
        session.text = "ISO 200 24mm sunsett"
        await Self.settle(session)

        #expect(Set(session.results.map(\.assetId)) == ["a", "b"])
        #expect(session.resultCount == 2)
        #expect(session.invite?.words == ["sunsett"])
        // Open in Library takes what is on screen: the invite does not narrow,
        // and Recents keeps the search the photos came from.
        let query = await session.currentQuery()
        #expect(!query.rules.contains { $0.field == .anyText })
        #expect(session.rememberedText == "ISO 200 24mm")

        session.acceptInvite()
        // What the parser read stays as text; the word becomes a token.
        #expect(session.text == "ISO 200 24mm")
        #expect(session.invite == nil)
        #expect(session.tokens.count == 1)
        let filename = session.tokens.last?.rules.first
        #expect(filename?.field == .filename && filename?.op == .contains && filename?.text == "sunsett")
        #expect(session.tokens.last?.name == "Filename contains sunsett")
        for _ in 0..<250 where session.resultCount != 0 || !session.hasResults {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(session.resultCount == 0)
        #expect(session.invite == nil)

        // Remove Filename Search under No Results: back to the two photos.
        session.removeFilenameTokens()
        #expect(session.tokens.isEmpty)
        for _ in 0..<250 where session.resultCount != 2 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(Set(session.results.map(\.assetId)) == ["a", "b"])
    }

    /// The x removes the set-aside word whatever its case, once, from the end.
    @Test func removingWordsIgnoresCase() {
        #expect(SearchSession.removing(["Sunsett"], from: "ISO 200 sunsett") == "ISO 200")
        #expect(SearchSession.removing(["beach"], from: "beach ISO 200 beach") == "beach ISO 200")
        #expect(SearchSession.removing(["x"], from: "ISO 200") == "ISO 200")
    }

    /// The invite's x drops the word from the field; the grid stays the same
    /// two photos and no invite is left.
    @Test func dismissingInviteKeepsTheGrid() async throws {
        let database = try SearchIndexTests.library([
            Self.exposure("a", iso: 200, focal: 24),
            Self.exposure("b", iso: 400, focal: 24),
        ])
        let session = Self.session(database)
        session.text = "ISO 200 sunsett"
        await Self.settle(session)
        #expect(session.invite?.words == ["sunsett"])

        session.dismissInvite()
        #expect(session.text == "ISO 200")
        try? await Task.sleep(for: .milliseconds(250))
        await Self.settle(session)
        #expect(session.results.map(\.assetId) == ["a"])
        #expect(session.invite == nil)
    }

    /// A leftover word that does match something keeps narrowing, as decided
    /// for partial reads (FS-02.07 §7): no invite, the grid is the match.
    @Test func leftoverThatMatchesKeepsNarrowing() async throws {
        let database = try SearchIndexTests.library([
            Self.exposure("a", iso: 200, focal: 24, filename: "beach_01.jpg"),
            Self.exposure("b", iso: 200, focal: 24, filename: "city_02.jpg"),
        ])
        let session = Self.session(database)
        session.text = "ISO 200 beach"
        await Self.settle(session)
        #expect(session.results.map(\.assetId) == ["a"])
        #expect(session.invite == nil)
    }

    /// A word that finds photos on its own is understood, just not with the
    /// other conditions: no invite, the grid stays empty.
    @Test func leftoverThatMatchesElsewhereIsNoInvite() async throws {
        let database = try SearchIndexTests.library([
            Self.exposure("a", iso: 200, focal: 24),
            Self.exposure("b", iso: 400, focal: 24, filename: "beach_01.jpg"),
        ])
        let session = Self.session(database)
        session.text = "ISO 200 beach"
        await Self.settle(session)
        #expect(session.resultCount == 0)
        #expect(session.invite == nil)
        #expect(!session.hasInviteTokens)
    }

    /// Nothing read at all and no token: free text as before, no invite.
    @Test func noConditionNoInvite() async throws {
        let database = try SearchIndexTests.library([Self.exposure("a", iso: 200, focal: 24)])
        let session = Self.session(database)
        session.text = "sunsett"
        await Self.settle(session)
        #expect(session.resultCount == 0)
        #expect(session.invite == nil)
    }

    // MARK: f > 1.2 and the lens 24.0-120.0 mm F4.0

    /// `f > 1.2` is an aperture comparison: the lens whose name has an `F`,
    /// a `1…` and a `2…` in it is not offered beside it.
    @Test func apertureComparisonOffersNoLens() async throws {
        var zoom = Self.photo("z", aperture: 4.0)
        zoom.lensModel = "24.0-120.0 mm F4.0"
        zoom.normalizedLensModel = "24.0-120.0 mm F4.0"
        let database = try SearchIndexTests.library([zoom, Self.photo("b", aperture: 1.8)])
        let session = Self.session(database)
        session.text = "f > 1.2"
        await Self.settle(session)

        let groups = session.suggestions.compactMap { row -> SearchGroup? in
            if case .group(let group) = row { return group }
            return nil
        }
        #expect(!groups.contains { $0.category == .lens }, "\(groups.map(\.name))")
        #expect(Set(session.results.map(\.assetId)) == ["z", "b"])
    }

    // MARK: VoiceOver count

    /// A suggestion row says `1 photo`, not `1 photos` (String Catalog plural).
    @Test func suggestionRowCountIsPlural() {
        #expect(SearchSuggestionRow.accessibilityText(name: "Fujifilm", kind: "Camera Brand", count: 1) == "Fujifilm, Camera Brand, 1 photo")
        #expect(SearchSuggestionRow.accessibilityText(name: "Canon", kind: "Camera Brand", count: 3) == "Canon, Camera Brand, 3 photos")
        #expect(SearchSuggestionRow.accessibilityText(name: "f > 1.2", kind: "Search for these conditions", count: nil) == "f > 1.2")
    }
}

/// FS-01.03c §7 (A4): the Recents strip resolves every stored query in one
/// pass on the reader pool.
@MainActor
struct SearchRecentsModelTests {

    // MARK: AC-18

    /// Eight recents, two of which no longer find anything: one reload fills
    /// the six that do, newest first, with each one's newest photo, and no
    /// statement runs on the main thread.
    @Test func eightRecentsInOnePassOffMain() async throws {
        let database = try SearchIndexTests.library([
            SearchIndexTests.photo("old", created: SearchIndexTests.noon(2022, 1, 1)),
            SearchIndexTests.photo("new", lens: "RF 85mm F1.2 L USM", focal: 85, created: SearchIndexTests.noon(2024, 6, 10)),
            SearchIndexTests.photo("fuji", camera: "X-T5", brand: "Fujifilm", created: SearchIndexTests.noon(2023, 3, 3)),
        ])
        let log = SearchSessionTests.StatementLog(database)
        let library = LibraryQueries(database: database)
        let store = RecentSearchStore(defaults: UserDefaults(suiteName: "recents-\(UUID().uuidString)")!)
        // Stored oldest first; the store keeps the newest at the top.
        let queries = ["canon", "85mm", "fujifilm", "nothing-here", "2022", "2024", "zzzz", "X-T5"]
        for query in queries { store.remember(query) }
        #expect(store.queries.count == 8)
        let service = SearchService(
            filterSuggestions: FilterSuggestionCache(libraryQueries: library),
            recentSearches: store
        )
        let model = SearchRecentsModel(store: store, service: service, libraryQueries: library)
        log.reset()
        model.reload()
        for _ in 0..<250 where model.isEmpty {
            try? await Task.sleep(for: .milliseconds(20))
        }

        let expected = store.queries.filter { $0 != "nothing-here" && $0 != "zzzz" }
        #expect(model.cards.map(\.query) == expected)
        let byQuery = Dictionary(uniqueKeysWithValues: model.cards.map { ($0.query, $0.assetId) })
        #expect(byQuery["canon"] == "new")
        #expect(byQuery["85mm"] == "new")
        #expect(byQuery["2022"] == "old")
        #expect(byQuery["X-T5"] == "fuji")
        let onMain = log.all.filter(\.onMain).map(\.sql)
        #expect(onMain.isEmpty, "\(onMain)")
    }
}

/// Row 9c (FS-01.03b §3, FS-01.03c §2): the invite rule shared by the Search
/// screen, the Library condition bar and the Mac, Recents on a fast Search
/// key, and values for words the parser left unread.
@MainActor
struct SearchInviteTests {
    static func groups(_ session: SearchSession) -> [SearchGroup] {
        session.suggestions.compactMap { row -> SearchGroup? in
            if case .group(let group) = row { return group }
            return nil
        }
    }

    static func offersBrand(_ session: SearchSession) -> Bool {
        groups(session).contains { $0.category == .cameraBrand }
    }

    /// The Search key pressed inside the typing pause, before the update set
    /// `sunsett` aside: Recents still keep only the search the photos came
    /// from (FS-01.03b §3).
    @Test func fastSearchKeyRemembersWithoutSetAsideWords() async throws {
        let database = try SearchIndexTests.library([
            SearchSessionTests.exposure("a", iso: 200, focal: 24),
            SearchSessionTests.exposure("b", iso: 400, focal: 24),
        ])
        let session = SearchSessionTests.session(database)
        session.text = "ISO 200 sunsett"
        #expect(session.invite == nil)
        await session.submit()
        #expect(session.service.recentSearches.queries.first == "ISO 200")
        #expect(session.invite?.words == ["sunsett"])
    }

    /// `iso > 3200 cano`, Canon half typed after a comparison: the parser
    /// reads the ISO and takes `cano` for part of a camera name, and Canon is
    /// still offered — only values of the compared field used to stay, and no
    /// value matches all the words (FS-01.03c §2). Same for a word left unread
    /// (`iso > 3200 zzcanon` reads nothing for it) via `nameParts`.
    @Test func unreadWordAfterComparisonStillSuggested() async throws {
        let database = try SearchIndexTests.library([
            SearchSessionTests.exposure("a", iso: 6400, focal: 35),
            SearchSessionTests.exposure("b", iso: 800, focal: 35),
        ])
        let session = SearchSessionTests.session(database)
        session.text = "iso > 3200 cano"
        await SearchSessionTests.settle(session)

        #expect(Self.groups(session).contains { $0.category == .cameraBrand && $0.name == "Canon" }, "\(Self.groups(session).map(\.name))")
        if case .interpretation = session.suggestions.first {} else {
            Issue.record("the reading row comes first: \(session.suggestions.map(\.id))")
        }
        // The whole word, read as the brand: Canon still offered.
        session.text = "iso > 3200 canon"
        for _ in 0..<250 where !Self.offersBrand(session) {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(Self.offersBrand(session))
        // A comparison alone still offers no unrelated value.
        session.text = "f > 1.2"
        for _ in 0..<250 where Self.offersBrand(session) {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(!Self.offersBrand(session))
    }

    /// The Library condition bar (FS-01.03b §3): a search handed to the grid
    /// — Siri, a Shortcut, the Mac's Return — whose leftover word would leave
    /// no photo runs the other conditions and carries the invite; tapping it
    /// adds `Filename contains …`, and any other change drops the chip.
    @Test func libraryBarCarriesTheInvite() async throws {
        let database = try SearchIndexTests.library([
            SearchSessionTests.exposure("a", iso: 200, focal: 24),
            SearchSessionTests.exposure("b", iso: 400, focal: 24),
        ])
        let dependencies = AppDependencies(database: database, photoLibrary: PhotoLibraryService())
        let model = LibraryModel(dependencies: dependencies)
        let service = SearchSessionTests.session(database).service
        model.applySearch("ISO 200 sunsett", using: service)
        for _ in 0..<250 where model.searchInvite == nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.searchInvite?.words == ["sunsett"])
        let conditions = try #require(model.advancedQuery)
        #expect(!conditions.rules.contains { (rule: SmartAlbumRule) in rule.field == .anyText })
        #expect(conditions.rules.contains { (rule: SmartAlbumRule) in rule.field == .iso })
        // Remembered as typed at once, then as the search the photos came from.
        #expect(service.recentSearches.queries == ["ISO 200"])

        model.acceptSearchInvite()
        #expect(model.searchInvite == nil)
        let accepted = try #require(model.advancedQuery)
        let filename = SmartAlbumRule(field: .filename, op: .contains, text: "sunsett")
        #expect(accepted.rules.contains { (rule: SmartAlbumRule) in rule.field == filename.field && rule.op == filename.op && rule.text == filename.text })
        #expect(accepted.matchMode == .all)
        // Remove Filename Search under the empty grid takes back only those.
        #expect(model.hasInviteFilenameRules)
        model.removeInviteFilenameRules()
        #expect(!model.hasInviteFilenameRules)
        let back: [SmartAlbumRule] = model.advancedQuery?.rules ?? []
        #expect(!back.contains { (rule: SmartAlbumRule) in rule.field == .filename })
        #expect(back.contains { (rule: SmartAlbumRule) in rule.field == .iso })

        // Another set-aside word: its x drops the chip, the conditions stay.
        model.applySearch("ISO 200 nothinghere", using: service)
        for _ in 0..<250 where model.searchInvite == nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.searchInvite?.words == ["nothinghere"])
        // A new search to the same conditions drops the old chip at once.
        model.applySearch("ISO 200", using: service)
        #expect(model.searchInvite == nil)
        model.applySearch("ISO 200 nothinghere", using: service)
        for _ in 0..<250 where model.searchInvite == nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        model.dismissSearchInvite()
        #expect(model.searchInvite == nil)
        let rules: [SmartAlbumRule] = model.advancedQuery?.rules ?? []
        #expect(rules.contains { (rule: SmartAlbumRule) in rule.field == .iso })

        // Open in Library hands the invite over with the query it left.
        model.applySearchQuery(conditions, remembering: "ISO 200", invite: SearchInvite(words: ["sunsett"]), using: service)
        #expect(model.searchInvite?.words == ["sunsett"])
        model.advancedQuery = nil
        #expect(model.searchInvite == nil)
    }

    /// The shared rule the three surfaces use: nil when the leftover matches
    /// photos elsewhere, when nothing else was read, or when the other
    /// conditions find nothing either.
    @Test func namePartsOfAReading() {
        let iso = SmartAlbumRule(field: .iso, op: .greaterThan, number: 3200)
        let camera = SmartAlbumRule(field: .cameraBody, op: .contains, text: "cano")
        #expect(SearchService.nameParts(of: ([iso, camera], []), typed: "iso > 3200 cano") == ["cano"])
        #expect(SearchService.nameParts(of: ([iso], ["canon"]), typed: "iso > 3200 canon") == ["canon"])
        // Nothing compared and nothing unread: the whole text is the match.
        #expect(SearchService.nameParts(of: ([camera], []), typed: "cano").isEmpty)
        #expect(SearchService.nameParts(of: ([iso], []), typed: "iso > 3200").isEmpty)
        #expect(SearchService.nameParts(of: ([], ["sunsett"]), typed: "sunsett").isEmpty)
    }

    @Test func setAsideRule() async throws {
        let database = try SearchIndexTests.library([
            SearchSessionTests.exposure("a", iso: 200, focal: 24),
            SearchSessionTests.exposure("b", iso: 400, focal: 24, filename: "beach_01.jpg"),
        ])
        let service = SearchSessionTests.session(database).service
        let library = LibraryQueries(database: database)
        let aside = await service.setAside(tokens: [], text: "ISO 200 sunsett", in: library)
        #expect(aside?.invite.words == ["sunsett"])
        #expect(await service.setAside(tokens: [], text: "ISO 200 beach", in: library) == nil)
        #expect(await service.setAside(tokens: [], text: "sunsett", in: library) == nil)
        #expect(await service.setAside(tokens: [], text: "ISO 12800 sunsett", in: library) == nil)
        #expect(SearchInvite(words: ["sunsett"]).filenameTokens.first?.name == "Filename contains sunsett")
    }
}
