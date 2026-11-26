import CoreGraphics
import Foundation

/// A slideshow in play (FS-02.04 §7, FS-26 §5–§6): the run, where it is,
/// whether it is paused. The device drives it; while a display shows
/// ShotDex the external screen shows `current` and the device becomes the
/// presenter view (`SlideshowStage`).
///
/// The run loops: Next on the last photo is the first again, Previous on
/// the first is the last (as the full-screen slideshow always did).
struct SlideshowRun: Equatable, Sendable {
    let assetIds: [String]
    private(set) var index: Int
    var isPaused = false

    init(assetIds: [String], startIndex: Int) {
        self.assetIds = assetIds
        index = assetIds.isEmpty ? 0 : min(max(startIndex, 0), assetIds.count - 1)
    }

    var count: Int { assetIds.count }

    /// The photo on screen.
    var current: String? { assetIds.indices.contains(index) ? assetIds[index] : nil }

    /// The photo after it (the presenter's Next, the one the external screen
    /// decodes ahead); `nil` with fewer than two photos.
    var next: String? {
        guard count > 1 else { return nil }
        return assetIds[(index + 1) % count]
    }

    /// One-based, for `3 of 20`.
    var position: Int { count == 0 ? 0 : index + 1 }

    /// ← → and the transport buttons; the timer's advance is `step(by: 1)`.
    mutating func step(by delta: Int) {
        guard count > 0 else { return }
        index = ((index + delta) % count + count) % count
    }

    mutating func togglePause() {
        isPaused.toggle()
    }

    /// The device went from presenter to full screen or back (FS-26 §6).
    /// Losing the external screen pauses the slideshow where it is — the room
    /// lost the picture, the photographer decides when it goes on — and
    /// getting it back does not start it again.
    mutating func stageChanged(from old: SlideshowStage, to new: SlideshowStage) {
        if old == .presenter, new == .fullScreen { isPaused = true }
    }

    /// A key or a button (FS-26 §5): what the run does with it. Blank and End
    /// are the screen's (the session's switch, the dismissal), so they come
    /// back for the caller to act on.
    mutating func perform(_ command: SlideshowCommand) -> SlideshowCommand? {
        switch command {
        case .previous: step(by: -1)
        case .next: step(by: 1)
        case .togglePause: togglePause()
        case .toggleBlank, .end: return command
        }
        return nil
    }
}

/// What the device shows while a slideshow runs (FS-26 §5): the presenter
/// view — current and next, counter, timer, controls — while the slideshow
/// is on the external screen; the full-screen slideshow of FS-02.04 §7
/// otherwise. A slideshow started in Hidden never goes out (AC-15), so it
/// is always full screen there.
enum SlideshowStage: Equatable, Sendable {
    case presenter
    case fullScreen

    static func resolve(isProjecting: Bool, isPrivate: Bool) -> Self {
        isProjecting && !isPrivate ? .presenter : .fullScreen
    }
}

/// The slideshow's keys (FS-26 §5): ← → change photo, Space pauses, `B`
/// blanks the external screen, Esc ends.
enum SlideshowCommand: Equatable, Sendable {
    case previous
    case next
    case togglePause
    case toggleBlank
    case end

    enum Key: CaseIterable, Sendable {
        case leftArrow, rightArrow, space, b, escape
    }

    /// `B` means something only while there is an external screen to blank.
    static func command(for key: Key, stage: SlideshowStage) -> SlideshowCommand? {
        switch key {
        case .leftArrow: .previous
        case .rightArrow: .next
        case .space: .togglePause
        case .b: stage == .presenter ? .toggleBlank : nil
        case .escape: .end
        }
    }
}

/// The external screen's decode-ahead during a slideshow (FS-26 §7, AC-17):
/// at most two display-sized images at once — the photo up and the next
/// one. The next is decoded only once the photo up is its own final and the
/// crossfade from the one before has ended (the outgoing layer still holds
/// its image until then); anything else held ahead is dropped first, so
/// Previous, a jump or a new run never leaves a third image alive.
enum ExternalSlideshowPrefetch {
    enum Decision: Equatable, Sendable {
        /// Keep what is held (nothing, or the right next photo).
        case keep
        /// Let the image held ahead go.
        case drop
        /// Decode this photo ahead (dropping whatever else is held).
        case fetch(String)
    }

    /// The most display-sized images the external screen keeps alive.
    static let budget = 2

