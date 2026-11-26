import CoreGraphics
import Foundation

/// The rules of FS-26 §4 Video Studio row and §5 (row 28i) as values: what
/// the external screen draws of the project being edited, and when the studio
/// reports it. The studio gains no button for it (AC-20); the screen draws
/// the project's frame only — the same player, a layer of its own — with the
/// project's text, stickers and captions over it, and none of the studio's
/// working chrome.
enum ExternalStudioProjection {
    /// The project's frame on the external screen: the project's canvas
    /// fitted on black and centred (AC-19: 16:9 on 1920×1080 fills it; 9:16
    /// is 608×1080 in the middle; 1:1 is 1080×1080). Never the device's
    /// export-preset framing — the client sees the project as it is.
    static func frame(canvas: CGSize, in bounds: CGRect) -> CGRect {
        ExternalProjectionGeometry.fit(canvas, in: bounds)
    }

    /// Whether the project's text, stickers and captions are drawn over the
    /// player: not while the device holds the original (Before/After hold —
    /// the player shows the clip with no look, and the device hides them
    /// too, FS-12.15 §3).
    static func drawsOverlays(showsOriginal: Bool) -> Bool {
        !showsOriginal
    }

    /// The external screen shows the After half of the player's picture while
    /// the device draws Before and After side by side or split (the preview
    /// item then renders the pair in one frame, Before left): never the pair.
    static func showsAfterHalf(drawsPair: Bool) -> Bool {
        drawsPair
    }

    /// The studio reports its project to the external screen: only while a
    /// display shows ShotDex and no private album holds it black — as the
    /// editor does (row 28g). Reporting with no display would leave a project
    /// as the "last shown" with nothing to draw it once one is plugged in.
    static func reportsProject(isProjecting: Bool, isInPrivateContext: Bool) -> Bool {
        isProjecting && !isInPrivateContext
    }

    /// The studio's Blank Display key: bare `B` (FS-26 §5 Video Studio,
    /// AC-20). The studio binds nothing else to a bare `B` (⌘B is Split), so
    /// unlike the photo editor — where B is Compare and the blank is ⇧B
    /// (`ExternalEditProjection.blankKey`) — no key changes meaning here.
    static let blankKey = VideoShortcut.Key(input: .character("b"))

    /// Bare `B` in the studio blanks the external screen: only while one
    /// shows ShotDex, and never while text is typed or a sheet or alert is up
    /// (FS-12.17b §3: a bare key there is text, or nobody's).
    static func bKeyBlanksExternalDisplay(isProjecting: Bool, isInPrivateContext: Bool,
                                          isTypingText: Bool, modalIsUp: Bool) -> Bool {
        isProjecting && !isInPrivateContext && !isTypingText && !modalIsUp
    }
}
