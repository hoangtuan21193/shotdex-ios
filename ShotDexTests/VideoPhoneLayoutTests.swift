import CoreGraphics
import Testing
@testable import ShotDex

/// FS-12.07 §2–3 — the phone's fixed frame, slice, overview and panel, on the
/// 402×874 board and scaled to other phones.
struct VideoPhoneLayoutTests {
    private func board(_ aspect: VideoAspect) -> VideoPhoneLayout {
        VideoPhoneLayout(width: 402, height: 874, aspect: aspect, bandHeight: 62, bottomInset: 34)
    }

    /// AC-4: frame heights 226/342/362/384/302/172 give slices
    /// 96/0/0/0/0/150 and panels 340/320/300/278/360/340.
    @Test func sliceAndPanelFollowTheFrame() {
        let cases: [(VideoAspect, CGFloat, CGFloat, CGFloat)] = [
            (.r16x9, 226, 96, 340), (.r1x1, 342, 0, 320), (.r4x5, 362, 0, 300),
            (.r9x16, 384, 0, 278), (.r4x3, 302, 0, 360), (.r21x9, 172, 150, 340),
        ]
        for (aspect, frame, slice, panel) in cases {
            let layout = board(aspect)
            #expect(layout.frame.height == frame, "\(aspect)")
            #expect(layout.slice == slice, "\(aspect)")
            #expect(layout.panel == panel, "\(aspect)")
            // Panel + overview + slice fill the timeline to the bottom row.
            #expect(layout.timelineTop + layout.slice + VideoPhoneLayout.overviewHeight + layout.panel == layout.bottomRowTop, "\(aspect)")
        }
    }

    /// AC-2: 16:9 idle — frame 402×226 at y 60, transport 286 tall 40,
    /// timeline 326–790, the bottom row 790–852.
    @Test func phoneSixteenNineMatchesTheBoard() {
        let layout = board(.r16x9)
        #expect(layout.frame == CGRect(x: 0, y: 60, width: 402, height: 226))
        #expect(layout.transportTop == 286)
        #expect(layout.timelineTop == 326)
        #expect(layout.bottomRowTop == 790)
        #expect(layout.idleTimeline == 464)
        #expect(layout.bottomRowTop + VideoPhoneLayout.bottomRowHeight == 852)
        #expect(layout.overviewTop == 422)
        #expect(layout.panelTop == 450)
        #expect(layout.overviewBar == CGRect(x: 12, y: 425, width: 378, height: 22))
    }

    /// AC-3: the frame does not depend on anything a selection changes — it
    /// is a function of the window and the ratio alone — and the tall
    /// ratios centre at the board's x (30 / 56 / 93).
    @Test func selectingNeverMovesTheFrame() {
        let xs: [VideoAspect: CGFloat] = [.r16x9: 0, .r1x1: 30, .r4x5: 56, .r9x16: 93, .r4x3: 0, .r21x9: 0]
        for aspect in VideoAspect.allCases {
            let layout = board(aspect)
            #expect(layout.frame.minX == xs[aspect], "\(aspect)")
            #expect(layout.frame.minY == 60, "\(aspect)")
            #expect(layout.panelTop >= layout.timelineTop + VideoPhoneLayout.overviewHeight, "\(aspect)")
        }
        // 21:9 keeps its 272–422 slice; 4:3 is 402×302.
        #expect(board(.r21x9).timelineTop == 272)
        #expect(board(.r21x9).overviewTop == 422)
        #expect(board(.r4x3).frame.size == CGSize(width: 402, height: 302))
    }

    /// AC-11: 9:16 pulled down — panel 78 at 712–790, timeline 484–712;
    /// only the projects with no slice can pull down.
    @Test func collapsedPanelGivesTheTimelineBack() {
        let tall = board(.r9x16)
        #expect(tall.canCollapse)
        #expect(tall.timelineTop == 484)
        #expect(tall.collapsedTimeline == 228)
        #expect(tall.bottomRowTop - VideoPhoneLayout.collapsedPanel == 712)
        #expect(!board(.r16x9).canCollapse)
        #expect(!board(.r21x9).canCollapse)
    }

    /// A phone of another width scales the frame and the panel; one with no
    /// home indicator keeps no strip.
    @Test func otherPhonesScale() {
        let narrow = VideoPhoneLayout(width: 375, height: 667, aspect: .r16x9, bandHeight: 48, bottomInset: 0)
        #expect(narrow.frame.width == 375)
        #expect(narrow.frame.height == 211)
        #expect(narrow.top == 48)
        #expect(narrow.bottomRowTop == 605)
        #expect(narrow.panel > 0)
        #expect(narrow.timelineTop + narrow.slice + VideoPhoneLayout.overviewHeight + narrow.panel == narrow.bottomRowTop)
    }

    /// A tall project on the shortest phone: the frame gives way so the
    /// panel keeps its 240, the frame keeps its 9:16 shape.
    @Test func aShortPhoneKeepsAUsablePanel() {
        let short = VideoPhoneLayout(width: 375, height: 667, aspect: .r9x16, bandHeight: 48, bottomInset: 0)
        #expect(short.panel == VideoPhoneLayout.minimumPanel)
        #expect(short.frame.height == 249)
        #expect(abs(short.frame.width / short.frame.height - 216.0 / 384.0) < 0.01)
        // The 874 boards never reach the floor.
        for aspect in VideoAspect.allCases {
            let board = VideoPhoneLayout(width: 402, height: 874, aspect: aspect, bandHeight: 62, bottomInset: 34)
            #expect(board.frame.height == VideoPhoneLayout.boardFrame(aspect).height, "\(aspect)")
        }
    }

