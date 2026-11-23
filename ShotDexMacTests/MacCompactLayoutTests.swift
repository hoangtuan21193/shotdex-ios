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
    /// the boards draw; the studio's hidden title bar is 32: 728 gives 760.
    @Test func contentMinimumLeavesRoomForTheChrome() {
        #expect(MacWindowMinimum.contentHeight(frameHeight: MacWindowMetrics.minimumSize.height, chrome: 52) == 648)
        #expect(MacWindowMinimum.contentHeight(frameHeight: MacVideoStudioWindow.minimumSize.height, chrome: 32) == 728)
    }

    /// Before the window is read (and in full screen, where the toolbar lies over
    /// the content) the whole minimum is the content's — never a negative chrome.
    @Test func unmeasuredOrOddChromeKeepsTheWholeMinimum() {
        #expect(MacWindowMinimum.contentHeight(frameHeight: 700, chrome: 0) == 700)
        #expect(MacWindowMinimum.contentHeight(frameHeight: 700, chrome: -20) == 700)
        #expect(MacWindowMinimum.contentHeight(frameHeight: 700, chrome: 900) == 0)
    }

    /// The minimums the spec names (01 §4 table).
    @Test func minimumsAreTheSpecs() {
        #expect(MacWindowMetrics.minimumSize == CGSize(width: 1024, height: 700))
        #expect(MacVideoStudioWindow.minimumSize == CGSize(width: 1180, height: 760))
    }

    /// The editor's toolbar at 1024: five icons take 130pt less than five words,
    /// what Hide Inspector, Revert to Original… and Done need to stay out of ».
    @Test func compactToolsAreNarrower() {
        #expect(MacEditorMetrics.compactToolsWidth <= MacEditorMetrics.toolsWidth - 130)
        #expect(MacEditorMetrics.compactToolsWidth == 5 * MacEditorMetrics.glyphCell.width + 12)
    }

    /// A narrow toolbar's words are the row's own, shorter, and keep the
    /// ellipsis that says a confirmation follows; others keep their toolbar words.
    @Test func narrowTitlesAreTheRowsFirstWords() {
        let narrow = MacCommand.revertToOriginal.narrowToolbarTitle
        #expect(narrow.count < MacCommand.revertToOriginal.title.count)
        #expect(MacCommand.revertToOriginal.title.hasPrefix(String(narrow.dropLast())))
        #expect(narrow.hasSuffix("…"))
        for command in MacCommand.allCases where command != .revertToOriginal {
            #expect(command.narrowToolbarTitle == command.toolbarTitle)
        }
    }

    /// Adjust keeps the photo under the overlaid inspector (AC-4); a tool that
    /// clicks on the photo fits it beside; a wide window or a closed inspector never pads.
    @Test(arguments: [
        (true, true, false, false),   // narrow, Adjust: overlay, photo keeps its width
        (true, true, true, true),     // narrow, Crop/Mask/Heal/Markup/eyedropper: photo beside
        (true, false, true, false),   // inspector closed: whole canvas
        (false, true, true, false),   // wide: the inspector is docked, nothing overlays
    ])
    func photoFitsBesideOnlyWhenAToolNeedsIt(_ compact: Bool, _ inspector: Bool, _ tool: Bool, _ expected: Bool) {
        #expect(MacCompactLayout.editorPhotoFitsBesideInspector(isCompact: compact, showsInspector: inspector,
                                                                 toolWorksOnPhoto: tool) == expected)
    }
}
