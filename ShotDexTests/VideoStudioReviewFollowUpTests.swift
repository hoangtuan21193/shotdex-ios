import Foundation
import Testing
@testable import ShotDex

/// Row 20d3's rules: the preview's one alert and its in-place state
/// (FS-12.01 §8), one undo step per VoiceOver adjust burst (FS-12.04 §5),
/// the overflow cue of a sideways row (FS-12.04b §2), the missing-LUT
/// line's jump (FS-12.06c §6) and the phone's frame-trim cue (FS-12.17 §3).
struct VideoStudioReviewFollowUpTests {
    // MARK: Preview unavailable

    @Test func theFirstFailureIsSaidAndTheStageKeepsSayingIt() {
        var health = VideoPreviewHealth()
        #expect(!health.isUnavailable)
        let first = health.itemFailed()
        #expect(first)
        #expect(health.isUnavailable)
        // Every rebuild fails the same way: no second alert, still shown.
        let second = health.itemFailed()
        let third = health.itemFailed()
        #expect(!second && !third)
        #expect(health.isUnavailable)
    }

    @Test func aPreviewThatPlaysClearsThePlaceholderAndTheLatch() {
        var health = VideoPreviewHealth()
        _ = health.itemFailed()
        health.itemReady()
        #expect(!health.isUnavailable)
        // A new streak of failures is said again.
        let again = health.itemFailed()
        #expect(again)
    }

    // MARK: VoiceOver adjust bursts

    private func recipe(volume: Double) -> VideoProjectRecipe {
        var clips = VideoStudioModelFixture.videoClips(1)
        clips[0].volume = volume
        return VideoProjectRecipe(clips: clips)
    }

    @Test func aBurstOfSwipesOnOneControlIsOneStep() {
        var history = VideoEditHistory()
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        history.pushAdjustment(recipe(volume: 1), key: "Volume", at: start)
        history.pushAdjustment(recipe(volume: 0.97), key: "Volume", at: start.addingTimeInterval(0.4))
        history.pushAdjustment(recipe(volume: 0.94), key: "Volume", at: start.addingTimeInterval(1.6))
        #expect(history.undoEntries.count == 1)
        #expect(history.undoEntries[0].snapshot.clips[0].volume == 1)
    }

    @Test func aPauseAnotherControlOrAnotherStepStartsANewOne() {
        var history = VideoEditHistory()
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        history.pushAdjustment(recipe(volume: 1), key: "Volume", at: start)
        // Past the window.
        history.pushAdjustment(recipe(volume: 0.9), key: "Volume", at: start.addingTimeInterval(1 + VideoEditHistory.adjustmentWindow))
        #expect(history.undoEntries.count == 2)
        // Another control, at once.
        history.pushAdjustment(recipe(volume: 0.8), key: "Fade in", at: start.addingTimeInterval(3))
        #expect(history.undoEntries.count == 3)
        // A discrete edit in between.
        history.push(recipe(volume: 0.7))
        history.pushAdjustment(recipe(volume: 0.7), key: "Fade in", at: start.addingTimeInterval(3.2))
        #expect(history.undoEntries.count == 5)
    }

    @Test func aSwipeAfterUndoIsANewStep() {
        var history = VideoEditHistory()
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        history.pushAdjustment(recipe(volume: 1), key: "Volume", at: start)
        _ = history.undo(from: recipe(volume: 0.9))
        history.pushAdjustment(recipe(volume: 1), key: "Volume", at: start.addingTimeInterval(0.2))
        #expect(history.undoEntries.count == 1)
        #expect(!history.canRedo)
    }

