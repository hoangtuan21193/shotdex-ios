import CoreGraphics
import Foundation
import Testing
@testable import ShotDex

/// FS-26 §5–§7, row 28h: the slideshow on the external screen with the
/// presenter view on the device — the run, the keys, unplugging (AC-9), the
/// decode-ahead that keeps two display-sized images at most (AC-17) and the
/// presenter's geometry per board.
struct SlideshowRunTests {
    private let twenty = (1...20).map { "P\($0)" }

    /// AC-8: `1 of 20`, Next → photo 2 (and the external screen follows,
    /// `ExternalDisplaySlideshowTests/ac8NextMovesBothScreens`).
    @Test func ac8StartsAtOneOfTwentyAndNextGoesToTwo() {
        var run = SlideshowRun(assetIds: twenty, startIndex: 0)
        #expect(run.position == 1)
        #expect(run.count == 20)
        #expect(run.current == "P1")
        #expect(run.next == "P2")
        #expect(run.perform(.next) == nil, "Next is the run's own")
        #expect(run.current == "P2")
        #expect(run.position == 2)
        #expect(run.next == "P3")
    }

    @Test func loopsBothWays() {
        var run = SlideshowRun(assetIds: twenty, startIndex: 19)
        #expect(run.next == "P1", "the last photo's next is the first")
        run.step(by: 1)
        #expect(run.current == "P1")
        run.step(by: -1)
        #expect(run.current == "P20")
        run.step(by: -41)
        #expect(run.current == "P19", "any distance wraps")
    }

    @Test func startIsClamped() {
        #expect(SlideshowRun(assetIds: twenty, startIndex: 99).current == "P20")
        #expect(SlideshowRun(assetIds: twenty, startIndex: -3).current == "P1")
        let empty = SlideshowRun(assetIds: [], startIndex: 4)
        #expect(empty.current == nil)
        #expect(empty.next == nil)
        #expect(empty.position == 0)
    }

    @Test func oneOrTwoPhotos() {
        let one = SlideshowRun(assetIds: ["A"], startIndex: 0)
        #expect(one.next == nil, "no next to show or decode ahead")
        var two = SlideshowRun(assetIds: ["A", "B"], startIndex: 1)
        #expect(two.next == "A")
        two.step(by: 1)
        #expect(two.current == "A")
    }

    /// AC-9: unplugged at photo 7 → paused at 7; plugged back in → still
    /// paused (FS-26 §6); full screen → presenter never starts it.
    @Test func ac9UnplugPausesAtTheSamePhotoAndReplugKeepsItPaused() {
        var run = SlideshowRun(assetIds: twenty, startIndex: 0)
        run.step(by: 6)
        #expect(run.current == "P7")
        run.stageChanged(from: .presenter, to: .fullScreen)
        #expect(run.isPaused)
        #expect(run.current == "P7")
        run.stageChanged(from: .fullScreen, to: .presenter)
        #expect(run.isPaused, "a re-plug does not start the room's slideshow again")
        #expect(run.current == "P7")
    }

    @Test func pluggingInDoesNotPauseARunningSlideshow() {
        var run = SlideshowRun(assetIds: twenty, startIndex: 0)
        run.stageChanged(from: .fullScreen, to: .presenter)
        #expect(!run.isPaused)
        run.stageChanged(from: .presenter, to: .presenter)
        #expect(!run.isPaused)
    }

    @Test func spaceTogglesAndBlankAndEndGoToTheScreen() {
        var run = SlideshowRun(assetIds: twenty, startIndex: 3)
        #expect(run.perform(.togglePause) == nil)
        #expect(run.isPaused)
        #expect(run.perform(.togglePause) == nil)
        #expect(!run.isPaused)
        #expect(run.perform(.toggleBlank) == .toggleBlank)
        #expect(run.perform(.end) == .end)
        #expect(run.current == "P4", "Blank and End do not move the run")
        #expect(run.perform(.previous) == nil)
        #expect(run.current == "P3")
    }

    @Test func emptyRunIgnoresSteps() {
        var run = SlideshowRun(assetIds: [], startIndex: 0)
        run.step(by: 1)
        run.step(by: -1)
        #expect(run.perform(.next) == nil)
        #expect(run.current == nil)
        #expect(SlideshowRun(assetIds: twenty, startIndex: 19).position == 20, "20 of 20")
    }

