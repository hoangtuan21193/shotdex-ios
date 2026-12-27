import CoreGraphics
import Testing
@testable import ShotDex

/// Which layout a window gets: its size and trailing inset decide, never the
/// device's name. The Library, Search and the viewer read `.duoInner` off it.
struct WindowLayoutClassTests {
    @Test(arguments: [
        (CGSize(width: 402, height: 874), CGFloat(0), WindowLayoutClass.phone),
        (CGSize(width: 466, height: 678), 84, .duoCover),
        (CGSize(width: 466, height: 678), 0, .phone),
        (CGSize(width: 951, height: 669), 0, .duoInner),
        (CGSize(width: 1376, height: 1032), 0, .iPadLandscape),
        (CGSize(width: 1032, height: 1376), 0, .iPadPortrait),
        (CGSize(width: 639, height: 1376), 0, .iPadPortrait),
        (CGSize(width: 507, height: 1032), 0, .phone),
        (CGSize(width: 1000, height: 800), 0, .iPadLandscape),
        (CGSize(width: 1000, height: 700), 0, .duoInner),
    ])
    func windowsResolveToTheirLayout(window: CGSize, trailingInset: CGFloat, expected: WindowLayoutClass) {
        #expect(WindowLayoutClass.resolve(window: window, trailingInset: trailingInset) == expected)
    }

    /// The Duo's cover reports its 84pt rail a beat after the first layout.
    /// Until it does, a compact window has no class — the screen draws
    /// nothing rather than a phone frame that then jumps to the rail. A
    /// wide window does not wait.
    @Test func aCompactWindowWaitsForItsTrailingInset() {
        let cover = CGSize(width: 466, height: 678)
        #expect(WindowLayoutClass.resolve(window: cover, knownTrailingInset: nil) == nil)
        #expect(WindowLayoutClass.resolve(window: cover, knownTrailingInset: 84) == .duoCover)
        #expect(WindowLayoutClass.resolve(window: cover, knownTrailingInset: 0) == .phone)
        let duoInner = CGSize(width: 951, height: 669)
        #expect(WindowLayoutClass.resolve(window: duoInner, knownTrailingInset: nil) == .duoInner)
    }

    /// The reader sits inside the safe area; the window is that plus the
    /// insets — the cover's 382pt of content is a 466pt window.
    @Test func theWindowIsTheContentPlusItsInsets() {
        let window = WindowLayoutClass.windowSize(
            content: CGSize(width: 382, height: 644), top: 0, bottom: 34, leading: 0, trailing: 84
        )
        #expect(window == CGSize(width: 466, height: 678))
        #expect(WindowLayoutClass.resolve(window: window, knownTrailingInset: 84) == .duoCover)
    }

    /// A Stage Manager window dragged from 800
    /// to 700 tall changes class — iPad landscape to the Duo inner layout —
    /// and nothing else about the window does.
    @Test func shrinkingAStageManagerWindowChangesClassOnly() {
        #expect(WindowLayoutClass.resolve(window: CGSize(width: 1000, height: 800), trailingInset: 0) == .iPadLandscape)
        #expect(WindowLayoutClass.resolve(window: CGSize(width: 1000, height: 720), trailingInset: 0) == .iPadLandscape)
        #expect(WindowLayoutClass.resolve(window: CGSize(width: 1000, height: 719), trailingInset: 0) == .duoInner)
        #expect(WindowLayoutClass.resolve(window: CGSize(width: 1000, height: 700), trailingInset: 0) == .duoInner)
    }

    @Test func shortWindowsAreUnder720() {
        for height in [CGFloat(669), 678, 719.5] {
            #expect(WindowLayoutClass.isShortWindow(height: height))
        }
        for height in [CGFloat(720), 812, 874, 1032] {
            #expect(!WindowLayoutClass.isShortWindow(height: height))
        }
    }
}