    /// AC-5: the window shows the selected lane — a 46pt music lane centred
    /// in a 62 window, an 80pt video lane from its top, never past the end.
    @Test func sliceScrollsToTheSelectedLane() {
        #expect(VideoPhoneLayout.sliceOffset(laneTop: 300, laneHeight: 46, window: 62, contentHeight: 500) == 292)
        #expect(VideoPhoneLayout.sliceOffset(laneTop: 129, laneHeight: 80, window: 62, contentHeight: 500) == 129)
        #expect(VideoPhoneLayout.sliceOffset(laneTop: 480, laneHeight: 46, window: 62, contentHeight: 500) == 438)
        #expect(VideoPhoneLayout.sliceOffset(laneTop: 0, laneHeight: 40, window: 62, contentHeight: 500) == 0)
    }
}

/// FS-12.07 AC-12, AC-13 — the pulled-down panel is a state of the
/// selection session, not of the project.
@MainActor
struct VideoPhoneCollapseTests {
    /// AC-12: pulled down, a trim of clip 2's trailing edge 1.0 s in is one
    /// step; pulling up keeps clip 2 selected and the panel full again.
    @Test func trimWhileCollapsedIsOneStep() {
        let model = VideoStudioModelFixture.model()
        let clip2 = model.recipe.clips[1].id
        let end = model.recipe.clips[1].trimEnd
        model.selectClip(clip2)
        model.setPanelCollapsed(true)
        #expect(model.session?.isCollapsed == true)
        model.edgeTrim(clip2, edge: .trailing, phase: .changed(-1))
        model.edgeTrim(clip2, edge: .trailing, phase: .ended(-1))
        #expect(model.recipe.clips[1].trimEnd == end.map { $0 - 1 })
        #expect(model.session?.isCollapsed == true, "trimming leaves the strip pulled down")
        model.setPanelCollapsed(false)
        #expect(model.selectedClipID == clip2)
        #expect(model.session?.isCollapsed == false)
        model.undo()
        #expect(model.recipe.clips[1].trimEnd == end)
        #expect(!model.canUndo)
    }

    /// AC-13: ✓ and selecting clip 2 again opens the panel full height.
    @Test func collapseResetsWithTheSession() {
        let model = VideoStudioModelFixture.model()
        let clip2 = model.recipe.clips[1].id
        model.selectClip(clip2)
        model.setPanelCollapsed(true)
        model.commitSession()
        model.selectClip(clip2)
        #expect(model.session?.isCollapsed == false)
        // An item command that opens a section brings the panel back up.
        model.setPanelCollapsed(true)
        model.toggleItemSection(.trim)
        #expect(model.session?.isCollapsed == false)
    }
}

/// tierd-unify D5 — with nothing open, a square or tall frame takes the
/// timeline's spare height under its lanes; a wide ratio keeps its frame.
struct VideoPhoneLayoutIdleGrowthTests {
    private func board(_ aspect: VideoAspect) -> VideoPhoneLayout {
        VideoPhoneLayout(width: 402, height: 874, aspect: aspect, bandHeight: 62, bottomInset: 34)
    }

    @Test func wideRatiosKeepTheirFrame() {
        for aspect in [VideoAspect.r16x9, .r4x3, .r21x9] {
            #expect(board(aspect).idleGrowth(laneNeed: 0) == 0, "\(aspect)")
        }
    }

    /// 9:16: timeline 484–790 is 306; lanes 200 + 12 clear leave 94.
    @Test func tallFrameTakesTheSpareUnderTheLanes() {
        #expect(board(.r9x16).idleGrowth(laneNeed: 200) == 94)
    }

    /// 1:1 at 342 can grow only to the screen's 402 width.
    @Test func growthStopsAtTheScreenWidth() {
        #expect(board(.r1x1).idleGrowth(laneNeed: 200) == 60)
    }

    @Test func lanesThatFillTheTimelineLeaveNoGrowth() {
        #expect(board(.r9x16).idleGrowth(laneNeed: 400) == 0)
    }

    /// The panel keeps the board's numbers: growth never feeds `panel`.
    @Test func panelIsUnchanged() {
        let layout = board(.r9x16)
        _ = layout.idleGrowth(laneNeed: 0)
        #expect(layout.panel == 278)
    }
}

/// tierd-unify D5 — the frame grows only when the screen is truly idle.
struct VideoPhoneLayoutIdleGateTests {
    @Test func onlyAnIdleScreenGrows() {
        #expect(VideoPhoneLayout.growsWhenIdle(presentsPanel: false, isFrameTrimming: false, isExportBusy: false))
        #expect(!VideoPhoneLayout.growsWhenIdle(presentsPanel: true, isFrameTrimming: false, isExportBusy: false))
        // A finger holds a clip edge: the lanes must not move under it.
        #expect(!VideoPhoneLayout.growsWhenIdle(presentsPanel: false, isFrameTrimming: true, isExportBusy: false))
        #expect(!VideoPhoneLayout.growsWhenIdle(presentsPanel: false, isFrameTrimming: false, isExportBusy: true))
    }
}