    @Test func steppingWhilePausedStaysPaused() {
        var run = SlideshowRun(assetIds: twenty, startIndex: 0)
        _ = run.perform(.togglePause)
        _ = run.perform(.next)
        #expect(run.isPaused)
        #expect(run.current == "P2")
    }
}

struct SlideshowStageAndKeysTests {
    @Test func presenterOnlyWhileProjectingOutsideHidden() {
        #expect(SlideshowStage.resolve(isProjecting: true, isPrivate: false) == .presenter)
        #expect(SlideshowStage.resolve(isProjecting: false, isPrivate: false) == .fullScreen)
        #expect(SlideshowStage.resolve(isProjecting: true, isPrivate: true) == .fullScreen,
                "a Hidden slideshow never goes out (AC-15)")
        #expect(SlideshowStage.resolve(isProjecting: false, isPrivate: true) == .fullScreen)
    }

    /// FS-26 §5: ← → Space B Esc — every key on the presenter; `B` only
    /// where there is an external screen to blank.
    @Test func everyKeyHasItsCommand() {
        let expected: [SlideshowCommand.Key: SlideshowCommand] = [
            .leftArrow: .previous, .rightArrow: .next, .space: .togglePause, .b: .toggleBlank, .escape: .end,
        ]
        for key in SlideshowCommand.Key.allCases {
            #expect(SlideshowCommand.command(for: key, stage: .presenter) == expected[key], "\(key)")
            let fullScreen = SlideshowCommand.command(for: key, stage: .fullScreen)
            #expect(fullScreen == (key == .b ? nil : expected[key]), "\(key) full screen")
        }
    }
}

