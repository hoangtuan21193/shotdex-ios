import Foundation
import GRDB
import Testing
@testable import ShotDex

/// FS-06.08 §3c — the smart album work done to match Photos: date units and
/// *is not in the last* (AC-33, AC-34), the *Photo is …* condition (AC-35),
/// the editor's row edits (AC-21, AC-23) and the one-condition match row (AC-20).
@MainActor
struct SmartAlbumPhotosParityTests {

    // MARK: Dates (AC-33, AC-34)

    @Test func lastAndNotLastWithCalendarUnits() async throws {
        let database = try AppDatabase.makeEmpty()
        let now = Date()
        func daysAgo(_ days: Int) -> Int { Int(now.addingTimeInterval(-Double(days) * 86_400).timeIntervalSince1970) }
        var undated = PhotoMarksStoreTests.record("undated")
        undated.creationDate = nil
        try MetadataStore(database: database).saveBatch([
            PhotoMarksStoreTests.record("d10", created: daysAgo(10)),
            PhotoMarksStoreTests.record("d40", created: daysAgo(40)),
            PhotoMarksStoreTests.record("d400", created: daysAgo(400)),
            undated,
        ], cursorAssetId: nil)
        let queries = LibraryQueries(database: database)
        func ids(_ op: RuleOperator, _ count: Double, _ unit: DateUnit?) async throws -> Set<String> {
            let query = SmartAlbumQuery(rules: [SmartAlbumRule(field: .dateTaken, op: op, number: count, unit: unit)])
            return Set(try await queries.gridItems(matching: query, sort: .dateTakenNewest).map(\.assetId))
        }
        #expect(try await ids(.inLastDays, 1, .months) == ["d10"])
        #expect(try await ids(.inLastDays, 1, .years) == ["d10", "d40"])
        #expect(try await ids(.notInLast, 1, .years) == ["d400"])
        #expect(try await ids(.inLastDays, 2, .weeks) == ["d10"])
        // No unit is days — what albums saved before units meant.
        #expect(try await ids(.inLastDays, 30, nil) == ["d10"])
        // Undated photos are in neither answer.
        #expect(try await ids(.notInLast, 1, .days) == ["d10", "d40", "d400"])
    }

    @Test func oldInLastDaysJSONReadsAsDaysAndRoundTrips() throws {
        let json = #"{"matchMode":"all","rules":[{"id":"\#(UUID().uuidString)","field":"dateTaken","op":"inLastDays","text":"","number":30,"boolValue":true,"focalMode":"actual"}]}"#
        let query = try JSONDecoder().decode(SmartAlbumQuery.self, from: Data(json.utf8))
        #expect(query.rules.count == 1)
        #expect(query.rules[0].op == .inLastDays)
        #expect(query.rules[0].unit == nil)
        #expect(query.rules[0].isValid)
        let again = try JSONDecoder().decode(SmartAlbumQuery.self, from: JSONEncoder().encode(query))
        #expect(again == query)

        var weeks = query
        weeks.rules[0].unit = .weeks
        weeks.rules[0].op = .notInLast
        #expect(try JSONDecoder().decode(SmartAlbumQuery.self, from: JSONEncoder().encode(weeks)) == weeks)
    }

