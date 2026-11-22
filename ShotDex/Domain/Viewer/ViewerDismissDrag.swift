import CoreGraphics

/// Swipe-down to close the viewer, the way Photos does it (FS-02 §8 D2):
/// the photo follows the finger and shrinks a little, the background and the
/// chrome fade with the distance, and the release decides between closing
/// and springing back. Pure numbers so the feel is pinned by tests, not by
/// eye.
struct ViewerDismissDrag: Equatable {
    /// Finger travel since the drag began, in points. Down is positive.
    var translation: CGSize = .zero
    /// Height of the viewer, so the feel is the same on a phone and a 13" iPad.
    var containerHeight: CGFloat = 1

    /// Distance past which a release closes, whatever the speed.
    static let closeDistance: CGFloat = 140
    /// Downward release speed (pt/s) that closes even a short drag — a flick.
    static let flickVelocity: CGFloat = 900
    /// Moving back up this fast at release cancels, even past `closeDistance`:
    /// the person changed their mind.
    static let cancelVelocity: CGFloat = -300
    /// Smallest size the photo shrinks to.
    static let minimumScale: CGFloat = 0.6
    /// The chrome is gone by this share of the progress, well before the
    /// background, so buttons never float over a half-faded photo.
    static let chromeFadeShare: CGFloat = 0.25

    var isActive: Bool { translation != .zero }

    /// Share of the screen height the fade takes: on a phone ~306pt, so the
    /// background is visibly half gone at `closeDistance` and the release
    /// point reads on screen.
    static let fadeReach: CGFloat = 0.35

    /// 0 at rest, 1 when the finger has travelled `fadeReach` of the screen.
    /// Upward travel counts as none.
    var progress: CGFloat {
        let reach = max(containerHeight * Self.fadeReach, 1)
        return min(max(translation.height, 0) / reach, 1)
    }

    /// Opacity of the viewer's background — what lets the grid show through.
    var backgroundOpacity: Double { Double(1 - progress) }

    /// Opacity of the close button, status cluster and action bar.
    var chromeOpacity: Double { Double(max(0, 1 - progress / Self.chromeFadeShare)) }

    /// Scale of the photo: 1 at rest down to `minimumScale`.
    var photoScale: CGFloat { 1 - (1 - Self.minimumScale) * progress }

    /// Where the photo sits. It follows the finger both ways — sideways too —
    /// but upward travel is damped so it can't be thrown off the top.
    var photoOffset: CGSize {
        let y = translation.height >= 0 ? translation.height : translation.height / 4
        return CGSize(width: translation.width, height: y)
    }

    /// Reduce Motion: the photo stays where it is and fades with the
    /// background instead of travelling (cross-fade only).
    var reducedMotionPhotoOpacity: Double { Double(1 - progress * 0.6) }

    /// Release: close, or spring back.
    static func shouldClose(translationY: CGFloat, velocityY: CGFloat) -> Bool {
        if velocityY <= cancelVelocity { return false }
        return translationY > closeDistance || velocityY > flickVelocity
    }
}