/// AC-17 (the logic; Instruments on a device in REAL_DEVICE_CHECKS §C): the
/// external screen never holds more than two display-sized images.
struct ExternalSlideshowPrefetchTests {
    @Test func fetchesTheNextOnceTheCurrentIsUpAndSettled() {
        #expect(ExternalSlideshowPrefetch.decision(current: "A", next: "B", shown: "A", shownIsFinal: true,
                                                   isFading: false, held: nil) == .fetch("B"))
        #expect(ExternalSlideshowPrefetch.decision(current: "A", next: "B", shown: "A", shownIsFinal: true,
                                                   isFading: false, held: "B") == .keep)
        #expect(ExternalSlideshowPrefetch.decision(current: "A", next: "B", shown: "A", shownIsFinal: true,
                                                   isFading: false, held: "Z") == .fetch("B"),
                "the wrong photo held is replaced (the loader drops it first)")
    }

    @Test func waitsWhileTheCurrentDecodesOrFades() {
        // Decoding: the old photo is up.
        #expect(ExternalSlideshowPrefetch.decision(current: "B", next: "C", shown: "A", shownIsFinal: true,
                                                   isFading: false, held: nil) == .keep)
        // A preview of the current, not its final.
        #expect(ExternalSlideshowPrefetch.decision(current: "B", next: "C", shown: "B", shownIsFinal: false,
                                                   isFading: false, held: nil) == .keep)
        // Final and up, but the old one still fades out under it.
        #expect(ExternalSlideshowPrefetch.decision(current: "B", next: "C", shown: "B", shownIsFinal: true,
                                                   isFading: true, held: nil) == .keep)
        // Previous after a decode-ahead: the held photo goes before the decode.
        #expect(ExternalSlideshowPrefetch.decision(current: "A", next: "B", shown: "B", shownIsFinal: true,
                                                   isFading: false, held: "C") == .drop)
    }

    /// Next pressed after the decode ahead: the held photo is the new slide
    /// and is taken over, never dropped and decoded again.
    @Test func heldPhotoBecomingTheSlideIsKept() {
        #expect(ExternalSlideshowPrefetch.decision(current: "B", next: "C", shown: "A", shownIsFinal: true,
                                                   isFading: false, held: "B") == .keep)
        #expect(ExternalSlideshowPrefetch.decision(current: "B", next: "C", shown: "A", shownIsFinal: true,
                                                   isFading: true, held: "B") == .keep)
        // Steady state, a key change for another reason (the fade flag the
        // screen passes first): the right next stays.
        #expect(ExternalSlideshowPrefetch.decision(current: "B", next: "C", shown: "B", shownIsFinal: true,
                                                   isFading: true, held: "C") == .keep)
        // …but not while this slide is not up yet (old + decode + held = 3).
        #expect(ExternalSlideshowPrefetch.decision(current: "B", next: "C", shown: "A", shownIsFinal: true,
                                                   isFading: false, held: "C") == .drop)
        #expect(ExternalSlideshowPrefetch.decision(current: "A", next: nil, shown: "A", shownIsFinal: true,
                                                   isFading: false, held: "B") == .drop)
    }

    @Test func decodedCountCountsEachLiveImage() {
        let cases: [(Bool, Bool, Bool, Int)] = [(false, false, false, 0), (true, false, false, 1), (true, true, false, 2),
                                                (true, false, true, 2), (true, true, true, 3), (false, false, true, 1)]
        for (shown, fading, held, expected) in cases {
            #expect(ExternalSlideshowPrefetch.decodedCount(shown: shown, fadingOut: fading, held: held) == expected)
        }
        #expect(ExternalSlideshowPrefetch.budget == 2)
    }

    @Test func nothingAheadOutsideASlideshow() {
        #expect(ExternalSlideshowPrefetch.decision(current: nil, next: nil, shown: "A", shownIsFinal: true,
                                                   isFading: false, held: "B") == .drop)
        #expect(ExternalSlideshowPrefetch.decision(current: nil, next: nil, shown: nil, shownIsFinal: false,
                                                   isFading: false, held: nil) == .keep)
        #expect(ExternalSlideshowPrefetch.decision(current: "A", next: nil, shown: "A", shownIsFinal: true,
                                                   isFading: false, held: nil) == .keep, "one photo")
        #expect(ExternalSlideshowPrefetch.decision(current: "A", next: "A", shown: "A", shownIsFinal: true,
                                                   isFading: false, held: "A") == .drop)
    }

    /// The external screen as a little machine — the photo drawn, the one
    /// fading out, the decode in flight, the one held ahead — driven through
    /// a 100-photo run (AC-17) with the timer, Previous, Next and jumps. The
    /// decisions keep it at two display-sized images at every moment.
    @Test func ac17HundredPhotoRunNeverHoldsMoreThanTwo() {
        struct Screen {
            var shown: String?
            var shownIsFinal = false
            var fadingOut = false
            var decoding: String?
            var held: String?
            var heldReady = false
            var peak = 0

            mutating func measure() {
                let alive = ExternalSlideshowPrefetch.decodedCount(shown: shown != nil, fadingOut: fadingOut,
                                                                   held: held != nil && heldReady)
                    + (decoding == nil ? 0 : 1)
                peak = max(peak, alive)
            }

            mutating func apply(_ decision: ExternalSlideshowPrefetch.Decision) {
                switch decision {
                case .keep: break
                case .drop: held = nil; heldReady = false
                case .fetch(let id): held = id; heldReady = false; measure(); heldReady = true
                }
                measure()
            }

            /// `ExternalPhotoLoader.load`: the photo held ahead goes up at
            /// once; anything else drops the held one and decodes.
            mutating func load(_ id: String) {
                if held == id, heldReady {
                    fadingOut = shown != nil
                    shown = id
                    shownIsFinal = true
                    held = nil
                    heldReady = false
                    measure()
                } else {
                    held = nil
                    heldReady = false
                    decoding = id
                    measure()
                    // The decode lands: the old photo fades out under it.
                    fadingOut = shown != nil
                    shown = id
                    shownIsFinal = true
                    decoding = nil
                    measure()
                }
            }
        }

        let ids = (1...100).map { "P\($0)" }
        var run = SlideshowRun(assetIds: ids, startIndex: 0)
        var screen = Screen()
        let moves: [Int] = Array(repeating: 1, count: 100) + [-1, -1, 1, 1, 1, 37, -12, 1, 1, -1]
        screen.load(run.current!)
        for move in moves {
            // Right after the change: only drops.
            screen.apply(ExternalSlideshowPrefetch.decision(current: run.current, next: run.next, shown: screen.shown,
                                                            shownIsFinal: screen.shownIsFinal,
                                                            isFading: screen.fadingOut, held: screen.held))
            // The crossfade ends; the next is decoded ahead.
            screen.fadingOut = false
            screen.apply(ExternalSlideshowPrefetch.decision(current: run.current, next: run.next, shown: screen.shown,
                                                            shownIsFinal: screen.shownIsFinal,
                                                            isFading: false, held: screen.held))
            if move == 1 { #expect(screen.held == run.next, "the next photo is ready before the timer fires") }
            run.step(by: move)
            screen.load(run.current!)
        }
        #expect(screen.peak <= ExternalSlideshowPrefetch.budget)
        #expect(screen.peak == 2, "the budget is used, not undershot")
    }
}

