import Foundation
import os
import Testing
@testable import ShotDex

/// FS-12.14 §9's project: Falls photo 0–3.0 · Coast video 3.0–9.2 · Lake
/// video 9.2–14.2 · Night photo 14.2–17.2 · Forest video 17.2–24.0; and the
/// captions the plan's ACs name, in source seconds of their clips.
enum CaptionFixture {
    static func recipe() -> VideoProjectRecipe {
        VideoStudioModelFixture.mediaSampleRecipe()
    }

    /// Words Coast and Lake say (source seconds).
    static let coastWords: [CaptionWord] = [
        .init(text: "The", start: 0.2, end: 0.4), .init(text: "road", start: 0.42, end: 0.7),
        .init(text: "to", start: 0.72, end: 0.8), .init(text: "Vík", start: 0.82, end: 1.2),
        .init(text: "starts", start: 3.0, end: 3.38), .init(text: "right", start: 3.4, end: 3.7),
        .init(text: "here.", start: 3.72, end: 4.4),
    ]
    static let lakeWords: [CaptionWord] = [
        .init(text: "Listen", start: 1.6, end: 2.0), .init(text: "to", start: 2.02, end: 2.4),
        .init(text: "that", start: 2.8, end: 3.1), .init(text: "water.", start: 3.12, end: 3.9),
    ]

    /// The lane as recognition leaves it for Coast and Lake.
    static func lane(in recipe: VideoProjectRecipe) -> VideoCaptionLane {
        var lane = VideoCaptionLane()
        lane.cues = CaptionChunker.cues(from: coastWords, clipID: recipe.clips[1].id)
            + CaptionChunker.cues(from: lakeWords, clipID: recipe.clips[2].id)
        lane.recognition = CaptionRecognitionState(
            plannedClipIDs: [recipe.clips[1].id, recipe.clips[2].id, recipe.clips[4].id],
            finishedClipIDs: [recipe.clips[1].id, recipe.clips[2].id, recipe.clips[4].id]
        )
        return lane
    }
}

struct CaptionLanguagesTests {
    @Test func unavailableIsDimAndInert() {
        let options = CaptionLanguages.options(supported: ["en-US", "vi-VN", "en-GB"], isAvailable: { $0 == "en-US" })
        let english = try! #require(options.first { $0.id == "en-US" })
        let vietnamese = try! #require(options.first { $0.id == "vi-VN" })
        #expect(english.name == "English (US)" && english.isAvailable)
        #expect(vietnamese.name == "Tiếng Việt" && !vietnamese.isAvailable)
    }

    @Test func defaultIsDeviceLanguageIfModelElseEnUS() {
        #expect(CaptionLanguages.defaultLanguage(preferred: ["de-DE"], isAvailable: { ["de-DE", "en-US"].contains($0) }) == "de-DE")
        #expect(CaptionLanguages.defaultLanguage(preferred: ["vi-VN"], isAvailable: { $0 == "en-US" }) == "en-US")
        #expect(CaptionLanguages.defaultLanguage(preferred: ["vi"], isAvailable: { $0 == "vi-VN" }) == "vi-VN")
        #expect(CaptionLanguages.defaultLanguage(preferred: ["vi-VN"], isAvailable: { _ in false }) == nil)
    }
}

// MARK: - Task 6 · AC-6

@MainActor
struct CaptionTimelineTests {
    private func project() -> VideoProjectRecipe {
        var recipe = CaptionFixture.recipe()
        recipe.captions = CaptionFixture.lane(in: recipe)
        return recipe
    }

    private func span(_ text: String, in recipe: VideoProjectRecipe) -> [Double]? {
        CaptionTimeline.placed(recipe.captions, in: recipe).first { $0.cue.text == text }.map { [($0.start * 10).rounded() / 10, ($0.end * 10).rounded() / 10] }
    }

    /// AC-6: one more second off clip 2's head moves "starts right here."
    /// from 6.0–7.4 to 5.0–6.4, words unchanged.
    @Test func trimHeadShiftsCue() {
        var recipe = project()
        #expect(span("starts right here.", in: recipe) == [6.0, 7.4])
        recipe.clips[1].trimStart = 1
        #expect(span("starts right here.", in: recipe) == [5.0, 6.4])
    }

