import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

/// FS-03.09 — Color Mixer and Point Color are sidebar sections of their own,
/// each with a ↺ that puts back that section alone, in one history step.
struct EditorColorSectionResetTests {
    @MainActor private func controller() -> PhotoEditorController {
        PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
    }

    @MainActor @Test func mixerResetIsOneStepAndLeavesTheRestOfColor() {
        let c = controller()
        c.setMixerValue(0.4, band: .red, property: .hue)
        c.setMixerValue(-0.3, band: .blue, property: .saturation)
        c.setAdjustment(.saturation, value: 0.2)
        let depth = c.historyTimeline.count
        c.resetMixerSection()
        #expect(c.recipe.color.mixer == PhotoEditRecipe.identity.color.mixer)
        #expect(c.recipe.adjustments.saturation == 0.2, "Color's basic sliders are another section")
        #expect(c.historyTimeline.count == depth + 1)
    }

    @MainActor @Test func mixerResetOnACleanPhotoRecordsNothing() {
        let c = controller()
        let depth = c.historyTimeline.count
        c.resetMixerSection()
        #expect(c.historyTimeline.count == depth)
    }

    @MainActor @Test func blackAndWhiteResetsTheGrayMixerOnly() {
        let c = controller()
        c.setMixerValue(0.4, band: .red, property: .hue)
        c.setAdjustment(.blackAndWhite, value: 1)
        c.setGrayMixerValue(0.5, band: .green)
        c.resetMixerSection()
        #expect(c.recipe.color.grayMixer == PhotoEditRecipe.identity.color.grayMixer)
        #expect(c.recipe.color.mixer[.red][.hue] == 0.4, "the colour mixer is not the one showing")
    }

    @MainActor @Test func pointColorResetRemovesEveryPointInOneStep() {
        let c = controller()
        c.recipe.color.points = [
            PointColorAdjustment(referenceHue: 20, referenceSaturation: 0.5, referenceValue: 0.5, hueShift: 10),
            PointColorAdjustment(referenceHue: 200, referenceSaturation: 0.5, referenceValue: 0.5, hueShift: -10),
        ]
        let depth = c.historyTimeline.count
        c.removeAllPointColors()
        #expect(c.recipe.color.points.isEmpty)
        #expect(c.historyTimeline.count == depth + 1)
        c.removeAllPointColors()
        #expect(c.historyTimeline.count == depth + 1, "nothing left: no second step")
    }
}