/// The presenter's frames against the boards (≤ 2pt).
struct SlideshowPresenterLayoutTests {
    private func near(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 1) -> Bool { abs(a - b) <= tolerance }

    /// `IP_ExternalDisplay` state `slideshow`, 1376×1032: Now 24,116 880×587,
    /// Next 928,116 424×283, column at 415, transport centred on the screen
    /// 120 from the bottom, key line 72 from the bottom.
    @Test func iPadBoard() {
        let layout = SlideshowPresenterLayout.make(size: CGSize(width: 1376, height: 1032), safeTop: 0, safeBottom: 20)
        #expect(layout.style == .sideBySide)
        #expect(layout.isTall)
        #expect(layout.barTop == 24)
        #expect(layout.nowLabelTop == 92)
        #expect(layout.now == CGRect(x: 24, y: 116, width: 880, height: 587))
        #expect(near(layout.captionTop, 715))
        #expect(layout.next == CGRect(x: 928, y: 116, width: 424, height: 283))
        #expect(layout.counter == CGPoint(x: 928, y: 415))
        #expect(layout.columnSpacing == 16)
        #expect(layout.transportCenter == CGPoint(x: 688, y: 880))
        #expect(layout.hintTop.map { near($0, 944) } == true)
    }

    /// `PH_ExternalDisplay` state `slideshow`, 402×874, island 62: stacked —
    /// Now 16,146 370×247, Next 16,458 176×117, counter 208,470, settings at
    /// 591, Blank Display 704, transport 760–824, no key line.
    @Test func iPhoneBoard() {
        let layout = SlideshowPresenterLayout.make(size: CGSize(width: 402, height: 874), safeTop: 62, safeBottom: 34)
        #expect(layout.style == .stacked)
        #expect(layout.barTop == 62)
        #expect(layout.nowLabelTop == 122)
        #expect(layout.now == CGRect(x: 16, y: 146, width: 370, height: 247))
        #expect(layout.captionTop == 401)
        #expect(layout.nextLabelTop == 434)
        #expect(layout.next == CGRect(x: 16, y: 458, width: 176, height: 117))
        #expect(layout.counter == CGPoint(x: 208, y: 470))
        #expect(layout.nextCaptionTop == 510)
        #expect(layout.controls.minY == 591)
        #expect(layout.blankTop == 704)
        #expect(layout.transportCenter == CGPoint(x: 201, y: 792))
        #expect(layout.hintTop == nil)
    }

    /// `DI_ExternalDisplay` state `slideshow`, 951×669: Now 24,112 560×373,
    /// Next 608,112 319×213, column at 337 (gap 10), transport under Now
    /// from 529, key line at 607.
    @Test func duoInnerBoard() {
        let layout = SlideshowPresenterLayout.make(size: CGSize(width: 951, height: 669), safeTop: 0, safeBottom: 20)
        #expect(layout.style == .sideBySide)
        #expect(!layout.isTall)
        #expect(layout.barTop == 32)
        #expect(layout.nowLabelTop == 88)
        #expect(layout.now == CGRect(x: 24, y: 112, width: 560, height: 373))
        #expect(layout.captionTop == 493)
        #expect(layout.next == CGRect(x: 608, y: 112, width: 319, height: 213))
        #expect(layout.counter == CGPoint(x: 608, y: 337))
        #expect(layout.columnSpacing == 10)
        #expect(layout.transportCenter == CGPoint(x: 304, y: 561))
        #expect(layout.hintTop == 607)
    }

