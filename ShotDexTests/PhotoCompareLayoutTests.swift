import CoreGraphics
import Testing
@testable import ShotDex

/// Compare puts its two panes side by side or stacked, whichever draws the
/// group's photos bigger (FS-06 §7.6).
@MainActor
struct PhotoCompareLayoutTests {

    @Test func twoThumbnailTapsReplaceBothPhotos() {
        var selection = DuplicatePaneSelection()
        let first = selection.pick("3", in: ["1", "2"])
        #expect(first == ["3", "2"])
        #expect(selection.target == 1)
        let second = selection.pick("4", in: first)
        #expect(second == ["3", "4"])
        #expect(selection.target == 0)
    }

    @Test func tappingDisplayedThumbnailTargetsThatPaneWithoutSwapping() {
        var selection = DuplicatePaneSelection()
        let pair = ["3", "4"]
        let same = selection.pick("4", in: pair)
        #expect(same == pair)
        let next = selection.pick("1", in: same)
        #expect(next == ["3", "1"])
    }

    @Test func arrowsSkipTheOtherPaneAndWrapInEitherDirection() {
        let all = ["1", "2", "3", "4"]
        let pair = ["1", "2"]
        #expect(DuplicatePaneSelection.neighbor(in: all, pair: pair, slot: 0, delta: 1) == "3")
        #expect(DuplicatePaneSelection.neighbor(in: all, pair: pair, slot: 1, delta: -1) == "4")
        #expect(DuplicatePaneSelection.neighbor(in: all, pair: pair, slot: 0, delta: -1) == "4")
        #expect(DuplicatePaneSelection.neighbor(in: pair, pair: pair, slot: 1, delta: 1) == nil)
    }

    private func sideBySide(_ width: CGFloat, _ height: CGFloat, _ aspects: [CGFloat]) -> Bool {
        PhotoCompareScreen.placesSideBySide(in: CGSize(width: width, height: height), aspects: aspects,
                                            sideSpacing: 8, stackSpacing: 6)
    }

    @Test func portraitPhotosSitSideBySideOnTheUprightDuo() {
        // Duo inner held upright: 669pt wide less the 8pt gutters.
        #expect(sideBySide(653, 760, [3.0 / 4, 3.0 / 4]))
    }

    @Test func landscapePhotosStackOnTheUprightDuo() {
        #expect(!sideBySide(653, 760, [4.0 / 3, 4.0 / 3]))
    }

    @Test func iPhoneStacksEvenPortraitPhotos() {
        // 386 × 620 on an iPhone 17: two 3:4 photos are bigger one above the other.
        #expect(!sideBySide(386, 620, [3.0 / 4, 3.0 / 4]))
    }

    @Test func wideScreensKeepSideBySide() {
        // Duo inner open flat and iPad landscape, landscape photos.
        #expect(sideBySide(935, 470, [4.0 / 3, 3.0 / 2]))
        #expect(sideBySide(1360, 800, [3.0 / 2, 3.0 / 2]))
    }

    @Test func theWholeGroupDecidesNotOnePair() {
        // One landscape photo among five portraits does not flip the layout.
        #expect(sideBySide(653, 760, [0.75, 0.75, 0.75, 0.75, 0.75, 4.0 / 3]))
    }

    @Test func noRoomYetFallsBackToTheScreenShape() {
        #expect(!sideBySide(0, 0, [0.75, 0.75]))
        #expect(sideBySide(900, 400, []))
    }
}
