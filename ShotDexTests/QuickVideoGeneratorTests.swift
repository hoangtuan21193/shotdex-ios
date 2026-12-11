import Foundation
import Testing
@testable import ShotDex

/// FS-12.19 §4 — the Quick Video generator. Songs are synthetic beat grids
/// (no copyrighted music); look-alikes are answered by the test, since the
/// simulator's Vision prints are constant.
struct QuickVideoGeneratorTests {
    // MARK: Fixtures

    static func song(bpm: Double, duration: Double, id: String = "song") -> QuickVideoSong {
        let period = 60 / bpm
        let beats = stride(from: 0.0, to: duration, by: period).map { $0 }
        return QuickVideoSong(
            source: .bundled(id: id),
            duration: duration,
            analysis: BeatAnalysis(bpm: bpm, beats: beats, downbeatPhase: 0, confidence: 1)
        )
    }

    static func photo(_ index: Int, landscape: Bool = false, minute: Double? = nil) -> QuickVideoItem {
        QuickVideoItem(
            assetID: "p\(index)", kind: .photo,
            creationDate: (minute ?? Double(index)) * 60,
            pixelWidth: landscape ? 4000 : 3000, pixelHeight: landscape ? 3000 : 4000
        )
    }

    static func video(_ id: String, seconds: Double, minute: Double) -> QuickVideoItem {
        QuickVideoItem(
            assetID: id, kind: .video, creationDate: minute * 60,
            pixelWidth: 1920, pixelHeight: 1080, sourceDuration: seconds
        )
    }

    /// Where each cut is on the timeline as playback lays it out (overlaps
    /// clamped the way the player clamps them): the middle of its crossfade.
    static func cuts(_ recipe: VideoProjectRecipe) -> [Double] {
        let durations = recipe.clips.map(\.effectiveDuration)
        let overlaps = VideoTimelineMath.effectiveOverlaps(
            requested: recipe.transitions.map(\.requestedOverlap), durations: durations
        )
        let placements = VideoTimelineMath.placements(durations: durations, overlaps: overlaps)
        return (0..<max(recipe.clips.count - 1, 0)).map { placements[$0 + 1].start + overlaps[$0] / 2 }
    }

    static func twelvePhotos() -> [QuickVideoItem] {
        (0..<12).map { photo($0, landscape: [2, 5, 8].contains($0)) }
    }

    // MARK: AC-3 / AC-4 — photos on the beat

