import Foundation
import Testing
@testable import ShotDex

/// FS-18.04 §5f: media dropped on the Mac timeline goes in at a seam — no
/// clip cut, one undo step — and a locked Video lane takes nothing.
@MainActor
struct VideoInsertAtBoundaryTests {
    private static let pick = VideoMediaPick(assetID: "fixture-dropped", kind: .photo, duration: nil)

    @Test func dropGoesInAtTheSeamWithoutCutting() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(3))
        let before = model.recipe.clips.map(\.id)
        model.insertMedia([Self.pick], atBoundary: 1)
        #expect(model.recipe.clips.count == 4)
        #expect(model.recipe.clips[1].assetID == "fixture-dropped")
        // The clips on either side are whole: nothing was cut.
        #expect([model.recipe.clips[0].id, model.recipe.clips[2].id, model.recipe.clips[3].id] == before)
    }

    @Test func oneUndoStepTakesTheDropBack() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(3))
        let before = model.recipe.clips.map(\.id)
        model.insertMedia([Self.pick, VideoMediaPick(assetID: "fixture-dropped-2", kind: .photo, duration: nil)], atBoundary: 3)
        #expect(model.recipe.clips.count == 5)
        #expect(model.recipe.clips.suffix(2).map(\.assetID) == ["fixture-dropped", "fixture-dropped-2"])
        model.undo()
        #expect(model.recipe.clips.map(\.id) == before)
    }

    @Test func aLockedVideoLaneTakesNothing() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(2))
        model.toggleLaneLock(.video)
        model.insertMedia([Self.pick], atBoundary: 1)
        #expect(model.recipe.clips.count == 2)
    }

    @Test func aSeamPastTheEndAppends() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(2))
        model.insertMedia([Self.pick], atBoundary: 99)
        #expect(model.recipe.clips.last?.assetID == "fixture-dropped")
    }
}
