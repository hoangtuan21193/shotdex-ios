import Testing
@testable import ShotDex

/// FS-03.07 §4 (D4, AC-1/AC-2) and FS-21 AC-39: the Resize button says the
/// whole job, on the phone's pinned button and the iPad toolbar alike.
struct ResizeActionTitleTests {
    @Test func sayingDeleteOriginalsWhenItDoes() {
        #expect(ResizeActionTitle.title(photoCount: 8, deletesOriginals: true) == "Resize 8 Photos and Delete Originals")
        #expect(ResizeActionTitle.title(photoCount: 1, deletesOriginals: true) == "Resize and Delete Original")
    }

    /// AC-39 / AC-2: the switch off → the plain words, at once.
    @Test func plainWordsWhenItKeepsThem() {
        #expect(ResizeActionTitle.title(photoCount: 8, deletesOriginals: false) == "Resize 8 Photos")
        #expect(ResizeActionTitle.title(photoCount: 1, deletesOriginals: false) == "Save to Photos")
    }
}
