import CoreGraphics
import Testing
@testable import ShotDex

/// The editor in the iPad frame (FS-21.02 §4–§5, AC-33, AC-72, AC-73).
struct EditorFrameLayoutTests {
    @Test func onlyThePadFrameGetsIt() {
        #expect(EditorFrameLayout.applies(isPad: true, isDuoInner: false, isWideEditor: true))
        #expect(!EditorFrameLayout.applies(isPad: true, isDuoInner: false, isWideEditor: false))
        #expect(!EditorFrameLayout.applies(isPad: false, isDuoInner: true, isWideEditor: true))
        #expect(!EditorFrameLayout.applies(isPad: false, isDuoInner: false, isWideEditor: true))
    }

    @Test func toolsAreTheBoardsFiveWithoutPresets() {
        #expect(EditorFrameLayout.tools == [.edit, .crop, .mask, .heal, .markup])
        #expect(EditorFrameLayout.toolPickerWidth == 386)
    }

    @Test func landscapeKeepsOneRowAndPortraitGivesTheToolsTheirOwn() {
        #expect(EditorFrameLayout.toolsFitOnToolbarRow(width: 1376))
        #expect(!EditorFrameLayout.toolsFitOnToolbarRow(width: 1032))
        // An 11" iPad in landscape (1210) still fits.
        #expect(EditorFrameLayout.toolsFitOnToolbarRow(width: 1210))
    }

    @Test func secondRowStillFitsTheNarrowestWideEditor() {
        // 700 is the wide editor's floor (`sidebarMinCanvasWidth`).
        let row = EditorFrameLayout.edgeInset * 2 + EditorFrameLayout.leadingWidth
            + EditorFrameLayout.groupGap + EditorFrameLayout.trailingWidth
        #expect(row <= EditorLayoutMetrics.sidebarMinCanvasWidth)
    }

    @Test func sidebarFloatsWhenThePhotoWouldBeTooNarrow() {
        // Landscape 13": 1376 − 320 − 360 = 696 → side by side.
        #expect(!EditorFrameLayout.sidebarOverlaysPhoto(windowWidth: 1376, showsInspector: true))
        // Portrait 13": 1032 − 680 = 352 → floats; without the inspector it fits.
        #expect(EditorFrameLayout.sidebarOverlaysPhoto(windowWidth: 1032, showsInspector: true))
        #expect(!EditorFrameLayout.sidebarOverlaysPhoto(windowWidth: 1032, showsInspector: false))
        #expect(EditorFrameLayout.sidebarOverlaysPhoto(windowWidth: 700, showsInspector: false))
    }

    @Test func subtitleLeavesOutWhatItDoesNotKnow() {
        let full = EditorFrameLayout.subtitle(source: "Photos Library", camera: "Fujifilm X-T5", index: 2, count: 48)
        #expect(full.hasPrefix("Photos Library · Fujifilm X-T5 · "))
        #expect(full.contains("3"))
        #expect(EditorFrameLayout.subtitle(source: "Photos Library", camera: nil, index: 0, count: 1) == "Photos Library")
        #expect(EditorFrameLayout.subtitle(source: nil, camera: nil, index: nil, count: 1).isEmpty)
    }
}
