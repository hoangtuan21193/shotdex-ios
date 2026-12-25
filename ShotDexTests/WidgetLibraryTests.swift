import Foundation
import Testing
@testable import ShotDex

/// Making and keeping several widgets (FS-08.05 AC-70…AC-78).
struct WidgetLibraryTests {
    // MARK: New Widget

    @Test func aNewWidgetCarriesExactlyTheChosenParts() {
        let design = PhotoWidgetDesign.make(parts: [.calendar, .music])
        #expect(PhotoWidgetPart.parts(of: design.settings) == [.calendar, .music])
        #expect(design.settings.source == .none)
        #expect(design.name == "Calendar and Music")
    }

    @Test func everyPartTurnsOnOnlyItself() {
        for part in PhotoWidgetPart.allCases where part != .photo {
            #expect(PhotoWidgetPart.parts(of: PhotoWidgetSettings(parts: [part])) == [part])
        }
        // The photo is picked in the editor; until then there is none.
        #expect(PhotoWidgetPart.parts(of: PhotoWidgetSettings(parts: [.photo])).isEmpty)
    }

    @Test func namesFollowThePartsAndNeverRepeat() {
        #expect(PhotoWidgetDesign.make(parts: [.calendar]).name == "Calendar")
        #expect(PhotoWidgetDesign.make(parts: [.calendar], taken: ["Calendar"]).name == "Calendar 2")
        #expect(PhotoWidgetDesign.make(parts: [.music, .photo]).name == "Photo and Music")
        #expect(PhotoWidgetDesign.make(parts: [.photo, .time, .date]).name == "My Widget")
    }

    /// The event list and the lines under it do not start on one another.
    @Test func theCalendarStartsAtTheTopAndTheRestAtTheBottom() {
        let settings = PhotoWidgetSettings(parts: [.calendar, .music])
        #expect(settings.anchor(for: .calendar).y == 0)
        #expect(settings.anchor(for: .music).y > 0.5)
        #expect(PhotoWidgetSettings(parts: [.calendar]).anchor(for: .calendar).y == 0)
        // Two lines fill the height: the list goes beside them.
        #expect(PhotoWidgetSettings(parts: [.calendar, .time, .weather]).anchor(for: .calendar).x == 1)
    }

    // MARK: The list

    @Test func theSecondLineListsThePartsUnlessItRepeatsTheName() {
        var design = PhotoWidgetDesign.make(parts: [.calendar])
        #expect(design.partsSummary == nil)
        design.name = "Work"
        #expect(design.partsSummary == "Calendar")
        var photo = PhotoWidgetDesign.make(parts: [.photo, .time, .date])
        photo.settings.source = .photo(assetId: "A")
        #expect(photo.partsSummary == "Photo · Time · Date")
    }

    @Test func editingOneWidgetLeavesTheOthersAlone() {
        let calendar = PhotoWidgetDesign.make(parts: [.calendar])
        let music = PhotoWidgetDesign.make(parts: [.music])
        var file = PhotoWidgetSettingsFile(designs: [calendar, music])
        file[calendar.id].source = .photo(assetId: "A")
        file[calendar.id].textColorHex = "#FF0000"
        file[calendar.id].showsTime = true
        #expect(file.design(id: music.id) == music)
    }

    @Test func deletingAWidgetTakesItsPicturesWithIt() throws {
        let manager = FileManager.default
        let container = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? manager.removeItem(at: container) }
        for id in ["A", "B"] {
            let folder = container.appendingPathComponent(PhotoWidgetDesign.directoryName(id: id))
            let thumbnail = PhotoWidgetThumbnail.url(id: id, in: container)
            for directory in [folder, thumbnail.deletingLastPathComponent()] {
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try Data([1]).write(to: folder.appendingPathComponent("frame.jpg"))
            try Data([1]).write(to: thumbnail)
        }
        PhotoWidgetSettingsStore.removeFiles(of: "A", in: container)
        #expect(!manager.fileExists(atPath: container.appendingPathComponent("photo-widget-A").path))
        #expect(!manager.fileExists(atPath: PhotoWidgetThumbnail.url(id: "A", in: container).path))
        #expect(manager.fileExists(atPath: container.appendingPathComponent("photo-widget-B/frame.jpg").path))
        #expect(manager.fileExists(atPath: PhotoWidgetThumbnail.url(id: "B", in: container).path))
    }

    /// A placed widget whose saved one is gone shows the first that is left.
    @Test func aPlacedWidgetFallsBackToTheFirstOneLeft() {
        let calendar = PhotoWidgetDesign.make(parts: [.calendar])
        let music = PhotoWidgetDesign.make(parts: [.music])
        #expect(PhotoWidgetSettingsFile(designs: [music]).design(id: calendar.id) == music)
        #expect(PhotoWidgetSettingsFile(designs: [calendar, music]).design(id: music.id) == music)
    }

    /// The picture Edit Widget shows is really drawn, and small.
    @MainActor
    @Test func theEditWidgetPictureIsDrawn() throws {
        let design = PhotoWidgetDesign.make(parts: [.time, .date])
        let data = try #require(WidgetFaceThumbnail.jpegData(for: design, content: WidgetFaceContent()))
        #expect(data.count > 1_000)
        #expect(data.count < 60_000)
    }
}
