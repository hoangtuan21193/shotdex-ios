import CoreGraphics
import Testing
@testable import ShotDex

/// FS-02 §8 D2 — swipe-down to close: the fade, the shrink and the release.
struct ViewerDismissDragTests {

    @Test func atRestNothingMovesOrFades() {
        let drag = ViewerDismissDrag(translation: .zero, containerHeight: 874)
        #expect(!drag.isActive)
        #expect(drag.progress == 0)
        #expect(drag.backgroundOpacity == 1)
        #expect(drag.chromeOpacity == 1)
        #expect(drag.photoScale == 1)
        #expect(drag.photoOffset == .zero)
    }

    @Test func backgroundFadesInProportionToTheDrag() {
        let quarter = ViewerDismissDrag(translation: CGSize(width: 0, height: 76.475), containerHeight: 874)
        #expect(abs(quarter.progress - 0.25) < 0.0001)
        #expect(abs(quarter.backgroundOpacity - 0.75) < 0.0001)
        let half = ViewerDismissDrag(translation: CGSize(width: 0, height: 305.9), containerHeight: 874)
        #expect(half.backgroundOpacity == 0)
        #expect(half.photoScale == ViewerDismissDrag.minimumScale)
        let past = ViewerDismissDrag(translation: CGSize(width: 0, height: 2000), containerHeight: 874)
        #expect(past.progress == 1)
    }

    @Test func chromeIsGoneBeforeTheBackground() {
        let drag = ViewerDismissDrag(translation: CGSize(width: 0, height: 80), containerHeight: 874)
        #expect(drag.chromeOpacity == 0)
        #expect(drag.backgroundOpacity > 0.7)
    }

    /// At the release point the screen has visibly changed: about half the
    /// background is gone, so "let go here and it closes" reads.
    @Test func closeDistanceIsVisible() {
        let atClose = ViewerDismissDrag(
            translation: CGSize(width: 0, height: ViewerDismissDrag.closeDistance), containerHeight: 874
        )
        #expect(atClose.backgroundOpacity < 0.6)
        #expect(atClose.backgroundOpacity > 0.4)
    }

    /// The same drag fades a 13" iPad less than a phone: the feel follows the screen.
    @Test func progressScalesWithTheScreen() {
        let phone = ViewerDismissDrag(translation: CGSize(width: 0, height: 200), containerHeight: 874)
        let pad = ViewerDismissDrag(translation: CGSize(width: 0, height: 200), containerHeight: 1376)
        #expect(pad.progress < phone.progress)
    }

    @Test func photoFollowsTheFingerSidewaysAndUpwardIsDamped() {
        let drag = ViewerDismissDrag(translation: CGSize(width: -40, height: 120), containerHeight: 874)
        #expect(drag.photoOffset == CGSize(width: -40, height: 120))
        let up = ViewerDismissDrag(translation: CGSize(width: 0, height: -80), containerHeight: 874)
        #expect(up.photoOffset.height == -20)
        #expect(up.progress == 0)
        #expect(up.backgroundOpacity == 1)
    }

    @Test func reduceMotionFadesThePhotoInstead() {
        let drag = ViewerDismissDrag(translation: CGSize(width: 0, height: 874), containerHeight: 874)
        #expect(abs(drag.reducedMotionPhotoOpacity - 0.4) < 0.0001)
    }

    @Test func releaseClosesPastTheDistanceOrOnAFlick() {
        #expect(ViewerDismissDrag.shouldClose(translationY: 141, velocityY: 0))
        #expect(!ViewerDismissDrag.shouldClose(translationY: 139, velocityY: 0))
        #expect(ViewerDismissDrag.shouldClose(translationY: 30, velocityY: 901))
        #expect(!ViewerDismissDrag.shouldClose(translationY: 30, velocityY: 400))
    }

    /// Dragged far, then pushed back up before letting go: springs back.
    @Test func movingBackUpAtReleaseCancels() {
        #expect(!ViewerDismissDrag.shouldClose(translationY: 300, velocityY: -300))
        #expect(ViewerDismissDrag.shouldClose(translationY: 300, velocityY: -100))
    }
}
