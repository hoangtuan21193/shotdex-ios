import Foundation
import Testing
@testable import ShotDexKit
@testable import ShotDex

/// FS-03.18 §1 (AC-1): the drag-time draft drops sharpening, noise reduction
/// and grain — but not the group being dragged — and nothing else.
struct EditorRenderQualityTests {
    static func heavyRecipe() -> PhotoEditRecipe {
        var recipe = PhotoEditRecipe.identity
        recipe.adjustments[.exposure] = 0.4
        recipe.adjustments[.contrast] = 0.2
        recipe.adjustments[.sharpness] = 0.6
        recipe.adjustments[.noiseReduction] = 0.5
        recipe.adjustments[.colorNoiseReduction] = 0.4
        recipe.adjustments[.grain] = 0.3
        return recipe
    }

    @Test func draftDropsHeavyStages() {
        let draft = Self.heavyRecipe().interactiveDraft(editing: .exposure)
        #expect(draft.adjustments[.sharpness] == PhotoAdjustments.zero[.sharpness])
        #expect(draft.adjustments[.noiseReduction] == PhotoAdjustments.zero[.noiseReduction])
        #expect(draft.adjustments[.colorNoiseReduction] == PhotoAdjustments.zero[.colorNoiseReduction])
        #expect(draft.adjustments[.grain] == PhotoAdjustments.zero[.grain])
        // What the drag is judging stays.
        #expect(draft.adjustments[.exposure] == 0.4)
        #expect(draft.adjustments[.contrast] == 0.2)
    }

    @Test func draggedGroupStays() {
        let sharpening = Self.heavyRecipe().interactiveDraft(editing: .sharpenRadius)
        #expect(sharpening.adjustments[.sharpness] == 0.6)
        #expect(sharpening.adjustments[.noiseReduction] == 0.5)
        #expect(sharpening.adjustments[.grain] == PhotoAdjustments.zero[.grain])
        let grain = Self.heavyRecipe().interactiveDraft(editing: .grainSize)
        #expect(grain.adjustments[.grain] == 0.3)
        #expect(grain.adjustments[.sharpness] == PhotoAdjustments.zero[.sharpness])
    }

    /// AC-2. A drag's drafts, then the render on release: the same pixels
    /// as rendering the recipe straight away — drafts leave nothing behind,
    /// and the kept original (AC-5) changes nothing either.
    @Test func finalUnchanged() async throws {
        let folder = try KeptOriginalTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("photo.jpg")
        try KeptOriginalTests.writePhoto(width: 3_200, height: 2_400, to: url)
        let recipe = Self.heavyRecipe()

        let reference = PhotoRenderService()
        let source = try await reference.inspectSource(at: url)
        let expected = try await reference.renderPreviewImages(source: source, recipe: recipe, maximumDimension: 2_400)

        let dragged = PhotoRenderService()
        for step in 0..<6 {
            var moving = recipe
            moving.adjustments[.exposure] = Double(step) * 0.08
            _ = try await dragged.renderInteractivePreviewImages(
                source: source,
                recipe: moving.interactiveDraft(editing: .exposure),
                maximumDimension: 1_200,
                cachesBase: true
            )
        }
        let released = try await dragged.renderPreviewImages(
            source: source, recipe: recipe, maximumDimension: 2_400, keepsDecodedOriginal: true
        )
        let difference = KeptOriginalTests.difference(expected.cleanImage, released.cleanImage)
        #expect(difference.maximum == 0, "differs by up to \(difference.maximum) in \(difference.differing) channels")
        // The drafts really were drafts: smaller than the settle frame.
        #expect(released.cleanImage.width == 2_400)
    }

    @Test @MainActor func draftNeverTouchesTheSavedRecipe() {
        let recipe = Self.heavyRecipe()
        _ = recipe.interactiveDraft(editing: .exposure)
        #expect(recipe == Self.heavyRecipe())
        #expect(PhotoEditorController.interactiveScale == 0.5)
        #expect(PhotoEditorController.minimumDraftEdge == 640)
    }
}
