import Foundation
import Testing
@testable import ShotDex

/// FS-18 Mac library interactions (loop row 24h): the shared logic behind
/// the Time of Day drill (AC-57), View › Group by Day (AC-31), photos
/// dropped on a sidebar album (AC-26) and loose files dropped on the window
/// (AC-28). The Mac views only call these.
struct MacLibraryInteractionTests {

    // MARK: AC-57 — Time of Day opens the Library at that hour

    private func record(_ id: String, creation: Int?) -> PhotoMetadata {
        PhotoMetadata(
            assetId: id, creationDate: creation, modificationDate: creation, mediaType: 1,
            cameraManufacturer: nil, cameraModel: "X-T5", normalizedCameraModel: "X-T5",
            normalizedCameraManufacturer: nil, lensManufacturer: nil, lensModel: nil, normalizedLensModel: nil,
            originalFilename: nil, iso: nil, aperture: nil, shutterSpeedSeconds: nil, shutterSpeedDisplay: nil,
            focalLength: nil, focalLengthIn35mm: nil, calculatedEquivalentFocalLength: nil,
            equivalentFocalLength: nil, sensorFormat: nil, cropFactor: nil, width: 4000, height: 3000,
            fileSize: 1_000_000, latitude: nil, longitude: nil, isFavorite: false, indexedAt: 1_780_000_000,
            exifStatus: ExifStatus.indexed.rawValue
        )
    }

