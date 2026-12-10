import Foundation
import SwiftUI
import Testing
@testable import ShotDex

/// The pure parts of the widget payloads: the day key both processes spell,
/// the deep links a tap carries, which photos a day features, how a clock
/// format is sanitized and which album frame is showing.
struct WidgetSharedTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: Day keys

    @Test func dayKeyPadsToFixedWidth() {
        #expect(WidgetSharedContainer.dayKey(for: date(2026, 9, 5), calendar: calendar) == "2026-09-05")
        #expect(WidgetSharedContainer.dayKey(for: date(2026, 12, 31), calendar: calendar) == "2026-12-31")
    }

    @Test func dayKeyRoundTripsToLocalMidnight() throws {
        let key = WidgetSharedContainer.dayKey(for: date(2026, 9, 20, hour: 23), calendar: calendar)
        let parsed = try #require(WidgetSharedContainer.date(fromDayKey: key, calendar: calendar))
        #expect(parsed == date(2026, 9, 20, hour: 0))
    }

    @Test func malformedDayKeysAreRejected() {
        for key in ["", "2026-9-5", "2026-13-01", "2026-02-30", "not-a-day", "2026-09-05-01"] {
            #expect(WidgetSharedContainer.date(fromDayKey: key, calendar: calendar) == nil)
        }
    }

    // MARK: Deep links

    @Test func onThisDayLinkRoundTrips() {
        let link = WidgetDeepLink.onThisDay(dayKey: "2026-09-20")
        #expect(WidgetDeepLink(url: link.url) == link)
    }

    /// A PhotoKit local identifier contains slashes, which is why it travels
    /// as a query item rather than a path component.
    @Test func photoLinkSurvivesAnIdentifierWithSlashes() {
        let link = WidgetDeepLink.photo(assetId: "9F3C1B2A-1111-2222-3333-444455556666/L0/001")
        #expect(WidgetDeepLink(url: link.url) == link)
    }

    @Test func foreignAndIncompleteURLsAreNotLinks() {
        for string in [
            "https://example.com/on-this-day?day=2026-09-20",
            "shotdex://on-this-day",
            "shotdex://photo?id=",
            "shotdex://statistics",
        ] {
            #expect(WidgetDeepLink(url: URL(string: string)!) == nil)
        }
    }

    // MARK: On This Day selection

    @Test func featuredPhotosTakeOneYearEachBeforeDoublingUp() {
        // Four photos from 2025, then one each from 2024 and 2022.
        let years = [2025, 2025, 2025, 2025, 2024, 2022]
        #expect(OnThisDaySnapshot.featuredIndices(years: years, limit: 4) == [0, 4, 5, 1])
    }

    /// AC-42: six years on the Tall widget are six tiles, one per year.
    @Test func sixYearsGiveSixTilesOneEach() {
        let years = [2025, 2025, 2024, 2023, 2022, 2021, 2020, 2020]
        let featured = OnThisDaySnapshot.featuredIndices(years: years)
        #expect(featured.count == 6)
        #expect(Set(featured.map { years[$0] }).count == 6)
    }

    /// AC-42: the tile grid never leaves a hole — the first row takes the
    /// remainder, so three years are one wide tile over two.
    @Test func yearGridRowsAreAlwaysFull() {
        #expect(OnThisDaySnapshot.gridRows(count: 6, columns: 2) == [[0, 1], [2, 3], [4, 5]])
        #expect(OnThisDaySnapshot.gridRows(count: 3, columns: 2) == [[0], [1, 2]])
        #expect(OnThisDaySnapshot.gridRows(count: 5, columns: 2) == [[0], [1, 2], [3, 4]])
        #expect(OnThisDaySnapshot.gridRows(count: 1, columns: 2) == [[0]])
        #expect(OnThisDaySnapshot.gridRows(count: 4, columns: 3) == [[0], [1, 2, 3]])
        #expect(OnThisDaySnapshot.gridRows(count: 0, columns: 2).isEmpty)
    }

    @Test func featuredPhotosFallBackToOrderWhenOneYearIsAll() {
        #expect(OnThisDaySnapshot.featuredIndices(years: [2024, 2024, 2024]) == [0, 1, 2])
        #expect(OnThisDaySnapshot.featuredIndices(years: []) == [])
    }

    @Test func writerCoversTodayAndTheDaysTheWidgetRollsOverTo() {
        let days = OnThisDaySnapshotWriter.days(from: date(2026, 9, 20, hour: 22), calendar: calendar)
        #expect(days.count == OnThisDaySnapshot.daysAhead + 1)
        #expect(days.first == date(2026, 9, 20, hour: 0))
        #expect(days.last == date(2026, 9, 20 + OnThisDaySnapshot.daysAhead, hour: 0))
    }

    // MARK: Clock formats

    /// A widget is rebuilt once a minute at best, so a seconds field would sit
    /// frozen on a wrong value — it is removed when the format is stored.
    @Test func secondsAreStrippedFromAClockFormat() {
        #expect(PhotoWidgetFormat.sanitized(pattern: "HH:mm:ss") == "HH:mm:")
        #expect(PhotoWidgetFormat.sanitized(pattern: "  h:mm a  ") == "h:mm a")
        #expect(PhotoWidgetFormat.sanitized(pattern: "") == "")
    }

    @Test func customPatternsAreUsedAndEmptyOnesFollowTheRegion() {
        var settings = PhotoWidgetSettings.default
        settings.timeFormat = "HH:mm"
        settings.dateFormat = "yyyy-MM-dd"
        let moment = date(2026, 9, 20, hour: 9)
        let zone = calendar.timeZone
        #expect(
            PhotoWidgetFormat.timeString(
                for: moment, settings: settings, locale: Locale(identifier: "en_GB"), timeZone: zone
            ) == "09:00"
        )
        #expect(
            PhotoWidgetFormat.dateString(
                for: moment, settings: settings, locale: Locale(identifier: "en_GB"), timeZone: zone
            ) == "2026-09-20"
        )

        settings.timeFormat = ""
        let systemTime = PhotoWidgetFormat.timeString(
            for: moment, settings: settings, locale: Locale(identifier: "en_GB"), timeZone: zone
        )
        // en_GB is a 24-hour region, so the short style has no AM/PM marker.
        #expect(systemTime.contains("09"))
    }

    // MARK: Clock rotation

    @Test func albumRotationPicksOneFramePerHourOrDay() {
        let noon = date(2026, 9, 20, hour: 12)
        let laterHour = date(2026, 9, 20, hour: 13)
        let nextDay = date(2026, 9, 21, hour: 12)

        let hourly = PhotoWidgetSnapshot.frameIndex(
            at: noon, count: 4, rotation: .hourly, calendar: calendar
        )
        let hourlyLater = PhotoWidgetSnapshot.frameIndex(
            at: laterHour, count: 4, rotation: .hourly, calendar: calendar
        )
        #expect(hourly != hourlyLater)

        let daily = PhotoWidgetSnapshot.frameIndex(
            at: noon, count: 4, rotation: .daily, calendar: calendar
        )
        #expect(
            PhotoWidgetSnapshot.frameIndex(
                at: laterHour, count: 4, rotation: .daily, calendar: calendar
            ) == daily
        )
        #expect(
            PhotoWidgetSnapshot.frameIndex(
                at: nextDay, count: 4, rotation: .daily, calendar: calendar
            ) != daily
        )

        #expect(
            PhotoWidgetSnapshot.frameIndex(
                at: laterHour, count: 4, rotation: .never, calendar: calendar
            ) == 0
        )
    }

    /// AC-39: periods are counted from local midnight, so 15 minutes turns at
    /// :00 :15 :30 :45 and 10:14 still shows what 10:00 showed.
    @Test func everyPeriodTurnsOnItsMarkFromMidnight() {
        let ten = date(2026, 9, 20, hour: 10)
        func index(_ minutes: Int, _ rotation: PhotoWidgetSettings.Rotation) -> Int? {
            PhotoWidgetSnapshot.frameIndex(
                at: ten.addingTimeInterval(TimeInterval(minutes * 60)),
                count: 60, rotation: rotation, order: .inOrder, calendar: calendar
            )
        }
        #expect(index(0, .every15Minutes) == index(14, .every15Minutes))
        #expect(index(15, .every15Minutes) == (index(0, .every15Minutes)! + 1) % 60)
        #expect(index(0, .every30Minutes) == index(29, .every30Minutes))
        #expect(index(30, .every30Minutes) != index(29, .every30Minutes))
        #expect(index(0, .hourly) == index(59, .hourly))
        #expect(index(60, .hourly) != index(59, .hourly))
        // 3 hours: 9:00–11:59 is one period, 12:00 the next.
        #expect(index(-60, .every3Hours) == index(119, .every3Hours))
        #expect(index(120, .every3Hours) != index(119, .every3Hours))
        // 6 hours: 6:00–11:59, then 12:00.
        #expect(index(-240, .every6Hours) == index(119, .every6Hours))
        #expect(index(120, .every6Hours) != index(119, .every6Hours))
        #expect(index(0, .daily) == index(13 * 60 + 59, .daily))
        #expect(index(14 * 60, .daily) != index(0, .daily))
        #expect(index(0, .never) == 0 && index(600, .never) == 0)
    }

    /// AC-40: Random walks a shuffle that shows every kept photo once before
    /// any repeats, and the same seed gives the same shuffle every time.
    @Test func randomOrderShowsEveryFrameOnceAndIsFixedBySeed() {
        let start = date(2026, 9, 20, hour: 0)
        func sequence(seed: String) -> [Int] {
            let first = PhotoWidgetSnapshot.periodIndex(at: start, rotation: .hourly, calendar: calendar)!
            // Start on a cycle boundary so 48 periods are exactly one pass.
            let offset = (48 - first % 48) % 48
            return (0..<48).compactMap { step in
                PhotoWidgetSnapshot.frameIndex(
                    at: start.addingTimeInterval(TimeInterval((offset + step) * 3600)),
                    count: 48, rotation: .hourly, order: .random, seed: seed, calendar: calendar
                )
            }
        }
        let once = sequence(seed: "photo-widget-design-A")
        #expect(once.count == 48)
        #expect(Set(once).count == 48)
        #expect(once != Array(0..<48))
        #expect(sequence(seed: "photo-widget-design-A") == once)
        #expect(sequence(seed: "photo-widget-design-B") != once)
    }

    /// AC-41: a big album keeps 48, swaps at most 12 per refresh, and over
    /// enough refreshes every photo has been kept at least once.
    @Test func aBigAlbumIsWalkedTwelveAtATime() {
        let album = (0..<200).map { "IMG-\($0)" }
        var selection = PhotoWidgetSnapshot.albumSelection(kept: [], album: album, cursor: nil)
        #expect(selection.assetIds == Array(album.prefix(48)))

        var seen = Set(selection.assetIds)
        for _ in 0..<20 {
            let before = Set(selection.assetIds)
            selection = PhotoWidgetSnapshot.albumSelection(
                kept: selection.assetIds, album: album, cursor: selection.cursor
            )
            let after = Set(selection.assetIds)
            #expect(after.count == 48)
            #expect(after.subtracting(before).count <= 12)
            // Written in album order, newest first.
            #expect(selection.assetIds == album.filter(after.contains))
            seen.formUnion(after)
        }
        #expect(seen.count == 200)
    }

    @Test func albumSelectionDropsDeletedAndTakesNewPhotosFirst() {
        let album = (0..<10).map { "IMG-\($0)" }
        let first = PhotoWidgetSnapshot.albumSelection(kept: [], album: album, cursor: nil)
        #expect(first.assetIds == album)

        // Two deleted, one added at the top: everything left is kept, the new
        // one comes in, nothing is capped.
        let changed = ["NEW"] + album.filter { $0 != "IMG-3" && $0 != "IMG-7" }
        let next = PhotoWidgetSnapshot.albumSelection(
            kept: first.assetIds, album: changed, cursor: first.cursor, recent: ["NEW"]
        )
        #expect(next.assetIds == changed)

        // A full album with a new photo: the new one is among the 12 swapped in.
        let big = ["NEW"] + (0..<100).map { "IMG-\($0)" }
        let full = PhotoWidgetSnapshot.albumSelection(
            kept: Array(big.dropFirst().prefix(48)), album: big, cursor: "IMG-47", recent: ["NEW"]
        )
        #expect(full.assetIds.count == 48)
        #expect(full.assetIds.contains("NEW"))
        #expect(PhotoWidgetSnapshot.albumSelection(kept: ["A"], album: [], cursor: nil).assetIds.isEmpty)
    }

    /// AC-43/44: a line's own typeface survives a change to the widget's;
    /// Use Widget Style (clearing the entry) puts it back on the widget's.
    @Test func aLineKeepsItsOwnTypefaceUntilItFollowsTheWidgetAgain() throws {
        var settings = PhotoWidgetSettings()
        settings.fontPostScriptName = "SFPro"
        settings.updateLineStyle(.date) {
            $0.fontPostScriptName = "NewYork-Regular"
            $0.fontDisplayName = "New York"
        }
        #expect(settings.resolved(for: .date).fontPostScriptName == "NewYork-Regular")
        #expect(settings.resolved(for: .time).fontPostScriptName == "SFPro")

        // Survives a round trip through the file.
        let decoded = try JSONDecoder().decode(
            PhotoWidgetSettings.self, from: JSONEncoder().encode(settings)
        )
        #expect(decoded.resolved(for: .date).fontDisplayName == "New York")

        settings.fontPostScriptName = "Avenir-Book"
        #expect(settings.resolved(for: .time).fontPostScriptName == "Avenir-Book")
        #expect(settings.resolved(for: .calendar).fontPostScriptName == "Avenir-Book")
        #expect(settings.resolved(for: .date).fontPostScriptName == "NewYork-Regular")

        settings.lineStyles[PhotoWidgetComponent.date.rawValue] = nil
        #expect(settings.resolved(for: .date).fontPostScriptName == "Avenir-Book")
        #expect(!settings.hasLineStyle(.date))
    }

    @Test func anEmptyLineStyleIsNotStored() {
        var settings = PhotoWidgetSettings()
        settings.updateLineStyle(.time) { $0.textColorHex = "#000000" }
        #expect(settings.hasLineStyle(.time))
        settings.updateLineStyle(.time) { $0.textColorHex = nil }
        #expect(settings.lineStyles.isEmpty)
    }

    @Test func rotationHasNoFrameWhenThereAreNoPictures() {
        for rotation in PhotoWidgetSettings.Rotation.allCases {
            #expect(
                PhotoWidgetSnapshot.frameIndex(
                    at: .now, count: 0, rotation: rotation, calendar: calendar
                ) == nil
            )
        }
    }

    // MARK: Colour

    @Test func hexColoursParseWithOrWithoutTheHash() throws {
        let withHash = try #require(WidgetTextColor.components(hex: "#EB9526"))
        let without = try #require(WidgetTextColor.components(hex: "eb9526"))
        #expect(withHash.red == without.red)
        #expect(abs(withHash.red - 235.0 / 255) < 0.001)
        #expect(abs(withHash.green - 149.0 / 255) < 0.001)
        #expect(abs(withHash.blue - 38.0 / 255) < 0.001)
    }

    @Test func nonsenseHexIsNotAColour() {
        for hex in ["", "#FFF", "#GGGGGG", "FFFFFFFF"] {
            #expect(WidgetTextColor.components(hex: hex) == nil)
            #expect(!WidgetTextColor.isValid(hex: hex))
        }
        #expect(WidgetTextColor.swatches.allSatisfy { WidgetTextColor.isValid(hex: $0) })
    }

    // MARK: Scaling

    @Test func theMediumWidgetGetsExactlyTheSizeTheUserSet() {
        var settings = PhotoWidgetSettings.default
        settings.timeSize = 40
        #expect(settings.scaledHeadlineSize(forWidgetWidth: 329) == 40)
        #expect(settings.scaledHeadlineSize(forWidgetWidth: 158) < 40)
        #expect(settings.scaledHeadlineSize(forWidgetWidth: 360) > 40)
        // A clock is never scaled into illegibility, however narrow the family.
        #expect(settings.scaledHeadlineSize(forWidgetWidth: 10) >= 40 * 0.6)
    }
}

