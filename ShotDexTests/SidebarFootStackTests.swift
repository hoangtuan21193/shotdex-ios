import Testing
@testable import ShotDex

/// FS-18.04 §3 AC-71: the Mac sidebar foot stacks one frame per running job.
@Suite struct SidebarFootStackTests {
    typealias Job = SidebarFootStack.Job

    /// The AC-71 case: index on top, the Common Photos run under it, no idle line.
    @Test func indexOverCommonPhotos() {
        let layout = SidebarFootStack.layout(running: [.commonPhotos, .index], hasLibrary: true)
        #expect(layout == .init(frames: [.index, .commonPhotos], hiddenCount: 0, showsIdleLine: false))
    }

    /// Index finished: the Common Photos frame stays, the Up to date line returns over it.
    @Test func indexDoneLeavesIdleLineOverTheRun() {
        let layout = SidebarFootStack.layout(running: [.commonPhotos], hasLibrary: true)
        #expect(layout == .init(frames: [.commonPhotos], hiddenCount: 0, showsIdleLine: true))
    }

    /// Nothing runs: only the idle line; no library model yet: nothing at all.
    @Test func idleAndEmpty() {
        #expect(SidebarFootStack.layout(running: [], hasLibrary: true) == .init(frames: [], hiddenCount: 0, showsIdleLine: true))
        #expect(SidebarFootStack.layout(running: [], hasLibrary: false) == .init(frames: [], hiddenCount: 0, showsIdleLine: false))
    }

    /// Whatever order they started in, frames read index, read, On Server, upload, card, copy to Photos, Common Photos.
    @Test func orderIsFixedTopToBottom() {
        let layout = SidebarFootStack.layout(running: [.cardImport, .sourceRead, .upload], hasLibrary: true)
        #expect(layout.frames == [.sourceRead, .upload, .cardImport])
        #expect(Job.allCases == [.index, .sourceRead, .onServer, .upload, .cardImport, .photosCopy, .commonPhotos])
    }

    /// More than three: the bottom three stay (the jobs the user started),
    /// the rest fold into "+N more", and the idle line gives its room up.
    @Test func overflowKeepsTheBottomThree() {
        let layout = SidebarFootStack.layout(running: Set(Job.allCases), hasLibrary: true)
        #expect(layout.frames == [.cardImport, .photosCopy, .commonPhotos])
        #expect(layout.hiddenCount == 4)
        #expect(!layout.showsIdleLine)
        // Folding hides the idle line even when the index is not among the jobs.
        let noIndex = SidebarFootStack.layout(running: [.sourceRead, .onServer, .upload, .cardImport], hasLibrary: true)
        #expect(noIndex.hiddenCount == 1)
        #expect(!noIndex.showsIdleLine)
    }

    /// Exactly the maximum: no "+N more".
    @Test func exactlyThreeFoldsNothing() {
        let layout = SidebarFootStack.layout(running: [.index, .upload, .commonPhotos], hasLibrary: true)
        #expect(layout.frames.count == SidebarFootStack.maximumFrames)
        #expect(layout.hiddenCount == 0)
    }

    /// Heights match the boards: 192pt at worst, 112 for index + Common Photos, 52 idle alone (8 + 28 + 16).
    @Test func heights() {
        let worst = SidebarFootStack.layout(running: Set(Job.allCases), hasLibrary: true)
        #expect(SidebarFootStack.height(worst) == 192)
        #expect(SidebarFootStack.height(.init(frames: [.index, .commonPhotos], hiddenCount: 0, showsIdleLine: false)) == 112)
        #expect(SidebarFootStack.height(.init(frames: [], hiddenCount: 0, showsIdleLine: true)) == 52)
        #expect(SidebarFootStack.height(.init(frames: [.commonPhotos], hiddenCount: 0, showsIdleLine: true)) == 96)
    }

    /// Five rows must stay above the tallest foot: three frames at the
    /// window's minimum height, two in a sidebar under 332pt.
    @Test func shortSidebarCapsAtTwo() {
        #expect(SidebarFootStack.maximumFrames(sidebarHeight: 648) == 3)
        #expect(SidebarFootStack.maximumFrames(sidebarHeight: 332) == 3)
        #expect(SidebarFootStack.maximumFrames(sidebarHeight: 331) == 2)
        let short = SidebarFootStack.layout(running: [.index, .upload, .commonPhotos], hasLibrary: true,
                                            maximumFrames: SidebarFootStack.maximumFrames(sidebarHeight: 300))
        #expect(short.frames == [.upload, .commonPhotos])
        #expect(short.hiddenCount == 1)
    }
}
