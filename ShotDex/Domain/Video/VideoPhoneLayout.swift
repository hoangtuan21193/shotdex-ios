import CoreGraphics

/// The phone's Video Studio, top to bottom (FS-12.07 §2–3, boards P1_Main,
/// P2_ClipSelected, P8–P12, P9_Collapsed): the frame is fixed at the top for
/// the whole project, sized by the project's ratio; opening a panel takes its
/// height from the timeline, never from the frame.
///
/// Numbers are the 402×874 board's; a phone of another width scales the
/// frame and the panel by `width / 402` and keeps the fixed bands (transport
/// 40, overview 28, bottom row 62) as they are. Pure, so it is unit-tested.
struct VideoPhoneLayout: Equatable {
    // MARK: Fixed bands

    static let referenceWidth: CGFloat = 402
    /// Where the frame starts on an island phone: under the 12–48 top band.
    static let frameTop: CGFloat = 60
    static let transportHeight: CGFloat = 40
    /// The project overview strip over a panel (378×22 bar at x 12).
    static let overviewHeight: CGFloat = 28
    static let overviewBarInset: CGFloat = 12
    static let overviewBarHeight: CGFloat = 22
    /// The bottom row: the five tools, or ✕ · name · ✓ (790–852 on 874).
    static let bottomRowHeight: CGFloat = 62
    /// The strip left empty under the bottom row for the home indicator
    /// (852–874). The board's, not the system's 34: at 34 the row stood at
    /// 778, 12pt above every board (FS-12.17 AC-15).
    static let homeStrip: CGFloat = 22
    /// The tallest a panel stands, and the most the timeline gives up before
    /// it keeps a slice of its own.
    static let fullPanel: CGFloat = 340
    /// A timeline slice under this is not worth drawing: the panel takes it.
    static let minimumSlice: CGFloat = 96
    /// A panel pulled down by its grabber: grabber + the command row.
    static let collapsedPanel: CGFloat = 78
    /// The least a panel keeps on a short phone (375×667): the command
    /// block and two rows of controls. Below it the frame gives way, not
    /// the panel — the boards' 402×874 never reaches it (278 at 9:16).
    static let minimumPanel: CGFloat = 240

    // MARK: Inputs

    let width: CGFloat
    let height: CGFloat
    let aspect: VideoAspect
    /// The top of the frame: the band's height, capped at the board's 60.
    let top: CGFloat
    /// What the device keeps clear at the bottom, capped at `homeStrip`.
    let bottomStrip: CGFloat

    init(width: CGFloat, height: CGFloat, aspect: VideoAspect, bandHeight: CGFloat = Self.frameTop, bottomInset: CGFloat = Self.homeStrip) {
        self.width = width
        self.height = height
        self.aspect = aspect
        self.top = min(bandHeight, Self.frameTop)
        self.bottomStrip = min(max(0, bottomInset), Self.homeStrip)
    }

    // MARK: The frame

    /// The frame's size on the 402 board (FS-12.07 §3): a wide ratio runs
    /// the full width; square and tall ones stop where the panel still fits.
    static func boardFrame(_ aspect: VideoAspect) -> CGSize {
        switch aspect {
        case .r16x9: CGSize(width: 402, height: 226)
        case .r1x1: CGSize(width: 342, height: 342)
        case .r4x5: CGSize(width: 290, height: 362)
        case .r9x16: CGSize(width: 216, height: 384)
        case .r4x3: CGSize(width: 402, height: 302)
        case .r21x9: CGSize(width: 402, height: 172)
        }
    }

    var scale: CGFloat { width > 0 ? width / Self.referenceWidth : 1 }

    var frame: CGRect {
        let board = Self.boardFrame(aspect)
        var size = CGSize(width: board.width * scale, height: board.height * scale)
        // A short phone: the frame shrinks, keeping its shape, so the panel
        // keeps `minimumPanel`.
        let room = bottomRowTop - top - Self.transportHeight - Self.overviewHeight - Self.minimumPanel
        if size.height > room, room > 0 {
            size = CGSize(width: size.width * room / size.height, height: room)
        }
        size = CGSize(width: size.width.rounded(), height: size.height.rounded())
        return CGRect(x: ((width - size.width) / 2).rounded(), y: top, width: size.width, height: size.height)
    }

