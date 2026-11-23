import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

/// FS-03.18 AC-3 and AC-4 — what one slider drag costs: drafts while the
/// finger moves, one full render on release, histograms throttled to five a
/// second plus one after release, and the original decoded once (AC-5).
@MainActor
@Suite(.serialized)
struct PhotoEditorControllerRenderTests {

    private func makeController(renderer: PhotoRenderService, photo: URL) async throws -> PhotoEditorController {
        let controller = PhotoEditorController(
            asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService(renderer: renderer)
        )
        controller.useSourceForTesting(try await renderer.inspectSource(at: photo))
        return controller
    }

    /// Waits for the render loop and the histogram after it to go quiet.
    private func settle(_ controller: PhotoEditorController, settles: Int) async {
        let clock = ContinuousClock()
        let start = clock.now
        while clock.now - start < .seconds(20) {
            if controller.renderCounts.settle >= settles, !controller.isRendering { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        // Then until the histogram after it has been built and nothing moves.
        var last = controller.renderCounts
        var quiet = 0
        while quiet < 4, clock.now - start < .seconds(25) {
            try? await Task.sleep(for: .milliseconds(150))
            quiet = controller.renderCounts == last ? quiet + 1 : 0
            last = controller.renderCounts
        }
    }

    /// Ten moves in one second (a tick every 100 ms), then release.
    private func drag(_ controller: PhotoEditorController, from start: Double) async {
        controller.beginContinuousChange()
        for tick in 1...10 {
            controller.setAdjustment(.exposure, value: start + Double(tick) * 0.05)
            try? await Task.sleep(for: .milliseconds(100))
        }
        controller.endContinuousChange()
    }

    /// AC-3 and AC-4: a drag of ten ticks draws drafts only — at most one
    /// per tick, since the loop keeps just the latest — and exactly one
    /// settle render on release. The histogram is built at most five times
    /// while dragging and once after the settle frame.
    @Test func dragDrawsDraftsThenOneSettle() async throws {
        let folder = try KeptOriginalTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("photo.jpg")
        try KeptOriginalTests.writePhoto(width: 3_000, height: 2_000, to: url)
        let renderer = PhotoRenderService()
        let controller = try await makeController(renderer: renderer, photo: url)

        await drag(controller, from: 0)
        let atRelease = controller.renderCounts
        await settle(controller, settles: 1)
        let counts = controller.renderCounts
        print("RENDER COUNTS drag of 10: \(counts) (at release \(atRelease))")

        #expect(counts.draft >= 1)
        #expect(counts.draft <= 10)
        #expect(counts.settle == 1)
        #expect(atRelease.histograms <= 5)
        #expect(counts.histograms <= 6)
        #expect(counts.histograms >= atRelease.histograms + 1, "no histogram after the settle frame")
        controller.close()
    }

    /// A pinch past the settle size lands on 400px steps, so the kept
    /// original (keyed by size) is not decoded again for every pixel of zoom.
    @Test func settleSizeStepsWhileZooming() throws {
        let controller = PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
        #expect(controller.settleDimension == 2_400)
        var sizes: Set<CGFloat> = []
        for edge in stride(from: CGFloat(2_401), through: 2_800, by: 7) {
            controller.setDisplaySize(CGSize(width: edge, height: edge * 0.75), scale: 1)
            sizes.insert(controller.settleDimension)
        }
        #expect(sizes == [2_800])
        controller.setDisplaySize(CGSize(width: 2_801, height: 2_000), scale: 1)
        #expect(controller.settleDimension == 3_200)
        controller.setDisplaySize(CGSize(width: 9_000, height: 6_000), scale: 1)
        #expect(controller.settleDimension == 4_800)
    }

    /// AC-5 through the editor: two drags on the same photo decode the
    /// original for the first settle render only; closing the editor frees it.
    @Test func twoReleasesDecodeOnce() async throws {
        let folder = try KeptOriginalTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("photo.jpg")
        try KeptOriginalTests.writePhoto(width: 3_000, height: 2_000, to: url)
        let renderer = PhotoRenderService()
        let controller = try await makeController(renderer: renderer, photo: url)

        await drag(controller, from: 0)
        await settle(controller, settles: 1)
        let afterFirst = await renderer.baseDecodeCount
        #expect(await renderer.keptBaseByteCount > 0)

        await drag(controller, from: 0.5)
        await settle(controller, settles: 2)
        #expect(controller.renderCounts.settle == 2)
        // The second release reuses the kept original: no decode at all,
        // drafts included (they read the interactive base).
        #expect(await renderer.baseDecodeCount == afterFirst)

        controller.close()
        let clock = ContinuousClock()
        let start = clock.now
        while await renderer.keptBaseByteCount > 0, clock.now - start < .seconds(5) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(await renderer.keptBaseByteCount == 0)
    }
}