    @Test func monthsBackIsTheSameDayNotThirtyDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 31, hour: 12)))
        let cutoff = DateUnit.months.cutoff(count: 1, from: now, calendar: calendar)
        #expect(calendar.dateComponents([.month, .day], from: cutoff) == DateComponents(month: 2, day: 28))
    }

    // MARK: Photo is … (AC-35)

    /// Every value: *is* matches the row that has it, *is not* the row that
    /// does not, and a row whose fact was never read matches neither.
    @Test func everyPhotoKindSplitsHasFromHasNot() async throws {
        for kind in PhotoKind.allCases {
            let database = try AppDatabase.makeEmpty()
            var has = PhotoMarksStoreTests.record("has")
            var hasNot = PhotoMarksStoreTests.record("not")
            Self.give(kind, to: &has)
            hasNot.mediaSubtypes = 0
            hasNot.isPanorama = false
            hasNot.hasAdjustments = false
            hasNot.isBurst = false
            hasNot.originalFilename = "IMG_0001.HEIC"
            var unread = PhotoMarksStoreTests.record("unread")
            unread.mediaSubtypes = nil
            unread.hasAdjustments = nil
            unread.isBurst = nil
            unread.originalFilename = "IMG_0002.HEIC"
            try MetadataStore(database: database).saveBatch([has, hasNot, unread], cursorAssetId: nil)
            let queries = LibraryQueries(database: database)
            func ids(_ op: RuleOperator) async throws -> Set<String> {
                let query = SmartAlbumQuery(rules: [SmartAlbumRule(field: .photoKind, op: op, text: kind.rawValue)])
                return Set(try await queries.gridItems(matching: query, sort: .dateTakenNewest).map(\.assetId))
            }
            let yes = try await ids(.isExactly)
            let no = try await ids(.isNot)
            #expect(yes == ["has"], "\(kind) is")
            #expect(no.contains("not") && !no.contains("has"), "\(kind) is not")
            // Facts read off the mask or the new columns: unknown stays out.
            let readFromFacts: Set<PhotoKind> = [.edited, .burst, .livePhoto, .panorama, .hdr, .portrait, .screenshot,
                                                 .screenRecording, .slowMotion, .timelapse, .cinematic, .spatial]
            if readFromFacts.contains(kind) {
                #expect(!no.contains("unread"), "\(kind) unread is not")
            }
        }
    }

    private static func give(_ kind: PhotoKind, to row: inout PhotoMetadata) {
        row.mediaSubtypes = 0
        row.isPanorama = false
        row.hasAdjustments = false
        row.isBurst = false
        row.originalFilename = "IMG_0003.HEIC"
        switch kind {
        case .favorite: row.isFavorite = true
        case .edited: row.hasAdjustments = true
        case .burst: row.isBurst = true
        case .taggedWithGPS: row.latitude = 10; row.longitude = 106
        case .raw: row.originalFilename = "DSC0001.ARW"
        case .animated: row.originalFilename = "loop.gif"
        case .video: row.mediaType = MediaKind.video.storedValue
        case .livePhoto: row.mediaSubtypes = PhotoMediaSubtype.livePhoto.bit
        case .panorama: row.isPanorama = true
        case .hdr: row.mediaSubtypes = PhotoMediaSubtype.hdr.bit
        case .portrait: row.mediaSubtypes = PhotoMediaSubtype.portrait.bit
        case .screenshot: row.mediaSubtypes = PhotoMediaSubtype.screenshot.bit
        case .slowMotion: row.mediaSubtypes = PhotoMediaSubtype.slowMotion.bit
        case .timelapse: row.mediaSubtypes = PhotoMediaSubtype.timelapse.bit
        case .cinematic: row.mediaSubtypes = PhotoMediaSubtype.cinematic.bit
        case .screenRecording: row.mediaSubtypes = PHAssetMediaSubtypeBit.screenRecording.rawValue
        case .spatial: row.mediaSubtypes = PHAssetMediaSubtypeBit.spatial.rawValue
        }
    }

    @Test func oneCaptureKindFilterSavesAsAPhotoRule() {
        var criteria = FilterCriteria()
        criteria.mediaSubtypes = [.livePhoto]
        #expect(SmartAlbumQuery.migrationGaps(criteria).isEmpty)
        let rule = SmartAlbumQuery.migrating(criteria).rules.first { $0.field == .photoKind }
        #expect(rule?.text == PhotoKind.livePhoto.rawValue)
        criteria.mediaSubtypes = [.livePhoto, .hdr]
        #expect(!SmartAlbumQuery.migrationGaps(criteria).isEmpty)
    }

    // MARK: Editor rows (AC-20, AC-21, AC-23)

    @Test func plusInsertsBelowOnTheSameField() {
        let a = SmartAlbumRule(field: .lens, op: .contains, text: "85")
        let b = SmartAlbumRule(field: .iso, op: .greaterThan, number: 3200)
        let c = SmartAlbumRule(field: .aperture, op: .lessThan, number: 2)
        var query = SmartAlbumQuery(rules: [a, b, c])
        let id = query.insertRule(after: a.id)
        #expect(query.rules.map(\.id) == [a.id, id, b.id, c.id])
        #expect(query.rules[1].field == .lens)
        #expect(query.rules[1].text.isEmpty)
        // Unknown id: the end, like Add Condition.
        let end = query.insertRule(after: UUID())
        #expect(query.rules.last?.id == end)
    }

    @Test func changingFieldKeepsWhatStillFits() {
        let range = SmartAlbumRule(field: .iso, op: .inRange, number: 100, numberUpper: 6400)
        let focal = range.changingField(to: .focalLength)
        #expect(focal.id == range.id)
        #expect(focal.op == .inRange && focal.number == 100 && focal.numberUpper == 6400)
        let lens = range.changingField(to: .lens)
        #expect(lens.op == RuleField.lens.defaultOperator)
        #expect(lens.number == nil && lens.text.isEmpty)
        let text = SmartAlbumRule(field: .lens, op: .doesNotContain, text: "Sigma").changingField(to: .cameraBody)
        #expect(text.op == .doesNotContain && text.text == "Sigma")
        // A choice value belongs to its own field.
        let choice = SmartAlbumRule(field: .fileType, op: .isNot, text: "raw").changingField(to: .photoKind)
        #expect(choice.op == .isNot && choice.text.isEmpty)
    }

    @Test func conditionCountLeavesMediaTypeOutAndCountsGroups() {
        var query = SmartAlbumQuery(rules: [SmartAlbumRule(field: .mediaType, op: .isExactly, text: "photo"), SmartAlbumRule()])
        #expect(query.conditionCount() == 1)
        query.groups = [SmartAlbumRuleGroup()]
        #expect(query.conditionCount() == 2)
    }

    // MARK: Rename / Duplicate (AC-31, AC-32)

    @Test func duplicateNamesCopiesAndShowsInPhotosOn() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SmartAlbumStore(database: database)
        let query = SmartAlbumQuery(rules: [SmartAlbumRule(field: .iso, op: .greaterThan, number: 3200)],
                                    groups: [SmartAlbumRuleGroup(matchMode: .any, rules: [SmartAlbumRule(field: .lens, op: .contains, text: "85")])])
        try store.upsert(SmartAlbum(id: "night", name: "Night", query: query, createdAt: 1))
        let first = try #require(try store.duplicate(id: "night"))
        let second = try #require(try store.duplicate(id: "night"))
        #expect(first.name == "Night copy")
        #expect(second.name == "Night copy 2")
        #expect(first.query == query && second.query == query)
        let links = SmartAlbumPhotosAlbumStore(database: database)
        // On like every smart album (user 2026-11-22), and the default-on
        // pass leaves them on.
        #expect(try links.isEnabled(first.id) == true)
        #expect(try links.isEnabled(second.id) == true)
        try links.addDefaultLinks()
        #expect(try links.isEnabled(first.id) == true)
        #expect(try links.isEnabled(second.id) == true)
        #expect(try store.duplicate(id: "missing") == nil)
    }

    @Test func renameRefusesTakenAndEmptyNames() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SmartAlbumStore(database: database)
        try store.upsert(SmartAlbum(id: "n", name: "Night", query: .empty, createdAt: 1))
        try store.upsert(SmartAlbum(id: "d", name: "Day", query: .empty, createdAt: 2))
        #expect(throws: SmartAlbumStore.NameError.taken("day")) { try store.rename(id: "n", to: " day ") }
        #expect(throws: SmartAlbumStore.NameError.empty) { try store.rename(id: "n", to: "  ") }
        #expect(try store.rename(id: "n", to: "Late")?.name == "Late")
        #expect(try store.fetch(id: "n")?.name == "Late")
        // Its own name, other case, is not "taken".
        #expect(try store.rename(id: "n", to: "LATE")?.name == "LATE")
    }

    /// Row 7b: a taken name says *Name Already Used* with the name as typed
    /// (not lowercased, not the other album's spelling); any other failure
    /// keeps the caller's title.
    @Test func takenNameAlertUsesTheTypedName() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SmartAlbumStore(database: database)
        try store.upsert(SmartAlbum(id: "n", name: "Night", query: .empty, createdAt: 1))
        try store.upsert(SmartAlbum(id: "d", name: "Nikon Shots", query: .empty, createdAt: 2))
        do {
            try store.rename(id: "n", to: "  nIKON shots ")
            Issue.record("rename to a taken name must throw")
        } catch {
            let alert = SmartAlbumStore.failureAlert(for: error, fallbackTitle: "Fallback")
            #expect(alert.title == "Name Already Used")
            #expect(alert.message == "Another smart album is already called “nIKON shots”. Choose a different name.")
        }
        let empty = SmartAlbumStore.failureAlert(for: SmartAlbumStore.NameError.empty, fallbackTitle: "Fallback")
        #expect(empty.title == "Name Required")
        let other = SmartAlbumStore.failureAlert(for: CocoaError(.fileWriteUnknown), fallbackTitle: "Fallback")
        #expect(other.title == "Fallback")
        #expect(try store.fetch(id: "n")?.name == "Night")
    }

    /// Row 7b: the In Photos line is plural-correct (String Catalog one/other).
    @Test func inPhotosLineIsPluralCorrect() {
        let one = PhotosAlbumSyncLine.line(state: .synced, isEnabled: true, assetCount: 1, lastSyncedAt: nil, progress: nil)
        let many = PhotosAlbumSyncLine.line(state: .synced, isEnabled: true, assetCount: 2, lastSyncedAt: nil, progress: nil)
        #expect(one?.text == "In Photos · 1 photo")
        #expect(many?.text == "In Photos · 2 photos")
    }

    // MARK: Count bar (AC-25)

    /// A new sheet with no valid condition counts the whole library — what
    /// an album with no condition would show (§3c D3).
    @Test func noValidConditionCountsTheWholeLibrary() async throws {
        let database = try AppDatabase.makeEmpty()
        try MetadataStore(database: database).saveBatch(
            (0..<100).map { PhotoMarksStoreTests.record("p\($0)") }, cursorAssetId: nil
        )
        let queries = LibraryQueries(database: database)
        #expect(try await queries.count(matching: SmartAlbumQuery.empty.cleaned) == 100)
        // A blank row just added does not narrow it.
        #expect(try await queries.count(matching: SmartAlbumQuery(rules: [SmartAlbumRule()]).cleaned) == 100)
    }

    // MARK: Live album (AC-30)

    /// A favorite written by the index wakes the open album's change signal,
    /// and the re-read count includes the photo.
    @Test(.timeLimit(.minutes(1)))
    func favoriteWriteWakesTheAlbumAndMovesItsCount() async throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        try store.saveBatch([PhotoMarksStoreTests.record("a", favorite: true), PhotoMarksStoreTests.record("b")],
                            cursorAssetId: nil)
        let queries = LibraryQueries(database: database)
        let favorites = SmartAlbumQuery(rules: [SmartAlbumRule(field: .photoKind, op: .isExactly,
                                                               text: PhotoKind.favorite.rawValue)])
        #expect(try await queries.count(matching: favorites) == 1)
        var changes = DatabaseChangeSignal.changes(
            in: database, tables: ["photo_metadata", "smart_albums", "photo_flag", "pending_photo_rating"]
        ).makeAsyncIterator()
        try store.saveBatch([PhotoMarksStoreTests.record("b", favorite: true)], cursorAssetId: nil)
        #expect(await changes.next() != nil)
        #expect(try await queries.count(matching: favorites) == 2)
    }

    // MARK: Index facts (AC-36)

    /// *edited* and *burst* are written by the fast pass (no file read), a
    /// fast pass that did not learn them never clears them, and rows from
    /// before the columns are listed for the backfill and filled by it.
    @Test func fastPassWritesEditedAndBurstAndOldRowsAreFilled() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        var old = PhotoMarksStoreTests.record("old")
        old.hasAdjustments = nil
        old.isBurst = nil
        var fresh = PhotoMarksStoreTests.record("fresh")
        fresh.hasAdjustments = true
        fresh.isBurst = true
        try store.saveBatch([old, fresh], cursorAssetId: nil)
        #expect(try store.assetIdsMissingPhotoKindFacts(limit: 10) == ["old"])

        // The fast pass: EXIF unread, facts straight off the asset.
        var unread = fresh
        unread.hasAdjustments = false
        unread.isBurst = nil
        try store.saveBatch([unread], unreadAssetIds: ["fresh"], cursorAssetId: nil)
        func row(_ id: String) throws -> PhotoMetadata? {
            try database.reader.read { db in try PhotoMetadata.fetchOne(db, key: id) }
        }
        #expect(try row("fresh")?.hasAdjustments == false)
        #expect(try row("fresh")?.isBurst == true)

        // The backfill fills the old row; nothing is left to read.
        try store.fillPhotoKindFacts(["old": (hasAdjustments: true, isBurst: false)])
        #expect(try row("old")?.hasAdjustments == true)
        #expect(try row("old")?.isBurst == false)
        #expect(try store.assetIdsMissingPhotoKindFacts(limit: 10).isEmpty)
    }

    // MARK: Save failure (AC-27)

    /// The write the sheet's Save makes throws on a database it cannot
    /// write, so the sheet takes its error path (alert, sheet stays) rather
    /// than closing as if it had saved.
    @Test func saveOnAReadOnlyDatabaseThrows() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ac27-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try AppDatabase(DatabaseQueue(path: url.path))
        var configuration = Configuration()
        configuration.readonly = true
        let readOnly = try AppDatabase(DatabaseQueue(path: url.path, configuration: configuration))
        let album = SmartAlbum(id: "night", name: "Night",
                               query: SmartAlbumQuery(rules: [SmartAlbumRule(field: .iso, op: .greaterThan, number: 3200)]),
                               createdAt: 1)
        #expect(throws: (any Error).self) { try SmartAlbumStore(database: readOnly).upsert(album) }
        #expect(try SmartAlbumStore(database: readOnly).fetch(id: "night") == nil)
    }
}
