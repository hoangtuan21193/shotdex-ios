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

    /// A calendar list at the top and the clock, date and song anchored
    /// elsewhere share one small widget: the list must leave the other blocks
    /// their room, or the rows are drawn over them (seen on the sim with nine
    /// events, 13/12). Worked out from the settings, because WidgetKit draws
    /// once and cannot measure the other blocks first.
    @Test func theCalendarListLeavesRoomForTheBlocksAnchoredElsewhere() throws {
        var settings = PhotoWidgetSettings()
        settings.showsCalendar = true
        settings.showsMusic = true
        settings.componentAnchors = [
            PhotoWidgetComponent.calendar.rawValue: .init(x: 0, y: 0),
            PhotoWidgetComponent.time.rawValue: .init(x: 0.5, y: 0.5),
        ]
        let small = CGSize(width: 170, height: 170)
        let groups = PhotoWidgetLayout.groups(
            PhotoWidgetComponent.components(settings: settings),
            anchors: settings.componentAnchorsByComponent,
            blockAnchor: settings.anchor
        ).map(\.components)
        let calendarGroup = try #require(groups.firstIndex(of: [.calendar]))
        let elsewhere = PhotoWidgetArrangedFace<EmptyView>.heightOfOtherGroups(
            groups, except: calendarGroup, date: .now, settings: settings, size: small
        )
        #expect(elsewhere > 60)

        func lines(_ above: CGFloat) -> Int {
            PhotoWidgetFace(
                date: .now, settings: settings, width: small.width, height: small.height,
                components: [.calendar], heightAboveList: above
            ).eventLines
        }
        #expect(lines(elsewhere) < lines(0))
        let face = PhotoWidgetFace(date: .now, settings: settings, width: small.width, height: small.height)
        #expect(CGFloat(lines(elsewhere)) * face.eventLineHeight + elsewhere <= small.height)

        // A playing song draws its buttons, a taller row than "Music is
        // off": the estimate has to see the same song the block draws.
        let playing = PhotoWidgetArrangedFace<EmptyView>.heightOfOtherGroups(
            groups, except: calendarGroup, date: .now, settings: settings, size: small,
            music: .sample
        )
        #expect(playing > elsewhere)

        // With almost no room left, one row ("+N more") rather than the two
        // a widget with nothing else would get.
        #expect(lines(small.height - 20 - face.eventLineHeight * 1.5) == 1) // 20: the margins every block keeps
        // And none at all when nothing fits: "+N more" would cover them too.
        #expect(lines(small.height) == 0)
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
