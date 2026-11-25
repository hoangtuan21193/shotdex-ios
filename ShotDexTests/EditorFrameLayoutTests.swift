import CoreGraphics
import Testing
import ShotDexKit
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

    /// Row 23b: a Split View window near 700 puts the file name on the
    /// second row with the tools instead of squeezing it to ~28pt.
    @Test func narrowWindowMovesTheNameToTheSecondRow() {
        #expect(EditorFrameLayout.titleFitsOnToolbarRow(width: 1032))
        #expect(!EditorFrameLayout.titleFitsOnToolbarRow(width: 700))
        #expect(!EditorFrameLayout.titleFitsOnToolbarRow(width: 790))
        // The second row then holds the name at its minimum and the tools.
        let secondRow = EditorFrameLayout.edgeInset * 2 + EditorFrameLayout.titleMinWidth
            + EditorFrameLayout.groupGap + EditorFrameLayout.toolPickerWidth
        #expect(secondRow <= EditorLayoutMetrics.sidebarMinCanvasWidth)
        // Portrait 1032 keeps the tools centred over the photo; 700 with the
        // inspector cannot.
        #expect(EditorFrameLayout.toolsFitOverPhoto(width: 1032, showsInspector: true))
        #expect(!EditorFrameLayout.toolsFitOverPhoto(width: 700, showsInspector: true))
        #expect(EditorFrameLayout.toolsFitOverPhoto(width: 700, showsInspector: false))
    }

    /// Board `IP1_Edit`: the tools stand at x 408 on a 1376 window, the
    /// toolbar row at y 32; an 11" (1210) window gives the name what is left.
    @Test func toolsStandWhereTheBoardPutsThem() {
        let at1376 = EditorFrameLayout.edgeInset + EditorFrameLayout.leadingWidth
            + EditorFrameLayout.titleColumnWidth(width: 1376) + EditorFrameLayout.groupGap
        #expect(at1376 == 408)
        #expect(EditorFrameLayout.titleColumnWidth(width: 1210) - EditorFrameLayout.groupGap >= EditorFrameLayout.titleMinWidth)
        #expect(EditorFrameLayout.toolbarTop + 8 == 32)
    }

    /// Board `IP1_Edit`'s histogram foot: ISO · focal length · aperture ·
    /// shutter, only what the row knows.
    @Test func exifStripReadsTheRow() {
        var row = PhotoMetadata(assetId: "a", mediaType: 1, isFavorite: false, indexedAt: 0, exifStatus: "ok")
        #expect(EditorFrameLayout.exifStrip(nil).isEmpty)
        #expect(EditorFrameLayout.exifStrip(row).isEmpty)
        row.iso = 400
        row.focalLength = 56
        row.aperture = 1.4
        row.shutterSpeedSeconds = 1.0 / 250
        #expect(EditorFrameLayout.exifStrip(row) == ["ISO 400", "56 mm", "f/1.4", "1/250 s"])
        row.iso = nil
        row.shutterSpeedSeconds = 0.6
        #expect(EditorFrameLayout.exifStrip(row) == ["56 mm", "f/1.4", "0.6 s"])
    }

    @Test func lookAmountClampsWhatIsTyped() {
        #expect(EditorFrameLayout.lookAmount(typed: "80") == 80)
        #expect(EditorFrameLayout.lookAmount(typed: " 140 ") == 100)
        #expect(EditorFrameLayout.lookAmount(typed: "-5") == 0)
        #expect(EditorFrameLayout.lookAmount(typed: "75%") == 75)
        #expect(EditorFrameLayout.lookAmount(typed: "abc") == nil)
        #expect(EditorFrameLayout.lookAmount(typed: "") == nil)
    }

    /// Board `IP12_Save`: "DSCF4127.RAF · Photos Library · 9 adjustments".
    @Test func saveSubtitleCountsTheEdit() {
        var recipe = PhotoEditRecipe()
        #expect(EditorAdjustmentSummary.adjustmentCount(of: recipe) == 0)
        #expect(EditorFrameLayout.saveSubtitle(fileName: "DSCF4127.RAF", source: "Photos Library", adjustmentCount: 0)
            == "DSCF4127.RAF · Photos Library")
        recipe.adjustments.exposure = 0.65
        recipe.adjustments.contrast = 12
        recipe.filter = PhotoFilter.allCases.first { $0 != .original } ?? .original
        #expect(EditorAdjustmentSummary.adjustmentCount(of: recipe) == 3)
        let subtitle = EditorFrameLayout.saveSubtitle(fileName: "DSCF4127.RAF", source: "Photos Library", adjustmentCount: 9)
        #expect(subtitle.hasPrefix("DSCF4127.RAF · Photos Library · "))
        #expect(subtitle.contains("9"))
        #expect(EditorFrameLayout.saveSubtitle(fileName: nil, source: "Photos Library", adjustmentCount: 1).hasPrefix("Photos Library · "))
    }
}