    private func localEpoch(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Int {
        Int(Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
            .timeIntervalSince1970)
    }

    /// AC-57: the column the chart draws for 18 holds exactly the photos the
    /// Library shows after the click — 18:00 and 18:59 in, 17:59 and 19:00 out,
    /// a photo with no date in neither.
    @Test func timeOfDayColumnOpensTheSameHourInTheLibrary() throws {
        let database = try AppDatabase.makeEmpty()
        try MetadataStore(database: database).saveBatch([
            record("six", creation: localEpoch(28, 18, 0)),
            record("sixLate", creation: localEpoch(29, 18, 59)),
            record("before", creation: localEpoch(28, 17, 59)),
            record("after", creation: localEpoch(28, 19, 0)),
            record("noDate", creation: nil),
        ], cursorAssetId: nil)

        let spec = ChartSpec(title: "Time of Day", kind: .bar, dimension: .hourOfDay)
        let columns = try StatisticsQueries(database: database).chartData(for: spec, scope: .allTime)
        let column = try #require(columns.first { $0.drillKey == "18" })
        #expect(column.value == 2)
        // A weekday still opens nothing (no such Library filter).
        #expect(ChartDimension.weekday.drillCriteria(key: "1") == nil)

        let criteria = try #require(ChartDimension.hourOfDay.drillCriteria(key: "18"))
        #expect(criteria.captureHour == 18)
        #expect(criteria.activeConditionCount == 1 && !criteria.isEmpty)
        #expect(try LibraryQueries(database: database).count(matching: criteria) == Int(column.value))
    }

    /// A key that is not an hour opens nothing rather than an empty Library.
    @Test func timeOfDayRefusesAKeyThatIsNotAnHour() {
        #expect(ChartDimension.hourOfDay.drillCriteria(key: "24") == nil)
        #expect(ChartDimension.hourOfDay.drillCriteria(key: "x") == nil)
        #expect(ChartDimension.hourOfDay.drillCriteria(key: "00")?.captureHour == 0)
    }

    /// The chip reads "18:00–18:59" (Mac: field "Time"), and its × clears it.
    @Test func hourChipReadsTheRangeAndClears() throws {
        var criteria = FilterCriteria()
        criteria.captureHour = 18
        let token = try #require(ActiveFilterToken.tokens(for: criteria).first { $0.id == "hour" })
        #expect(token.label == "18:00–18:59")
        #expect(token.value == "18:00–18:59")
        #expect(token.field != nil)
        token.clear(&criteria)
        #expect(criteria.captureHour == nil && criteria.isEmpty)
        #expect(CaptureHour.rangeLabel(7) == "07:00–07:59")
    }

    /// A stored filter keeps its hour; an hour out of range, or unreadable,
    /// is no condition (decode stays lossy).
    @Test func captureHourDecodesLossily() throws {
        var criteria = FilterCriteria()
        criteria.captureHour = 6
        let data = try JSONEncoder().encode(criteria)
        #expect(try JSONDecoder().decode(FilterCriteria.self, from: data) == criteria)
        for broken in [#"{"captureHour":24}"#, #"{"captureHour":"six"}"#, #"{"captureHour":-1}"#] {
            let decoded = try JSONDecoder().decode(FilterCriteria.self, from: Data(broken.utf8))
            #expect(decoded.captureHour == nil && decoded.isEmpty)
        }
    }

    /// Row 24h4: Save as Smart Album keeps the hour — the filter becomes a
    /// Time of Day rule that matches exactly the photos the Library shows.
    @Test func hourSavesAsATimeOfDayRule() async throws {
        let database = try AppDatabase.makeEmpty()
        try MetadataStore(database: database).saveBatch([
            record("six", creation: localEpoch(28, 18, 0)),
            record("sixLate", creation: localEpoch(29, 18, 59)),
            record("before", creation: localEpoch(28, 17, 59)),
            record("noDate", creation: nil),
        ], cursorAssetId: nil)
        var criteria = FilterCriteria()
        criteria.captureHour = 18
        let query = SmartAlbumQuery.migrating(criteria)
        let rule = try #require(query.rules.first)
        #expect(query.rules.count == 1)
        #expect(rule.field == .hourOfDay && rule.op == .isExactly && rule.text == "18")
        #expect(SmartAlbumQuery.migrationGaps(criteria).isEmpty)
        let saved = try await LibraryQueries(database: database).gridItems(matching: query, sort: .dateTakenNewest)
        #expect(Set(saved.map(\.assetId)) == ["six", "sixLate"])
        #expect(saved.count == (try LibraryQueries(database: database).count(matching: criteria)))
        // *is not* keeps undated photos out, as the other calendar rules do.
        let other = SmartAlbumQuery(rules: [SmartAlbumRule(field: .hourOfDay, op: .isNot, text: "18")])
        let notSix = try await LibraryQueries(database: database).gridItems(matching: other, sort: .dateTakenNewest)
        #expect(Set(notSix.map(\.assetId)) == ["before"])
    }

    /// The rule offers the 24 hours by their range, reads as the chip does,
    /// and a value that is not an hour compiles to no condition.
    @Test func timeOfDayRuleValues() {
        #expect(RuleField.hourOfDay.kind == .choice)
        #expect(RuleField.hourOfDay.choiceValues.count == 24)
        #expect(RuleField.hourOfDay.choiceValues.first?.label == "00:00–00:59")
        #expect(RuleField.selectableCases(extendedMetadata: false).contains(.hourOfDay))
        #expect(SmartAlbumRule(field: .hourOfDay, op: .isExactly, text: "18").compactDisplaySummary == "18:00–18:59")
        #expect(SmartAlbumSQLBuilder.clause(for: SmartAlbumRule(field: .hourOfDay, op: .isExactly, text: "24")) == nil)
        #expect(CaptureHour.hour("7") == 7)
        #expect(CaptureHour.hour("x") == nil)
    }

    /// Every chip's × has a VoiceOver label (localized, row 24h4).
    @Test func everyChipHasARemovalLabel() {
        var criteria = FilterCriteria()
        criteria.captureHour = 18
        criteria.favoritesOnly = true
        criteria.isoRange = NumericRangeFilter(lowerBound: 3200, upperBound: 12800)
        let tokens = ActiveFilterToken.tokens(for: criteria)
        #expect(tokens.count == 3)
        #expect(tokens.allSatisfy { $0.removalAccessibilityLabel.hasPrefix("Remove ") })
        #expect(tokens.first { $0.id == "hour" }?.removalAccessibilityLabel == "Remove time of day filter 18:00–18:59")
    }

    // MARK: AC-31 — View › Group by Day

    /// On by default; off gives the Library a flat grid; albums and size
    /// orders never get day headers; On This Day keeps its years either way.
    @Test func groupByDayDecidesTheDayHeaders() {
        #expect(LibraryDayGrouping.defaultValue)
        #expect(LibraryDayGrouping.showsDayHeaders(groupsByDay: true, isCollection: false, isDateOrdered: true, isOnThisDay: false))
        #expect(!LibraryDayGrouping.showsDayHeaders(groupsByDay: false, isCollection: false, isDateOrdered: true, isOnThisDay: false))
        #expect(!LibraryDayGrouping.showsDayHeaders(groupsByDay: true, isCollection: true, isDateOrdered: true, isOnThisDay: false))
        #expect(!LibraryDayGrouping.showsDayHeaders(groupsByDay: true, isCollection: false, isDateOrdered: false, isOnThisDay: false))
        #expect(LibraryDayGrouping.showsDayHeaders(groupsByDay: false, isCollection: false, isDateOrdered: true, isOnThisDay: true))
    }

    // MARK: AC-26 — photos dropped on a sidebar album

    /// AC-26: three photos onto an album of 120 add three; Undo takes out
    /// exactly those three, so the album is back at 120.
    @Test func dropAddsTheNewPhotosAndUndoTakesOutOnlyThose() {
        let album = Set((0..<120).map { "a\($0)" })
        let plan = AlbumDropPlan.plan(dragged: ["p1", "p2", "p3"], albumMembers: album)
        #expect(plan.toAdd == ["p1", "p2", "p3"])
        #expect(album.union(plan.toAdd).count == 123)
        #expect(album.union(plan.toAdd).subtracting(plan.undoRemoves) == album)
    }

    /// A photo the album already held is not added again, and Undo never
    /// takes it out; a photo dragged twice counts once; order is kept.
    @Test func dropSkipsPhotosAlreadyInTheAlbum() {
        let plan = AlbumDropPlan.plan(dragged: ["p2", "a1", "p1", "p2"], albumMembers: ["a1"])
        #expect(plan.toAdd == ["p2", "p1"])
        #expect(plan.alreadyInAlbum == 1)
        #expect(!plan.undoRemoves.contains("a1"))
        #expect(AlbumDropPlan.plan(dragged: ["a1"], albumMembers: ["a1"]).isEmpty)
        #expect(AlbumDropPlan.plan(dragged: [], albumMembers: []).isEmpty)
    }

    /// Row 24h4: a Photos album skips photos not in Photos and counts
    /// them; already-in and skipped never reach Undo; the toast says both.
    @Test func dropOnAPhotosAlbumSkipsWhatIsNotInPhotos() {
        let plan = AlbumDropPlan.plan(dragged: ["p1", "file1", "a1", "p2", "file2"], albumMembers: ["a1"],
                                      addable: ["p1", "p2", "a1"])
        #expect(plan.toAdd == ["p1", "p2"])
        #expect(plan.alreadyInAlbum == 1)
        #expect(plan.notAddable == 2)
        #expect(plan.undoRemoves == ["p1", "p2"])
        #expect(plan.outcomeLine == "Added 2 photos. 1 was already in the album. 2 aren’t in your Photos Library and were skipped.")
        #expect(AlbumDropPlan.plan(dragged: ["p1", "f1"], albumMembers: [], addable: ["p1"]).outcomeLine
                == "Added 1 photo. 1 isn’t in your Photos Library and was skipped.")
        #expect(AlbumDropPlan.plan(dragged: ["a1", "a2", "p1"], albumMembers: ["a1", "a2"]).outcomeLine
                == "Added 1 photo. 2 were already in the album.")
        // A photo both in the album and not in Photos counts as skipped, once.
        let odd = AlbumDropPlan.plan(dragged: ["f1", "f1"], albumMembers: ["f1"], addable: [])
        #expect(odd.notAddable == 1 && odd.alreadyInAlbum == 0)
        // A ShotDex album (no `addable`) takes every photo.
        #expect(AlbumDropPlan.plan(dragged: ["file1"], albumMembers: []).toAdd == ["file1"])
    }

    /// Everything went in: no toast. All there already, or none in Photos:
    /// one plain sentence each.
    @Test func dropOutcomeLines() {
        #expect(AlbumDropPlan.plan(dragged: ["p1"], albumMembers: []).outcomeLine == nil)
        #expect(AlbumDropPlan.plan(dragged: ["a1"], albumMembers: ["a1"]).outcomeLine == "These photos are already in the album.")
        let none = AlbumDropPlan.plan(dragged: ["f1", "f2"], albumMembers: [], addable: [])
        #expect(none.isEmpty && none.notAddable == 2)
        #expect(none.outcomeLine == AlbumDropPlan.noneInPhotos)
        let mixed = AlbumDropPlan.plan(dragged: ["a1", "f1"], albumMembers: ["a1"], addable: ["a1"])
        #expect(mixed.outcomeLine?.hasPrefix("Nothing added.") == true)
    }

    /// A drag of more than 500 photos is one pasteboard item: every id, in
    /// order, back out of it.
    @Test func bigDragsAreOneItem() {
        #expect(!PhotoDragType.isBulk(count: PhotoDragType.bulkLimit))
        #expect(PhotoDragType.isBulk(count: PhotoDragType.bulkLimit + 1))
        let ids = (0..<2_000).map { "photo-\($0)/L0/001" }
        #expect(PhotoDragType.ids(fromBulk: PhotoDragType.bulkData(ids)) == ids)
        #expect(PhotoDragType.ids(fromBulk: Data()).isEmpty)
    }

    // MARK: AC-28 — loose files dropped on the window

    private let media: Set<String> = ["jpg", "heic", "raf", "mov"]
    private let downloads = URL(fileURLWithPath: "/Users/test/Downloads", isDirectory: true)

    /// AC-28 first drop: DSC0001.JPG from Downloads (not a source) asks
    /// "Add “Downloads” as a Source?" with Add Folder offered.
    @Test func looseFileAsksToAddItsFolder() {
        let file = downloads.appendingPathComponent("DSC0001.JPG")
        let plan = LooseFileDrop.plan([.init(url: file, isFolder: false)], sources: [], mediaExtensions: media)
        #expect(plan.asks && plan.offersAddFolder)
        #expect(plan.photos == [file])
        #expect(plan.foldersToAdd.map(\.path) == [downloads.path])
        #expect(plan.title == "Add “Downloads” as a Source?")
        #expect(plan.folders.isEmpty && plan.unsupported.isEmpty)
    }

    /// AC-28 second drop, after Downloads became a source: only Copy to
    /// Photos Library is offered — Add Folder would add nothing.
    @Test func looseFileFromASourceOffersOnlyCopy() {
        let file = downloads.appendingPathComponent("DSC0002.JPG")
        let sources = [SourceOverlap.Existing(name: "Downloads", path: downloads.path)]
        let plan = LooseFileDrop.plan([.init(url: file, isFolder: false)], sources: sources, mediaExtensions: media)
        #expect(plan.asks && !plan.offersAddFolder)
        #expect(plan.foldersAlreadySources.map(\.path) == [downloads.path])
        #expect(plan.title == "Copy 1 Photo to Photos Library?")
    }

    /// Files from two folders: each folder once, in drop order; a folder
    /// dropped next to its own files is added as a folder, not asked about;
    /// a PDF is refused, not copied.
    @Test func mixedDropSortsFoldersFilesAndTheRest() {
        let card = URL(fileURLWithPath: "/Volumes/CARD/DCIM/100FUJI", isDirectory: true)
        let dropped: [LooseFileDrop.Dropped] = [
            .init(url: downloads.appendingPathComponent("a.jpg"), isFolder: false),
            .init(url: card.appendingPathComponent("DSCF1.RAF"), isFolder: false),
            .init(url: downloads.appendingPathComponent("b.HEIC"), isFolder: false),
            .init(url: downloads.appendingPathComponent("notes.pdf"), isFolder: false),
            .init(url: card, isFolder: true),
        ]
        let plan = LooseFileDrop.plan(dropped, sources: [], mediaExtensions: media)
        #expect(plan.photos.count == 3)
        #expect(plan.foldersToAdd.map(\.path) == [downloads.path])
        #expect(plan.folders == [card])
        #expect(plan.unsupported.map(\.lastPathComponent) == ["notes.pdf"])
        #expect(plan.title == "Add “Downloads” as a Source?")
        #expect(LooseFileDrop.isVideo(URL(fileURLWithPath: "/x/clip.MOV")))
        #expect(!LooseFileDrop.isVideo(URL(fileURLWithPath: "/x/a.jpg")))
    }

    /// Only folders, or nothing usable: no question (folders are added,
    /// the rest is refused as before).
    @Test func noQuestionWithoutLooseFiles() {
        let onlyFolder = LooseFileDrop.plan([.init(url: downloads, isFolder: true)], sources: [], mediaExtensions: media)
        #expect(!onlyFolder.asks && onlyFolder.folders == [downloads])
        let onlyPDF = LooseFileDrop.plan([.init(url: downloads.appendingPathComponent("x.pdf"), isFolder: false)],
                                         sources: [], mediaExtensions: media)
        #expect(!onlyPDF.asks && onlyPDF.unsupported.count == 1)
    }
}