    @Test(arguments: [
        CGSize(width: 402, height: 874), CGSize(width: 382, height: 678), CGSize(width: 1376, height: 1032),
        CGSize(width: 951, height: 669), CGSize(width: 874, height: 402), CGSize(width: 1032, height: 1376),
    ])
    func photosKeepTheirShapeAndNeverOverlap(size: CGSize) {
        let layout = SlideshowPresenterLayout.make(size: size, safeTop: 20, safeBottom: 20)
        if layout.now.width > 1 { #expect(abs(layout.now.width / layout.now.height - 1.5) < 0.05) }
        if layout.next.width > 1 { #expect(abs(layout.next.width / layout.next.height - 1.5) < 0.05) }
        #expect(layout.now.maxY <= layout.captionTop)
        if layout.style == .stacked {
            #expect(layout.now.maxY <= layout.nextLabelTop)
            #expect(layout.next.maxY <= layout.controls.minY)
            #expect(layout.blankTop! >= layout.controls.minY + SlideshowPresenterLayout.stackedControlsHeight)
            #expect(layout.blankTop! + SlideshowPresenterLayout.rowHeight <= layout.transportCenter.y - 32)
        }
    }

    @Test func styleAndProfileBoundaries() {
        #expect(SlideshowPresenterLayout.make(size: CGSize(width: 1376, height: 900)).isTall)
        #expect(!SlideshowPresenterLayout.make(size: CGSize(width: 1376, height: 899)).isTall)
        #expect(SlideshowPresenterLayout.make(size: CGSize(width: 800, height: 800)).style == .stacked, "square is portrait")
        #expect(SlideshowPresenterLayout.make(size: CGSize(width: 801, height: 800)).style == .sideBySide)
        #expect(SlideshowPresenterLayout.make(size: CGSize(width: 1376, height: 1032), safeTop: 60).barTop == 60)
    }

    /// Shorter windows than the boards (the Duo cover beside its rail, an
    /// iPhone on its side, an 11" iPad): the photos shrink, the transport and
    /// key line stay on screen, nothing goes negative.
    @Test(arguments: [
        CGSize(width: 382, height: 678), CGSize(width: 874, height: 402), CGSize(width: 1180, height: 820),
        CGSize(width: 1032, height: 1376), CGSize(width: 320, height: 568), CGSize(width: 1366, height: 700),
    ])
    func shortWindowsKeepEverythingOnScreen(size: CGSize) {
        let layout = SlideshowPresenterLayout.make(size: size, safeTop: 20, safeBottom: 20)
        #expect(layout.now.width >= 0 && layout.now.height >= 0)
        #expect(layout.next.width >= 0 && layout.next.height >= 0)
        #expect(layout.now.maxX <= size.width)
        #expect(layout.next.maxX <= size.width)
        #expect(layout.transportCenter.y + SlideshowPresenterLayout.transportHeight / 2 <= size.height - 16)
        if let hint = layout.hintTop { #expect(hint + 16 <= size.height - 16) }
        if layout.style == .sideBySide {
            #expect(layout.now.maxX <= layout.next.minX - 24 + 0.5, "Now never runs under the column")
            #expect(layout.counter.y + layout.columnHeight <= size.height - 16, "the column's controls fit")
        } else {
            #expect(layout.counter.x < size.width)
        }
        #expect(layout.size == size)
    }
}

/// The model side: what the slideshow reports, the decode-ahead photo, the
/// unplug notice and its toast (FS-26 §5–§6).
@MainActor
struct ExternalDisplaySlideshowTests {
    private let display = ExternalDisplayModel.Display(bounds: CGSize(width: 1920, height: 1080),
                                                       pixelSize: CGSize(width: 3840, height: 2160))

    private func model(active: Bool = true) -> ExternalDisplayModel {
        ExternalDisplayModel(disconnectConfirmation: .milliseconds(1), appIsActive: { active })
    }

    /// AC-8: Start Slideshow → the external screen shows photo 1, Next →
    /// photo 2, with the one after it to decode ahead.
    @Test func ac8NextMovesBothScreens() {
        let model = model()
        model.displayConnected(display, session: "tv")
        var run = SlideshowRun(assetIds: (1...20).map { "P\($0)" }, startIndex: 0)
        model.showSlideshow(run.current!, next: run.next, now: 100)
        #expect(model.content == .item(.slideshow(assetId: "P1")))
        #expect(model.slideshowNext(after: "P1") == "P2")
        _ = run.perform(.next)
        model.showSlideshow(run.current!, next: run.next, now: 105)
        #expect(model.content == .item(.slideshow(assetId: "P2")))
        #expect(model.slideshowNext(after: "P2") == "P3")
        #expect(model.slideshowNext(after: "P1") == nil, "only for the photo on screen")
    }

    @Test func anythingElseShownEndsTheDecodeAhead() {
        let model = model()
        model.showSlideshow("A", next: "B", now: 100)
        model.show(.photo(assetId: "X", region: nil))
        #expect(model.slideshowNext == nil)
        model.showSlideshow("A", next: "B", now: 200)
        model.endSlideshow()
        #expect(model.slideshowNext == nil)
        #expect(model.content == .item(.slideshow(assetId: "A")), "the last slide stays up (Q2)")
        model.showSlideshow("A", next: "A", now: 300)
        #expect(model.slideshowNext == nil, "a one-photo run has nothing ahead")
    }

    @Test func blankAndHiddenAndWithdrawHoldNothingAhead() {
        let model = model()
        model.showSlideshow("A", next: "B", now: 100)
        model.isBlank = true
        #expect(model.slideshowNext(after: "A") == nil, "black: nothing to decode for")
        model.isBlank = false
        #expect(model.slideshowNext(after: "A") == "B")

        let lease = model.privateContextLease()
        lease.begin()
        #expect(model.slideshowNext == nil)
        model.showSlideshow("H", next: "I", now: 200)
        #expect(model.slideshowNext == nil, "a Hidden slideshow reports nothing")
        lease.end()
        #expect(model.content == .item(.slideshow(assetId: "A")))

        model.showSlideshow("A", next: "B", now: 300)
        model.withdraw(["B"])
        #expect(model.slideshowNext == nil, "a hidden or deleted next photo is not decoded")
        #expect(model.content == .item(.slideshow(assetId: "A")))
    }

    /// AC-9: the cable comes out → one notice, the toast for 4 s; the
    /// slideshow's photo and Blank stay for the re-plug.
    @Test func ac9UnplugNoticesOnceAndKeepsTheSlide() async {
        let model = model()
        model.displayConnected(display, session: "tv")
        model.showSlideshow("P7", next: "P8", now: 100)
        model.isBlank = true
        model.displayDisconnected(session: "tv")
        #expect(!model.isProjecting)
        await model.waitForDisconnectCheck()
        #expect(model.disconnectNotice == 1)
        #expect(model.isDisconnectToastShown)
        #expect(model.content == .black, "blank held")
        model.isBlank = false
        #expect(model.content == .item(.slideshow(assetId: "P7")))
        model.displayConnected(display, session: "tv")
        #expect(!model.isDisconnectToastShown, "plugged back in: the toast goes")
    }

    /// Going to the background disconnects the scene too: not an unplug.
    @Test func backgroundIsNotAnUnplug() async {
        let model = model(active: false)
        model.displayConnected(display, session: "tv")
        model.displayDisconnected(session: "tv")
        await model.waitForDisconnectCheck()
        #expect(model.disconnectNotice == 0)
        #expect(!model.isDisconnectToastShown)
    }

    @Test func replugInsideTheConfirmationIsNoUnplug() async {
        let model = ExternalDisplayModel(disconnectConfirmation: .seconds(5), appIsActive: { true })
        model.displayConnected(display, session: "tv")
        model.displayDisconnected(session: "tv")
        model.displayConnected(display, session: "tv")
        await model.waitForDisconnectCheck()
        #expect(model.disconnectNotice == 0)
    }

    @Test func oneOfTwoDisplaysGoingIsNoUnplug() async {
        let model = model()
        model.displayConnected(display, session: "tv")
        model.displayConnected(display, session: "monitor")
        model.displayDisconnected(session: "tv")
        await model.waitForDisconnectCheck()
        #expect(model.disconnectNotice == 0)
        #expect(model.isProjecting)
    }

    /// Pressing Next fast: one press goes out at once, the rest wait for
    /// the presses to stop and only the photo they stop on goes out — never
    /// two crossfades on top of each other (AC-17), and the next to decode
    /// ahead always belongs to the slide on screen.
    @Test func fastNextSendsOnlyWhereItStops() async {
        let model = ExternalDisplayModel(pagingPace: ExternalPagingPace(quiet: 0.6, settle: 0.01),
                                         disconnectConfirmation: .milliseconds(1), appIsActive: { true })
        model.showSlideshow("P1", next: "P2", now: 100)
        model.showSlideshow("P2", next: "P3", now: 100.1)
        model.showSlideshow("P3", next: "P4", now: 100.2)
        #expect(model.content == .item(.slideshow(assetId: "P1")))
        #expect(model.slideshowNext(after: "P1") == nil, "P4 is P3's next, not P1's")
        await model.waitForPendingPage()
        #expect(model.content == .item(.slideshow(assetId: "P3")))
        #expect(model.slideshowNext(after: "P3") == "P4")
    }

    /// Unplug, quick re-plug, unplug again: one unplug, one notice.
    @Test func unplugReplugUnplugNoticesOnce() async {
        let model = ExternalDisplayModel(disconnectConfirmation: .milliseconds(30), appIsActive: { true })
        model.displayConnected(display, session: "tv")
        model.displayDisconnected(session: "tv")
        model.displayConnected(display, session: "tv")
        model.displayDisconnected(session: "tv")
        await model.waitForDisconnectCheck()
        try? await Task.sleep(for: .milliseconds(80))
        #expect(model.disconnectNotice == 1)
    }

    @Test func twoSeparateUnplugsNoticeTwice() async {
        let model = model()
        for expected in 1...2 {
            model.displayConnected(display, session: "tv")
            model.displayDisconnected(session: "tv")
            await model.waitForDisconnectCheck()
            #expect(model.disconnectNotice == expected)
        }
    }

    /// A session the model never had (a stray callback) is not an unplug.
    @Test func strayDisconnectIsNoUnplug() async {
        let model = model()
        model.displayDisconnected(session: "ghost")
        await model.waitForDisconnectCheck()
        #expect(model.disconnectNotice == 0)
    }

    /// AC-9: the toast goes after its time; a fresh unplug puts it back.
    @Test func toastHidesAfterItsDurationAndAFreshUnplugRestartsIt() async {
        let model = ExternalDisplayModel(disconnectConfirmation: .milliseconds(1), toastDuration: .milliseconds(40),
                                         appIsActive: { true })
        model.displayConnected(display, session: "tv")
        model.displayDisconnected(session: "tv")
        await model.waitForDisconnectCheck()
        #expect(model.isDisconnectToastShown)
        await model.waitForToast()
        #expect(!model.isDisconnectToastShown, "gone after its duration")
        model.displayConnected(display, session: "tv")
        model.displayDisconnected(session: "tv")
        await model.waitForDisconnectCheck()
        #expect(model.isDisconnectToastShown)
    }

    /// The decode-ahead survives the unplug, so a re-plug picks it up.
    @Test func unplugKeepsTheDecodeAheadForTheReplug() async {
        let model = model()
        model.displayConnected(display, session: "tv")
        model.showSlideshow("P7", next: "P8", now: 100)
        model.displayDisconnected(session: "tv")
        await model.waitForDisconnectCheck()
        #expect(model.slideshowNext(after: "P7") == "P8")
        #expect(model.content == .item(.slideshow(assetId: "P7")))
    }

    @Test func withdrawingTheCurrentSlideLeavesNothingAhead() {
        let model = model()
        model.showSlideshow("A", next: "B", now: 100)
        model.withdraw(["A"])
        #expect(model.slideshowNext == nil)
        #expect(model.content == .black, "a hidden photo is not left up")
    }

    /// AC-9 glue: the stage follows the display at once and pauses the run;
    /// only a real unplug (app still in front) says so. Going to the
    /// background pauses too — the room lost the picture either way.
    @Test func ac9StageFollowsTheDisplayAndBackgroundPausesWithoutANotice() async {
        for active in [true, false] {
            let model = model(active: active)
            model.displayConnected(display, session: "tv")
            var run = SlideshowRun(assetIds: (1...20).map { "P\($0)" }, startIndex: 6)
            let before = SlideshowStage.resolve(isProjecting: model.isProjecting, isPrivate: false)
            #expect(before == .presenter)
            model.displayDisconnected(session: "tv")
            let after = SlideshowStage.resolve(isProjecting: model.isProjecting, isPrivate: false)
            run.stageChanged(from: before, to: after)
            #expect(run.isPaused && run.current == "P7", "paused at 7 (active=\(active))")
            await model.waitForDisconnectCheck()
            #expect(model.disconnectNotice == (active ? 1 : 0))
        }
    }

    @Test func toastHostEdges() {
        let model = model()
        let a = UUID()
        #expect(!model.isTopToastHost(a), "no host, no toast")
        model.disappearToastHost(a)
        #expect(model.toastHosts.isEmpty)
    }

    /// Only the surface on top draws the toast: a cover over the root.
    @Test func newestToastHostDraws() {
        let model = model()
        let root = UUID(), slideshow = UUID()
        model.appearToastHost(root)
        model.appearToastHost(slideshow)
        #expect(model.isTopToastHost(slideshow))
        #expect(!model.isTopToastHost(root))
        model.disappearToastHost(slideshow)
        #expect(model.isTopToastHost(root))
        model.appearToastHost(root)
        #expect(model.toastHosts == [root], "appearing again does not double a host")
    }
}