    var transportTop: CGFloat { frame.maxY }
    var timelineTop: CGFloat { transportTop + Self.transportHeight }
    /// The top of the bottom row — 790 on 874.
    var bottomRowTop: CGFloat { height - bottomStrip - Self.bottomRowHeight }
    /// The timeline with nothing selected: under the transport to the row.
    var idleTimeline: CGFloat { max(0, bottomRowTop - timelineTop) }

    // MARK: Nothing open

    /// What the lowest default lane keeps clear above the tool row when the
    /// frame grows into the timeline's spare room.
    static let idleLaneClearance: CGFloat = 12

    /// How much taller a square or tall frame stands while no panel is up
    /// (tierd-unify D5): the timeline's room under its lanes, which on the
    /// board is 100pt of black at 9:16. A wide ratio already runs the full
    /// width and keeps its frame; a frame never grows past the screen's
    /// width, and the growth goes back the moment a panel opens, so the
    /// panel's height (`panel`, `slice`) is the board's.
    /// - Parameter laneNeed: the height the timeline's lanes need without
    ///   scrolling (ruler, overlay, video and music lanes).
    /// Ask `growsWhenIdle` first: this is only the size, not whether the
    /// screen is idle.
    func idleGrowth(laneNeed: CGFloat) -> CGFloat {
        let current = frame
        guard Self.boardFrame(aspect).width < Self.referenceWidth, current.height > 0, current.width > 0 else { return 0 }
        let spare = idleTimeline - laneNeed - Self.idleLaneClearance
        let widthCap = width * current.height / current.width - current.height
        return max(0, min(spare, widthCap)).rounded(.down)
    }

    /// Whether the frame may take `idleGrowth` now: nothing up, no frame
    /// trim (a finger holds a clip edge — the lanes must not move under it)
    /// and no export running (the panel's state is not the user's then).
    static func growsWhenIdle(presentsPanel: Bool, isFrameTrimming: Bool, isExportBusy: Bool) -> Bool {
        !presentsPanel && !isFrameTrimming && !isExportBusy
    }

    // MARK: A panel open

    /// What the frame leaves to share between the slice and the panel: 662
    /// minus the frame on the board (FS-12.07 §3 rule).
    private var budget: CGFloat {
        max(0, bottomRowTop - top - Self.transportHeight - Self.overviewHeight - frame.height)
    }

    /// The timeline slice kept over the overview while a panel is up: what
    /// is left over a 340 panel, when that is at least 96, else none.
    var slice: CGFloat {
        let left = budget - Self.fullPanel * scale
        return left >= Self.minimumSlice ? left.rounded() : 0
    }

    /// The panel's height above the bottom row: 340 / 320 / 300 / 278 / 360
    /// / 340 for 16:9 / 1:1 / 4:5 / 9:16 / 4:3 / 21:9 on the board.
    var panel: CGFloat { max(0, budget - slice) }

    var overviewTop: CGFloat { timelineTop + slice }
    var panelTop: CGFloat { overviewTop + Self.overviewHeight }

    /// The overview's bar: 378×22, 12 in, centred in its 28 strip.
    var overviewBar: CGRect {
        CGRect(
            x: Self.overviewBarInset,
            y: overviewTop + (Self.overviewHeight - Self.overviewBarHeight) / 2,
            width: max(0, width - Self.overviewBarInset * 2),
            height: Self.overviewBarHeight
        )
    }

    /// Pulled down (FS-12.07 §3, board P9_Collapsed): only a project with
    /// no slice can — 16:9 and 21:9 keep theirs and the grabber does not
    /// pull.
    var canCollapse: Bool { slice == 0 }

    /// The timeline over a pulled-down panel: under the transport to the
    /// 78pt strip (9:16: 484–712).
    var collapsedTimeline: CGFloat { max(0, bottomRowTop - Self.collapsedPanel - timelineTop) }

    /// How far the slice's lane stack scrolls so the selected lane shows in
    /// its window (FS-12.07 AC-5): the lane centred when it fits, its top
    /// when it is taller than the window; never past the content.
    static func sliceOffset(laneTop: CGFloat, laneHeight: CGFloat, window: CGFloat, contentHeight: CGFloat) -> CGFloat {
        guard window > 0 else { return 0 }
        let wanted = laneHeight >= window ? laneTop : laneTop - (window - laneHeight) / 2
        let maximum = max(0, contentHeight - window)
        return min(max(0, wanted), maximum).rounded()
    }
}
