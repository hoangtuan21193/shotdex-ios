import Foundation
import Testing
@testable import ShotDex

/// The Video Studio project as stored JSON (FS-12.04 §7, FS-12.18 §5): it
/// reads leniently. A key this build no longer writes is ignored, a key it
/// has added since is defaulted, and one unreadable clip, overlay or music
/// bed costs that element only — never the project, which the model would
/// otherwise quietly rebuild from scratch.
struct VideoRecipeDecodingTests {
    private func decode(_ json: String) throws -> VideoProjectRecipe {
        try JSONDecoder().decode(VideoProjectRecipe.self, from: Data(json.utf8))
    }

    private let clipA = "11111111-1111-1111-1111-111111111111"
    private let clipB = "22222222-2222-2222-2222-222222222222"
    private let clipC = "33333333-3333-3333-3333-333333333333"

    /// FS-12.04 AC-15: a project saved with a Master level of 0.5 opens, and
    /// the level it had is nowhere in what the project now holds.
    @Test func aMasterKeyIsIgnored() throws {
        let recipe = try decode("""
        {"clips":[{"id":"\(clipA)","assetID":"a","kind":"video","trimStart":0,"trimEnd":10,"sourceDuration":10}],
         "videoVolume":1,"masterVolume":0.5}
        """)
        #expect(recipe.clips.count == 1)
        #expect(recipe.videoVolume == 1)
        // Round trip: the key is gone from what this build writes.
        let written = String(decoding: try JSONEncoder().encode(recipe), as: UTF8.self)
        #expect(!written.contains("masterVolume"))
    }

    /// A draft from an older build has none of the keys added since — not
    /// even the ones every recipe now writes. It opens with their defaults.
    @Test func aProjectMissingNewerKeysStillOpens() throws {
        let recipe = try decode("""
        {"clips":[{"id":"\(clipA)","assetID":"a","kind":"photo"},
                  {"id":"\(clipB)","assetID":"b","kind":"video"}]}
        """)
        #expect(recipe.clips.map(\.assetID) == ["a", "b"])
        #expect(recipe.clips[0].photoDuration == VideoClip.defaultPhotoDuration)
        #expect(recipe.clips[1].speed == 1)
        #expect(recipe.clips[1].trimEnd == nil)
        #expect(recipe.transitions.count == 1)
        #expect(recipe.nodes.count == 1)
        #expect(recipe.aspect == .r16x9)
        #expect(recipe.videoVolume == 1)
        #expect(recipe.musicTracks.isEmpty)
        #expect(recipe.overlays.isEmpty)
    }

    /// FS-12.18 AC-10: one clip this build cannot read is dropped and the
    /// rest of the project — the other clips, the boundaries between them,
    /// music, captions — opens as it was.
    @Test func oneBrokenClipKeepsTheRest() throws {
        let recipe = try decode("""
        {"clips":[{"id":"\(clipA)","assetID":"a","kind":"photo","photoDuration":2},
                  {"id":"\(clipB)","assetID":"b","kind":"hologram"},
                  {"id":"\(clipC)","assetID":"c","kind":"photo","photoDuration":4}],
         "transitions":[{"kind":"crossfade","duration":0.5},{"kind":"none","duration":0.5}],
         "musicTracks":[{"id":"\(clipA)","source":{"bundled":{"id":"calm"}},"volume":0.6},
                        {"id":"\(clipB)","source":{"streamed":{"url":"x"}}}],
         "overlays":[{"overlay":{"broken":true}}],
         "aspect":"r9x16","videoVolume":0.4}
        """)
        #expect(recipe.clips.map(\.assetID) == ["a", "c"])
        #expect(recipe.clips[1].photoDuration == 4)
        #expect(recipe.transitions.count == 1)
        #expect(recipe.musicTracks.count == 1)
        #expect(recipe.musicTracks[0].volume == 0.6)
        #expect(recipe.overlays.isEmpty)
        #expect(recipe.aspect == .r9x16)
        #expect(recipe.videoVolume == 0.4)
    }

    /// A value this build does not know falls back to the default for that
    /// one field; the clip stays.
    @Test func anUnknownEffectKeepsTheClip() throws {
        let recipe = try decode("""
        {"clips":[{"id":"\(clipA)","assetID":"a","kind":"video","effect":"hyperspace","speed":2}],
         "aspect":"r7x3"}
        """)
        #expect(recipe.clips.count == 1)
        #expect(recipe.clips[0].effect == .none)
        #expect(recipe.clips[0].speed == 2)
        #expect(recipe.aspect == .r16x9)
    }

    /// What this build writes, it reads back unchanged.
    @Test func aRecipeRoundTrips() throws {
        var recipe = VideoProjectRecipe(clips: VideoStudioModelFixture.videoClips(2))
        recipe.syncTransitionsWithClips()
        recipe.clips[1].speed = 2
        recipe.clips[0].fadeIn = 0.5
        recipe.musicTracks = [MusicTrack(source: .bundled(id: "calm"))]
        recipe.markers = [TimedMarker(time: 3)]
        recipe.videoVolume = 0.7
        let data = try JSONEncoder().encode(recipe)
        #expect(try JSONDecoder().decode(VideoProjectRecipe.self, from: data) == recipe)
    }