    @Test @MainActor func theModelUndoesAWholeBurstAtOnce() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.videoClips(2))
        let id = model.recipe.clips[0].id
        let start = Date.now
        for (step, level) in [0.9, 0.8, 0.7].enumerated() {
            model.noteAccessibilityAdjust("Volume", at: start.addingTimeInterval(Double(step) * 0.3))
            model.setClipVolume(level, for: id)
        }
        #expect(model.recipe.clips[0].volume == 0.7)
        model.undo()
        #expect(model.recipe.clips[0].volume == 1)
        #expect(!model.canUndo)
    }

    @Test @MainActor func theSameSliderOnAnotherClipIsAnotherStep() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.videoClips(2))
        let first = model.recipe.clips[0].id, second = model.recipe.clips[1].id
        let start = Date.now
        model.selectClip(first)
        model.noteAccessibilityAdjust("Volume", at: start)
        model.setClipVolume(0.5, for: first)
        model.selectClip(second)
        model.noteAccessibilityAdjust("Volume", at: start.addingTimeInterval(0.5))
        model.setClipVolume(0.4, for: second)
        model.undo()
        #expect(model.recipe.clips[1].volume == 1)
        #expect(model.recipe.clips[0].volume == 0.5)
    }

    // MARK: Overflow cue

    @Test func aRowThatFitsShowsNoFade() {
        let edges = VideoScrollOverflow.edges(contentMinX: 0, contentWidth: 240, viewportWidth: 264)
        #expect(edges == .init(leading: false, trailing: false))
    }

    @Test func theFadeFollowsTheHiddenCells() {
        // Seven Motion tiles in the Duo's 264 column: 454 wide.
        #expect(VideoScrollOverflow.edges(contentMinX: 0, contentWidth: 454, viewportWidth: 264) == .init(leading: false, trailing: true))
        #expect(VideoScrollOverflow.edges(contentMinX: -100, contentWidth: 454, viewportWidth: 264) == .init(leading: true, trailing: true))
        #expect(VideoScrollOverflow.edges(contentMinX: -190, contentWidth: 454, viewportWidth: 264) == .init(leading: true, trailing: false))
        // A bounce past the start is not "scrolled".
        #expect(VideoScrollOverflow.edges(contentMinX: 12, contentWidth: 454, viewportWidth: 264).leading == false)
    }

    // MARK: Missing-LUT jump

    @Test func theWholeVideosLookComesFirst() {
        var recipe = VideoProjectRecipe(clips: VideoStudioModelFixture.photoClips(3))
        recipe.clips[2].look = VideoLook(.lut(id: "gone-2", name: "Two"))
        #expect(VideoLookEditing.firstMissingLUTPlace(in: recipe, lutExists: { _ in false }) == .clip(recipe.clips[2].id))
        recipe.look = VideoLook(.lut(id: "gone", name: "One"))
        #expect(VideoLookEditing.firstMissingLUTPlace(in: recipe, lutExists: { _ in false }) == .wholeVideo)
        #expect(VideoLookEditing.firstMissingLUTPlace(in: recipe, lutExists: { _ in true }) == nil)
    }

    @Test @MainActor func theLineOpensTheWholeVideosLookOnLUTs() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(2)) {
            $0.look = VideoLook(.lut(id: "gone", name: "Kodak 2383"))
        }
        model.lutExists = { _ in false }
        model.showToolPanel(.videoSettings)
        model.showMissingLUTLook()
        #expect(model.activeToolPanel == .look)
        #expect(model.lookTarget == .allClips)
        #expect(model.lookShelf == .luts)
    }

    @Test @MainActor func theLineOpensAClipsOwnLook() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(3)) {
            $0.clips[1].look = VideoLook(.lut(id: "gone", name: "Kodak 2383"))
        }
        model.lutExists = { _ in false }
        model.showToolPanel(.videoSettings)
        model.showMissingLUTLook()
        #expect(model.selectedClipID == model.recipe.clips[1].id)
        #expect(model.activeItemCommand == .look)
        #expect(model.lookTarget == .thisClip)
        #expect(model.lookShelf == .luts)
        #expect(model.activeToolPanel == nil)
    }

    // MARK: Frame-trim cue

    @Test @MainActor func theCueShowsOncePerInstall() {
        let prefs = VideoInputPreferences(defaults: UserDefaults(suiteName: "tip.\(UUID().uuidString)")!)
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.frameTrimSampleClips())
        model.offerFrameTrimTip(preferences: prefs)
        #expect(!model.isFrameTrimTipShown)          // nothing selected yet
        model.selectClip(model.recipe.clips[1].id)
        model.offerFrameTrimTip(preferences: prefs)
        #expect(model.isFrameTrimTipShown)
        #expect(!prefs.hasShownFrameTrimTip)          // not read yet
        model.frameTrimTipWasSeen(preferences: prefs)
        #expect(prefs.hasShownFrameTrimTip)
        model.isFrameTrimTipShown = false
        model.selectClip(model.recipe.clips[2].id)
        model.offerFrameTrimTip(preferences: prefs)
        #expect(!model.isFrameTrimTipShown)
    }

    @Test @MainActor func deselectingTakesTheCueAwayAndItDoesNotComeBack() {
        let prefs = VideoInputPreferences(defaults: UserDefaults(suiteName: "tip.\(UUID().uuidString)")!)
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.frameTrimSampleClips())
        model.selectClip(model.recipe.clips[1].id)
        model.selectionChangedForFrameTrimTip(isVoiceOverRunning: false, preferences: prefs)
        #expect(model.isFrameTrimTipShown)
        model.frameTrimTipWasSeen(preferences: prefs)
        model.selectClip(nil)
        model.selectionChangedForFrameTrimTip(isVoiceOverRunning: false, preferences: prefs)
        #expect(!model.isFrameTrimTipShown)
        model.selectClip(model.recipe.clips[1].id)
        model.selectionChangedForFrameTrimTip(isVoiceOverRunning: false, preferences: prefs)
        #expect(!model.isFrameTrimTipShown)
    }

    @Test @MainActor func aCueGoneBeforeItWasReadComesBack() {
        let prefs = VideoInputPreferences(defaults: UserDefaults(suiteName: "tip.\(UUID().uuidString)")!)
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.frameTrimSampleClips())
        model.selectClip(model.recipe.clips[1].id)
        model.selectionChangedForFrameTrimTip(isVoiceOverRunning: false, preferences: prefs)
        model.selectClip(nil)
        model.selectionChangedForFrameTrimTip(isVoiceOverRunning: false, preferences: prefs)
        model.selectClip(model.recipe.clips[2].id)
        model.selectionChangedForFrameTrimTip(isVoiceOverRunning: false, preferences: prefs)
        #expect(model.isFrameTrimTipShown)
    }

    @Test @MainActor func voiceOverNeverGetsTheCue() {
        let prefs = VideoInputPreferences(defaults: UserDefaults(suiteName: "tip.\(UUID().uuidString)")!)
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.frameTrimSampleClips())
        model.selectClip(model.recipe.clips[1].id)
        model.selectionChangedForFrameTrimTip(isVoiceOverRunning: true, preferences: prefs)
        #expect(!model.isFrameTrimTipShown)
        #expect(!prefs.hasShownFrameTrimTip)
    }

    @Test @MainActor func holdingAnEdgeTakesTheCueAway() {
        let prefs = VideoInputPreferences(defaults: UserDefaults(suiteName: "tip.\(UUID().uuidString)")!)
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.frameTrimSampleClips())
        model.selectClip(model.recipe.clips[1].id)
        model.offerFrameTrimTip(preferences: prefs)
        #expect(model.beginFrameTrim(model.recipe.clips[1].id, edge: .trailing))
        #expect(!model.isFrameTrimTipShown)
    }

    // MARK: Corner clearance (row 20d4)

    /// Only the Duo's inner column runs into a display corner: there every
    /// head with ✕ (Music, the Look session, Export) comes down 11 and in
    /// 20, a 32 button landing at 899–931 × 18–50; phone, cover and iPad
    /// keep the plain head.
    @Test func onlyTheDuoInnerHeadClearsTheCorner() {
        typealias Head = VideoStudioMetrics.CornerPanelHead
        let windowClasses: [VideoStudioWindowClass?] = VideoStudioWindowClass.allCases + [nil]
        for windowClass in windowClasses {
            let expected = windowClass == .duoInner ? Head(top: 11, trailing: 20) : Head(top: 0, trailing: 10)
            #expect(Head.for(windowClass) == expected, "\(String(describing: windowClass))")
        }
    }
}
