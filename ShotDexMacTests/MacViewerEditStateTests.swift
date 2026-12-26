@testable import ShotDex
import ShotDexKit
import Testing

/// FS-18.02 §6: when the viewer's inspector has an Edits section.
@Suite struct MacViewerEditStateTests {
    typealias Edits = PhotoReverter.Edits

    @Test func photoAsItCameShowsNothing() {
        #expect(MacViewerEditState(Edits(), keepsRecipe: true) == nil)
        #expect(MacViewerEditState(Edits(), keepsRecipe: false) == nil)
    }

    @Test func folderPhotoShowsItsRecipe() throws {
        let state = try #require(MacViewerEditState(Edits(inShotDex: true), keepsRecipe: true))
        #expect(state.inShotDex && !state.inPhotos)
    }

    /// A Photos-library picture: the edit Photos holds shows, the editor's unfinished draft does not.
    @Test func photosPictureShowsWhatPhotosHolds() throws {
        let state = try #require(MacViewerEditState(Edits(inPhotos: true), keepsRecipe: false))
        #expect(state.inPhotos && !state.inShotDex)
        #expect(MacViewerEditState(Edits(inShotDex: true), keepsRecipe: false) == nil)
        let both = try #require(MacViewerEditState(Edits(inPhotos: true, inShotDex: true), keepsRecipe: false))
        #expect(both.inPhotos && !both.inShotDex)
    }

    /// A photo in Photos and in a folder says both.
    @Test func photoInBothPlacesShowsBoth() throws {
        let state = try #require(MacViewerEditState(Edits(inPhotos: true, inShotDex: true), keepsRecipe: true))
        #expect(state.inPhotos && state.inShotDex)
    }
}