    /// A boundary that cannot be read keeps its place with defaults; the
    /// ones after it do not slide.
    @Test func aBrokenTransitionKeepsItsPlace() throws {
        let ids = (1...4).map { "0000000\($0)-0000-0000-0000-000000000000" }
        let clips = ids.map { "{\"id\":\"\($0)\",\"assetID\":\"a\",\"kind\":\"photo\"}" }.joined(separator: ",")
        let json = """
        {"clips":[\(clips)],
         "transitions":[{"kind":"crossfade","duration":0.5},{"kind":"teleport"},{"kind":"wipe","duration":1}],
         "markers":[{"time":3}]}
        """
        let recipe = try JSONDecoder().decode(VideoProjectRecipe.self, from: Data(json.utf8))
        #expect(recipe.transitions.map(\.kind) == [.crossfade, .none, .wipe])
        #expect(recipe.transitions[2].duration == 1)
        #expect(recipe.markers.map(\.time) == [3])
    }
}

extension VideoRecipeDecodingTests {
    /// FS-12.10 §6: the old 1080p/4K preset key and the old colour-only
    /// background are ignored; the project opens at the defaults.
    @Test func oldRenderPresetKeyIsIgnored() throws {
        let recipe = try JSONDecoder().decode(VideoProjectRecipe.self, from: Data("""
        {"clips":[{"id":"11111111-1111-1111-1111-111111111111","assetID":"a","kind":"photo"}],
         "renderPreset":"uhd4K","background":{"red":0.5,"green":0.5,"blue":0.5},"aspect":"r9x16"}
        """.utf8))
        #expect(recipe.clips.count == 1)
        #expect(recipe.aspect == .r9x16)
        #expect(recipe.resolution == .p1080)
        #expect(recipe.background == VideoBackground())
        let written = String(decoding: try JSONEncoder().encode(recipe), as: UTF8.self)
        #expect(!written.contains("renderPreset"))
    }

    /// A codec, a rate, a ratio or a framing this build cannot read falls
    /// back to its default; the rest of Video Settings is kept.
    @Test func unknownCodecFallsBackToH264() throws {
        let recipe = try JSONDecoder().decode(VideoProjectRecipe.self, from: Data("""
        {"clips":[{"id":"11111111-1111-1111-1111-111111111111","assetID":"a","kind":"photo"}],
         "codec":"av1","frameRate":48,"resolution":"uhd4K","framing":"fill",
         "background":{"kind":"blur","blurAmount":70}}
        """.utf8))
        #expect(recipe.codec == .h264)
        #expect(recipe.frameRate == .fps30)
        #expect(recipe.resolution == .uhd4K)
        #expect(recipe.framing == .fill)
        #expect(recipe.background.kind == .blur && recipe.background.blurAmount == 70)
    }

    /// Video Settings round-trip whole.
    @Test func videoSettingsRoundTrip() throws {
        var recipe = VideoProjectRecipe(clips: [VideoClip(assetID: "a", kind: .photo)])
        recipe.aspect = .r21x9
        recipe.framing = .fill
        recipe.background = VideoBackground(kind: .image, colour: .white, blurAmount: 20, imageAssetID: "bg")
        recipe.resolution = .p720
        recipe.frameRate = .fps60
        recipe.codec = .hevc
        let back = try JSONDecoder().decode(VideoProjectRecipe.self, from: JSONEncoder().encode(recipe))
        #expect(back == recipe)
    }

    /// FS-12.12 §7: a music bed stored before beats existed opens with Snap
    /// off, Every Beat, Offset 0.
    @Test func musicTrackWithoutBeatKeysDecodesDefaults() throws {
        let recipe = try decode("""
        {"clips":[{"id":"\(clipA)","assetID":"a","kind":"photo"}],
         "musicTracks":[{"id":"\(clipB)","source":{"bundled":{"id":"song"}},"start":0,"volume":0.8}]}
        """)
        let bed = try #require(recipe.musicTracks.first)
        #expect(bed.beatSnap == MusicBeatSnap())
        #expect(bed.volume == 0.8)
    }

    /// Beat keys that will not read — a division this build does not know,
    /// an Offset of the wrong type, one out of range — cost those keys, not
    /// the bed or the project.
    @Test func garbageBeatKeysDecodeDefaults() throws {
        let recipe = try decode("""
        {"clips":[{"id":"\(clipA)","assetID":"a","kind":"photo"}],
         "musicTracks":[
           {"id":"\(clipB)","source":{"bundled":{"id":"song"}},"beatSnap":{"isOn":true,"division":"halfBar","offsetMs":"x"}},
           {"id":"\(clipC)","source":{"bundled":{"id":"song"}},"beatSnap":{"isOn":"yes","offsetMs":900}}]}
        """)
        #expect(recipe.musicTracks.count == 2)
        #expect(recipe.musicTracks[0].beatSnap == MusicBeatSnap(isOn: true, division: .beat, offsetMs: 0))
        #expect(recipe.musicTracks[1].beatSnap == MusicBeatSnap(isOn: false, division: .beat, offsetMs: 250))
        // And it writes back what it read.
        let again = try JSONDecoder().decode(VideoProjectRecipe.self, from: JSONEncoder().encode(recipe))
        #expect(again.musicTracks.map(\.beatSnap) == recipe.musicTracks.map(\.beatSnap))
    }
}
