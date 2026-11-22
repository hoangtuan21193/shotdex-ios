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
        #expect(SearchSuggestionsScreen.remainingToIndex(IndexProgress(processed: 766, total: 2_000)) == 1_234)
        #expect(SearchSuggestionsScreen.remainingToIndex(IndexProgress(processed: 2_000, total: 2_000)) == 0)
        #expect(SearchSuggestionsScreen.remainingToIndex(IndexProgress(processed: 0, total: 0)) == nil)
        #expect(SearchSuggestionsScreen.remainingToIndex(nil) == nil)
        #expect(1_234.formatted(.number.locale(Locale(identifier: "en_US"))) == "1,234")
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