    /// - Parameters:
    ///   - current: the slideshow's photo the screen should show (`nil` when
    ///     the screen shows anything else, or black).
    ///   - next: the one after it.
    ///   - shown: the photo the screen has decoded and drawn now.
    ///   - shownIsFinal: that decode is the sharp final.
    ///   - isFading: the crossfade from the previous photo is still running.
    ///   - held: the photo decoded (or decoding) ahead.
    static func decision(current: String?, next: String?, shown: String?, shownIsFinal: Bool,
                         isFading: Bool, held: String?) -> Decision {
        guard let current, let next, next != current else {
            // One photo, or no slideshow: nothing ahead — but the photo held
            // for the slide now coming up is about to be taken over.
            return held == nil || (held == current && shown != current) ? .keep : .drop
        }
        // Next was pressed: the held photo is this slide, and the loader takes
        // it over rather than decode it again (once up, a copy is not kept).
        if held == current { return shown == current ? .drop : .keep }
        let settled = shown == current && shownIsFinal && !isFading
        if settled { return held == next ? .keep : .fetch(next) }
        // The photo up is not yet this slide's sharp final (the old one stays
        // up while it decodes — two already), or the one before still fades
        // out under it. The right next photo already held stays only while
        // this slide is the one up (a fade); anything else goes.
        if held == next, shown == current { return .keep }
        return held == nil ? .keep : .drop
    }

    /// Display-sized images alive in the external screen at once: the photo
    /// drawn, the one still fading out under it, and the one held ahead.
    static func decodedCount(shown: Bool, fadingOut: Bool, held: Bool) -> Int {
        [shown, fadingOut, held].filter { $0 }.count
    }
}

/// The presenter view's geometry (FS-26 §5; boards `IP_ExternalDisplay`,
/// `PH_ExternalDisplay`, `DI_ExternalDisplay` state `slideshow`), in the
/// window's points.
///
/// - **Side by side** in a landscape window: the photo on the external
///   screen large on the left (3:2), a column on the right with Next, the
///   counter, Seconds per Photo, Show Info and Blank Display; the transport
///   (Previous · Play/Pause · Next) under it. Two profiles: a tall window
///   (iPad, ≥ 900pt) and a short one (the Duo inner display, 669pt).
/// - **Stacked** in a portrait window (iPhone, the Duo cover, an iPad in a
///   narrow window): Now on top, Next with the counter beside it under it,
///   then the settings and the transport at the bottom.
///
/// When the window is too short for the photos at their full width, the
/// photos shrink and everything else keeps its size.
struct SlideshowPresenterLayout: Equatable, Sendable {
    enum Style: Equatable, Sendable { case sideBySide, stacked }

    var style: Style
    /// The window the layout was made for.
    var size: CGSize
    /// The tall side-by-side profile (iPad): the full `End Slideshow`, a 15pt
    /// caption, the key line on the bottom edge.
    var isTall: Bool
    /// The top bar (End Slideshow · title): its top, 44pt high.
    var barTop: CGFloat
    var margin: CGFloat
    var nowLabelTop: CGFloat
    var now: CGRect
    /// The file name and camera line under Now.
    var captionTop: CGFloat
    var nextLabelTop: CGFloat
    var next: CGRect
    /// The counter's top-left (28pt). Side by side, the column's controls
    /// stack under it at `columnSpacing`.
    var counter: CGPoint
    /// Stacked: the next photo's file name, under the counter.
    var nextCaptionTop: CGFloat?
    /// The settings block (Seconds per Photo, Show Info): its top-left and
    /// width. Side by side it continues the column under the counter.
    var controls: CGRect
    var columnSpacing: CGFloat
    /// Side by side: the column's controls from the counter's top to Blank
    /// Display's foot.
    var columnHeight: CGFloat
    /// Stacked: Blank Display's own row; side by side it ends the column.
    var blankTop: CGFloat?
    /// The middle of the transport row (the 64pt Play/Pause).
    var transportCenter: CGPoint
    /// The key line (`← → change photo · …`), side by side only.
    var hintTop: CGFloat?

    static let photoAspect: CGFloat = 3.0 / 2.0
    static let transportHeight: CGFloat = 64
    /// The settings block's height, stacked: label + segmented (58), gap 12,
    /// Show Info (44), gap 1 to Blank Display.
    static let stackedControlsHeight: CGFloat = 113
    static let rowHeight: CGFloat = 44

    static func make(size: CGSize, safeTop: CGFloat = 0, safeBottom: CGFloat = 0) -> Self {
        size.width > size.height
            ? sideBySide(size: size, safeTop: safeTop, safeBottom: safeBottom)
            : stacked(size: size, safeTop: safeTop, safeBottom: safeBottom)
    }

