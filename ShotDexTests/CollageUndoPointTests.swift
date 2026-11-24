import Testing
@testable import ShotDex

/// FS-21.02b §2 (row 22g3): an edit made of many small changes — a slider
/// drag, the colour picker, typing a title — is one undo step, and a touch
/// that changed nothing leaves no step behind (no empty Undo, no "Discard
/// changes?" on Close, Redo kept).
@MainActor
@Suite struct CollageUndoPointTests {
    private func model() -> CollageEditorModel {
        let dependencies = AppDependencies.preview()
        return CollageEditorModel(
            photos: [],
            photoLibrary: dependencies.photoLibrary,
            indexPipeline: dependencies.indexPipeline,
            overlayFontRecents: dependencies.overlayFontRecents,
            presetStore: dependencies.collagePresets
        )
    }

    @Test func aTouchThatChangesNothingLeavesNoStep() {
        let collage = model()
        collage.recordUndoPoint()
        collage.dropUndoPointIfUnchanged()
        #expect(!collage.hasEdits)
        #expect(!collage.canUndo)
    }

    @Test func aDragIsOneStep() {
        let collage = model()
        let before = collage.recipe.gutter
        collage.recordUndoPoint()
        collage.setGutter(0.01)
        collage.setGutter(0.03)
        collage.setGutter(0.05)
        collage.dropUndoPointIfUnchanged()
        #expect(collage.hasEdits)
        collage.undo()
        #expect(collage.recipe.gutter == before)
        #expect(!collage.canUndo)
    }

    @Test func aDroppedStepKeepsRedo() {
        let collage = model()
        collage.setPolaroid(true)
        collage.undo()
        #expect(collage.canRedo)
        collage.recordUndoPoint()
        collage.dropUndoPointIfUnchanged()
        #expect(collage.canRedo)
    }

    @Test func aTitleTypedAndErasedLeavesNothing() throws {
        let collage = model()
        // Focus, first keystroke adds the title (inside the open step),
        // erase it, leave the field.
        collage.recordUndoPoint()
        collage.addTextOverlay("H")
        let id = try #require(collage.selectedOverlayID)
        collage.updateSelectedOverlay { $0.text = "" }
        collage.removeOverlayIfEmpty(id)
        collage.dropUndoPointIfUnchanged()
        #expect(collage.recipe.overlays.isEmpty)
        #expect(!collage.hasEdits)
    }

    @Test func aTitleTypedIsOneUndo() {
        let collage = model()
        collage.recordUndoPoint()
        collage.addTextOverlay("H")
        collage.updateSelectedOverlay { $0.text = "Hello" }
        collage.dropUndoPointIfUnchanged()
        #expect(collage.recipe.overlays.map(\.text) == ["Hello"])
        collage.undo()
        #expect(collage.recipe.overlays.isEmpty)
        #expect(!collage.canUndo)
    }
}
