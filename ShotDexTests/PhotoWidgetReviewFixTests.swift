import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import ShotDex

/// The photo widget fixes left over from the v3 review: blocks that landed on
/// one another, album photos counted as new by capture date, and slider
/// readouts in four different units.
struct PhotoWidgetReviewFixTests {
    private let widget = CGSize(width: 338, height: 158)

    // MARK: Many widgets at once

    @Test func aTimelineStopsBeforeItsFourthPhoto() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let dates = (0..<60).map { start.addingTimeInterval(Double($0) * 60) }
        let quarter: (Date) -> Int? = { Int($0.timeIntervalSince(start)) / 900 }
        let shown = PhotoWidgetSnapshot.leadingDates(dates, showingAtMost: 3, frameIndex: quarter)
        #expect(shown.count == 45)
        // One photo for the hour, or none at all, costs nothing extra.
        #expect(PhotoWidgetSnapshot.leadingDates(dates, showingAtMost: 3) { _ in 0 }.count == 60)
        #expect(PhotoWidgetSnapshot.leadingDates(dates, showingAtMost: 3) { _ in nil }.count == 60)
    }

    @Test func aFrameIsDecodedForTheWidgetItFills() {
        let landscape = CGSize(width: 1600, height: 1200)
        let small = CGSize(width: 160, height: 160)
        // The short edge has to cover 160 pt at 3x: 480 px high, 640 wide.
        #expect(PhotoWidgetSnapshot.decodePixels(image: landscape, filling: small, scale: 3) == 640)
        #expect(PhotoWidgetSnapshot.decodePixels(image: landscape, filling: small, scale: 3, zoom: 2) == 1280)
        #expect(PhotoWidgetSnapshot.decodePixels(image: landscape, filling: small, scale: 3, zoom: 9) == 1600)
        #expect(PhotoWidgetSnapshot.decodePixels(image: .zero, filling: small, scale: 3) == 1600)
    }

    @Test func aSharedFolderIsAbandonedAfterTwoWeeksUnread() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        let day: TimeInterval = 24 * 3600
        #expect(!PhotoWidgetSnapshot.isAbandoned(lastUsed: now.addingTimeInterval(-13 * day), now: now))
        #expect(PhotoWidgetSnapshot.isAbandoned(lastUsed: now.addingTimeInterval(-15 * day), now: now))
        // A design's own folder is never up for this.
        #expect(!PhotoWidgetSnapshot.isSharedDirectory(named: PhotoWidgetDesign.directoryName(id: UUID().uuidString)))
        #expect(PhotoWidgetSnapshot.isSharedDirectory(named: PhotoWidgetSnapshot.assetDirectoryName(assetId: "A/L0/001")))
        #expect(PhotoWidgetSnapshot.isSharedDirectory(named: PhotoWidgetSnapshot.albumDirectoryName(albumId: "A/L0/040")))
    }

    @Test func tenWidgetsSetUpInOneGoAllStayQueued() {
        var queue: [PhotoWidgetFrameRequest] = []
        for index in 0..<10 {
            queue = PhotoWidgetFrameRequests.merged(
                queue, adding: PhotoWidgetFrameRequest(albumId: "\(index)", title: "", requestedAt: .distantPast)
            )
        }
        #expect(queue.count == 10)
    }

    @Test func oneUnreadableDesignDoesNotTakeTheOthers() throws {
        let file = PhotoWidgetSettingsFile(designs: [.makeDefault(name: "One"), .makeDefault(name: "Two")])
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(file)) as? [String: Any]
        )
        var designs = try #require(json["designs"] as? [Any])
        designs.insert("not a design", at: 1)
        json["designs"] = designs
        let decoded = try JSONDecoder().decode(
            PhotoWidgetSettingsFile.self, from: JSONSerialization.data(withJSONObject: json)
        )
        #expect(decoded.designs.map(\.name) == ["One", "Two"])
    }

    @Test func anAlbumThatLeftTheCatalogueKeepsItsName() {
        var settings = PhotoWidgetSettings()
        settings.source = .album(collectionId: "A/L0/040", title: "Iceland")
        PhotoWidgetIntentApplication.apply(
            to: &settings, photoId: nil, photoLabel: nil, albumId: "A/L0/040", albumTitle: nil,
            rotation: .daily, dimming: nil, signature: "s"
        )
        #expect(settings.source == .album(collectionId: "A/L0/040", title: "Iceland"))
        #expect(settings.rotation == .daily)
    }

    @Test func aTakenNameGetsTheNextNumber() {
        #expect(PhotoWidgetDesign.uniqueName("Beach", taken: []) == "Beach")
        #expect(PhotoWidgetDesign.uniqueName("Beach", taken: ["Beach", "Beach 2"]) == "Beach 3")
    }

    // MARK: Blocks kept apart

    @Test func blocksInDifferentColumnsAreLeftWhereTheyAre() {
        let left = CGRect(x: 0, y: 0, width: 100, height: 80)
        let right = CGRect(x: 200, y: 20, width: 100, height: 80)
        #expect(PhotoWidgetLayout.separated([left, right], in: widget) == [left, right])
    }

    @Test func aBlockThatMeetsOneAboveItIsPushedJustBelowIt() {
        let calendar = CGRect(x: 0, y: 0, width: 200, height: 90)
        let clock = CGRect(x: 40, y: 60, width: 120, height: 40)
        let result = PhotoWidgetLayout.separated([calendar, clock], in: widget)
        #expect(result[0] == calendar)
        #expect(result[1].minY == calendar.maxY)
        #expect(result[1].minX == clock.minX)
    }

    @Test func aBlockPushedPastTheBottomSlidesBackUpAndPushesTheOneAbove() {
        let top = CGRect(x: 0, y: 40, width: 200, height: 70)
        let bottom = CGRect(x: 0, y: 100, width: 200, height: 70)
        let result = PhotoWidgetLayout.separated([top, bottom], in: widget)
        #expect(result[1].maxY == widget.height)
        #expect(result[0].maxY == result[1].minY)
        #expect(!result[0].intersects(result[1]))
    }

    @Test func aChainOfThreeIsUntangledInOrder() {
        let a = CGRect(x: 0, y: 0, width: 150, height: 40)
        let b = CGRect(x: 10, y: 10, width: 150, height: 40)
        let c = CGRect(x: 20, y: 20, width: 150, height: 40)
        let result = PhotoWidgetLayout.separated([c, a, b], in: widget)
        #expect(result[1].minY == 0)
        #expect(result[2].minY == 40)
        #expect(result[0].minY == 80)
    }

    @Test func blocksThatDoNotTouchAreNotMoved() {
        let top = CGRect(x: 0, y: 0, width: 200, height: 40)
        let bottom = CGRect(x: 0, y: 100, width: 200, height: 40)
        #expect(PhotoWidgetLayout.separated([top, bottom], in: widget) == [top, bottom])
    }

    @Test func anAnchorPlacesABlockInTheRoomLeftOver() {
        let rects = PhotoWidgetLayout.anchoredRects(
            sizes: [CGSize(width: 100, height: 40), CGSize(width: 400, height: 40)],
            anchors: [.init(x: 1, y: 1), .init(x: 1, y: 0)],
            in: widget
        )
        #expect(rects[0] == CGRect(x: 238, y: 118, width: 100, height: 40))
        // Wider than the widget: pinned to the left, never pushed off it.
        #expect(rects[1].minX == 0)
    }

    /// A calendar line with a style of its own is drawn by a face of its
    /// own, told what the block's other lines take: it draws only what fits
    /// under them, nothing when nothing does, never a forced row over them.
    @Test func aStyledCalendarLineDrawsOnlyWhatFitsUnderItsBlock() {
        var settings = PhotoWidgetSettings()
        settings.showsCalendar = true
        let small = CGSize(width: 170, height: 170)
        func lines(_ above: CGFloat) -> Int {
            PhotoWidgetFace(
                date: .now, settings: settings, width: small.width, height: small.height,
                components: [.calendar], heightAboveList: above
            ).eventLines
        }
        let face = PhotoWidgetFace(date: .now, settings: settings, width: small.width, height: small.height)
        #expect(lines(small.height - 20 - face.eventLineHeight * 1.5) == 1) // 20: the margins every block keeps
        #expect(lines(small.height) == 0)
    }

    /// The room a calendar list gets is the real gap between the blocks it
    /// shares a column with, around the spot its anchor names — not the
    /// widget's height less everything else, which left an empty band above
    /// a centred clock and one "+9 more" row under it (sim, 13/12).
    @Test func theListGetsTheGapAroundItsAnchor() {
        let clock = CGRect(x: 60, y: 60, width: 60, height: 30)
        let dateAndSong = CGRect(x: 0, y: 110, width: 120, height: 48)
        let column: ClosedRange<CGFloat> = 0...150
        // Anchored at the top: everything above the clock.
        #expect(PhotoWidgetLayout.freeRoom(column: column, anchorY: 0, obstacles: [clock, dateAndSong], in: widget) == 0...60)
        // Anchored between the two: the gap between them.
        #expect(PhotoWidgetLayout.freeRoom(column: column, anchorY: 0.62, obstacles: [clock, dateAndSong], in: widget) == 90...110)
        // Anchored on the clock itself: the bigger of the gaps beside it.
        #expect(PhotoWidgetLayout.freeRoom(column: column, anchorY: 0.47, obstacles: [clock, dateAndSong], in: widget) == 0...60)
        // A block in another column is not in the way.
        #expect(PhotoWidgetLayout.freeRoom(column: 200...330, anchorY: 0, obstacles: [clock, dateAndSong], in: widget) == 0...158)
        // Placed inside its gap by the same fraction its anchor gives.
        #expect(PhotoWidgetLayout.placedY(height: 20, in: 0...60, anchorY: 0) == 0)
        #expect(PhotoWidgetLayout.placedY(height: 20, in: 0...60, anchorY: 1) == 40)
    }

    /// The calendar rows are "as wide as the text, at most the widget": a
    /// short row must not claim the whole width, and a long one must stop at
    /// the limit *and be cut there* — measured on the drawn pixels, because a
    /// row can report 100pt and still paint its text past it.
    @MainActor @Test func aRowIsAsWideAsItsTextAndALongOneIsCutAtTheLimit() throws {
        func row(_ text: String) -> some View {
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .lineLimit(1)
                .cappedWidth(100)
        }
        func width(_ text: String) -> CGFloat {
            UIHostingController(rootView: row(text))
                .sizeThatFits(in: CGSize(width: 300, height: 100)).width
        }
        #expect(width("Hi") < 40)
        let long = width(String(repeating: "Founding Day ", count: 10))
        #expect(long > 80 && long <= 100)

        let renderer = ImageRenderer(
            content: row(String(repeating: "Founding Day ", count: 10))
                .frame(width: 300, height: 30, alignment: .leading)
        )
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(Self.rightmostInkColumn(image) <= 101)
    }

    /// The last column with any opaque pixel, in the image's own pixels.
    private static func rightmostInkColumn(_ image: CGImage) -> Int {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var rightmost = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 20 && x > rightmost {
                rightmost = x
            }
        }
        return rightmost
    }

    @Test func theSmartColourIsJudgedWhereTheAnchorPutsTheBlock() {
        let corner = PhotoWidgetLayout.smartColorRect(anchor: .init(x: 1, y: 1), in: widget)
        #expect(abs(corner.minX - 169) < 0.001 && abs(corner.maxY - 158) < 0.001)
        #expect(abs(corner.width - 169) < 0.001 && abs(corner.height - 63.2) < 0.001)
        let topLeft = PhotoWidgetLayout.smartColorRect(anchor: .init(x: 0, y: 0), in: widget)
        #expect(topLeft.origin == .zero)
    }

    // MARK: New to the album

    @Test func aPhotoNotInTheLastListIsNewHoweverOldItsCaptureDate() {
        let recent = PhotoWidgetSnapshot.recentlyAdded(
            album: ["dropped-in-today-from-2019", "a", "b"],
            seen: ["a", "b"]
        )
        #expect(recent == ["dropped-in-today-from-2019"])
    }

    @Test func withNoEarlierListNothingCountsAsNew() {
        #expect(PhotoWidgetSnapshot.recentlyAdded(album: ["a", "b"], seen: nil).isEmpty)
    }

    @Test func aPhotoRemovedFromTheAlbumIsNotNew() {
        #expect(PhotoWidgetSnapshot.recentlyAdded(album: ["a"], seen: ["a", "gone"]).isEmpty)
    }

    // MARK: Readouts

    @Test func relativeValuesReadAsPercentages() {
        #expect(PhotoWidgetReadout.signedPercent(-0.1) == "\u{2212}10%")
        #expect(PhotoWidgetReadout.signedPercent(0) == "0%")
        #expect(PhotoWidgetReadout.signedPercent(0.2) == "+20%")
        #expect(PhotoWidgetReadout.percent(0.5) == "50%")
        #expect(PhotoWidgetReadout.percent(1.5) == "150%")
        #expect(PhotoWidgetReadout.percent(0, zero: "Off") == "Off")
        #expect(PhotoWidgetReadout.percent(0.3, zero: "Off") == "30%")
    }

    @Test func textSizesReadInPoints() {
        #expect(PhotoWidgetReadout.points(34) == "34 pt")
        #expect(PhotoWidgetReadout.points(17.6) == "18 pt")
    }
}