    private static func sideBySide(size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> Self {
        let isTall = size.height >= 900
        let margin: CGFloat = 24
        let barTop = max(safeTop, isTall ? 24 : 32)
        let labelTop = barTop + (isTall ? 68 : 56)
        let photoTop = labelTop + 24
        let columnWidth: CGFloat = isTall ? 424 : 319
        let captionGap: CGFloat = isTall ? 12 : 8
        let captionHeight: CGFloat = 18
        let bottom = size.height - max(safeBottom, 16)

        var nowWidth = max(0, size.width - margin * 3 - columnWidth)
        var nowHeight = (nowWidth / photoAspect).rounded()
        // The tall profile keeps its transport and key line on the bottom
        // edge; the short one hangs them under the caption.
        let maxNowHeight: CGFloat = isTall
            ? (size.height - 120 - transportHeight) - 24 - captionGap - captionHeight - photoTop
            : bottom - photoTop - captionGap - 36 - 78 - 16
        if nowHeight > maxNowHeight {
            nowHeight = max(0, maxNowHeight.rounded(.down))
            nowWidth = (nowHeight * photoAspect).rounded(.down)
        }
        let now = CGRect(x: margin, y: photoTop, width: nowWidth, height: nowHeight)
        let captionTop = now.maxY + captionGap
        let columnX = size.width - margin - columnWidth
        let columnGap: CGFloat = isTall ? 16 : 12
        // Counter (34) and three rows (58, 44, 44) at the column's spacing.
        let columnHeight: CGFloat = 34 + 58 + 44 + 44 + 3 * (isTall ? 16 : 10)
        var nextHeight = (columnWidth / photoAspect).rounded()
        var nextWidth = columnWidth
        let maxNextHeight = bottom - photoTop - columnGap - columnHeight
        if nextHeight > maxNextHeight {
            // A short window (a phone on its side): Next shrinks, the
            // controls under it stay whole.
            nextHeight = max(0, maxNextHeight.rounded(.down))
            nextWidth = (nextHeight * photoAspect).rounded(.down)
        }
        let next = CGRect(x: columnX, y: photoTop, width: nextWidth, height: nextHeight)
        let columnTop = next.maxY + columnGap
        let transportCenter: CGPoint
        let hintTop: CGFloat
        if isTall {
            transportCenter = CGPoint(x: size.width / 2, y: size.height - 120 - transportHeight / 2)
            hintTop = size.height - 72 - 16
        } else {
            let transportTop = captionTop + 36
            transportCenter = CGPoint(x: now.midX, y: transportTop + transportHeight / 2)
            hintTop = transportTop + 78
        }
        return Self(style: .sideBySide, size: size, isTall: isTall, barTop: barTop, margin: margin, nowLabelTop: labelTop, now: now,
                    captionTop: captionTop, nextLabelTop: labelTop, next: next,
                    counter: CGPoint(x: columnX, y: columnTop), nextCaptionTop: nil,
                    controls: CGRect(x: columnX, y: columnTop, width: columnWidth, height: 0),
                    columnSpacing: isTall ? 16 : 10, columnHeight: columnHeight, blankTop: nil,
                    transportCenter: transportCenter, hintTop: hintTop)
    }

    private static func stacked(size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> Self {
        let margin: CGFloat = 16
        let barTop = max(safeTop, 24)
        let labelTop = barTop + 60
        let photoTop = labelTop + 24
        let bottom = size.height - max(safeBottom, 16)
        // Everything but the two photos, from the bar to the transport's foot.
        let fixed: CGFloat = 60 + 24 + 8 + 33 + 24 + 16 + stackedControlsHeight + 56 + transportHeight

        var nowWidth = max(0, size.width - margin * 2)
        var nowHeight = (nowWidth / photoAspect).rounded()
        var nextWidth = ((nowWidth - 18) / 2).rounded(.down)
        var nextHeight = (nextWidth / photoAspect).rounded()
        let room = bottom - barTop - fixed
        if nowHeight + nextHeight > room {
            // Now and Next keep their 2:1 widths; both shrink together.
            nowHeight = max(0, (room * 2 / 3).rounded(.down))
            nowWidth = (nowHeight * photoAspect).rounded(.down)
            nextWidth = max(0, ((nowWidth - 18) / 2).rounded(.down))
            nextHeight = (nextWidth / photoAspect).rounded()
        }
        let now = CGRect(x: margin, y: photoTop, width: nowWidth, height: nowHeight)
        let captionTop = now.maxY + 8
        let nextLabelTop = captionTop + 33
        let next = CGRect(x: margin, y: nextLabelTop + 24, width: nextWidth, height: nextHeight)
        let counter = CGPoint(x: next.maxX + 16, y: next.minY + 12)
        let controlsTop = next.maxY + 16
        let blankTop = controlsTop + stackedControlsHeight
        let transportTop = blankTop + rowHeight + 12
        return Self(style: .stacked, size: size, isTall: false, barTop: barTop, margin: margin, nowLabelTop: labelTop, now: now,
                    captionTop: captionTop, nextLabelTop: nextLabelTop, next: next,
                    counter: counter, nextCaptionTop: counter.y + 40,
                    controls: CGRect(x: margin, y: controlsTop, width: size.width - margin * 2, height: 0),
                    columnSpacing: 12, columnHeight: 0, blankTop: blankTop,
                    transportCenter: CGPoint(x: size.width / 2, y: transportTop + transportHeight / 2),
                    hintTop: nil)
    }
}
