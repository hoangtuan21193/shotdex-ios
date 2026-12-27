import CoreGraphics
import CoreML
import Foundation
import Testing
@testable import ShotDexKit

/// Edits made in the photo editor before it was removed keep their look.
///
/// A folder or drive photo has no finished picture: Save and Export, Resize, a
/// drag to the Finder and Markup draw its saved recipe on the original each
/// time. Rotate and Markup do the same to a ShotDex edit in Photos. So every
/// stage such a recipe can hold has to stay in the renderer, although nothing
/// in the app makes these edits any more.
struct EarlierEditTests {
    struct Stage: Sendable, CustomTestStringConvertible {
        let name: String
        let recipe: PhotoEditRecipe
        var testDescription: String { name }

        init(_ name: String, _ edit: (inout PhotoEditRecipe) -> Void) {
            self.name = name
            var recipe = PhotoEditRecipe.identity
            edit(&recipe)
            self.recipe = recipe
        }

        /// A mask of one area that darkens what it covers.
        static func mask(_ kind: PhotoMaskComponentKind, _ edit: (inout PhotoMaskComponent) -> Void = { _ in }) -> Stage {
            Stage("mask \(kind.rawValue)") {
                var component = PhotoMaskComponent(kind: kind)
                edit(&component)
                var mask = PhotoMask(name: "Mask", component: component)
                mask.adjustments.exposure = -1
                mask.adjustments.saturation = -0.5
                $0.masks = [mask]
            }
        }
    }

    static let stages: [Stage] = [
        Stage("light") {
            $0.adjustments.exposure = 0.4
            $0.adjustments.highlights = -0.4
            $0.adjustments.shadows = 0.3
            $0.adjustments.contrast = 0.2
            $0.adjustments.warmth = 0.2
        },
        Stage("detail") {
            $0.adjustments.sharpness = 0.6
            $0.adjustments.noiseReduction = 0.4
            $0.adjustments.colorNoiseReduction = 0.4
            $0.adjustments.clarity = 0.4
        },
        Stage("dehaze") { $0.adjustments.dehaze = 0.5 },
        Stage("effects") {
            $0.adjustments.vignette = -0.6
            $0.adjustments.grain = 0.4
        },
        Stage("black and white") { $0.adjustments.blackAndWhite = 1 },
        Stage("mixer") { $0.color.mixer.orange.hue = 0.6 },
        Stage("grading") {
            $0.color.grading.highlights.hue = 200
            $0.color.grading.highlights.saturation = 0.6
        },
        Stage("curve") { $0.curve.rgb = [CurvePoint(x: 0, y: 0.1), CurvePoint(x: 0.5, y: 0.6), CurvePoint(x: 1, y: 1)] },
        Stage("region curve") { $0.curve.region.shadows = 0.6 },
        Stage("film look") { $0.filter = .classicChrome },
        Stage("basic look") {
            $0.filter = .vividWarm
            $0.filterIntensity = 0.7
        },
        Stage("lens profile") {
            $0.lensProfile = PhotoLensProfileChoice(
                lensID: LensProfileLibrary.shared.lenses.first { !$0.distortion.isEmpty && !$0.vignetting.isEmpty }?.id ?? "no lens data",
                cameraCropFactor: 1, isAutomatic: true
            )
        },
        Stage("manual lens") {
            $0.adjustments.lensManualDistortion = 0.6
            $0.adjustments.lensManualVignetting = 0.6
        },
        Stage("defringe") {
            $0.adjustments.defringePurpleAmount = 1
            $0.adjustments.defringeGreenAmount = 1
            $0.adjustments.chromaticAberration = 1
        },
        Stage("geometry") {
            $0.adjustments.geoVertical = 0.3
            $0.adjustments.geoRotate = 0.1
        },
        Stage("upright") {
            $0.upright.mode = .full
            $0.upright.solved.vertical = 0.3
            $0.upright.solved.rotate = 0.05
        },
        Stage("crop") {
            $0.crop.rect = NormalizedRect(x: 0.1, y: 0.1, width: 0.7, height: 0.8)
            $0.crop.straightenDegrees = 4
            $0.crop.quarterTurns = 1
            $0.crop.flippedHorizontally = true
        },
        Stage("healing") {
            $0.healing = [
                PhotoHealingSpot(mode: .clone, center: NormalizedPoint(x: 0.5, y: 0.48), source: NormalizedPoint(x: 0.2, y: 0.8), radius: 0.06),
                PhotoHealingSpot(mode: .heal, center: NormalizedPoint(x: 0.46, y: 0.61), source: NormalizedPoint(x: 0.7, y: 0.8), radius: 0.05),
            ]
        },
        Stage("overlays") {
            var text = PhotoOverlay(kind: .text)
            text.text = "ShotDex"
            var box = PhotoOverlay.shape(.rectangle)
            box.center = NormalizedPoint(x: 0.3, y: 0.3)
            $0.overlays = [box, text]
        },
        .mask(.brush) {
            $0.brushStrokes = [BrushStroke(points: [NormalizedPoint(x: 0.2, y: 0.2), NormalizedPoint(x: 0.8, y: 0.4)],
                                           size: 0.2, feather: 0.5, flow: 1, isEraser: false)]
        },
        .mask(.linearGradient),
        .mask(.radialGradient),
        .mask(.luminanceRange),
        .mask(.colorRange) {
            $0.sampledRed = 0.4
            $0.sampledGreen = 0.5
            $0.sampledBlue = 0.6
            $0.colorTolerance = 0.4
        },
        // The sky model in the app's bundle.
        .mask(.sky),
    ]

    static let photo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/kernel-reference.jpg")

    static func draw(_ recipe: PhotoEditRecipe, by renderer: PhotoRenderService = PhotoRenderService()) async throws -> CGImage {
        let source = try await renderer.inspectSource(at: photo)
        return try await renderer.previewImage(try await renderer.render(source: source, recipe: recipe))
    }

    /// The recipe as the library and the sidecar hold it, read back whole and
    /// drawn: the picture is not the plain original.
    @Test(arguments: stages) func everyStageIsStillDrawn(_ stage: Stage) async throws {
        let stored = try #require(PhotoEditRecipe.whole(from: JSONEncoder().encode(stage.recipe)))
        #expect(stored == stage.recipe && !stored.isIdentity)
        let plain = try await Self.draw(.identity), edited = try await Self.draw(stored)
        #expect(KeptOriginalTests.difference(plain, edited).maximum > 8, "\(stage.name) draws nothing")
    }

    /// Lens Blur on a photo with no depth of its own asks the depth model.
    @Test func lensBlurIsStillDrawn() async throws {
        var recipe = PhotoEditRecipe.identity
        recipe.lensBlur.amount = 1
        let renderer = PhotoRenderService()
        await renderer.setDepthEstimator(CoreMLDepthEstimator())
        let plain = try await Self.draw(.identity), edited = try await Self.draw(recipe, by: renderer)
        #expect(KeptOriginalTests.difference(plain, edited).maximum > 8)
    }

    /// Photos hands an edit back as the original and its recipe only while
    /// these are what it was saved with. Changed, Rotate would refuse every
    /// earlier edit and Markup would open its flat picture.
    @Test func photosStillKnowsTheEdit() {
        #expect(PhotoEditRecipe.formatIdentifier == "com.hoangtuan.shotdex.photo-edit")
        #expect(PhotoEditRecipe.formatVersion == "1.0")
    }
}