/// The calendar and weather the widgets draw: the month grid's arithmetic, the
/// event list's cut-off, and the temperature conversion. All pure, so none of
/// it waits for a particular month, a particular region or the weather.
struct PhotoWidgetDataTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        calendar.firstWeekday = 1
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: Month grid

    /// The grid follows the region's own first weekday unless the user asked
    /// for Monday, so this is measured in a Sunday-first region.
    @Test func monthGridPadsToWholeWeeksAndMarksToday() throws {
        // September 2026 starts on a Tuesday and has 30 days.
        let layout = MonthGrid.layout(
            for: date(2026, 9, 20),
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        #expect(layout.days.count % 7 == 0)
        #expect(layout.weekdaySymbols.count == 7)
        // Two leading blanks: Sunday and Monday before Tuesday the 1st.
        #expect(layout.days.prefix(2).allSatisfy { $0 == nil })
        #expect(layout.days[2] == 1)
        let todayIndex = try #require(layout.todayIndex)
        #expect(layout.days[todayIndex] == 20)
        #expect(layout.days.compactMap { $0 }.count == 30)
    }

    @Test func aMondayFirstGridShiftsEveryColumn() throws {
        let sundayFirst = MonthGrid.layout(
            for: date(2026, 9, 20),
            calendar: calendar,
            locale: Locale(identifier: "en_US"),
            weekStartsOnMonday: false
        )
        let mondayFirst = MonthGrid.layout(
            for: date(2026, 9, 20),
            calendar: calendar,
            locale: Locale(identifier: "en_US"),
            weekStartsOnMonday: true
        )
        #expect(sundayFirst.weekdaySymbols != mondayFirst.weekdaySymbols)
        // One fewer leading blank when the week starts on Monday and the month
        // starts on Tuesday.
        let sundayBlanks = sundayFirst.days.prefix { $0 == nil }.count
        let mondayBlanks = mondayFirst.days.prefix { $0 == nil }.count
        #expect(mondayBlanks == sundayBlanks - 1)
        let todayIndex = try #require(mondayFirst.todayIndex)
        #expect(mondayFirst.days[todayIndex] == 20)
    }

    @Test func februaryInALeapYearFillsTwentyNineDays() {
        let layout = MonthGrid.layout(
            for: date(2028, 2, 10),
            calendar: calendar,
            locale: Locale(identifier: "en_GB")
        )
        #expect(layout.days.compactMap { $0 }.count == 29)
    }

    // MARK: Events

    /// The Lock Screen strip has room for one event, so which one it picks is
    /// the whole design: what is running or still to come, and an all-day
    /// entry only when nothing timed is left.
    @Test func theLockScreenPicksTheEventStillToCome() throws {
        let allDay = CalendarSnapshot.Event(
            id: "all", title: "Film scans due",
            startDate: date(2026, 9, 21, hour: 0), endDate: date(2026, 9, 22, hour: 0),
            isAllDay: true, colorHex: nil
        )
        let morning = CalendarSnapshot.Event(
            id: "am", title: "Client shoot",
            startDate: date(2026, 9, 21, hour: 9), endDate: date(2026, 9, 21, hour: 11),
            isAllDay: false, colorHex: nil
        )
        let afternoon = CalendarSnapshot.Event(
            id: "pm", title: "Lens pickup",
            startDate: date(2026, 9, 21, hour: 14), endDate: date(2026, 9, 21, hour: 15),
            isAllDay: false, colorHex: nil
        )
        let events = [allDay, morning, afternoon]

        // Before anything starts: the first timed event.
        #expect(CalendarFormat.nextEvent(in: events, at: date(2026, 9, 21, hour: 8))?.id == "am")
        // While one is running: that one, not the next.
        #expect(CalendarFormat.nextEvent(in: events, at: date(2026, 9, 21, hour: 10))?.id == "am")
        // After it ends: the next one.
        #expect(CalendarFormat.nextEvent(in: events, at: date(2026, 9, 21, hour: 12))?.id == "pm")
        // Once the timed ones are over, the all-day entry is what is left.
        #expect(CalendarFormat.nextEvent(in: events, at: date(2026, 9, 21, hour: 20))?.id == "all")
        // A day with only an all-day entry shows it at any hour.
        #expect(CalendarFormat.nextEvent(in: [allDay], at: date(2026, 9, 21, hour: 8))?.id == "all")
        #expect(CalendarFormat.nextEvent(in: [], at: date(2026, 9, 21)) == nil)
    }

    /// The anchor is a fraction of the space the text block can occupy, and
    /// the offset is measured from the alignment stop it rounds to — that is
    /// what keeps a block dragged to an edge inside the widget.
    @Test func theAnchorPlacesTheTextInsideTheWidget() {
        let size = CGSize(width: 300, height: 150)
        let content = CGSize(width: 100, height: 40)
        let inset: CGFloat = 4
        // Top-left: sits at the stop, so no offset.
        let topLeading = PhotoWidgetSettings.Anchor(x: 0, y: 0)
        #expect(topLeading.offset(in: size, contentSize: content, inset: inset) == .zero)
        #expect(topLeading.alignment == .topLeading)
        // Bottom-right: also at a stop, and the alignment carries it.
        let bottomTrailing = PhotoWidgetSettings.Anchor(x: 1, y: 1)
        #expect(bottomTrailing.offset(in: size, contentSize: content, inset: inset) == .zero)
        #expect(bottomTrailing.alignment == .bottomTrailing)
        // A point between stops is offset from the nearest one, and never
        // past the free space.
        let middle = PhotoWidgetSettings.Anchor(x: 0.5, y: 0.5)
        #expect(middle.offset(in: size, contentSize: content, inset: inset) == .zero)
        let quarter = PhotoWidgetSettings.Anchor(x: 0.25, y: 0.25)
        let offset = quarter.offset(in: size, contentSize: content, inset: inset)
        #expect(offset.width > 0)
        #expect(offset.height > 0)
        #expect(offset.width <= size.width - content.width - inset * 2)
    }

    @Test func anchorsAreClampedAndReadAsAlignments() {
        #expect(PhotoWidgetSettings.Anchor(x: -3, y: 9) == PhotoWidgetSettings.Anchor(x: 0, y: 1))
        #expect(PhotoWidgetSettings.Anchor(x: 0.1, y: 0.5).isLeading)
        #expect(PhotoWidgetSettings.Anchor(x: 0.9, y: 0.5).isTrailing)
        #expect(!PhotoWidgetSettings.Anchor(x: 0.5, y: 0.5).isLeading)
    }

    /// A settings file from the version whose text sat in a corner opens where
    /// that corner was, instead of jumping to the middle.
    @Test func theOldCornerPlacementBecomesAnAnchor() throws {
        let legacy = """
        {"placement":"bottomLeading","showsTime":true,"timeSize":34}
        """
        let decoded = try JSONDecoder().decode(
            PhotoWidgetSettings.self, from: Data(legacy.utf8)
        )
        #expect(decoded.anchor == .bottomLeading)
        #expect(decoded.timeSize == 34)
        // Fields the old file never had fall back to their defaults.
        #expect(decoded.photoScale == 1)

        #expect(PhotoWidgetSettings.anchor(forLegacyPlacement: "center") == .center)
        #expect(PhotoWidgetSettings.anchor(forLegacyPlacement: "nonsense") == nil)
    }

    // MARK: Home Screen configuration

    private func snapshot(
        frames: Int,
        sourceId: String?,
        pixels: Int? = 1_600
    ) -> PhotoWidgetSnapshot {
        PhotoWidgetSnapshot(
            frames: (0..<frames).map {
                .init(assetId: "asset-\($0)", fileName: "frame-\($0).jpg")
            },
            generatedAt: .now,
            renderedPixels: pixels,
            sourceId: sourceId
        )
    }

    /// The menu out there and the screen in the app edit one set of settings,
    /// so an answer is taken in once. After that the app is free to change the
    /// same thing without a menu that has not moved undoing it.
    @Test func theHomeScreenAnswerIsAppliedOnceAndThenLetsTheAppWin() {
        var settings = PhotoWidgetSettings()
        let signature = PhotoWidgetIntentApplication.signature(
            photoId: nil, albumId: "ALB/L0/040", rotationRawValue: "every3Hours", dimming: 0.3
        )

        let firstApply = PhotoWidgetIntentApplication.apply(
            to: &settings,
            photoId: nil, photoLabel: nil,
            albumId: "ALB/L0/040", albumTitle: "Iceland",
            rotation: .every3Hours, dimming: 0.3,
            signature: signature
        )
        #expect(firstApply)
        #expect(settings.source == .album(collectionId: "ALB/L0/040", title: "Iceland"))
        #expect(settings.rotation == .every3Hours)
        #expect(settings.photoBrightness == -0.3)

        // The app then points the same widget at a photo.
        settings.source = .photo(assetId: "PIC/L0/001")

        // The menu still says the album, but it has not changed, so it is not
        // applied again and the app's newer word stands.
        let secondApply = PhotoWidgetIntentApplication.apply(
            to: &settings,
            photoId: nil, photoLabel: nil,
            albumId: "ALB/L0/040", albumTitle: "Iceland",
            rotation: .every3Hours, dimming: 0.3,
            signature: signature
        )
        #expect(!secondApply)
        #expect(settings.source == .photo(assetId: "PIC/L0/001"))

        // Changing the menu is a new answer, and that wins in turn.
        let newSignature = PhotoWidgetIntentApplication.signature(
            photoId: "PIC/L0/009", albumId: nil, rotationRawValue: nil, dimming: nil
        )
        #expect(
            PhotoWidgetIntentApplication.apply(
                to: &settings,
                photoId: "PIC/L0/009", photoLabel: "Sep 21",
                albumId: nil, albumTitle: nil,
                rotation: nil, dimming: nil,
                signature: newSignature
            )
        )
        #expect(settings.source == .photo(assetId: "PIC/L0/009"))
        // "As Set in ShotDex" answers nothing, so these are untouched.
        #expect(settings.rotation == .every3Hours)
        #expect(settings.photoBrightness == -0.3)
    }

    /// One photo beats a whole album when the menu answers both — the more
    /// specific answer is the one the user just gave.
    @Test func aChosenPhotoBeatsAChosenAlbum() {
        var settings = PhotoWidgetSettings()
        PhotoWidgetIntentApplication.apply(
            to: &settings,
            photoId: "PIC/L0/001", photoLabel: "Sep 21",
            albumId: "ALB/L0/040", albumTitle: "Iceland",
            rotation: nil, dimming: nil,
            signature: "photo-wins"
        )
        #expect(settings.source == .photo(assetId: "PIC/L0/001"))
    }

    /// A widget's own folder is used while it holds the source the settings
    /// name; otherwise the folder keyed by that album or photo.
    @Test func framesAreReadFromTheFolderThatHoldsTheSource() {
        let own = PhotoWidgetDesign.directoryName(id: "D1")
        let albumFolder = PhotoWidgetSnapshot.albumDirectoryName(albumId: "ALB/L0/040")

        let fromOwn = PhotoWidgetResolvedConfiguration.resolve(
            designId: "D1",
            source: .album(collectionId: "ALB/L0/040", title: "Iceland"),
            snapshot: { name in
                name == own ? self.snapshot(frames: 3, sourceId: "ALB/L0/040") : .empty
            }
        )
        #expect(fromOwn.frameDirectoryName == own)
        #expect(fromOwn.pendingSource == nil)

        // The widget's own folder holds something else now, so the shared one
        // is read instead.
        let fromShared = PhotoWidgetResolvedConfiguration.resolve(
            designId: "D1",
            source: .album(collectionId: "ALB/L0/040", title: "Iceland"),
            snapshot: { name in
                switch name {
                case own: self.snapshot(frames: 1, sourceId: "PIC/L0/001")
                case albumFolder: self.snapshot(frames: 4, sourceId: "ALB/L0/040")
                default: .empty
                }
            }
        )
        #expect(fromShared.frameDirectoryName == albumFolder)
        #expect(fromShared.pendingSource == nil)
    }

    @Test func aSourceWithoutFramesIsPending() throws {
        let resolved = PhotoWidgetResolvedConfiguration.resolve(
            designId: "D2",
            source: .photo(assetId: "PIC/L0/002"),
            snapshot: { _ in .empty }
        )
        let pending = try #require(resolved.pendingSource)
        #expect(pending.id == "PIC/L0/002")
        #expect(pending.kind == .photo)
        #expect(resolved.frameDirectoryName == PhotoWidgetSnapshot.assetDirectoryName(assetId: "PIC/L0/002"))
    }

    /// Frames written before snapshots recorded their source keep working
    /// rather than blanking a widget that has been fine all along.
    @Test func framesFromBeforeSourcesWereRecordedAreTrusted() {
        let resolved = PhotoWidgetResolvedConfiguration.resolve(
            designId: "D3",
            source: .album(collectionId: "ALB/L0/040", title: "Iceland"),
            snapshot: { name in
                name == PhotoWidgetDesign.directoryName(id: "D3")
                    ? self.snapshot(frames: 2, sourceId: nil)
                    : .empty
            }
        )
        #expect(resolved.frameDirectoryName == PhotoWidgetDesign.directoryName(id: "D3"))
        #expect(resolved.pendingSource == nil)
    }

    /// Two widgets wearing one design share its settings, so a second one
    /// with an untouched menu must not overwrite what the first chose — or
    /// the two would take turns rewriting the file for ever.
    @Test func anUntouchedMenuChangesNothing() {
        var settings = PhotoWidgetSettings()
        settings.source = .photo(assetId: "PIC/L0/001")
        settings.appliedIntentSignature = "PIC/L0/001|-|-|-"

        let changed = PhotoWidgetIntentApplication.apply(
            to: &settings,
            photoId: nil, photoLabel: nil,
            albumId: nil, albumTitle: nil,
            rotation: nil, dimming: nil,
            signature: "-|-|-|-"
        )
        #expect(!changed)
        #expect(settings.source == .photo(assetId: "PIC/L0/001"))
        #expect(settings.appliedIntentSignature == "PIC/L0/001|-|-|-")
    }

    @Test func aSignatureChangesWithEveryAnswer() {
        let base = PhotoWidgetIntentApplication.signature(
            photoId: nil, albumId: "A", rotationRawValue: nil, dimming: nil
        )
        #expect(base != PhotoWidgetIntentApplication.signature(
            photoId: nil, albumId: "B", rotationRawValue: nil, dimming: nil
        ))
        #expect(base != PhotoWidgetIntentApplication.signature(
            photoId: nil, albumId: "A", rotationRawValue: "daily", dimming: nil
        ))
        #expect(base != PhotoWidgetIntentApplication.signature(
            photoId: nil, albumId: "A", rotationRawValue: nil, dimming: 0.3
        ))
        #expect(base == PhotoWidgetIntentApplication.signature(
            photoId: nil, albumId: "A", rotationRawValue: nil, dimming: nil
        ))
    }

    /// The signature travels in the settings file, so the answer is not taken
    /// in twice across launches.
    @Test func theAppliedSignatureSurvivesAWriteAndRead() throws {
        var settings = PhotoWidgetSettings()
        settings.appliedIntentSignature = "photo|-|-|-"
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(PhotoWidgetSettings.self, from: data)
        #expect(decoded.appliedIntentSignature == "photo|-|-|-")
    }

    @Test func anAlbumFolderNameIsSafeToPutOnDisk() {
        let name = PhotoWidgetSnapshot.albumDirectoryName(albumId: "9F98-3C/L0/040")
        #expect(!name.contains("/"))
        #expect(name.hasPrefix("photo-widget-album-"))
        // Two albums never collide into one folder.
        #expect(name != PhotoWidgetSnapshot.albumDirectoryName(albumId: "9F98-3C/L0/041"))
    }

    @Test func theRenderQueueKeepsTheNewestAsksAndNoDuplicates() {
        let first = PhotoWidgetFrameRequest(albumId: "a", title: "A", requestedAt: date(2026, 9, 21, hour: 1))
        let second = PhotoWidgetFrameRequest(albumId: "b", title: "B", requestedAt: date(2026, 9, 21, hour: 2))
        let againA = PhotoWidgetFrameRequest(albumId: "a", title: "A renamed", requestedAt: date(2026, 9, 21, hour: 3))

        var queue = PhotoWidgetFrameRequests.merged([], adding: first)
        queue = PhotoWidgetFrameRequests.merged(queue, adding: second)
        #expect(queue.map(\.albumId) == ["b", "a"])

        queue = PhotoWidgetFrameRequests.merged(queue, adding: againA)
        #expect(queue.map(\.albumId) == ["a", "b"])
        #expect(queue.first?.title == "A renamed")

        // The queue is capped, oldest first out.
        var long: [PhotoWidgetFrameRequest] = []
        for index in 0..<12 {
            long = PhotoWidgetFrameRequests.merged(
                long,
                adding: PhotoWidgetFrameRequest(
                    albumId: "album-\(index)", title: "\(index)",
                    requestedAt: date(2026, 9, 21, hour: 1)
                ),
                limit: 8
            )
        }
        #expect(long.count == 8)
        #expect(long.first?.albumId == "album-11")
    }

    @Test func theAlbumCatalogFindsNamesWithoutAccentsOrCase() {
        let catalog = WidgetAlbumCatalog(
            albums: [
                .init(id: "1", title: "Đà Lạt", count: 40),
                .init(id: "2", title: "Iceland", count: 12),
            ],
            generatedAt: .now
        )
        #expect(catalog.matching("da lat").map(\.id) == ["1"])
        #expect(catalog.matching("ICE").map(\.id) == ["2"])
        #expect(catalog.matching("").count == 2)
        #expect(catalog.album(id: "2")?.title == "Iceland")
        #expect(catalog.album(id: "nope") == nil)
    }

    /// Every design reaches the Lock Screen now, and which face it wears
    /// there follows what it carries — never the clock, because the Lock
    /// Screen already has one.
    @Test func theLockScreenFaceFollowsWhatTheDesignCarries() {
        var settings = PhotoWidgetSettings()
        #expect(!settings.showsWeather)
        #expect(!settings.showsCalendar)
        settings.showsCalendar = true
        #expect(PhotoWidgetComponent.components(settings: settings).contains(.calendar))
        settings.showsWeather = true
        #expect(PhotoWidgetComponent.components(settings: settings).contains(.weather))
    }

    /// A widget left unrefreshed for a week must not show last week's
    /// meetings as this week's; a one-day file from before v3 covers its day.
    @Test func eventsAreOnlyOfferedForTheDaysTheyWereReadFor() {
        var snapshot = CalendarSnapshot(
            dayKey: WidgetSharedContainer.dayKey(for: date(2026, 9, 20), calendar: calendar),
            events: [],
            hasAccess: true,
            generatedAt: date(2026, 9, 20)
        )
        #expect(snapshot.events(on: date(2026, 9, 20), calendar: calendar) != nil)
        #expect(snapshot.events(on: date(2026, 9, 21), calendar: calendar) == nil)
        snapshot.dayCount = 7
        #expect(snapshot.events(on: date(2026, 9, 26), calendar: calendar) != nil)
        #expect(snapshot.events(on: date(2026, 9, 27), calendar: calendar) == nil)
    }

    @Test func anAllDayEventSaysSoInsteadOfATime() {
        let allDay = CalendarSnapshot.Event(
            id: "1", title: "Trip", startDate: date(2026, 9, 20, hour: 0),
            endDate: date(2026, 9, 21, hour: 0), isAllDay: true, colorHex: nil
        )
        #expect(CalendarFormat.timeString(for: allDay) == "All day")
    }

    // MARK: Weather

    @Test func temperatureFollowsTheUnitAsked() {
        let us = Locale(identifier: "en_US")
        let gb = Locale(identifier: "en_GB")
        #expect(WeatherFormat.temperatureString(celsius: 21.4, unit: .celsius, locale: us) == "21°")
        #expect(WeatherFormat.temperatureString(celsius: 100, unit: .fahrenheit, locale: gb) == "212°")
        // System follows the region, not the setting.
        #expect(WeatherFormat.temperatureString(celsius: 0, unit: .system, locale: gb) == "0°")
        #expect(WeatherFormat.temperatureString(celsius: 0, unit: .system, locale: us) == "32°")
    }

    @Test func highAndLowNeedBothEnds() {
        #expect(
            WeatherFormat.highLowString(
                highCelsius: 30, lowCelsius: 22, unit: .celsius
            ) == "H 30°  L 22°"
        )
        #expect(WeatherFormat.highLowString(highCelsius: 30, lowCelsius: nil, unit: .celsius) == nil)
    }

    @Test func conditionCodesBecomeWordsAndNightSymbols() {
        #expect(WeatherFormat.conditionName(code: 0) == "Clear")
        #expect(WeatherFormat.conditionName(code: 95) == "Thunderstorms")
        #expect(WeatherFormat.conditionName(code: 4242) == "—")
        #expect(WeatherFormat.symbolName(code: 0, isNight: false) == "sun.max.fill")
        #expect(WeatherFormat.symbolName(code: 0, isNight: true) == "moon.stars.fill")
    }

    @Test func aReadingGoesStaleRatherThanLying() {
        let reading = WeatherSnapshot(
            temperatureCelsius: 20, highCelsius: nil, lowCelsius: nil,
            conditionCode: 0, placeName: nil, isNight: false,
            updatedAt: date(2026, 9, 20, hour: 6)
        )
        #expect(!reading.isStale(at: date(2026, 9, 20, hour: 8)))
        // AC-46: seven hours after the last good fetch the widget says
        // "Weather out of date" instead of showing the old number.
        #expect(!reading.isStale(at: date(2026, 9, 20, hour: 11)))
        #expect(reading.isStale(at: date(2026, 9, 20, hour: 13)))
    }

    /// AC-47: a new design starts at −10 over the whole photo, no blur.
    @Test func effectsStartAtMinusTenOverTheWholePhoto() {
        let settings = PhotoWidgetSettings()
        #expect(settings.effectArea == .wholePhoto)
        #expect(settings.photoBrightness == -0.1)
        #expect(settings.photoBlur == 0)
    }

    /// AC-50: Smart colour reads the picture after Brightness — a white wash
    /// pulls towards 1, a black one multiplies.
    @Test func smartColourMeasuresThePhotoAfterBrightness() {
        let lifted = PhotoWidgetSettings.luma(0.5, brightness: 0.4)
        #expect(abs(lifted - 0.7) < 1e-9)
        #expect(lifted > 0.62)
        let dimmed = PhotoWidgetSettings.luma(0.5, brightness: -0.1)
        #expect(abs(dimmed - 0.45) < 1e-9)
        #expect(PhotoWidgetEffects.blurRadius(1, in: CGSize(width: 170, height: 170)) == 20)
        #expect(PhotoWidgetEffects.blurRadius(0.5, in: CGSize(width: 364, height: 170)) == 10)
    }

    /// Out-of-range numbers in the file are clamped, not trusted.
    @Test func effectValuesAreClampedOnDecode() throws {
        let json = #"{"photoBrightness": -3, "photoBlur": 7, "effectArea": "behindText"}"#
        let settings = try JSONDecoder().decode(PhotoWidgetSettings.self, from: Data(json.utf8))
        #expect(settings.photoBrightness == -0.6)
        #expect(settings.photoBlur == 1)
        #expect(settings.effectArea == .behindText)
    }

    /// AC-45: one WeatherKit call per three hours, whatever the number of
    /// widgets — the app fetches into one shared file.
    @Test func weatherIsFetchedEveryThreeHoursNotSooner() {
        let last = date(2026, 9, 20, hour: 6)
        #expect(WeatherSnapshot.isDue(lastReading: nil, now: last))
        #expect(!WeatherSnapshot.isDue(lastReading: last, now: last.addingTimeInterval(2 * 3600 + 59 * 60)))
        #expect(WeatherSnapshot.isDue(lastReading: last, now: last.addingTimeInterval(3 * 3600 + 60)))
    }

    @Test func backgroundRefreshIsAskedForThreeHoursAfterTheLastReading() {
        let last = date(2026, 9, 20, hour: 6)
        #expect(WeatherBackgroundRefresh.nextBeginDate(lastReading: nil, now: last) == last)
        #expect(WeatherBackgroundRefresh.nextBeginDate(lastReading: last, now: last.addingTimeInterval(3600))
            == last.addingTimeInterval(3 * 3600))
        // Already overdue: as soon as iOS allows, never in the past.
        let late = last.addingTimeInterval(5 * 3600)
        #expect(WeatherBackgroundRefresh.nextBeginDate(lastReading: last, now: late) == late)
    }

    // MARK: Designs

    @Test func aNewDesignCarriesTheTimeAndDateAndNothingElse() {
        let design = PhotoWidgetDesign.makeDefault()
        #expect(design.settings.showsTime)
        #expect(design.settings.showsDate)
        #expect(!design.settings.showsWeather)
        #expect(!design.settings.showsCalendar)
        #expect(PhotoWidgetComponent.components(settings: design.settings) == [.time, .date])
    }

    /// The id, not the name, is what a placed widget remembers — so renaming
    /// a design must not move its pictures or orphan the widget wearing it.
    @Test func aDesignsFolderFollowsItsIdNotItsName() {
        var design = PhotoWidgetDesign(id: "ABC", name: "Morning", settings: PhotoWidgetSettings())
        let before = design.directoryName
        design.name = "Evening"
        #expect(design.directoryName == before)
        #expect(design.directoryName == "photo-widget-ABC")
    }

    @Test func theFileKeepsOneEntryPerDesign() {
        var file = PhotoWidgetSettingsFile(designs: [
            PhotoWidgetDesign(id: "A", name: "A", settings: PhotoWidgetSettings()),
            PhotoWidgetDesign(id: "B", name: "B", settings: PhotoWidgetSettings()),
        ])
        #expect(file["A"].showsHighLow)
        file["A"].showsHighLow = false
        #expect(!file["A"].showsHighLow)
        // One design's edit leaves the others alone.
        #expect(file["B"].showsHighLow)
    }

    /// A widget placed before it was configured, and one whose design was
    /// deleted, both have to draw something rather than nothing.
    @Test func anUnknownDesignIdFallsBackToTheFirst() {
        let file = PhotoWidgetSettingsFile(designs: [
            PhotoWidgetDesign(id: "A", name: "First", settings: PhotoWidgetSettings()),
            PhotoWidgetDesign(id: "B", name: "Second", settings: PhotoWidgetSettings()),
        ])
        #expect(file.design(id: nil).name == "First")
        #expect(file.design(id: "gone").name == "First")
        #expect(file.design(id: "B").name == "Second")
    }

    // MARK: Migration off the four kinds

    /// Only the kinds the user actually put a photo on become designs. The
    /// other three were defaults nobody chose, and carrying them in would
    /// hand someone four rows they never made.
    @Test func onlyConfiguredKindsBecomeDesigns() throws {
        let data = Data("""
        {"byKind":{
          "clock":{"source":{"photo":{"assetId":"PIC/L0/001"}}},
          "weather":{"source":{"album":{"collectionId":"ALB/L0/040","title":"Iceland"}}},
          "calendar":{"source":{"none":{}}},
          "combined":{"source":{"none":{}}}
        }}
        """.utf8)
        let file = try #require(PhotoWidgetSettingsFile.migrated(from: data))
        #expect(file.designs.map(\.name) == ["Clock", "Weather"])
        #expect(file.designs[0].settings.source == .photo(assetId: "PIC/L0/001"))
    }

    /// What the kind used to imply becomes a stored flag, so a migrated
    /// Weather design still shows the weather.
    @Test func migrationStoresWhatTheKindUsedToImply() throws {
        let data = Data("""
        {"byKind":{
          "weather":{"source":{"photo":{"assetId":"P1"}}},
          "combined":{"source":{"photo":{"assetId":"P2"}}}
        }}
        """.utf8)
        let file = try #require(PhotoWidgetSettingsFile.migrated(from: data))
        let weather = try #require(file.designs.first { $0.name == "Weather" })
        #expect(weather.settings.showsWeather)
        #expect(!weather.settings.showsCalendar)
        let combined = try #require(file.designs.first { $0.name == "Time, Date and Weather" })
        #expect(combined.settings.showsWeather)
        #expect(combined.settings.showsCalendar)
    }

    /// A file where nothing was ever set up still has to answer a placed
    /// widget, so it comes back with one design rather than none.
    @Test func anEmptyLegacyFileStillYieldsOneDesign() throws {
        let data = Data(#"{"byKind":{}}"#.utf8)
        let file = try #require(PhotoWidgetSettingsFile.migrated(from: data))
        #expect(file.designs.count == 1)
    }

    @Test func aFileThatIsNotTheLegacyShapeDoesNotMigrate() {
        #expect(PhotoWidgetSettingsFile.migrated(from: Data("not json".utf8)) == nil)
    }

    /// A design's id is a fresh UUID, so a migration that is not written back
    /// mints different ids on every read. The store compares what it holds
    /// against what is on disk to pick up edits made in the Home Screen's
    /// menu; two reads that never agree made that comparison always true, and
    /// the app never went idle.
    @Test func migratingTwiceFromTheSameFileGivesTheSameIds() throws {
        let data = Data(#"{"byKind":{"clock":{"source":{"photo":{"assetId":"P1"}}}}}"#.utf8)
        let first = try #require(PhotoWidgetSettingsFile.migrated(from: data))
        let encoded = try JSONEncoder().encode(first)
        let reread = try JSONDecoder().decode(PhotoWidgetSettingsFile.self, from: encoded)
        #expect(reread == first)
        #expect(reread.designs.map(\.id) == first.designs.map(\.id))
    }

}
