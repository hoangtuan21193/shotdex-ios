import CoreGraphics
@testable import ShotDex
import Testing

/// FS-18.01 §4 (AC-1, AC-4, AC-5): the window's minimum is its frame, and
/// pages fold under 1100pt — the numbers the views lay out by.
struct MacCompactLayoutTests {
    @Test(arguments: [
        (0.0, false),     // not measured yet: the wide layout
        (1024.0, true),   // the minimum
        (1099.0, true),
        (1100.0, false),  // the line itself is wide
        (1440.0, false),
    ])
    func foldsUnder1100(_ width: Double, _ compact: Bool) {
        #expect(MacCompactLayout.isCompact(windowWidth: width) == compact)
    }

    /// The main window's unified toolbar is 52pt: content 648 gives the 700 frame
    /// the boards draw.
    @Test func contentMinimumLeavesRoomForTheChrome() {
        #expect(MacWindowMinimum.contentHeight(frameHeight: MacWindowMetrics.minimumSize.height, chrome: 52) == 648)
    }

    /// Before the window is read (and in full screen, where the toolbar lies over
    /// the content) the whole minimum is the content's — never a negative chrome.
    @Test func unmeasuredOrOddChromeKeepsTheWholeMinimum() {
        #expect(MacWindowMinimum.contentHeight(frameHeight: 700, chrome: 0) == 700)
        #expect(MacWindowMinimum.contentHeight(frameHeight: 700, chrome: -20) == 700)
        #expect(MacWindowMinimum.contentHeight(frameHeight: 700, chrome: 900) == 0)
    }

    /// The minimum the spec names (01 §4 table).
    @Test func minimumIsTheSpecs() {
        #expect(MacWindowMetrics.minimumSize == CGSize(width: 1024, height: 700))
    }
}
