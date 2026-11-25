import AVFoundation
import CoreGraphics
import Foundation
import Testing
@testable import ShotDex
import ShotDexKit

/// The preview player over a project of stills only. On the Duo 27.1 sim a
/// two-photo project showed "The preview can't play this project" (log:
/// `itemfig_rebuildRenderPipelinesAndBoss() failed with err=-12784`): iOS
/// 27.1 gives an empty composition track an invalid time range, the old
/// "shorter than a frame" check read NaN and kept the builder's two empty
/// audio tracks, and the player could not build an audio pipeline for them.
/// The test host has no video target (no AVPlayerLayer), so the playback half
/// covers the audio pipeline only: the other 27.1 failure — any video
/// composition on a layer — is the simulator runtime's (INTENTS_LOOP 20d2).
@Suite(.serialized) @MainActor
struct VideoPhotoPreviewPlaybackTests {
    /// An empty composition track carries no media whatever its time range
    /// reads as on this OS; one with a second of samples does.
    @Test func emptyTrackCarriesNoMedia() async throws {
        let directory = try VideoExportFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let tone = directory.appendingPathComponent("tone.m4a")
        try await VideoExportFixtures.writeTone(seconds: 1, to: tone)
        // The asset stays in a local: a track does not retain its asset, and
        // inserting from a released one fails -11800 / -12780.
        let asset = AVURLAsset(url: tone)
        let source = try #require(try await asset.loadTracks(withMediaType: .audio).first)

        let composition = AVMutableComposition()
        let empty = try #require(composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid))
        let full = try #require(composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid))
        try withExtendedLifetime(asset) {
            try full.insertTimeRange(CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 1)), of: source, at: .zero)
        }

        #expect(!VideoCompositionBuilder.carriesMedia(empty))
        #expect(VideoCompositionBuilder.carriesMedia(full))
    }

    /// Two photos (one landscape, one portrait) in a 4:3 project, sound on: the item carries no audio track, and it
    /// plays to the end without failing.
    @Test func twoPhotosAtFourByThreePlayToTheEnd() async throws {
        let directory = try VideoExportFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let photoA = directory.appendingPathComponent("a.jpg")
        let photoB = directory.appendingPathComponent("b.jpg")
        try VideoExportFixtures.writePhoto(width: 1600, height: 1200, to: photoA)
        try VideoExportFixtures.writePhoto(width: 1200, height: 1600, red: 0.1, green: 0.6, blue: 0.3, to: photoB)

        let clipA = VideoClip(assetID: "S1|a.jpg", kind: .photo)
        let clipB = VideoClip(assetID: "S1|b.jpg", kind: .photo)
        var recipe = VideoProjectRecipe(clips: [clipA, clipB])
        recipe.syncTransitionsWithClips()
        recipe.aspect = .r4x3

        let service = VideoExportFixtures.service()
        defer { service.cleanupSession() }
        service.setServerFiles([clipA.assetID: photoA, clipB.assetID: photoB])
        let build = try await service.makePreviewItem(recipe: recipe, sources: [
            clipA.id: .photo(assetID: clipA.assetID, pixelSize: CGSize(width: 1600, height: 1200)),
            clipB.id: .photo(assetID: clipB.assetID, pixelSize: CGSize(width: 1200, height: 1600)),
        ])
        let item = build.playerItem
        let composition = try #require(item.asset as? AVComposition)
        let audio = composition.tracks(withMediaType: .audio)
        #expect(audio.isEmpty, "audio tracks left: \(audio.map(\.trackID))")

        // Not muted: a muted player never builds the audio pipeline, which
        // is the part that failed.
        let player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
        player.play()
        player.rate = 2
        let total = build.layout.totalDuration
        func ended() -> Bool { player.currentTime().seconds >= total - 0.05 }
        var ticks = 0
        while !ended(), item.status != .failed, ticks < Int(total / 2 * 10) + 60 {
            try await Task.sleep(for: .milliseconds(100))
            ticks += 1
        }
        let error = item.error as NSError?
        let underlying = error?.userInfo[NSUnderlyingErrorKey] as? NSError
        #expect(item.status != .failed, "\(error?.domain ?? "-") \(error?.code ?? 0) underlying \(underlying?.domain ?? "-") \(underlying?.code ?? 0)")
        #expect(ended(), "stopped at \(player.currentTime().seconds) of \(total)")
    }
}