    @Test func photosLandOnBars96() {
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(
            items: Self.twelvePhotos(), songs: [Self.song(bpm: 96, duration: 120)], length: .allPhotos
        ))
        let cuts = Self.cuts(plan.recipe)
        #expect(cuts.count == 11)
        for (index, cut) in cuts.enumerated() {
            #expect(abs(cut - Double(index + 1) * 2.5) < 1.0 / 30, "cut \(index) at \(cut)")
        }
        #expect(plan.recipe.transitions.allSatisfy { $0.kind == .crossfade && $0.duration == 0.5 })
        #expect(QuickVideoGenerator.beatsPerPhoto(bpm: 96) == 4)
    }

    @Test func fastMusicCutsStraight() {
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(
            items: Self.twelvePhotos(), songs: [Self.song(bpm: 140, duration: 120)], length: .allPhotos
        ))
        #expect(plan.recipe.transitions.allSatisfy { $0.kind == .none })
        let beat = 60.0 / 140
        for (index, cut) in Self.cuts(plan.recipe).enumerated() {
            #expect(abs(cut - Double(index + 1) * 4 * beat) < 1.0 / 30)
        }
        #expect(abs(plan.recipe.clips[3].photoDuration - 4 * beat) < 0.001)
    }

    // MARK: AC-5 — no music

    @Test func noMusicDefaults() {
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(items: Self.twelvePhotos(), length: .allPhotos))
        #expect(plan.recipe.clips.allSatisfy { $0.photoDuration == 3 })
        #expect(plan.recipe.transitions.count == 11)
        #expect(plan.recipe.transitions.allSatisfy { $0.kind == .crossfade && $0.duration == 0.5 })
        #expect(plan.recipe.musicTracks.isEmpty)
        let effects = plan.recipe.clips.map(\.effect)
        #expect(!effects.contains(.none))
        #expect(!effects.contains { [.shake, .blurIn, .blurOut, .softGlow, .vignettePulse].contains($0) })
        // Photos 2, 5, 8 are landscape: the third one (8) pans.
        #expect(effects[8] == .panLeft)
        #expect(effects[0] == .zoomIn && effects[1] == .zoomOut && effects[2] == .zoomIn)
    }

    @Test func reduceMotionKeepsPhotosStill() {
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(
            items: Self.twelvePhotos(), length: .allPhotos, reducesMotion: true
        ))
        #expect(plan.recipe.clips.allSatisfy { $0.effect == .none })
    }

    // MARK: AC-6 — bursts and look-alikes

    @Test func burstsKeepOneFavourite() {
        var items = (0..<6).map { Self.photo($0) }
        // A burst of four, the third a favourite, shot a second apart.
        let burst = (0..<4).map { index -> QuickVideoItem in
            var item = Self.photo(100 + index, minute: 10)
            item.creationDate = 600 + Double(index)
            item.burstID = "B"
            item.isFavorite = index == 2
            return item
        }
        // Two look-alikes a second apart.
        var first = Self.photo(200, minute: 20)
        var second = Self.photo(201, minute: 20)
        first.creationDate = 1200; second.creationDate = 1201
        second.sharpness = 0.9; first.sharpness = 0.3
        items += burst + [first, second]
        let plan = QuickVideoGenerator.plan(
            QuickVideoRequest(items: items, length: .allPhotos),
            lookAlike: { Set([$0.assetID, $1.assetID]) == ["p200", "p201"] }
        )
        let ids = plan.recipe.clips.map(\.assetID)
        #expect(ids.filter { $0.hasPrefix("p10") }.count == 1)
        #expect(ids.contains("p102"))
        #expect(ids.contains("p201") && !ids.contains("p200"))
        #expect(plan.usedCount == 8 && plan.totalCount == 12)
    }

    @Test func sampledLookAlikesNeverStandTogether() {
        // p1 and p3 look alike but are minutes apart; sampling drops p2.
        let items = (0..<5).map { Self.photo($0) }
        let kept = QuickVideoGenerator.removeAdjacentLookAlikes(
            [items[0], items[1], items[3], items[4]],
            lookAlike: { Set([$0.assetID, $1.assetID]) == ["p1", "p3"] }
        )
        #expect(kept.map(\.assetID) == ["p0", "p1", "p4"])

        // The last picture looks like the one before it: that one gives way.
        let tail = QuickVideoGenerator.removeAdjacentLookAlikes(
            [items[0], items[1], items[2], items[4]],
            lookAlike: { Set([$0.assetID, $1.assetID]) == ["p2", "p4"] }
        )
        #expect(tail.map(\.assetID) == ["p0", "p1", "p4"])

        // The swap must not leave a new pair behind: p1 ~ p4 and p2 ~ p4.
        let chain = QuickVideoGenerator.removeAdjacentLookAlikes(
            [items[0], items[1], items[2], items[4]],
            lookAlike: { [["p2", "p4"], ["p1", "p4"]].contains(Set([$0.assetID, $1.assetID])) }
        )
        #expect(chain.map(\.assetID) == ["p0", "p4"])
    }

    // The stand-in look-alike test needs both the moment and the
    // orientation: a trip of landscapes a day apart keeps every picture.
    @Test func sameMomentNeedsTimeAndOrientation() {
        var a = Self.photo(0), b = Self.photo(1)
        a.creationDate = 1_000; b.creationDate = 1_002
        #expect(QuickVideoGenerator.sameMoment(a, b))
        b.creationDate = 1_000 + 86_400
        #expect(!QuickVideoGenerator.sameMoment(a, b))
        b.creationDate = 1_001
        swap(&b.pixelWidth, &b.pixelHeight)
        #expect(!QuickVideoGenerator.sameMoment(a, b))

        let days = (0..<14).map { index -> QuickVideoItem in
            var item = Self.photo(index)
            item.creationDate = Double(index) * 86_400
            return item
        }
        let plan = QuickVideoGenerator.plan(
            QuickVideoRequest(items: days, songs: [], length: .allPhotos, aspect: nil, reducesMotion: false),
            lookAlike: QuickVideoGenerator.sameMoment
        )
        #expect(plan.usedCount == 14)
    }

    // Detected beats wander: a video that does not reach its first beat is
    // left out, and the cuts stay on the grid.
    @Test func jitteredBeatsDropAVideoThatFallsShort() {
        let even = Self.song(bpm: 96, duration: 120).analysis
        var analysis = even
        analysis.beats = even.beats.enumerated().map { $0.offset % 2 == 1 ? $0.element + 0.2 : $0.element }
        let song = QuickVideoSong(source: .bundled(id: "song"), duration: 120, analysis: analysis)
        var items = Self.twelvePhotos()
        // 0.625 s nominal beat + 0.5 crossfade = 1.125 s: passes the nominal
        // check, but the jittered gap after a photo is 0.825 s + 1 s halves.
        items.insert(Self.video("edge", seconds: 1.2, minute: 2.5), at: 3)
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(items: items, songs: [song], length: .allPhotos))
        for cut in Self.cuts(plan.recipe) {
            #expect(song.analysis.beats.contains { abs($0 - cut) < 1.0 / 30 }, "cut \(cut) off the beat")
        }
        for clip in plan.recipe.clips where clip.kind == .video {
            #expect(clip.effectiveDuration <= (clip.sourceDuration ?? 0) + 0.0001)
        }
    }

    // A video too short for a beat is left out; one a little longer than a
    // beat still keeps every later cut on the grid.
    @Test func shortVideosKeepTheGrid() {
        var items = Self.twelvePhotos()
        items.insert(Self.video("tiny", seconds: 0.5, minute: 0.5), at: 1)
        items.insert(Self.video("brief", seconds: 1.4, minute: 4.5), at: 6)
        let song = Self.song(bpm: 96, duration: 120)
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(items: items, songs: [song], length: .allPhotos))
        let ids = plan.recipe.clips.map(\.assetID)
        #expect(!ids.contains("tiny") && ids.contains("brief"))
        let brief = plan.recipe.clips.first { $0.assetID == "brief" }
        #expect((brief?.effectiveDuration ?? 99) <= 1.4 + 0.0001)
        let beats = song.analysis.beats
        for cut in Self.cuts(plan.recipe) {
            #expect(beats.contains { abs($0 - cut) < 1.0 / 30 }, "cut \(cut) off the beat")
        }
        let durations = plan.recipe.clips.map(\.effectiveDuration)
        let played = VideoTimelineMath.totalDuration(
            durations: durations,
            overlaps: VideoTimelineMath.effectiveOverlaps(
                requested: plan.recipe.transitions.map(\.requestedOverlap), durations: durations
            )
        )
        #expect(abs(played - plan.duration) < 0.001)
    }

    // MARK: AC-7 — videos by length

    @Test func videoSegmentsByLength() {
        let items = [
            Self.video("v4", seconds: 4, minute: 0),
            Self.video("v20", seconds: 20, minute: 1),
            Self.video("v60", seconds: 60, minute: 2),
        ]
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(
            items: items, songs: [Self.song(bpm: 96, duration: 120)], length: .allPhotos
        ))
        let cuts = Self.cuts(plan.recipe)
        #expect(abs(cuts[0] - 3.75) < 0.001)
        #expect(abs(cuts[1] - cuts[0] - 6.25) < 0.001)
        #expect(abs(plan.duration - cuts[1] - 10.0) < 0.3)
        #expect(plan.recipe.clips.allSatisfy { $0.isMuted })
        // v20 plays from its middle.
        let middle = plan.recipe.clips[1]
        #expect(abs((middle.trimStart + (middle.trimEnd ?? 0)) / 2 - 10) < 0.001)

        let silent = QuickVideoGenerator.plan(QuickVideoRequest(items: items, length: .allPhotos))
        #expect(silent.recipe.clips[0].effectiveDuration == 4)
        #expect(silent.recipe.clips.allSatisfy { !$0.isMuted })
        #expect(abs(silent.recipe.clips[1].effectiveDuration - 20.0 / 3) < 0.001)
        #expect(silent.recipe.clips[2].effectiveDuration == 10)
    }

    // MARK: AC-8 — length presets

    @Test func lengthPresetsSampleEvenly() {
        let album = (0..<240).map { Self.photo($0) }
        let short = QuickVideoGenerator.plan(QuickVideoRequest(items: album, length: .short))
        #expect(short.duration <= 32 && short.duration > 25)
        #expect(short.usedCount < 240 && short.totalCount == 240)
        #expect(short.recipe.clips.first?.assetID == "p0")
        #expect(short.recipe.clips.last?.assetID == "p239")
        #expect(short.recipe.clips.allSatisfy { $0.photoDuration >= 1.2 })

        let all = QuickVideoGenerator.plan(QuickVideoRequest(items: album, length: .allPhotos))
        #expect(all.usedCount == 240)

        let huge = (0..<1500).map { Self.photo($0) }
        let capped = QuickVideoGenerator.plan(QuickVideoRequest(items: huge, length: .allPhotos))
        #expect(capped.usedCount == 1000 && capped.totalCount == 1500)

        let withMusic = QuickVideoGenerator.plan(QuickVideoRequest(
            items: album, songs: [Self.song(bpm: 96, duration: 180)], length: .oneMinute
        ))
        #expect(withMusic.duration <= 60.5)
        #expect(withMusic.duration > 50)
    }

    // MARK: AC-9 — aspect

    @Test func majorityPortraitIs916() {
        let mostlyPortrait = (0..<10).map { Self.photo($0, landscape: $0 < 3) }
        #expect(QuickVideoGenerator.plan(QuickVideoRequest(items: mostlyPortrait)).recipe.aspect == .r9x16)
        let mostlyLandscape = (0..<10).map { Self.photo($0, landscape: $0 < 6) }
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(items: mostlyLandscape))
        #expect(plan.recipe.aspect == .r16x9)
        #expect(plan.recipe.framing == .fit && plan.recipe.background.kind == .blur)
        let forced = QuickVideoGenerator.plan(QuickVideoRequest(items: mostlyPortrait, aspect: .r1x1))
        #expect(forced.recipe.aspect == .r1x1)
    }

    // MARK: AC-19 — a short song repeats

    @Test func shortSongRepeats() {
        let song = Self.song(bpm: 96, duration: 20, id: "mine")
        let photos = (0..<18).map { Self.photo($0) }
        let plan = QuickVideoGenerator.plan(QuickVideoRequest(items: photos, songs: [song], length: .allPhotos))
        #expect(plan.duration > 40)
        let tracks = plan.recipe.musicTracks
        #expect(tracks.count >= 3)
        #expect(tracks.allSatisfy { $0.source == .bundled(id: "mine") })
        #expect(abs(tracks[1].start - 18) < 0.001 && tracks[1].fadeIn == 2)
        #expect(tracks[0].fadeIn == 0)
        #expect(abs((tracks.last?.end ?? 0) - plan.duration) < 0.001)

        // A few-second clip is not a song: no music, nothing muted.
        let jingle = Self.song(bpm: 96, duration: 3, id: "jingle")
        let silent = QuickVideoGenerator.plan(QuickVideoRequest(items: photos, songs: [jingle], length: .allPhotos))
        #expect(silent.recipe.musicTracks.isEmpty)

        // A song with no steady beat still plays; cuts follow their own
        // lengths and the videos' sound is off.
        let loose = QuickVideoSong(
            source: .bundled(id: "loose"), duration: 60,
            analysis: BeatAnalysis(bpm: 0, beats: [], downbeatPhase: 0, confidence: 0)
        )
        let unsynced = QuickVideoGenerator.plan(QuickVideoRequest(items: photos, songs: [loose], length: .allPhotos))
        #expect(!unsynced.recipe.musicTracks.isEmpty)
        #expect(unsynced.recipe.clips.allSatisfy { $0.photoDuration == 3 })
        let beats = QuickVideoGenerator.timelineBeats([song], until: 100)
        for cut in Self.cuts(plan.recipe) {
            #expect(beats.contains { abs($0 - cut) < 1.0 / 30 }, "cut \(cut) off the beat")
        }
    }

    // MARK: AC-17 — Studio defaults

    @Test func studioDefaultsCrossfadeAndMove() {
        var recipe = VideoProjectRecipe(clips: (0..<5).map { VideoClip(assetID: "a\($0)", kind: .photo) })
        QuickVideoGenerator.applyStudioDefaults(to: &recipe)
        #expect(recipe.transitions.count == 4)
        #expect(recipe.transitions.allSatisfy { $0.kind == .crossfade && $0.duration == 0.5 })
        #expect(recipe.clips.allSatisfy { $0.effect != .none })

        var single = VideoProjectRecipe(clips: [VideoClip(assetID: "v", kind: .video)])
        QuickVideoGenerator.applyStudioDefaults(to: &single)
        #expect(single.clips[0].effect == .none && single.transitions.isEmpty)
    }

    // MARK: Bundled songs (§6)

    @Test func creditSitsOnTheLastThreeSeconds() {
        let credits = QuickVideoGenerator.creditOverlays(["\u{201C}Dreamer\u{201D} Kevin MacLeod · CC BY 4.0"], videoEnd: 30)
        #expect(credits.count == 1)
        #expect(credits[0].start == 27 && credits[0].duration == 3)
        #expect(credits[0].overlay.text.contains("Kevin MacLeod"))
        #expect(credits[0].overlay.center.x == 0.5 && credits[0].overlay.center.y == 0.5)
        #expect(QuickVideoGenerator.creditOverlays([], videoEnd: 30).isEmpty)
        // A video shorter than the credit shows it all along.
        let short = QuickVideoGenerator.creditOverlays(["x"], videoEnd: 2)
        #expect(short[0].start == 0 && short[0].duration == 2)
    }

    @Test func bundledChainStartsWithTheChoiceAndWraps() {
        let ids = MusicTrackCatalog.availableTracks.map(\.id)
        let chain = MusicTrackCatalog.chain(startingWith: ids[2]).map(\.id)
        #expect(chain == Array(ids[2...] + ids[..<2]))
        #expect(MusicTrackCatalog.chain(startingWith: "missing").isEmpty)
    }

    /// Every catalog entry has its file in the app and a credit naming its
    /// author — the licence's one condition.
    @Test func everyBundledSongShipsWithItsCredit() {
        for track in MusicTrackCatalog.availableTracks {
            #expect(track.url != nil, "\(track.id).m4a is not in the app bundle")
            #expect(track.credit.contains(track.artist) && track.credit.contains("4.0"))
            // The author's site or the licence link, as each asks.
            #expect(track.credit.contains("incompetech.com") || track.credit.contains("scottbuckley.com.au"))
            #expect(MusicTrackCatalog.track(id: track.id) == track)
        }
    }

    /// `songsCover` agrees with where `musicTracks` places the songs: true
    /// exactly when the last song, played once, reaches the end.
    @Test func songsCoverMatchesPlacement() {
        let songs = [Self.song(bpm: 100, duration: 60, id: "a"), Self.song(bpm: 100, duration: 40, id: "b")]
        let reach = 60 + 40 - 2 * QuickVideoGenerator.songCrossfade
        for length in [30.0, 59, 61, reach - 0.5, reach, reach + 0.5, 150] {
            let tracks = QuickVideoGenerator.musicTracks(songs, length: length)
            let ids = tracks.compactMap { track -> String? in
                if case .bundled(let id) = track.source { return id }
                return nil
            }
            // Covered = no song plays a second time.
            let repeats = Set(ids).count < ids.count
            #expect(QuickVideoGenerator.songsCover(songs, length: length) == !repeats, "length \(length)")
        }
        #expect(!QuickVideoGenerator.songsCover([Self.song(bpm: 100, duration: 5)], length: 3))
    }
}
