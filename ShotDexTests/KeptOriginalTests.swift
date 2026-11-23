import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
@testable import ShotDexKit

/// FS-03.18 AC-5 — the editor keeps the decoded original between settle
/// renders: one decode per photo and size, the same pixels as decoding every
/// time, and a bounded amount of memory.
@Suite(.serialized)
struct KeptOriginalTests {

    /// A JPEG of noise over a gradient: detail everywhere, and smooth ramps
    /// where a rounding difference would show. No faces.
    static func writePhoto(width: Int, height: Int, to url: URL) throws {
        let extent = CGRect(x: 0, y: 0, width: width, height: height)
        let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.35, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0.35, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0.35, w: 0),
            ])
            .cropped(to: extent)
        let ramp = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: CGFloat(width), y: CGFloat(height)),
            "inputColor0": CIColor(red: 0.05, green: 0.2, blue: 0.4),
            "inputColor1": CIColor(red: 0.6, green: 0.55, blue: 0.3),
        ])!.outputImage!.cropped(to: extent)
        let photo = noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: ramp])
        try CIContext().writeJPEGRepresentation(of: photo, to: url, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("KeptOriginal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A recipe that runs most passes: light, colour, curve-free detail,
    /// a radial mask and the effects.
    static func recipe(exposure: Double = 0.3) -> PhotoEditRecipe {
        var recipe = PhotoEditRecipe.identity
        recipe.adjustments[.exposure] = exposure
        recipe.adjustments[.contrast] = 0.25
        recipe.adjustments[.saturation] = 0.2
        recipe.adjustments[.sharpness] = 0.5
        recipe.adjustments[.noiseReduction] = 0.4
        recipe.adjustments[.vignette] = 0.3
        recipe.adjustments[.grain] = 0.2
        var mask = PhotoMask(name: "Radial", component: PhotoMaskComponent(kind: .radialGradient))
        mask.adjustments[.exposure] = -0.4
        recipe.masks = [mask]
        return recipe
    }

    /// RGBA8 bytes of `image`, drawn into one fixed format so two renders
    /// compare byte for byte.
    static func bytes(of image: CGImage) -> [UInt8] {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    /// Largest per-channel difference, and how many channels differ at all.
    static func difference(_ a: CGImage, _ b: CGImage) -> (maximum: Int, differing: Int) {
        guard a.width == b.width, a.height == b.height else { return (255, Int.max) }
        let left = bytes(of: a), right = bytes(of: b)
        var maximum = 0, differing = 0
        for index in left.indices where left[index] != right[index] {
            differing += 1
            maximum = max(maximum, abs(Int(left[index]) - Int(right[index])))
        }
        return (maximum, differing)
    }

    /// Pixel identity: a settle render from the kept original equals one that
    /// decodes the file — on its first (decoding) and its later (kept)
    /// render, at a size that divides evenly and one that does not.
    @Test(arguments: [(3_000, 2_000), (4_000, 2_997)])
    func keptRenderMatchesDecodingRender(size: (Int, Int)) async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("photo.jpg")
        try Self.writePhoto(width: size.0, height: size.1, to: url)

        let decoding = PhotoRenderService()
        let source = try await decoding.inspectSource(at: url)
        let recipe = Self.recipe()
        let reference = try await decoding.renderPreviewImages(source: source, recipe: recipe, maximumDimension: 2_400)

        let keeping = PhotoRenderService()
        let first = try await keeping.renderPreviewImages(
            source: source, recipe: recipe, maximumDimension: 2_400, keepsDecodedOriginal: true
        )
        // A drag elsewhere and back: the kept picture is used again.
        _ = try await keeping.renderPreviewImages(
            source: source, recipe: Self.recipe(exposure: -0.5), maximumDimension: 2_400, keepsDecodedOriginal: true
        )
        let again = try await keeping.renderPreviewImages(
            source: source, recipe: recipe, maximumDimension: 2_400, keepsDecodedOriginal: true
        )
        #expect(await keeping.baseDecodeCount == 1)

        let firstDifference = Self.difference(reference.cleanImage, first.cleanImage)
        let againDifference = Self.difference(reference.cleanImage, again.cleanImage)
        print("KEPT ORIGINAL \(size.0)x\(size.1): first max \(firstDifference.maximum) (\(firstDifference.differing) channels), again max \(againDifference.maximum) (\(againDifference.differing))")
        #expect(firstDifference.maximum == 0, "first render differs by up to \(firstDifference.maximum) in \(firstDifference.differing) channels")
        #expect(againDifference.maximum == 0, "kept render differs by up to \(againDifference.maximum) in \(againDifference.differing) channels")
    }

    /// One decode per photo and size: slider changes reuse it; a new size or
    /// a new photo decodes; release (editor closed, memory warning) frees it.
    @Test func decodesOncePerPhotoAndSize() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("a.jpg"), second = folder.appendingPathComponent("b.jpg")
        try Self.writePhoto(width: 2_000, height: 1_500, to: first)
        try Self.writePhoto(width: 1_800, height: 1_200, to: second)

        let renderer = PhotoRenderService()
        let a = try await renderer.inspectSource(at: first)
        let b = try await renderer.inspectSource(at: second)
        func settle(_ source: PhotoRenderSourceInfo, exposure: Double, size: CGFloat = 1_600) async throws {
            _ = try await renderer.renderPreviewImages(
                source: source, recipe: Self.recipe(exposure: exposure), maximumDimension: size, keepsDecodedOriginal: true
            )
        }

        // Ten releases of a slider on one photo: one decode.
        for step in 0..<10 { try await settle(a, exposure: Double(step) * 0.1) }
        #expect(await renderer.baseDecodeCount == 1)
        #expect(await renderer.keptBaseByteCount == 1_600 * 1_200 * 8)

        // Zoomed in: a new size decodes once, then is kept.
        try await settle(a, exposure: 0.2, size: 1_900)
        try await settle(a, exposure: 0.3, size: 1_900)
        #expect(await renderer.baseDecodeCount == 2)

        // Another photo replaces it — one photo is kept, never two.
        try await settle(b, exposure: 0.2)
        try await settle(b, exposure: 0.4)
        #expect(await renderer.baseDecodeCount == 3)
        #expect(await renderer.keptBaseByteCount > 0)

        // A late release from the editor that had photo A leaves B kept.
        await renderer.releaseDecodedOriginal(of: a.url)
        #expect(await renderer.keptBaseByteCount > 0)
        try await settle(b, exposure: 0.1)
        #expect(await renderer.baseDecodeCount == 3)

        // Closing the editor on B frees it; the next render decodes again.
        await renderer.releaseDecodedOriginal(of: b.url)
        #expect(await renderer.keptBaseByteCount == 0)
        try await settle(b, exposure: 0.1)
        #expect(await renderer.baseDecodeCount == 4)

        // Renders that don't ask (thumbnails, export) never keep anything.
        await renderer.releaseDecodedOriginal()
        _ = try await renderer.renderPreviewImages(source: a, recipe: Self.recipe(), maximumDimension: 400)
        #expect(await renderer.keptBaseByteCount == 0)
    }

    /// Over the limit: nothing is kept, every render decodes as before, and
    /// what was kept stays — a zoom that won't fit must not empty the slot.
    @Test func overLimitIsNotKept() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("photo.jpg")
        try Self.writePhoto(width: 2_000, height: 1_500, to: url)
        let renderer = PhotoRenderService()
        let source = try await renderer.inspectSource(at: url)
        _ = try await renderer.renderPreviewImages(source: source, recipe: Self.recipe(), maximumDimension: 800, keepsDecodedOriginal: true)
        let kept = await renderer.keptBaseByteCount
        #expect(kept == 800 * 600 * 8)
        // A limit that holds the 800px picture and not the 1600px one.
        await renderer.setKeptBaseByteLimit(kept + 1)
        for _ in 0..<3 {
            _ = try await renderer.renderPreviewImages(source: source, recipe: Self.recipe(), maximumDimension: 1_600, keepsDecodedOriginal: true)
        }
        #expect(await renderer.baseDecodeCount == 4)
        #expect(await renderer.keptBaseByteCount == kept)
        // The kept 800px one is still used.
        _ = try await renderer.renderPreviewImages(source: source, recipe: Self.recipe(exposure: 0), maximumDimension: 800, keepsDecodedOriginal: true)
        #expect(await renderer.baseDecodeCount == 4)
    }

    /// A memory warning frees it; the next render decodes again.
    @Test func memoryPressureReleases() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("photo.jpg")
        try Self.writePhoto(width: 1_600, height: 1_200, to: url)
        let renderer = PhotoRenderService()
        let source = try await renderer.inspectSource(at: url)
        _ = try await renderer.renderPreviewImages(source: source, recipe: Self.recipe(), maximumDimension: 800, keepsDecodedOriginal: true)
        #expect(await renderer.isWatchingMemoryPressure)
        await renderer.memoryPressureDidFire()
        #expect(await renderer.keptBaseByteCount == 0)
        #expect(await !renderer.isWatchingMemoryPressure)
        _ = try await renderer.renderPreviewImages(source: source, recipe: Self.recipe(), maximumDimension: 800, keepsDecodedOriginal: true)
        #expect(await renderer.baseDecodeCount == 2)
    }

    /// The 48 MP sample (8000 × 6000) the spec asks about: peak footprint of
    /// the first settle render (decode + keep), of a kept one, and of one
    /// that decodes every time. Printed for the report; the simulator's
    /// memory is not a phone's.
    @Test func fortyEightMegapixelPeak() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("48mp.jpg")
        try Self.writePhoto(width: 8_000, height: 6_000, to: url)

        let renderer = PhotoRenderService()
        let source = try await renderer.inspectSource(at: url)
        #expect(source.pixelWidth * source.pixelHeight == 48_000_000)
        let recipe = Self.recipe()

        func peak(_ work: () async throws -> Void) async rethrows -> Int {
            _ = await FootprintSampler.waitForQuietProcess(timeout: .seconds(60))
            let baseline = FootprintSampler.current()
            let sampler = FootprintSampler()
            sampler.start()
            try await work()
            let top = sampler.stop()
            return Int((top > baseline ? top - baseline : 0) / 1_048_576)
        }

        let decodingPeak = try await peak {
            _ = try await renderer.renderPreviewImages(source: source, recipe: recipe, maximumDimension: 2_400)
        }
        var missTime = Duration.zero
        let firstKeptPeak = try await peak {
            missTime = try await ContinuousClock().measure {
                _ = try await renderer.renderPreviewImages(
                    source: source, recipe: recipe, maximumDimension: 2_400, keepsDecodedOriginal: true
                )
            }
        }
        let decodesBefore = await renderer.baseDecodeCount
        let clock = ContinuousClock()
        var keptTime = Duration.zero
        let keptPeak = try await peak {
            keptTime = try await clock.measure {
                _ = try await renderer.renderPreviewImages(
                    source: source, recipe: Self.recipe(exposure: -0.2), maximumDimension: 2_400, keepsDecodedOriginal: true
                )
            }
        }
        let decodingTime = try await clock.measure {
            _ = try await renderer.renderPreviewImages(source: source, recipe: recipe, maximumDimension: 2_400)
        }
        let keptMB = await renderer.keptBaseByteCount / 1_048_576
        print("KEPT ORIGINAL 48MP: kept \(keptMB) MB; peak decoding render \(decodingPeak) MB, first kept render \(firstKeptPeak) MB, kept render \(keptPeak) MB; settle with kept \(keptTime), first (decode + keep) \(missTime), decoding \(decodingTime)")
        #expect(await renderer.baseDecodeCount == decodesBefore + 1) // the decoding render only
        #expect(await renderer.keptBaseByteCount == 2_400 * 1_800 * 8)
        await renderer.releaseDecodedOriginal()
        #expect(await renderer.keptBaseByteCount == 0)
    }
}