    /// A cue whose words fall inside the trimmed second hides — and comes
    /// back with the trim.
    @Test func cueInsideTrimmedSecondHides() {
        var recipe = project()
        #expect(span("The road to Vík", in: recipe) != nil)
        recipe.clips[1].trimStart = 1.3
        #expect(span("The road to Vík", in: recipe) == nil)
        #expect(recipe.captions?.cues.contains { $0.text == "The road to Vík" } == true, "hidden, not deleted")
        recipe.clips[1].trimStart = 0
        #expect(span("The road to Vík", in: recipe) != nil)
    }

    /// Twice the speed: a cue plays in half the time.
    @Test func speedScalesCue() {
        var recipe = project()
        recipe.clips[1].speed = 2
        #expect(span("starts right here.", in: recipe) == [4.5, 5.2])
    }

    /// Dragged on C1, a block never overlaps the one beside it nor leaves
    /// its clip.
    @Test func dragNeverOverlapsNeighbour() {
        let recipe = project()
        let lake = recipe.captions!.cues.first { $0.text == "Listen to" }!
        let moved = try! #require(CaptionTimeline.dragged(lake.id, edge: .body, by: 5, in: recipe))
        // "that water." starts at 12.0: "Listen to" (0.8 s) ends there at most.
        var after = recipe
        after.captions!.cues[after.captions!.cues.firstIndex { $0.id == lake.id }!] = moved
        #expect(span("Listen to", in: after) == [11.2, 12.0])
        let back = CaptionTimeline.dragged(lake.id, edge: .body, by: -5, in: recipe)!
        after.captions!.cues[after.captions!.cues.firstIndex { $0.id == lake.id }!] = back
        #expect(span("Listen to", in: after) == [9.2, 10.0], "never before its clip starts")
        let stretched = CaptionTimeline.dragged(lake.id, edge: .end, by: 3, in: recipe)!
        after.captions!.cues[after.captions!.cues.firstIndex { $0.id == lake.id }!] = stretched
        #expect(span("Listen to", in: after) == [10.8, 12.0])
    }

    /// AC-17: the overview's marks are the cues, where they play.
    @Test func overviewMarksMatchCues() {
        let recipe = project()
        let placed = CaptionTimeline.placed(recipe.captions, in: recipe)
        #expect(placed.count == recipe.captions!.cues.count)
        #expect(placed.map(\.start) == placed.map(\.start).sorted())
    }
}

// MARK: - Task 9 · AC-9

struct CaptionLayoutTests {
    /// AC-9: Box, 6 %, Bottom on 1080×1920 — text 65 ± 3 px, centred on
    /// y 1632 ± 19.
    @Test func boxSixPercentBottomOn1080x1920() {
        var lane = VideoCaptionLane()
        lane.style = .box
        let frame = CGSize(width: 1080, height: 1920)
        #expect(abs(CaptionLayout.textHeight(frame: frame, sizePercent: 6) - 64.8) < 0.01)
        let typeset = VideoCaptionRenderer.typeset("starts right here.", lane: lane, frame: frame)
        #expect(abs(typeset.textHeight - 64.8) < 3)
        #expect(abs(typeset.plate.midY - 1632) < 19)
        #expect(abs(typeset.plate.midX - 540) < 1)
    }

    /// Word by Word shows each word from when it is said.
    @Test func wordByWordRevealsAtWordTimes() {
        let cue = CaptionLayout.Cue(id: UUID(), start: 6.0, end: 7.4, text: "starts right here.", words: [
            .init(text: "starts", start: 6.0, end: 6.38), .init(text: "right", start: 6.4, end: 6.7), .init(text: "here.", start: 6.72, end: 7.4),
        ])
        #expect(CaptionLayout.visibleWordCount(cue, at: 6.1) == 1)
        #expect(CaptionLayout.visibleWordCount(cue, at: 6.5) == 2)
        #expect(CaptionLayout.visibleWordCount(cue, at: 7.0) == 3)
    }

    /// A cue typed over has no word times: its words share its time evenly.
    @Test func editedCueSpreadsWordsEvenly() {
        let cue = CaptionCue(clipID: UUID(), sourceStart: 2, sourceEnd: 3.2, text: "one two three", isEdited: true)
        let words = CaptionEditing.evenWords(cue)
        #expect(zip(words.map(\.start), [2, 2.4, 2.8]).allSatisfy { abs($0 - $1) < 1e-9 })
        #expect(abs(words.last!.end - 3.2) < 1e-9)
    }
}
