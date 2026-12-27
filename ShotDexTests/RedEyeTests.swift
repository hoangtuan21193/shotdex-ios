import CoreImage
import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

/// FS-03.15c AC-35 — Red Eye. Synthetic eyes only: no test here uses a
/// photo of a real face.
struct RedEyeTests {

    private static let size = 1024
    private static let pupilRadius = 12.0
    private static let irisRadius = 30.0
    private static let red: SIMD3<Float> = [220 / 255, 40 / 255, 40 / 255]
    private static let iris: SIMD3<Float> = [0.35, 0.25, 0.18]

    /// Grey, with one eye at the centre: a brown iris around a red pupil.
    private static func eye() -> CIImage {
        var pixels = [Float](repeating: 1, count: size * size * 4)
        let centre = Double(size) / 2
        for y in 0..<size {
            for x in 0..<size {
                let d = hypot(Double(x) + 0.5 - centre, Double(y) + 0.5 - centre)
                let colour: SIMD3<Float> = d <= pupilRadius ? red : d <= irisRadius ? iris : [0.5, 0.5, 0.5]
                let index = (y * size + x) * 4
                pixels[index] = colour.x
                pixels[index + 1] = colour.y
                pixels[index + 2] = colour.z
            }
        }
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        return CIImage(bitmapData: data, bytesPerRow: size * 16, size: CGSize(width: size, height: size),
                       format: .RGBAf, colorSpace: nil)
    }

    private static func pixels(_ image: CIImage) -> [Float] {
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        var values = [Float](repeating: 0, count: size * size * 4)
        context.render(image, toBitmap: &values, rowBytes: size * 16,
                       bounds: CGRect(x: 0, y: 0, width: size, height: size), format: .RGBAf, colorSpace: nil)
        return values
    }

    /// AC-35. Inside the pupil red drops to within 10/255 of green and blue;
    /// the iris is left within 2/255.
    @Test func onlyThePupilLosesItsRed() {
        let spot = PhotoRedEyeSpot(center: NormalizedPoint(x: 0.5, y: 0.5), radius: Self.irisRadius * 2 / Double(Self.size) * 0.45)
        let input = Self.eye()
        let before = Self.pixels(input)
        let after = Self.pixels(PhotoRenderService.applyRedEyes([spot], to: input))
        let centre = Double(Self.size) / 2
        var worstRed: Float = 0, worstIris: Float = 0
        for y in 0..<Self.size {
            for x in 0..<Self.size {
                let d = hypot(Double(x) + 0.5 - centre, Double(y) + 0.5 - centre)
                let index = (y * Self.size + x) * 4
                if d <= Self.pupilRadius - 1.5 {
                    worstRed = max(worstRed, after[index] - max(after[index + 1], after[index + 2]))
                } else if d >= Self.pupilRadius + 4, d <= Self.irisRadius - 1 {
                    for channel in 0..<3 { worstIris = max(worstIris, abs(after[index + channel] - before[index + channel])) }
                }
            }
        }
        #expect(worstRed <= 10 / 255, "pupil red over green/blue by \(worstRed * 255)/255")
        #expect(worstIris <= 2 / 255, "iris moved \(worstIris * 255)/255")
    }

    /// The bug the Heal panel screenshot caught (2026-09-29): on a photo past
    /// the GPU's texture limit (the simulator library's 30000px panoramas),
    /// one heal spot turned the whole preview black — the base was scaled
    /// down lazily, so the heal kernel's region reached back into the full
    /// original. Pixels far from the edits must match the plain preview,
    /// with and without a Red Eye spot.
    @Test func healAndRedEyeLeaveTheRestOfTheFrame() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("redeye-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("wide.jpg")
        let wide = CIFilter(name: "CIRandomGenerator")!.outputImage!
            .cropped(to: CGRect(x: 0, y: 0, width: 17_000, height: 400))
        try CIContext().writeJPEGRepresentation(of: wide, to: url, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        let renderer = PhotoRenderService()
        let source = try await renderer.inspectSource(at: url)
        #expect(source.pixelWidth > PhotoRenderService.largestLazilyScaledEdge)

        var recipe = PhotoEditRecipe.identity
        recipe.healing = [PhotoHealingSpot(center: NormalizedPoint(x: 0.3, y: 0.5), source: NormalizedPoint(x: 0.36, y: 0.5))]
        recipe.redEyes = [PhotoRedEyeSpot(center: NormalizedPoint(x: 0.6, y: 0.6), radius: 0.01)]
        var healOnly = recipe
        healOnly.redEyes = []
        let plain = try await renderer.renderPreviewImages(source: source, recipe: .identity, maximumDimension: 1600).cleanImage
        for (step, recipe) in [healOnly, recipe].enumerated() {
            let edited = try await renderer.renderPreviewImages(source: source, recipe: recipe, maximumDimension: 1600).cleanImage
            #expect(edited.width == plain.width && edited.height == plain.height)
            let a = CIImage(cgImage: edited), b = CIImage(cgImage: plain)
            let w = edited.width, h = edited.height
            for (x, y) in [(20, 20), (w - 30, 10), (w / 2, h - 5), (w * 3 / 4, h / 2)] {
                let rect = CGRect(x: x, y: y, width: 4, height: 1)
                let la = LensBlurTests.luminance(of: a, in: rect)[0], lb = LensBlurTests.luminance(of: b, in: rect)[0]
                #expect(zip(la, lb).allSatisfy { abs($0 - $1) < 0.02 }, "step \(step) (\(x), \(y)): \(la) vs \(lb)")
            }
        }
    }
}
