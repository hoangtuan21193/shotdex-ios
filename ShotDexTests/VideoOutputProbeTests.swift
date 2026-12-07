import AVFoundation
import CoreGraphics
import Foundation
import Testing
@testable import ShotDex
import ShotDexKit

/// The preview item with a video target attached — what the Video Studio
/// stage does. On the iOS 27.0 (iPhone 17) and 27.1 (Duo) simulators an
/// item that carries a video composition fails once a video output is
/// attached (-11800 / -12784, "The preview can't play this project"); the
/// same item without its composition gets past one second there, and iOS
/// 26.5 plays both.
/// That failure is recorded as a known issue on those simulators only, so a
/// run on a real iOS 27 device is the proof that the preview works
/// (REAL_DEVICE_CHECKS).
@Suite(.serialized) @MainActor
struct VideoOutputProbeTests {
    @Test(arguments: [true, false])
    func previewWithVideoOutput(keepsVideoComposition: Bool) async throws {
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
        if !keepsVideoComposition { item.videoComposition = nil }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        item.add(output)
        let player = AVPlayer(playerItem: item)
        // Registered after the directory's defer, so it runs first: the
        // player stops reading before its files go.
        defer {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        player.isMuted = true
        player.play()
        func played() -> Bool {
            let time = player.currentTime()
            return time.isNumeric && time.seconds >= 1.0
        }
        var ticks = 0
        while item.status != .failed, !played(), ticks < 80 {
            try await Task.sleep(for: .milliseconds(100))
            ticks += 1
        }
        let error = item.error as NSError?
        let underlying = error?.userInfo[NSUnderlyingErrorKey] as? NSError
        let codes = "\(error?.code ?? 0) / \(underlying?.code ?? 0) at \(player.currentTime().seconds) s"
        let refusedByRuntime = error?.code == AVError.Code.unknown.rawValue && underlying?.code == -12784
        if keepsVideoComposition, Self.isMeasuredIOS27Simulator {
            // Deterministic there: a runtime that starts playing it makes
            // this report "known issue not recorded" — drop the branch then.
            withKnownIssue("iOS 27.0/27.1 simulators refuse video compositions on a playback target") {
                #expect(item.status == .readyToPlay && played(), Comment(rawValue: codes))
            }
            #expect(item.status == .failed && refusedByRuntime, "not the runtime's refusal (a stall or another error): \(codes)")
        } else {
            #expect(item.status == .readyToPlay, Comment(rawValue: codes))
            #expect(played(), Comment(rawValue: codes))
        }
    }

    /// The two runtimes measured on 2026-12-08: iPhone 17 27.0, Duo 27.1.
    private static var isMeasuredIOS27Simulator: Bool {
        #if targetEnvironment(simulator)
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return version.majorVersion == 27 && version.minorVersion <= 1
        #else
        return false
        #endif
    }
}
