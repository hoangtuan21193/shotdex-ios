import Accelerate
import CoreImage
import CoreML
import ImageIO
import UniformTypeIdentifiers
import Vision

public struct PhotoRenderSourceInfo: @unchecked Sendable {
    public init(
        url: URL,
        type: UTType,
        pixelWidth: Int,
        pixelHeight: Int,
        orientation: CGImagePropertyOrientation,
        isRAW: Bool,
        properties: [CFString: Any],
    ) {
        self.url = url
        self.type = type
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.orientation = orientation
        self.isRAW = isRAW
        self.properties = properties
    }

    public let url: URL
    public let type: UTType
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let orientation: CGImagePropertyOrientation
    public let isRAW: Bool
    public let properties: [CFString: Any]
    /// Who this photo is across launches — the app's asset, source and edit
    /// date — when the caller knows. Keys the saved mattes; without it a
    /// matte is only remembered in memory.
    public var persistentIdentity: String?
}

public struct PhotoRenderResult {
    public let image: CIImage
    public let colorSpace: CGColorSpace
    public let properties: [CFString: Any]
    /// A watermark still to be composited (FS-05.04): `write` stamps it into
    /// the encoded pixels inside its box only, so every pixel outside the box
    /// is the unstamped render to the bit; `previewImage` composites it too.
    /// Survives `resize` — it is placed by the short edge, so it lands in
    /// proportion at any size.
    public var watermark: WatermarkStamp?

    /// The same picture written in another profile (FS-03.07b §3a): `write`
    /// renders the pixels into `colorSpace` and the encoder embeds it, so
    /// this converts the colours, not just the label.
    public func converted(to colorSpace: CGColorSpace) -> PhotoRenderResult {
        PhotoRenderResult(image: image, colorSpace: colorSpace, properties: properties, watermark: watermark)
    }
}

public struct ResolvedAutomaticMasks: @unchecked Sendable {
    public let images: [UUID: CGImage]
}

public struct ResolvedMaskThumbnails: @unchecked Sendable {
    public let images: [UUID: CGImage]
}

public struct ResolvedFilterThumbnails: @unchecked Sendable {
    public let images: [PhotoFilter: CGImage]
}

/// Swatches for imported LUTs, keyed by LUT id.
public struct ResolvedLUTThumbnails: @unchecked Sendable {
    public let images: [String: CGImage]
}

public struct PhotoRenderPreview: @unchecked Sendable {
    public let displayImage: CGImage
    public let cleanImage: CGImage
}

/// Core Image render graph shared by the editor, single-photo compression and
/// bulk export. The actor owns one CIContext and the Core ML model so neither is
/// repeatedly constructed while sliders move.
public actor PhotoRenderService {
    public init() {}

    deinit {
        memoryPressureSource?.cancel()
    }

    /// Internal so the watermark extension renders through the same context.
    let context = CIContext(options: [
        .cacheIntermediates: false,
        .name: "ShotDex Photo Renderer",
    ])

    private struct RAWBaseSignature: Equatable {
        public let exposure: Double
        public let temperature: Double
        public let tint: Double
        /// The absolute white balance an imported look carries (E7).
        public let absoluteKelvin: Double?
        public let absoluteTint: Double?
        public let luminanceNoise: Double
        public let colorNoise: Double
        public let sharpness: Double
        public let lensCorrection: Double
        /// Apple's decoder correction is the lens source (FS-03.16a §6).
        public let usesAppleLensCorrection: Bool
        /// The profile vignetting the decoder's linear slot runs: lens and
        /// strength, nil when none.
        public let profileVignetting: String?
    }

    private struct InteractiveBaseCache {
        public let sourceURL: URL
        public let rawSignature: RAWBaseSignature?
        public let image: CGImage
        public let colorSpace: CGColorSpace
    }

    private var interactiveBaseCache: InteractiveBaseCache?
    /// The decoded original of the photo being edited, at the settle
    /// render's size (FS-03.18 AC-5, A2). See `keptBaseImage`.
    private var keptBase: KeptBase?
    /// Frees `keptBase` when the system runs short of memory.
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?
    /// How many times a base picture was decoded from its file — what AC-5's
    /// test counts. Every decode passes through `makeBaseImage`.
    private(set) var baseDecodeCount = 0
    private var skyModel: MLModel?
    private var automaticMaskCache: [String: CIImage] = [:]
    /// Normalized depth maps, by file. One entry per photo the Depth Range mask
    /// has been used on in this session; cleared with the rest of the caches.
    private var disparityCache: [String: CIImage] = [:]
    private var filesWithoutDisparity: Set<String> = []
    /// The preview's Lens Blur levels and mixed picture (FS-03.15e §2).
    let lensBlurPreview = LensBlurPreviewCache()
    private var automaticMaskCacheOrder: [String] = []
    private static let automaticMaskCacheCapacity = 8
    /// Automatic masks (subject, sky, face parts) that came back with nothing —
    /// Vision found no subject, or threw. Remembered by size key so the next render
    /// does not run Vision again on the same frame, and so a failure costs one
    /// empty matte rather than the whole render (it used to throw up to the
    /// editor's error alert, once per render, for as long as the mask existed).
    private var emptyAutomaticMaskKeys: Set<String> = []
    private var emptyAutomaticComponents: Set<UUID> = []
    private var foundAutomaticComponents: Set<UUID> = []

    /// Components whose automatic mask came back empty on the last render that
    /// asked for them. The editor reads it to say "Couldn't find a subject".
    public func emptyAutomaticMaskComponentIDs() -> Set<UUID> {
        emptyAutomaticComponents
    }

    /// Components whose automatic mask has been computed (found or empty) at
    /// least once — the editor's "detecting" state ends when its id is here.
    public func resolvedAutomaticMaskComponentIDs() -> Set<UUID> {
        emptyAutomaticComponents.union(foundAutomaticComponents)
    }

    // Mask kernels: `Kernels/MaskKernels.ci.metal`.
    public static let addMaskKernel = CoreImageKernelLibrary.kit.colorKernel(named: "addMask")
    public static let subtractMaskKernel = CoreImageKernelLibrary.kit.colorKernel(named: "subtractMask")
    public static let intersectMaskKernel = CoreImageKernelLibrary.kit.colorKernel(named: "intersectMask")
    public static let invertMaskKernel = CoreImageKernelLibrary.kit.colorKernel(named: "invertMask")
    public static let luminanceMaskKernel = CoreImageKernelLibrary.kit.colorKernel(named: "luminanceMask")
    public static let colorMaskKernel = CoreImageKernelLibrary.kit.colorKernel(named: "colorMask")

    public func inspectSource(at url: URL, typeHint: UTType? = nil) throws -> PhotoRenderSourceInfo {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let rawProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                  as? [CFString: Any]
        else {
            // A RAW by its type or its name is still the decoder's refusal
            // when ImageIO can't read even its header (FS-03.04b AC-9), never
            // the generic "couldn't be decoded".
            let namedType = UTType(filenameExtension: url.pathExtension)
            if typeHint?.conforms(to: .rawImage) == true || namedType?.conforms(to: .rawImage) == true {
                throw PhotoEditingError.unsupportedRAW
            }
            throw PhotoEditingError.cannotDecode
        }

        let detectedType = CGImageSourceGetType(source)
            .flatMap { UTType($0 as String) }
            ?? typeHint
            ?? .image
        let width = (rawProperties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (rawProperties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let orientationRaw =
            (rawProperties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let orientation = CGImagePropertyOrientation(rawValue: orientationRaw) ?? .up
        let isRAW = detectedType.conforms(to: .rawImage)

        if isRAW, !Self.canDecodeRAW(at: url) {
            throw PhotoEditingError.unsupportedRAW
        }

        return PhotoRenderSourceInfo(
            url: url,
            type: detectedType,
            pixelWidth: width,
            pixelHeight: height,
            orientation: orientation,
            isRAW: isRAW,
            properties: rawProperties
        )
    }

    public func renderPreview(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat,
        showsMaskOverlay: Bool = false,
        selectedMaskID: UUID? = nil,
        keepsDecodedOriginal: Bool = false
    ) throws -> CGImage {
        try renderPreviewImages(
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension,
            showsMaskOverlay: showsMaskOverlay,
            selectedMaskID: selectedMaskID,
            keepsDecodedOriginal: keepsDecodedOriginal
        ).displayImage
    }

    public func renderPreviewImages(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat,
        showsMaskOverlay: Bool = false,
        selectedMaskID: UUID? = nil,
        keepsDecodedOriginal: Bool = false
    ) throws -> PhotoRenderPreview {
        let result = try renderPhoto(
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension,
            keepsDecodedOriginal: keepsDecodedOriginal
        )
        return try makePreviewImages(
            result: result,
            source: source,
            recipe: recipe,
            showsMaskOverlay: showsMaskOverlay,
            selectedMaskID: selectedMaskID
        )
    }

    public func installInteractiveBase(
        _ image: CGImage,
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe
    ) {
        interactiveBaseCache = InteractiveBaseCache(
            sourceURL: source.url,
            rawSignature: rawBaseSignature(source: source, recipe: recipe),
            image: image,
            colorSpace: preservedColorSpace(
                from: source.properties,
                isRAW: source.isRAW
            )
        )
    }

    public func renderInteractivePreviewImages(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat,
        cachesBase: Bool,
        showsMaskOverlay: Bool = false,
        selectedMaskID: UUID? = nil
    ) throws -> PhotoRenderPreview {
        let baseResult = try makeInteractiveBaseImage(
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension,
            cachesBase: cachesBase
        )
        let result = try render(
            baseResult: baseResult,
            source: source,
            recipe: recipe,
            maximumDimension: nil,
            reusesLensBlur: true
        )
        return try makePreviewImages(
            result: result,
            source: source,
            recipe: recipe,
            showsMaskOverlay: showsMaskOverlay,
            selectedMaskID: selectedMaskID
        )
    }

    private func makePreviewImages(
        result: PhotoRenderResult,
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        showsMaskOverlay: Bool,
        selectedMaskID: UUID?
    ) throws -> PhotoRenderPreview {
        guard let cleanImage = context.createCGImage(
            result.image,
            from: result.image.extent,
            format: .RGBA8,
            colorSpace: result.colorSpace
        ) else {
            throw PhotoEditingError.cannotRender
        }
        var display = result.image
        var isDisplayDistinct = false

        if showsMaskOverlay,
           let selectedMaskID,
           let mask = recipe.masks.first(where: { $0.id == selectedMaskID }),
           let renderedMask = try renderMask(
               mask,
               over: result.image,
               rawSkyMatte: nil,
               disparity: alignedDisparity(source: source, recipe: recipe, to: result.image.extent),
               cacheIdentity: maskCacheIdentity(source: source, recipe: recipe)
           ) {
            // The tint answers "where is the mask", not "is its effect on" — it
            // shows whenever the overlay is asked for, even with the effect
            // unticked. The controller hides the overlay at the moment the effect
            // is switched off, so an eye that is lit is always an explicit request.
            // (An earlier build refused to tint an effect-off mask instead, which
            // made the eye a button that sometimes did nothing.)
            display = overlayMask(renderedMask, on: display)
            isDisplayDistinct = true
        }

        // Overlays — drawing layers included — land on the display copy only, and
        // after the mask tint: the clean copy is what the eyedropper samples and
        // what the histogram is built from, and neither a scribble nor a caption is
        // part of the photo's exposure.
        if !recipe.overlays.isEmpty {
            display = Self.applyOverlays(recipe.overlays, to: display)
            isDisplayDistinct = true
        }

        guard isDisplayDistinct else {
            return PhotoRenderPreview(
                displayImage: cleanImage,
                cleanImage: cleanImage
            )
        }
        guard let displayImage = context.createCGImage(
            display,
            from: display.extent,
            format: .RGBA8,
            colorSpace: result.colorSpace
        ) else {
            throw PhotoEditingError.cannotRender
        }
        return PhotoRenderPreview(
            displayImage: displayImage,
            cleanImage: cleanImage
        )
    }

    /// The finished photo, overlays included — every path that writes a file goes
    /// through here, so a saved photo can never be missing its watermark.
    ///
    /// The overlay composite lives here rather than inside `render(baseResult:)` so
    /// the preview path can keep an overlay-free copy: the eyedropper and the
    /// histogram read the *photo*, and a white credit line would otherwise be
    /// sampled as a colour and spike the highlight end of the histogram.
    public func render(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat? = nil
    ) throws -> PhotoRenderResult {
        let result = try renderPhoto(
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension
        )
        guard !recipe.overlays.isEmpty else { return result }
        // Every layer, drawings included, in stack order.
        let image = Self.applyOverlays(recipe.overlays, to: result.image)
        return PhotoRenderResult(
            image: image,
            colorSpace: result.colorSpace,
            properties: result.properties
        )
    }

    /// Everything except the overlays.
    private func renderPhoto(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat? = nil,
        keepsDecodedOriginal: Bool = false
    ) throws -> PhotoRenderResult {
        let baseResult = if keepsDecodedOriginal, let maximumDimension {
            try keptBaseImage(source: source, recipe: recipe, maximumDimension: maximumDimension)
        } else {
            try makeBaseImage(source: source, recipe: recipe, maximumDimension: maximumDimension)
        }
        return try render(
            baseResult: baseResult,
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension
        )
    }

    /// `reusesLensBlur` is the slider path: Lens Blur comes from the
    /// preview's eight prebuilt levels, and a frame whose Lens Blur did not
    /// change reuses the last mixed picture.
    private func render(
        baseResult: BaseImageResult,
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat?,
        reusesLensBlur: Bool = false
    ) throws -> PhotoRenderResult {
        // The Lens Blur slot (pass 2), on the untouched picture: a
        // capture-time property being re-decided, not a look laid over the
        // result (FS-03.15e).
        let depth = recipe.lensBlur.isIdentity ? nil : lensBlurDepthMap(source: source, base: baseResult.image)
        let unadjusted = reusesLensBlur
            ? lensBlurPreview.image(
                for: recipe.lensBlur,
                base: baseResult.image,
                depth: depth,
                identity: "\(source.url.path)|\(String(describing: rawBaseSignature(source: source, recipe: recipe)))",
                colorSpace: baseResult.colorSpace,
                context: context
            )
            : LensBlurRenderer.apply(recipe.lensBlur, to: baseResult.image, depth: depth)
        var image = Self.applyPreMaskStages(
            of: recipe,
            source: source,
            appliesExposure: !source.isRAW,
            to: unadjusted
        )
        let croppedRawSkyMatte = baseResult.rawSkyMatte.map {
            Self.applyCrop(recipe.crop, to: $0)
        }
        let cacheIdentity = maskCacheIdentity(source: source, recipe: recipe)
        let maskDisparity = alignedDisparity(source: source, recipe: recipe, to: image.extent)

        for mask in recipe.masks where mask.isVisible {
            guard let maskImage = try renderMask(
                mask,
                over: image,
                rawSkyMatte: croppedRawSkyMatte,
                disparity: maskDisparity,
                cacheIdentity: cacheIdentity
            ) else { continue }
            let adjusted = Self.applyMaskAdjustments(of: mask, to: image)
            image = blend(adjusted: adjusted, original: image, mask: maskImage)
        }
        image = Self.applyPostMaskStages(of: recipe, to: image)

        if let maximumDimension {
            image = scaleDown(image, maximumDimension: maximumDimension)
        }
        image = image.transformed(by:
            CGAffineTransform(
                translationX: -image.extent.origin.x,
                y: -image.extent.origin.y
            )
        )
        return PhotoRenderResult(
            image: image,
            colorSpace: baseResult.colorSpace,
            properties: source.properties
        )
    }

    /// One step of a photo's render, in the order of FS-03.15 §3. Steps a
    /// feature has not reached yet are listed and do nothing, so the order is
    /// written once and every new pass drops into its place.
    public enum RenderPass: CaseIterable, Sendable {
        case decode
        case lensBlur
        case manualLensVignetting
        case calibration
        case light
        case detail
        case dehaze
        /// HSL mixer, Black & White, point colour, grading.
        case color
        case curve
        case lensWarp
        case optics
        case geo
        case look
        case crop
        case retouch
        case masks
        /// Post-crop vignette, then grain.
        case effects
        case output
    }

    /// The whole order. The still, a Live Photo's motion frames and the
    /// automatic-mask pass all read this one list — three hand-copied chains is
    /// how a Live Photo comes to save differently from the frame the editor
    /// showed (FS-03.15 E15).
    public static let renderPassOrder: [RenderPass] = RenderPass.allCases

    /// The steps between the decoded, depth-blurred picture and the masks.
    public static var preMaskPasses: [RenderPass] {
        let order = renderPassOrder
        guard let start = order.firstIndex(of: .lensBlur),
              let end = order.firstIndex(of: .masks) else { return [] }
        return Array(order[(start + 1)..<end])
    }

    /// The steps after the masks, before the preview is scaled down.
    public static var postMaskPasses: [RenderPass] {
        let order = renderPassOrder
        guard let start = order.firstIndex(of: .masks),
              let end = order.firstIndex(of: .output) else { return [] }
        return Array(order[(start + 1)..<end])
    }

    /// `appliesExposure` is false for a RAW still, whose exposure the decoder
    /// already applied.
    public static func applyPreMaskStages(
        of recipe: PhotoEditRecipe,
        source: PhotoRenderSourceInfo,
        appliesExposure: Bool,
        to input: CIImage
    ) -> CIImage {
        var image = input
        for pass in preMaskPasses {
            switch pass {
            case .manualLensVignetting:
                // The profile's vignetting first, then the manual slider —
                // both in linear light before tone (FS-03.16a §5).
                image = applyProfileVignetting(of: recipe, source: source, to: image)
                image = applyManualLensVignetting(recipe.adjustments, to: image)
            case .calibration: image = applyCalibration(recipe.color.calibration, to: image)
            case .light:
                image = applyLight(recipe.adjustments, to: image, appliesExposure: appliesExposure)
            case .detail: image = applyDetail(recipe.adjustments, to: image)
            case .dehaze: image = applyDehazePass(recipe.adjustments, to: image)
            case .color:
                image = applyColor(
                    recipe.color,
                    blackAndWhite: recipe.adjustments.blackAndWhite >= 0.5,
                    to: image
                )
            case .curve: image = applyCurve(recipe.curve, to: image)
            case .lensWarp: image = applyLensProfile(of: recipe, source: source, to: image)
            case .optics: image = applyOptics(recipe.adjustments, to: image)
            case .geo: image = applyGeo(recipe.adjustments, upright: recipe.upright.solved, to: image)
            case .look: image = applyLook(of: recipe, to: image)
            case .crop: image = applyCrop(recipe.crop, to: image)
            case .retouch:
                // Red Eye samples the frame before the heal spots — no region
                // kernel reads another's output (the rule the heal pass keeps,
                // see `applyHealing`) — and its layers land over the healed
                // frame.
                let unhealed = image
                image = applyHealing(recipe.healing, to: image)
                image = applyRedEyes(recipe.redEyes, sampling: unhealed, over: image)
            case .decode, .lensBlur, .masks, .effects, .output:
                break
            }
        }
        return image
    }

    /// The steps after the masks.
    public static func applyPostMaskStages(of recipe: PhotoEditRecipe, to input: CIImage) -> CIImage {
        var image = input
        for pass in postMaskPasses where pass == .effects {
            image = applyEffects(recipe.adjustments, vignetteStyle: recipe.vignetteStyle, to: image)
        }
        return image
    }

    /// What one mask does to the picture before it is blended through the
    /// mask: light, white balance, presence, detail and dehaze. No Black &
    /// White, vignette or grain — Lightroom's masks have none either
    /// (FS-03.15 E13). Shared by the still and the Live Photo frames.
    public static func applyMaskAdjustments(of mask: PhotoMask, to image: CIImage) -> CIImage {
        var result = applyLight(mask.adjustments, to: image, appliesExposure: true)
        result = applyDetail(mask.adjustments, to: result)
        result = applyDehazePass(mask.adjustments, to: result)
        // FS-03.15d §2 order: the standard set, then Hue, then Color.
        result = applyHueRotation(mask.adjustments.maskHue, to: result)
        if let tint = mask.tint { result = applyTint(tint, to: result) }
        if let points = mask.pointColors, !points.isEmpty { result = applyPointColors(points, to: result) }
        if let curve = mask.curve, !curve.isIdentity { result = applyCurve(curve, to: result) }
        result = applyMoire(mask.adjustments.maskMoire, to: result)
        result = applyMaskDefringe(mask.adjustments.maskDefringe, to: result)
        return result
    }

    /// Moiré: fine colour stripes flattened by moving chroma toward a 4px blur
    /// of it — the same kernel as Color Smoothness, luminance untouched.
    public static func applyMoire(_ amount: Double, to image: CIImage) -> CIImage {
        guard amount > 0.001, let blend = chromaBlendKernel else { return image }
        let wide = blurred(image, radius: 4)
        return blend.apply(extent: image.extent, arguments: [image, wide, min(1, amount)]) ?? image
    }

    /// A mask's Defringe: the global Defringe's edge-only pull toward grey,
    /// with both bands opened to take in every hue.
    static func applyMaskDefringe(_ amount: Double, to image: CIImage) -> CIImage {
        guard amount > 0.001 else { return image }
        var everyHue = PhotoAdjustments()
        everyHue.defringePurpleAmount = amount
        everyHue.defringePurpleHueMinimum = 0
        everyHue.defringePurpleHueMaximum = 1
        everyHue.defringeGreenAmount = amount
        everyHue.defringeGreenHueMinimum = 0
        everyHue.defringeGreenHueMaximum = 1
        return applyDefringe(everyHue, to: image, bandStarts: (purple: 180, green: 0), bandSpan: 180)
    }

    /// A mask's Color: the tint's chroma — its colour minus its own Rec. 709
    /// luminance — added to every pixel, so hue moves toward the tint and
    /// luminance does not move at all. Half a full-strength colour at 100.
    public static func applyTint(_ tint: PhotoMaskTint, to image: CIImage) -> CIImage {
        guard !tint.isIdentity else { return image }
        let h = (tint.hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        let (r, g, b): (Double, Double, Double) = switch Int(h) {
        case 0: (1, x, 0)
        case 1: (x, 1, 0)
        case 2: (0, 1, x)
        case 3: (0, x, 1)
        case 4: (x, 0, 1)
        default: (1, 0, x)
        }
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let amount = min(1, max(0, tint.saturation)) * 0.5
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputBiasVector": CIVector(x: (r - luma) * amount, y: (g - luma) * amount, z: (b - luma) * amount, w: 0),
        ])
    }

    /// Turns every hue by `amount` × 180° about the grey axis, keeping
    /// luminance — the hue-rotate matrix SVG and CSS use, whose weights
    /// (0.213, 0.715, 0.072) are Rec. 709's.
    public static func applyHueRotation(_ amount: Double, to image: CIImage) -> CIImage {
        guard abs(amount) > 0.0001 else { return image }
        let angle = min(1, max(-1, amount)) * .pi
        let c = cos(angle), s = sin(angle)
        let lr = 0.213, lg = 0.715, lb = 0.072
        let r = CIVector(x: lr + c * (1 - lr) - s * lr, y: lg - c * lg - s * lg, z: lb - c * lb + s * (1 - lb), w: 0)
        let g = CIVector(x: lr - c * lr + s * 0.143, y: lg + c * (1 - lg) + s * 0.140, z: lb - c * lb - s * 0.283, w: 0)
        let b = CIVector(x: lr - c * lr - s * (1 - lr), y: lg - c * lg + s * lg, z: lb + c * (1 - lb) + s * lb, w: 0)
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": r, "inputGVector": g, "inputBVector": b,
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
    }

    public func resize(
        _ result: PhotoRenderResult,
        preset: ResizePreset,
        cropAnchor: NormalizedPoint
    ) -> PhotoRenderResult {
        let sourceExtent = result.image.extent.integral
        let target = preset.targetPixelSize(
            sourceWidth: Int(sourceExtent.width),
            sourceHeight: Int(sourceExtent.height)
        )
        guard target.width > 0, target.height > 0 else { return result }

        let output: CIImage
        switch preset.kind {
        case .original:
            output = result.image
        case .longEdge:
            let scale = min(
                target.width / sourceExtent.width,
                target.height / sourceExtent.height
            )
            output = lanczosScale(result.image, scale: scale)
        case .exact:
            switch preset.cropMode {
            case .fit:
                let scale = min(
                    target.width / sourceExtent.width,
                    target.height / sourceExtent.height
                )
                output = lanczosScale(result.image, scale: scale)
            case .fill:
                let scale = max(
                    target.width / sourceExtent.width,
                    target.height / sourceExtent.height
                )
                let scaled = lanczosScale(result.image, scale: scale)
                let overflowX = max(0, scaled.extent.width - target.width)
                let overflowY = max(0, scaled.extent.height - target.height)
                let cropX = scaled.extent.minX + overflowX * cropAnchor.x
                let cropY = scaled.extent.minY + overflowY * (1 - cropAnchor.y)
                output = scaled.cropped(
                    to: CGRect(x: cropX, y: cropY, width: target.width, height: target.height)
                )
            }
        }

        let normalized = output.transformed(by:
            CGAffineTransform(
                translationX: -output.extent.minX,
                y: -output.extent.minY
            )
        )
        return PhotoRenderResult(
            image: normalized,
            colorSpace: result.colorSpace,
            properties: result.properties,
            watermark: result.watermark
        )
    }

    public func write(
        _ result: PhotoRenderResult,
        to url: URL,
        format: PhotoOutputFormat,
        quality: Double,
        metadata: MetadataLevel
    ) throws {
        let resolvedFormat = format == .preserve ? .jpeg : format
        let cgImage = try encodablePixels(result)

        let type = resolvedFormat.uniformType.identifier as CFString
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            type,
            1,
            nil
        ) else {
            throw PhotoEditingError.cannotEncode
        }
        var properties = metadata.filteredProperties(result.properties)
        properties[kCGImagePropertyOrientation] = 1
        properties[kCGImagePropertyPixelWidth] = cgImage.width
        properties[kCGImagePropertyPixelHeight] = cgImage.height
        properties[kCGImageDestinationLossyCompressionQuality] = min(1, max(0.1, quality))
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw PhotoEditingError.cannotEncode
        }
    }

    public func estimatedEncodedByteCount(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        options: PhotoExportOptions
    ) throws -> Int {
        let encodedWidth = max(1, source.pixelWidth)
        let encodedHeight = max(1, source.pixelHeight)
        var originalSize: (width: Int, height: Int)
        switch source.orientation {
        case .left, .leftMirrored, .right, .rightMirrored:
            originalSize = (encodedHeight, encodedWidth)
        default:
            originalSize = (encodedWidth, encodedHeight)
        }
        if !recipe.crop.quarterTurns.isMultiple(of: 2) {
            originalSize = (originalSize.height, originalSize.width)
        }
        let presetTarget = options.preset.targetPixelSize(
            sourceWidth: originalSize.width,
            sourceHeight: originalSize.height
        )
        let target: CGSize
        if options.preset.kind == .exact, options.preset.cropMode == .fit {
            let fitScale = min(
                presetTarget.width / CGFloat(originalSize.width),
                presetTarget.height / CGFloat(originalSize.height)
            )
            target = CGSize(
                width: max(1, (CGFloat(originalSize.width) * fitScale).rounded()),
                height: max(1, (CGFloat(originalSize.height) * fitScale).rounded())
            )
        } else {
            target = presetTarget
        }
        let proxyScale = min(1, 1_200 / max(1, max(target.width, target.height)))
        let proxyPreset = ResizePreset(
            name: "Estimate",
            kind: .exact,
            width: max(1, Int((target.width * proxyScale).rounded())),
            height: max(1, Int((target.height * proxyScale).rounded())),
            cropMode: options.preset.cropMode,
            quality: options.quality,
            format: options.format
        )
        let preview = try render(source: source, recipe: recipe, maximumDimension: 1_200)
        let previewResized = resize(
            preview,
            preset: proxyPreset,
            cropAnchor: options.cropAnchor
        )
        let resolvedFormat = resolvedOutputFormat(
            requested: options.format,
            sourceType: source.type,
            sourceIsRAW: source.isRAW
        )
        let data = NSMutableData()
        guard let cgImage = context.createCGImage(
            previewResized.image,
            from: previewResized.image.extent,
            format: .RGBA8,
            colorSpace: previewResized.colorSpace
        ), let destination = CGImageDestinationCreateWithData(
            data,
            resolvedFormat.uniformType.identifier as CFString,
            1,
            nil
        ) else {
            throw PhotoEditingError.cannotEncode
        }
        CGImageDestinationAddImage(
            destination,
            cgImage,
            [kCGImageDestinationLossyCompressionQuality: options.quality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else {
            throw PhotoEditingError.cannotEncode
        }

        let targetPixels = max(1, target.width * target.height)
        let previewPixels = max(
            1,
            previewResized.image.extent.width * previewResized.image.extent.height
        )
        let ratio = pow(targetPixels / previewPixels, 0.82)
        let metadataOverhead: Int
        let kept = options.metadata.filteredProperties(source.properties)
        if !kept.isEmpty,
           PropertyListSerialization.propertyList(
               kept,
               isValidFor: .binary
           ), let encoded = try? PropertyListSerialization.data(
               fromPropertyList: kept,
               format: .binary,
               options: 0
           ) {
            metadataOverhead = encoded.count
        } else {
            metadataOverhead = 0
        }
        return max(
            data.length,
            Int(Double(data.length) * ratio) + metadataOverhead
        )
    }

    public func previewImage(
        _ result: PhotoRenderResult,
        maximumDimension: CGFloat = 1_800
    ) throws -> CGImage {
        let image = scaleDown(Self.watermarked(result), maximumDimension: maximumDimension)
        guard let cgImage = context.createCGImage(
            image,
            from: image.extent,
            format: .RGBA8,
            colorSpace: result.colorSpace
        ) else {
            throw PhotoEditingError.cannotRender
        }
        return cgImage
    }

    /// Samples the display histogram of the whole image. It is never scoped to a
    /// mask: the card has to keep describing the frame's exposure, otherwise it
    /// changes meaning the moment a mask is opened.
    public func histogram(
        of image: CGImage,
        binCount: Int = 64
    ) -> PhotoHistogram {
        let count = max(16, min(256, binCount))
        let longestEdge = max(image.width, image.height)
        guard longestEdge > 0 else { return .empty }
        let sampleScale = min(1, 256 / CGFloat(longestEdge))
        let width = max(1, Int((CGFloat(image.width) * sampleScale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * sampleScale).rounded()))
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        let didDraw = pixels.withUnsafeMutableBytes { bytes in
            guard let baseAddress = bytes.baseAddress,
                  let bitmapContext = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  )
            else {
                return false
            }
            bitmapContext.interpolationQuality = .low
            bitmapContext.draw(
                image,
                in: CGRect(x: 0, y: 0, width: width, height: height)
            )
            return true
        }
        guard didDraw else {
            return .empty
        }

        var red = [Double](repeating: 0, count: count)
        var green = [Double](repeating: 0, count: count)
        var blue = [Double](repeating: 0, count: count)
        var sampleCount = 0.0
        var clippedHighlights = 0.0
        var clippedShadows = 0.0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[offset])
            let g = Int(pixels[offset + 1])
            let b = Int(pixels[offset + 2])
            red[min(count - 1, r * count / 256)] += 1
            green[min(count - 1, g * count / 256)] += 1
            blue[min(count - 1, b * count / 256)] += 1
            sampleCount += 1
            if r >= 254 || g >= 254 || b >= 254 { clippedHighlights += 1 }
            if r <= 1, g <= 1, b <= 1 { clippedShadows += 1 }
        }
        guard sampleCount > 0 else { return .empty }

        // A white wall or clipped highlight can dominate one bin. Lightroom-
        // style display histograms clip rare peaks and use a perceptual curve
        // so the rest of the tonal distribution remains readable.
        let populatedBins = (red + green + blue).filter { $0 > 0 }.sorted()
        guard !populatedBins.isEmpty else { return .empty }
        let percentileIndex = min(
            populatedBins.count - 1,
            Int(Double(populatedBins.count - 1) * 0.98)
        )
        let displayMaximum = max(1, populatedBins[percentileIndex])
        func normalized(_ values: [Double]) -> [Double] {
            values.map { sqrt(min(1, $0 / displayMaximum)) }
        }
        return PhotoHistogram(
            red: normalized(red),
            green: normalized(green),
            blue: normalized(blue),
            clippedHighlightFraction: clippedHighlights / sampleCount,
            clippedShadowFraction: clippedShadows / sampleCount
        )
    }

    public func automaticMaskImages(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat = 2_400
    ) throws -> ResolvedAutomaticMasks {
        let base = try makeBaseImage(
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension
        )
        let image = Self.applyPreMaskStages(
            of: recipe,
            source: source,
            appliesExposure: !source.isRAW,
            to: base.image
        )
        let croppedRawSkyMatte = base.rawSkyMatte.map {
            Self.applyCrop(recipe.crop, to: $0)
        }
        let cacheIdentity = maskCacheIdentity(source: source, recipe: recipe)
        var images: [UUID: CGImage] = [:]
        // Depth Range and the face parts ride with Subject and Sky here: all
        // read something the motion frames do not carry (a model's answer, the
        // still's depth map, Vision's landmarks), so they are resolved once on
        // the still and scaled across.
        let stillDisparity = alignedDisparity(source: source, recipe: recipe, to: image.extent)
        for component in recipe.masks.flatMap(\.components)
        where component.kind == .subject || component.kind == .object || component.kind == .people
            || component.kind == .sky
            || component.kind == .depthRange || component.kind.isFacePart {
            guard let mask = try componentMask(
                component,
                image: image,
                rawSkyMatte: croppedRawSkyMatte,
                disparity: stillDisparity,
                cacheIdentity: cacheIdentity
            ), let cgImage = context.createCGImage(
                mask,
                from: mask.extent,
                format: .L8,
                colorSpace: CGColorSpaceCreateDeviceGray()
            ) else { continue }
            images[component.id] = cgImage
        }
        return ResolvedAutomaticMasks(images: images)
    }

    /// Small per-mask previews for the mask list: the edited image with that
    /// mask's real shape tinted. Rendered once per mask-set change, not per
    /// slider frame.
    public func maskThumbnails(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat = 120
    ) throws -> ResolvedMaskThumbnails {
        guard !recipe.masks.isEmpty else { return ResolvedMaskThumbnails(images: [:]) }
        // `renderPhoto`, so a caption sitting over the mask never appears in a 120pt
        // matte swatch whose whole job is to show a shape.
        let result = try renderPhoto(
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension
        )
        let cacheIdentity = maskCacheIdentity(source: source, recipe: recipe)
        // Lightroom-style matte swatch: the mask's red shape on flat grey, no
        // photo underneath. Red-over-the-picture at 42pt was unreadable — the
        // shape drowned in the image it was tinting.
        let extent = result.image.extent
        let backdrop = CIImage(color: CIColor(red: 0.16, green: 0.16, blue: 0.18))
            .cropped(to: extent)
        let fill = CIImage(color: CIColor(red: 1, green: 0.08, blue: 0.13))
            .cropped(to: extent)
        var images: [UUID: CGImage] = [:]
        let thumbnailDisparity = alignedDisparity(source: source, recipe: recipe, to: result.image.extent)
        for mask in recipe.masks {
            guard let matte = try renderMask(
                mask,
                over: result.image,
                rawSkyMatte: nil,
                disparity: thumbnailDisparity,
                cacheIdentity: cacheIdentity
            ), let cgImage = context.createCGImage(
                blend(adjusted: fill, original: backdrop, mask: matte),
                from: extent,
                format: .RGBA8,
                colorSpace: result.colorSpace
            ) else { continue }
            images[mask.id] = cgImage
        }
        return ResolvedMaskThumbnails(images: images)
    }

    /// Swatches for the Filters tab: the photo being edited, at thumbnail size,
    /// through every look asked for.
    ///
    /// Masks, Clean Up strokes and overlays are dropped rather than rendered — at
    /// 150px they are invisible, and solving a Remove fill fifty times over would
    /// cost seconds to show nothing. Everything that does change the colour of a swatch —
    /// adjustments, the Color tab, the crop — is kept, so a swatch always predicts
    /// what tapping it will do. Filter intensity is ignored on purpose: a swatch
    /// shows the whole look, and the slider then dials it back.
    public func filterThumbnails(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        filters: [PhotoFilter],
        maximumDimension: CGFloat = 150
    ) throws -> ResolvedFilterThumbnails {
        guard !filters.isEmpty else { return ResolvedFilterThumbnails(images: [:]) }
        var base = recipe
        base.filter = .original
        base.lutID = nil
        base.filterIntensity = 1
        base.masks = []
        base.overlays = []
        let result = try renderPhoto(
            source: source,
            recipe: base,
            maximumDimension: maximumDimension
        )
        // Flattened once: reusing the recipe's `CIImage` per look would make Core
        // Image re-evaluate the whole adjustment chain fifty times over.
        guard let flattened = context.createCGImage(
            result.image,
            from: result.image.extent,
            format: .RGBA8,
            colorSpace: result.colorSpace
        ) else { return ResolvedFilterThumbnails(images: [:]) }
        let unfiltered = CIImage(cgImage: flattened)
        var images: [PhotoFilter: CGImage] = [:]
        for filter in filters {
            guard filter != .original else {
                images[filter] = flattened
                continue
            }
            guard let cgImage = context.createCGImage(
                Self.applyFilter(filter, to: unfiltered),
                from: unfiltered.extent,
                format: .RGBA8,
                colorSpace: result.colorSpace
            ) else { continue }
            images[filter] = cgImage
        }
        return ResolvedFilterThumbnails(images: images)
    }

    /// The photo through each imported LUT at full strength, for the My LUTs
    /// row. Same flatten-once shape as `filterThumbnails`; a LUT whose file is
    /// gone gets no swatch.
    public func lutThumbnails(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        lutIDs: [String],
        maximumDimension: CGFloat = 150
    ) throws -> ResolvedLUTThumbnails {
        guard !lutIDs.isEmpty else { return ResolvedLUTThumbnails(images: [:]) }
        var base = recipe
        base.filter = .original
        base.lutID = nil
        base.filterIntensity = 1
        base.masks = []
        base.overlays = []
        let result = try renderPhoto(source: source, recipe: base, maximumDimension: maximumDimension)
        guard let flattened = context.createCGImage(
            result.image,
            from: result.image.extent,
            format: .RGBA8,
            colorSpace: result.colorSpace
        ) else { return ResolvedLUTThumbnails(images: [:]) }
        let unfiltered = CIImage(cgImage: flattened)
        var images: [String: CGImage] = [:]
        for id in lutIDs {
            guard let table = ImportedLUTFiles.table(for: id),
                  let cgImage = context.createCGImage(
                      Self.applyLUT(table, intensity: 1, to: unfiltered),
                      from: unfiltered.extent,
                      format: .RGBA8,
                      colorSpace: result.colorSpace
                  )
            else { continue }
            images[id] = cgImage
        }
        return ResolvedLUTThumbnails(images: images)
    }

    public func resolvedOutputFormat(
        requested: PhotoOutputFormat,
        sourceType: UTType,
        sourceIsRAW: Bool
    ) -> PhotoOutputFormat {
        guard requested == .preserve else { return requested }
        if sourceIsRAW { return .jpeg }
        return sourceType.conforms(to: .heic) ? .heic : .jpeg
    }

    // MARK: Base image

    private struct BaseImageResult {
        public var image: CIImage
        public let colorSpace: CGColorSpace
        public let rawSkyMatte: CIImage?
        /// Portrait depth, loaded only when the recipe asks for depth blur —
        /// reading it for every render would cost a second decode on photos
        /// that never use it.
        public var disparity: CIImage?
        public var portraitMatte: CIImage?
    }

    private func makeInteractiveBaseImage(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat,
        cachesBase: Bool
    ) throws -> BaseImageResult {
        let signature = rawBaseSignature(source: source, recipe: recipe)
        if let cache = interactiveBaseCache,
           cache.sourceURL == source.url,
           cache.rawSignature == signature {
            var image = CIImage(
                cgImage: cache.image,
                options: [.colorSpace: cache.colorSpace]
            )
            image = scaleDown(image, maximumDimension: maximumDimension)
            let cachedMaps = depthMaps(source: source, recipe: recipe)
            return BaseImageResult(
                image: image,
                colorSpace: cache.colorSpace,
                rawSkyMatte: nil,
                disparity: cachedMaps.disparity,
                portraitMatte: cachedMaps.matte
            )
        }

        let baseResult = try makeBaseImage(
            source: source,
            recipe: recipe,
            maximumDimension: maximumDimension
        )
        guard cachesBase,
              let image = context.createCGImage(
                  baseResult.image,
                  from: baseResult.image.extent,
                  format: .RGBA8,
                  colorSpace: baseResult.colorSpace
              )
        else {
            return baseResult
        }
        interactiveBaseCache = InteractiveBaseCache(
            sourceURL: source.url,
            rawSignature: signature,
            image: image,
            colorSpace: baseResult.colorSpace
        )
        return BaseImageResult(
            image: CIImage(
                cgImage: image,
                options: [.colorSpace: baseResult.colorSpace]
            ),
            colorSpace: baseResult.colorSpace,
            rawSkyMatte: nil,
            disparity: baseResult.disparity,
            portraitMatte: baseResult.portraitMatte
        )
    }

    /// The photo's depth, normalized to 0 (farthest) … 1 (nearest), cropped the
    /// way the recipe crops the picture and scaled onto `targetExtent` — or nil
    /// when no mask asks for depth or the photo has none.
    ///
    /// Normalized per photo because raw disparity has no fixed range: a
    /// landscape and a close portrait put "near" at completely different
    /// numbers, and a Depth Range slider has to mean the same thing on both.
    /// Geometry corrections are not replayed on the map; a keystone of a few
    /// degrees moves the mask edge by a sliver of a low-resolution depth map,
    /// which the feather already covers.
    private func alignedDisparity(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        to targetExtent: CGRect
    ) -> CIImage? {
        // Every mask render passes through here before its masks, so this is
        // also where People learns which file its semantic mattes live in.
        semanticMatteSource = (source.url, recipe.crop)
        let wantsDepth = recipe.masks.contains { mask in
            mask.components.contains { $0.kind == .depthRange }
        }
        guard wantsDepth, let normalized = normalizedDisparity(at: source.url) else { return nil }
        let cropped = Self.applyCrop(recipe.crop, to: normalized)
        guard cropped.extent.width > 0, cropped.extent.height > 0 else { return nil }
        let scale = CGAffineTransform(translationX: -cropped.extent.minX, y: -cropped.extent.minY)
            .concatenating(CGAffineTransform(
                scaleX: targetExtent.width / cropped.extent.width,
                y: targetExtent.height / cropped.extent.height
            ))
            .concatenating(CGAffineTransform(translationX: targetExtent.minX, y: targetExtent.minY))
        // A depth map is a fraction of the photo's resolution (a Portrait
        // capture's is about a quarter), so scaled up it steps: blur by about
        // one map pixel at output size so a Depth Range edge is a slope, not
        // a staircase.
        let upscale = max(targetExtent.width / cropped.extent.width, targetExtent.height / cropped.extent.height)
        let scaled = cropped
            .transformed(by: scale)
            .clampedToExtent()
            .cropped(to: targetExtent)
        return upscale > 1.5 ? Self.blurred(scaled, radius: upscale * 0.6) : scaled
    }

    /// The disparity map stretched to 0…1 using its own min and max, kept per
    /// file — reading and reducing it again on every slider frame would be a
    /// second decode per render.
    private func normalizedDisparity(at url: URL) -> CIImage? {
        let key = url.path
        if let cached = disparityCache[key] { return cached }
        // A photo with no map is asked on every Lens Blur frame; reading the
        // file twice each time to learn it again would be a decode per frame.
        guard !filesWithoutDisparity.contains(key) else { return nil }
        guard let disparity = DepthImageReader.disparity(at: url) else {
            filesWithoutDisparity.insert(key)
            return nil
        }
        let normalized = Self.normalizedDisparity(disparity, context: context)
        disparityCache[key] = normalized
        return normalized
    }

    /// `disparity` stretched to 0…1 by its own minimum and maximum.
    ///
    /// `CIAreaMinMaxRed` answers with **one** pixel: the minimum in red, the
    /// maximum in green. (A first version read the maximum from a second
    /// pixel that does not exist, got 0, and stretched every value off the
    /// top of the band — the Depth Range mask came out empty on a real file.)
    static func normalizedDisparity(_ disparity: CIImage, context: CIContext) -> CIImage {
        let reduced = disparity.applyingFilter(
            "CIAreaMinMaxRed",
            parameters: [kCIInputExtentKey: CIVector(cgRect: disparity.extent)]
        )
        var pixel = [Float](repeating: 0, count: 4)
        context.render(
            reduced,
            toBitmap: &pixel,
            rowBytes: 4 * MemoryLayout<Float>.size,
            bounds: CGRect(origin: reduced.extent.origin, size: CGSize(width: 1, height: 1)),
            format: .RGBAf,
            colorSpace: nil
        )
        let minimum = CGFloat(pixel[0])
        let maximum = CGFloat(pixel[1])
        let span = max(0.0001, maximum - minimum)
        return disparity.applyingFilter(
            "CIColorMatrix",
            parameters: [
                "inputRVector": CIVector(x: 1 / span, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 1 / span, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 1 / span, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: -minimum / span, y: -minimum / span, z: -minimum / span, w: 0),
            ]
        )
    }

    /// The depth maps this render needs, or nothing when the recipe asks for
    /// no lens blur.
    private func depthMaps(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe
    ) -> (disparity: CIImage?, matte: CIImage?) {
        guard !recipe.lensBlur.isIdentity else { return (nil, nil) }
        return (
            DepthImageReader.disparity(at: source.url),
            DepthImageReader.matte(at: source.url)
        )
    }

    /// Whether the system RAW decoder reads this file (FS-03.04b §2).
    /// `CIRAWFilter(imageURL:)` never returns nil — measured on iOS 18.6,
    /// 26.5 and 27.0, it hands back an object even for a junk file — so the
    /// answer is its output: nil for a camera the decoder does not know or a
    /// cut-off file, an empty 0 × 0 image for a file that is not RAW at all.
    /// Reads the header only; no pixels are decoded.
    public static func canDecodeRAW(at url: URL) -> Bool {
        guard let image = CIRAWFilter(imageURL: url)?.outputImage else { return false }
        return !image.extent.isEmpty && !image.extent.isInfinite
    }

    /// A RAW's As Shot white balance — what the RAW White Balance slider
    /// reads in Kelvin around. Nil for a file the decoder cannot open.
    public static func asShotWhiteBalance(at url: URL) -> (kelvin: Double, tint: Double)? {
        guard let raw = CIRAWFilter(imageURL: url) else { return nil }
        return (Double(raw.neutralTemperature), Double(raw.neutralTint))
    }

    private func rawBaseSignature(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe
    ) -> RAWBaseSignature? {
        guard source.isRAW else { return nil }
        let adjustments = recipe.adjustments
        return RAWBaseSignature(
            exposure: adjustments.exposure,
            temperature: adjustments.rawTemperature,
            tint: adjustments.rawTint,
            absoluteKelvin: adjustments.rawWhiteBalanceKelvin,
            absoluteTint: adjustments.rawWhiteBalanceTint,
            luminanceNoise: adjustments.rawLuminanceNoise,
            colorNoise: adjustments.rawColorNoise,
            sharpness: adjustments.rawSharpness,
            lensCorrection: adjustments.lensCorrection,
            usesAppleLensCorrection: recipe.lensProfile?.usesAppleBuiltIn ?? true,
            profileVignetting: Self.profileVignettingFilter(of: recipe, source: source).map { _ in
                "\(recipe.lensProfile?.lensID ?? "")|\(adjustments.lensVignettingScale)"
            }
        )
    }

    private func makeBaseImage(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat?
    ) throws -> BaseImageResult {
        baseDecodeCount += 1
        let colorSpace = preservedColorSpace(from: source.properties, isRAW: source.isRAW)
        if source.isRAW {
            guard let raw = CIRAWFilter(imageURL: source.url) else {
                throw PhotoEditingError.unsupportedRAW
            }
            raw.orientation = source.orientation
            raw.exposure = Float(recipe.adjustments.exposure)
            // As Shot moved by the sliders, or the absolute pair an imported
            // look carries (E7). `RAWWhiteBalance` records the measured
            // directions: this used to subtract, and the sliders ran backwards.
            let neutral = RAWWhiteBalance.neutral(
                asShotKelvin: Double(raw.neutralTemperature),
                asShotTint: Double(raw.neutralTint),
                adjustments: recipe.adjustments
            )
            raw.neutralTemperature = Float(neutral.kelvin)
            raw.neutralTint = Float(neutral.tint)
            if raw.isLuminanceNoiseReductionSupported {
                raw.luminanceNoiseReductionAmount = clampedUnit(
                    Double(raw.luminanceNoiseReductionAmount)
                        + recipe.adjustments.rawLuminanceNoise
                )
            }
            if raw.isColorNoiseReductionSupported {
                raw.colorNoiseReductionAmount = clampedUnit(
                    Double(raw.colorNoiseReductionAmount) + recipe.adjustments.rawColorNoise
                )
            }
            if raw.isSharpnessSupported {
                raw.sharpnessAmount = clampedUnit(
                    Double(raw.sharpnessAmount) + recipe.adjustments.rawSharpness
                )
            }
            if raw.isLensCorrectionSupported {
                // One switch for every source (FS-03.16a §6); Apple's own
                // correction only when the resolver chose it, never under a
                // profile. A recipe with no choice yet is a RAW opened before
                // the resolver ran: Apple's correction, as it always was.
                raw.isLensCorrectionEnabled = recipe.adjustments.lensCorrection >= 0.5
                    && (recipe.lensProfile?.usesAppleBuiltIn ?? true)
            }
            raw.linearSpaceFilter = Self.profileVignettingFilter(of: recipe, source: source)
            if let maximumDimension {
                let nativeLongEdge = max(raw.nativeSize.width, raw.nativeSize.height)
                raw.scaleFactor = Float(min(1, maximumDimension / max(1, nativeLongEdge)))
                raw.isDraftModeEnabled = true
            } else {
                raw.scaleFactor = 1
                raw.isDraftModeEnabled = false
            }
            guard let image = raw.outputImage else {
                throw PhotoEditingError.unsupportedRAW
            }
            return BaseImageResult(
                image: image,
                colorSpace: colorSpace,
                rawSkyMatte: raw.semanticSegmentationSkyMatte
            )
        }

        let options: [CIImageOption: Any] = [
            .applyOrientationProperty: true,
            .colorSpace: colorSpace,
        ]
        var image: CIImage
        if let maximumDimension,
           max(source.pixelWidth, source.pixelHeight) > Self.largestLazilyScaledEdge,
           let small = Self.decodedThumbnail(of: source.url, maximumDimension: maximumDimension) {
            // A preview of a photo past the GPU's texture limit: decode it at
            // preview size. Scaled down lazily, every region kernel after it
            // (heal, Red Eye, masks) asks Core Image for its region of the
            // 30000px original, which comes back black — the whole preview
            // did, the first time a heal spot met a 300MP panorama.
            image = CIImage(cgImage: small, options: [.colorSpace: colorSpace])
                .insertingIntermediate(cache: false)
        } else {
            guard let decoded = CIImage(contentsOf: source.url, options: options) else {
                throw PhotoEditingError.cannotDecode
            }
            image = decoded
            if let maximumDimension {
                image = scaleDown(image, maximumDimension: maximumDimension)
                    // One buffer after the scale, as a kept original is
                    // (FS-03.18 AC-5): without it Core Image fuses the
                    // scale into the next pass and the two round apart.
                    .insertingIntermediate(cache: false)
            }
        }
        let maps = depthMaps(source: source, recipe: recipe)
        return BaseImageResult(
            image: image,
            colorSpace: colorSpace,
            rawSkyMatte: nil,
            disparity: maps.disparity,
            portraitMatte: maps.matte
        )
    }

    // MARK: Kept original (FS-03.18 AC-5)

    /// The decoded, scaled original the editor's settle renders start from.
    private struct KeptBase {
        let sourceURL: URL
        let maximumDimension: CGFloat
        /// Half-float, in the context's working space: the buffer the
        /// decode-and-scale step hands the next pass, so a render from it
        /// matches one that decodes (`KeptOriginalTests`).
        let image: CGImage
        /// The photo's own space, the one the render outputs in.
        let colorSpace: CGColorSpace
        var byteCount: Int { image.bytesPerRow * image.height }
    }

    /// The working space the kept picture is stored in — the context's own,
    /// so storing and reading it back converts nothing.
    private static let keptBaseColorSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!

    /// The most a kept original may hold. A settle render at 2400px is 35 MB
    /// in half floats and a zoomed 4800px one 138 MB; an app extension lives
    /// under a ~120 MB ceiling, so there only the plain settle size fits.
    /// Larger than the limit: not kept, every render decodes as before.
    static let keptBaseByteLimit: Int = isAppExtension ? 48 * 1_048_576 : 160 * 1_048_576

    /// An app extension, by its bundle or by the key only an extension's
    /// Info.plist carries.
    static var isAppExtension: Bool {
        Bundle.main.bundleURL.pathExtension == "appex"
            || Bundle.main.object(forInfoDictionaryKey: "NSExtension") != nil
    }

    /// The limit in force; tests lower it.
    private var activeKeptBaseByteLimit = PhotoRenderService.keptBaseByteLimit

    func setKeptBaseByteLimit(_ bytes: Int) {
        activeKeptBaseByteLimit = bytes
    }

    var isWatchingMemoryPressure: Bool { memoryPressureSource != nil }

    /// The kept picture as the next pass reads it.
    private static func keptImage(_ image: CGImage) -> CIImage {
        CIImage(cgImage: image, options: [.colorSpace: keptBaseColorSpace])
            .insertingIntermediate(cache: false)
    }

    /// Bytes held by the kept original now; 0 when none.
    var keptBaseByteCount: Int { keptBase?.byteCount ?? 0 }

    /// The base picture for a settle render, decoded once per photo and size
    /// (FS-03.18 §1 A2): dragging a slider and letting go no longer reads the
    /// file again. A different file or size decodes anew and replaces it —
    /// one photo is kept, never more.
    private func keptBaseImage(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe,
        maximumDimension: CGFloat
    ) throws -> BaseImageResult {
        // A RAW's base is re-decided by its decode sliders, and its preview
        // pixels with a kept base are not proven equal yet: decoded as before.
        guard !source.isRAW else {
            return try makeBaseImage(source: source, recipe: recipe, maximumDimension: maximumDimension)
        }
        if let kept = keptBase,
           kept.sourceURL == source.url,
           kept.maximumDimension == maximumDimension {
            let maps = depthMaps(source: source, recipe: recipe)
            return BaseImageResult(
                image: Self.keptImage(kept.image),
                colorSpace: kept.colorSpace,
                rawSkyMatte: nil,
                disparity: maps.disparity,
                portraitMatte: maps.matte
            )
        }
        // Too large to keep (a deep zoom): decode as before, and leave what
        // is kept alone — the slot is not emptied for a picture that won't
        // go in it.
        let longEdge = CGFloat(max(source.pixelWidth, source.pixelHeight))
        let scale = longEdge > 0 ? min(1, maximumDimension / longEdge) : 1
        let estimatedBytes = Int((CGFloat(source.pixelWidth) * scale).rounded(.up))
            * Int((CGFloat(source.pixelHeight) * scale).rounded(.up)) * 8
        guard estimatedBytes <= activeKeptBaseByteLimit else {
            return try makeBaseImage(source: source, recipe: recipe, maximumDimension: maximumDimension)
        }
        // The old photo goes before the new one is decoded: two at once is
        // the peak this exists to avoid.
        keptBase = nil
        let base = try makeBaseImage(source: source, recipe: recipe, maximumDimension: maximumDimension)
        let extent = base.image.extent
        guard !extent.isInfinite, extent.origin == .zero,
              Int(extent.width.rounded(.up)) * Int(extent.height.rounded(.up)) * 8 <= activeKeptBaseByteLimit,
              let flattened = context.createCGImage(
                  base.image,
                  from: extent,
                  format: .RGBAh,
                  colorSpace: Self.keptBaseColorSpace
              )
        else { return base }
        keptBase = KeptBase(
            sourceURL: source.url,
            maximumDimension: maximumDimension,
            image: flattened,
            colorSpace: base.colorSpace
        )
        watchMemoryPressure()
        var result = base
        result.image = Self.keptImage(flattened)
        return result
    }

    /// Lets go of the kept original — the editor closing, or memory running
    /// short. `url` set: only when it is that photo's, so a late release from
    /// an editor that has closed cannot drop the next photo's. (The same
    /// photo reopened at once can lose its fresh one to the late release:
    /// one extra decode, accepted.)
    public func releaseDecodedOriginal(of url: URL? = nil) {
        if let url, keptBase?.sourceURL != url { return }
        keptBase = nil
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
    }

    /// A memory warning frees the kept original — it is only a speed-up, and
    /// the next render decodes again. Watched only while something is kept.
    private func watchMemoryPressure() {
        guard memoryPressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))
        source.setEventHandler { @Sendable [weak self] in
            Task { await self?.memoryPressureDidFire() }
        }
        source.resume()
        memoryPressureSource = source
    }

    /// The memory-pressure handler's work (a test calls it directly).
    func memoryPressureDidFire() {
        releaseDecodedOriginal()
    }

    private func preservedColorSpace(
        from properties: [CFString: Any],
        isRAW: Bool
    ) -> CGColorSpace {
        let profile = (properties[kCGImagePropertyProfileName] as? String)?.lowercased() ?? ""
        if profile.contains("display p3") || profile.contains("p3") || isRAW {
            return CGColorSpace(name: CGColorSpace.displayP3)!
        }
        if profile.contains("adobe") {
            return CGColorSpace(name: CGColorSpace.adobeRGB1998)!
        }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }

    // MARK: Adjustment graph

    /// Video Studio's chain, in the order it has always had: Black & White,
    /// light, detail, dehaze, vignette, grain. Photos follow `renderPassOrder`
    /// instead; video keeps this until FS-12 decides its own order (FS-03.15
    /// decision E13).
    public static func applyAdjustments(
        _ adjustments: PhotoAdjustments,
        to input: CIImage,
        appliesExposure: Bool
    ) -> CIImage {
        var image = applyBlackAndWhite(adjustments, to: input)
        image = applyLight(adjustments, to: image, appliesExposure: appliesExposure)
        image = applyDetail(adjustments, to: image)
        image = applyDehazePass(adjustments, to: image)
        return applyEffects(adjustments, to: image)
    }

    /// Grey, with nothing else changed. Grading after it can split-tone.
    static func applyBlackAndWhite(_ adjustments: PhotoAdjustments, to input: CIImage) -> CIImage {
        guard adjustments.blackAndWhite >= 0.5 else { return input }
        return filtered("CIColorControls", image: input, values: [kCIInputSaturationKey: 0])
    }

    /// Light, white balance and presence.
    static func applyLight(
        _ adjustments: PhotoAdjustments,
        to input: CIImage,
        appliesExposure: Bool
    ) -> CIImage {
        var image = input
        if appliesExposure, abs(adjustments.exposure) > 0.0001 {
            image = filtered(
                "CIExposureAdjust",
                image: image,
                values: [kCIInputEVKey: adjustments.exposure]
            )
        }

        let shadowValue = min(1, max(-1, adjustments.shadows + adjustments.brilliance * 0.35))
        let highlightValue = min(
            1,
            max(-1, adjustments.highlights + adjustments.brilliance * 0.2)
        )
        if abs(shadowValue) > 0.0001 || abs(highlightValue) > 0.0001 {
            image = filtered(
                "CIHighlightShadowAdjust",
                image: image,
                values: [
                    "inputShadowAmount": max(0, shadowValue),
                    "inputHighlightAmount": max(0.15, 1 + highlightValue * 0.75),
                    "inputRadius": 0,
                ]
            )
        }

        if abs(adjustments.whites) > 0.0001 {
            // Whites moves the top of the tone curve only: the two upper control
            // points travel while the shadow anchors stay put, so a highlight
            // recovery does not wash the midtones out the way brightness does.
            let lift = adjustments.whites
            image = filtered(
                "CIToneCurve",
                image: image,
                values: [
                    "inputPoint0": CIVector(x: 0, y: 0),
                    "inputPoint1": CIVector(x: 0.25, y: 0.25),
                    "inputPoint2": CIVector(x: 0.5, y: CGFloat(0.5 + lift * 0.04)),
                    "inputPoint3": CIVector(x: 0.75, y: CGFloat(0.75 + lift * 0.13)),
                    "inputPoint4": CIVector(x: 1, y: CGFloat(min(1, 1 + lift * 0.1))),
                ]
            )
        }

        if abs(adjustments.blackPoint) > 0.0001 {
            let minimum = max(0, adjustments.blackPoint * 0.18)
            image = filtered(
                "CIColorClamp",
                image: image,
                values: [
                    "inputMinComponents": CIVector(
                        x: minimum,
                        y: minimum,
                        z: minimum,
                        w: 0
                    ),
                    "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
                ]
            )
        }

        let saturation = max(
            0,
            1 + adjustments.saturation + adjustments.brilliance * 0.08
        )
        let contrast = max(0.2, 1 + adjustments.contrast * 0.75)
        if abs(saturation - 1) > 0.0001
            || abs(contrast - 1) > 0.0001
            || abs(adjustments.brightness) > 0.0001 {
            image = filtered(
                "CIColorControls",
                image: image,
                values: [
                    kCIInputSaturationKey: saturation,
                    kCIInputContrastKey: contrast,
                    kCIInputBrightnessKey: adjustments.brightness * 0.5,
                ]
            )
        }
        if abs(adjustments.vibrance) > 0.0001 || abs(adjustments.brilliance) > 0.0001 {
            image = filtered(
                "CIVibrance",
                image: image,
                values: [
                    "inputAmount": adjustments.vibrance + adjustments.brilliance * 0.25
                ]
            )
        }
        if abs(adjustments.warmth) > 0.0001 || abs(adjustments.tint) > 0.0001 {
            // Channel gains in linear light, like Lightroom's white balance —
            // not luminance-preserving, so warmth re-tones colours (and a
            // Black & White conversion after it). See `WhiteBalanceMath`.
            let gains = WhiteBalanceMath.gains(warmth: adjustments.warmth, tint: adjustments.tint)
            image = filtered(
                "CIColorMatrix",
                image: image,
                values: [
                    "inputRVector": CIVector(x: CGFloat(gains.x), y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: CGFloat(gains.y), z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: CGFloat(gains.z), w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                ]
            )
        }
        return image
    }

    /// Detail and Effects are two-way. Dragging right does the obvious thing;
    /// dragging left does its opposite, which is what a photographer expects
    /// from a slider with a centre tick.
    ///
    /// `radiusScale` multiplies every radius: the Video Studio runs these
    /// stages on frames from 1280 to 3840 long and scales them to its frame
    /// (FS-12.06c §5), so the preview and the export are one picture. A
    /// photo leaves it at 1.
    public static func applyDetail(
        _ adjustments: PhotoAdjustments,
        to input: CIImage,
        radiusScale: Double = 1
    ) -> CIImage {
        var image = input
        for pass in detailPassOrder {
            image = apply(pass, adjustments, to: image, radiusScale: radiusScale)
        }
        return image
    }

    public static func applyDehazePass(
        _ adjustments: PhotoAdjustments,
        to input: CIImage,
        radiusScale: Double = 1
    ) -> CIImage {
        guard abs(adjustments.dehaze) > 0.0001 else { return input }
        return applyDehaze(adjustments.dehaze, to: input, radiusScale: radiusScale)
    }

    /// Post-crop vignette, then grain — after the masks, so the vignette
    /// follows the cropped frame and the grain sits on top of everything.
    static func applyEffects(
        _ adjustments: PhotoAdjustments,
        vignetteStyle: PhotoVignetteStyle = .highlightPriority,
        to input: CIImage
    ) -> CIImage {
        var image = applyVignette(adjustments, style: vignetteStyle, to: input)
        if adjustments.grain > 0 {
            image = applyGrain(
                adjustments.grain,
                size: adjustments.grainSize,
                roughness: adjustments.grainRoughness,
                to: image
            )
        }
        return image
    }

    /// Luminance noise reduction with a Detail control.
    ///
    /// `CINoiseReduction`'s noise level is a threshold: differences under it
    /// are smoothed, and grain and skin texture are both small differences, so
    /// at a strength that clears ISO 6400 grain it waxes faces. Its own
    /// sharpness input is no help — it sharpens the grain back too.
    ///
    /// Detail tells the two apart by **size** instead of strength. What the
    /// filter took away (`original − denoised`) is grain plus the texture it
    /// flattened; grain is pixel-sized and averages out under a 1px blur,
    /// texture is a few pixels across and survives it. So the blurred residual
    /// is mostly texture, and Detail adds that much of it back. Tuned on a
    /// synthetic frame (±0.08 grain, ±0.12 texture): Luminance 60 · Detail 50
    /// leaves ~9% of the grain variance and ~70% of the texture. A classic
    /// filter, not a model (FS-03.11 §6).
    ///
    /// Contrast (FS-03.15b §1) hands back the local contrast the smoothing
    /// took at edges: the original is mixed back through a soft edge map
    /// found on the *denoised* frame, where grain no longer reads as edges,
    /// so flat areas stay as smooth as Luminance left them.
    public static func applyLuminanceNoiseReduction(
        amount: Double,
        detail: Double,
        contrast: Double = 0,
        to image: CIImage
    ) -> CIImage {
        guard amount > 0.001 else { return image }
        let denoised = filtered(
            "CINoiseReduction",
            image: image,
            values: [
                "inputNoiseLevel": min(1, amount) * 0.2,
                "inputSharpness": 0,
            ]
        ).cropped(to: image.extent)
        var output = denoised
        let detail = min(1, max(0, detail))
        if detail > 0.001,
           let residualKernel = noiseResidualKernel,
           let addKernel = noiseDetailKernel,
           let residual = residualKernel.apply(extent: image.extent, arguments: [image, denoised]) {
            let texture = blurred(residual, radius: 1)
            output = addKernel.apply(extent: image.extent, arguments: [denoised, texture, detail])
                ?? denoised
        }
        return restoreEdgeContrast(min(1, max(0, contrast)), original: image, denoised: denoised, over: output)
    }

    /// The original mixed back over `output` by `contrast` × a soft edge map
    /// of `denoised`. Untouched when the edge kernel is missing.
    private static func restoreEdgeContrast(
        _ contrast: Double,
        original: CIImage,
        denoised: CIImage,
        over output: CIImage
    ) -> CIImage {
        guard contrast > 0.001, let kernel = edgeMaskKernel else { return output }
        let extent = original.extent
        let edges = filtered("CIEdges", image: denoised, values: [kCIInputIntensityKey: 4.0])
        guard let hard = kernel.apply(extent: extent, arguments: [edges, 0.15, 0.4]) else { return output }
        // Grown a couple of pixels, then softened: `CIEdges` marks the one or
        // two pixels on the step, and the contrast the smoothing took is
        // spread a little either side of it.
        let grown = filtered("CIMorphologyMaximum", image: hard, values: [kCIInputRadiusKey: 2])
        let mask = filtered(
            "CIColorMatrix",
            image: blurred(grown, radius: 1),
            values: [
                "inputRVector": CIVector(x: contrast, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: contrast, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: contrast, w: 0),
            ]
        )
        return filtered(
            "CIBlendWithMask",
            image: original,
            values: [
                kCIInputBackgroundImageKey: output,
                kCIInputMaskImageKey: mask,
            ]
        ).cropped(to: extent)
    }

    /// Colour noise reduction with a Detail control (FS-03.15b §1).
    ///
    /// Chroma only: the frame is blurred and its chroma — colour minus
    /// luminance — replaces the original's, so luminance and texture are
    /// untouched. Detail keeps the original chroma where it changes by more
    /// than noise does, which is a fine coloured edge (red lettering, a leaf
    /// rim) rather than speckle.
    ///
    /// Smoothness then clears the blotches too wide for that blur — colour
    /// mottling 8–32px across — by moving chroma toward a 16px blur of it.
    public static func applyColorNoiseReduction(
        amount: Double,
        detail: Double,
        smoothness: Double = 0,
        to image: CIImage
    ) -> CIImage {
        guard amount > 0.001, let kernel = chromaDenoiseKernel else { return image }
        let soft = blurred(image, radius: 1 + min(1, amount) * 4)
        let detail = min(1, max(0, detail))
        let denoised = kernel.apply(extent: image.extent, arguments: [image, soft, detail]) ?? image
        let smoothness = min(1, max(0, smoothness))
        guard smoothness > 0.001, let blend = chromaBlendKernel else { return denoised }
        let wide = blurred(denoised, radius: 16)
        return blend.apply(extent: image.extent, arguments: [denoised, wide, smoothness]) ?? denoised
    }

    /// Original luminance, blurred chroma, original chroma kept at edges.
    static let chromaDenoiseKernel = CoreImageKernelLibrary.kit.colorKernel(named: "chromaDenoise")

    /// An image's luminance with its chroma moved toward another's.
    static let chromaBlendKernel = CoreImageKernelLibrary.kit.colorKernel(named: "chromaBlend")

    /// What noise reduction removed, kept signed.
    static let noiseResidualKernel = CoreImageKernelLibrary.kit.colorKernel(named: "noiseResidual")

    /// Denoised plus `amount` of the (blurred) residual.
    static let noiseDetailKernel = CoreImageKernelLibrary.kit.colorKernel(named: "noiseDetail")

    /// The detail passes, in the order they run.
    ///
    /// Noise reduction is **first**, before anything that sharpens: sharpening
    /// and the three local-contrast passes are unsharp masks, and an unsharp
    /// mask run on a noisy frame amplifies the noise it is about to be asked
    /// to remove. Lightroom and every raw converter run it in this order. Data
    /// rather than a sequence of statements so the order is something a test
    /// can read (FS-03.11 AC-13).
    public enum DetailPass: CaseIterable, Sendable {
        case noiseReduction
        case sharpen
        case definition
        case texture
        case clarity
    }

    public static let detailPassOrder: [DetailPass] = [
        .noiseReduction, .sharpen, .definition, .texture, .clarity,
    ]

    private static func apply(
        _ pass: DetailPass,
        _ adjustments: PhotoAdjustments,
        to input: CIImage,
        radiusScale k: Double = 1
    ) -> CIImage {
        var image = input
        switch pass {
        case .noiseReduction:
            if adjustments.noiseReduction > 0 {
                image = applyLuminanceNoiseReduction(
                    amount: adjustments.noiseReduction,
                    detail: adjustments.noiseDetail,
                    contrast: adjustments.noiseContrast,
                    to: image
                )
            }
            if adjustments.colorNoiseReduction > 0 {
                image = applyColorNoiseReduction(
                    amount: adjustments.colorNoiseReduction,
                    detail: adjustments.colorNoiseDetail,
                    smoothness: adjustments.colorNoiseSmoothness,
                    to: image
                )
            }
        case .sharpen:
            image = applySharpen(adjustments, to: image, radiusScale: k)
        case .definition:
            if adjustments.definition > 0 {
                image = filtered(
                    "CIUnsharpMask",
                    image: image,
                    values: [
                        kCIInputRadiusKey: (2 + adjustments.definition * 4) * k,
                        kCIInputIntensityKey: adjustments.definition,
                    ]
                )
            } else if adjustments.definition < 0 {
                // Negative definition flattens local contrast by mixing in a blurred
                // copy — the inverse of an unsharp mask rather than a plain blur.
                let amount = -adjustments.definition
                image = filtered(
                    "CIMix",
                    image: blurred(image, radius: (1 + amount * 3) * k),
                    values: [
                        kCIInputBackgroundImageKey: image,
                        "inputAmount": amount * 0.7,
                    ]
                ).cropped(to: image.extent)
            }
        case .texture:
            // Texture: fine-detail local contrast — a small-radius unsharp mask one way,
            // a light smooth of the same band the other.
            if adjustments.texture > 0 {
                image = filtered(
                    "CIUnsharpMask",
                    image: image,
                    values: [
                        kCIInputRadiusKey: (1 + adjustments.texture * 1.5) * k,
                        kCIInputIntensityKey: adjustments.texture * 0.8,
                    ]
                )
            } else if adjustments.texture < 0 {
                let amount = -adjustments.texture
                image = filtered(
                    "CIMix",
                    image: blurred(image, radius: (0.5 + amount * 1.5) * k),
                    values: [
                        kCIInputBackgroundImageKey: image,
                        "inputAmount": amount * 0.5,
                    ]
                ).cropped(to: image.extent)
            }
        case .clarity:
            // Clarity: midtone local contrast — the same idea at a much larger radius,
            // so it shapes broad regions rather than fine grain.
            if adjustments.clarity > 0 {
                image = filtered(
                    "CIUnsharpMask",
                    image: image,
                    values: [
                        kCIInputRadiusKey: (8 + adjustments.clarity * 20) * k,
                        kCIInputIntensityKey: adjustments.clarity * 0.7,
                    ]
                )
            } else if adjustments.clarity < 0 {
                let amount = -adjustments.clarity
                image = filtered(
                    "CIMix",
                    image: blurred(image, radius: (4 + amount * 10) * k),
                    values: [
                        kCIInputBackgroundImageKey: image,
                        "inputAmount": amount * 0.6,
                    ]
                ).cropped(to: image.extent)
            }
        }
        return image
    }

    /// Gaussian blur that keeps the image's extent: the filter itself grows the
    /// extent and leaves transparent edges unless the input is clamped first.
    public static func blurred(_ input: CIImage, radius: Double) -> CIImage {
        guard radius > 0.01 else { return input }
        return filtered(
            "CIGaussianBlur",
            image: input.clampedToExtent(),
            values: [kCIInputRadiusKey: radius]
        ).cropped(to: input.extent)
    }

    /// `CIRandomGenerator` is deterministic per pixel coordinate, so the grain
    /// pattern stays put between renders instead of boiling while a slider moves.
    /// The noise is desaturated and soft-light blended so it reads as film grain
    /// rather than colored sensor noise.
    ///
    /// `offset` moves the pattern: a still keeps the default and its grain
    /// never moves; a video frame passes one that changes every frame,
    /// because grain that stands still on moving pictures reads as dust on
    /// the lens (FS-12.06c §5).
    public static func applyGrain(
        _ amount: Double,
        size: Double = 0,
        roughness: Double = 0,
        offset: CGPoint = .zero,
        to input: CIImage
    ) -> CIImage {
        let extent = input.extent
        guard extent.width > 1, extent.height > 1,
              var noise = CIFilter(name: "CIRandomGenerator")?.outputImage
        else { return input }
        if offset != .zero {
            noise = noise.transformed(by: CGAffineTransform(translationX: offset.x, y: offset.y))
        }
        var grayNoise = filtered(
            "CIColorMatrix",
            image: noise,
            values: [
                "inputRVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
                "inputGVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
                "inputBVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ]
        )
        // Roughness hardens the grain by stretching the noise's contrast about its
        // midpoint. 0 leaves the pattern as it was (so a plain Grain amount renders
        // exactly as before); higher makes fewer, harsher specks.
        if roughness > 0.0001 {
            grayNoise = filtered(
                "CIColorControls",
                image: grayNoise,
                values: [kCIInputContrastKey: 1 + roughness * 1.5]
            )
        }
        // Grain clumps are scaled with the image so a 2400 px preview and the
        // full-resolution save show the same texture; Size coarsens them on top of
        // that (0 keeps the previous fine default).
        let grainScale = max(1, max(extent.width, extent.height) / 1_600) * (1 + size * 1.5)
        let sized = grayNoise
            .transformed(by: CGAffineTransform(scaleX: grainScale, y: grainScale))
            .cropped(to: extent)
        let blended = filtered(
            "CISoftLightBlendMode",
            image: sized,
            values: [kCIInputBackgroundImageKey: input]
        )
        return filtered(
            "CIMix",
            image: blended,
            values: [
                kCIInputBackgroundImageKey: input,
                "inputAmount": min(1, max(0, amount)),
            ]
        ).cropped(to: extent)
    }

    /// A pragmatic dehaze — not a dark-channel transmission estimate, but the look
    /// one produces. Positive lifts contrast and saturation, deepens the black
    /// point and adds midtone local contrast to cut through flat haze; negative
    /// fades the image and veils it toward a light haze grey.
    public static func applyDehaze(_ amount: Double, to input: CIImage, radiusScale: Double = 1) -> CIImage {
        var image = filtered(
            "CIColorControls",
            image: input,
            values: [
                kCIInputContrastKey: 1 + amount * 0.35,
                kCIInputSaturationKey: 1 + amount * 0.30,
                kCIInputBrightnessKey: -amount * 0.04,
            ]
        )
        if amount > 0 {
            image = filtered(
                "CIUnsharpMask",
                image: image,
                values: [
                    kCIInputRadiusKey: (12 + amount * 18) * radiusScale,
                    kCIInputIntensityKey: amount * 0.4,
                ]
            )
        } else {
            let veil = -amount * 0.14
            let haze = CIImage(color: CIColor(red: 0.85, green: 0.86, blue: 0.88))
                .cropped(to: input.extent)
            image = filtered(
                "CIMix",
                image: haze,
                values: [
                    kCIInputBackgroundImageKey: image,
                    "inputAmount": veil,
                ]
            ).cropped(to: input.extent)
        }
        return image
    }

    /// Sharpening with Lightroom-style Amount / Radius / Detail / Masking.
    ///
    /// Amount drives a luminance sharpen; Radius adds a wider unsharp band; Detail
    /// adds a fine high-frequency pass — an **approximation** of Lightroom's halo
    /// suppression: it emphasises texture rather than truly deconvolving. Masking
    /// restricts the whole sharpen to edges through an edge-magnitude mask so flat
    /// areas (skies, skin) stay clean, with the amount narrowing the mask to the
    /// strongest edges. Dragging Amount left of centre softens instead.
    public static func applySharpen(
        _ adjustments: PhotoAdjustments,
        to input: CIImage,
        radiusScale: Double = 1
    ) -> CIImage {
        guard adjustments.sharpness != 0 else { return input }
        if adjustments.sharpness < 0 {
            return blurred(input, radius: -adjustments.sharpness * 2.5 * radiusScale)
        }
        let base = input
        var luminance: [String: Any] = ["inputSharpness": adjustments.sharpness * 1.2]
        // 1.69 is the filter's own default radius; a photo never sets it.
        if radiusScale != 1 { luminance[kCIInputRadiusKey] = 1.69 * radiusScale }
        var sharp = filtered("CISharpenLuminance", image: input, values: luminance)
        // Radius adds a coarser edge-emphasis pass so sharpening can work at a
        // wider scale than `CISharpenLuminance`'s fixed one.
        if adjustments.sharpenRadius > 0 {
            sharp = filtered(
                "CIUnsharpMask",
                image: sharp,
                values: [
                    kCIInputRadiusKey: (0.5 + adjustments.sharpenRadius * 3) * radiusScale,
                    kCIInputIntensityKey: adjustments.sharpness * 0.5,
                ]
            )
        }
        // Detail: a tight-radius unsharp pass that lifts fine texture on top of the
        // base sharpen. Scaled by Amount, so Detail does nothing without Amount.
        if adjustments.sharpenDetail > 0 {
            sharp = filtered(
                "CIUnsharpMask",
                image: sharp,
                values: [
                    kCIInputRadiusKey: 0.6 * radiusScale,
                    kCIInputIntensityKey: adjustments.sharpenDetail * adjustments.sharpness * 0.7,
                ]
            )
        }
        guard adjustments.sharpenMasking > 0.001 else { return sharp }
        return blendSharpenEdges(sharpened: sharp, original: base, masking: adjustments.sharpenMasking)
    }

    /// Builds a soft edge mask from the original and blends the sharpened image over
    /// the original through it, so only edges keep the sharpen. Higher `masking`
    /// slides the threshold up so fewer, stronger edges pass. Falls back to the
    /// unmasked sharpen if the edge kernel fails to compile.
    private static func blendSharpenEdges(
        sharpened: CIImage,
        original: CIImage,
        masking: Double
    ) -> CIImage {
        let extent = original.extent
        let edges = filtered(
            "CIEdges",
            image: original,
            values: [kCIInputIntensityKey: 4.0]
        )
        guard let kernel = edgeMaskKernel else { return sharpened }
        let lo = masking * 0.5
        let hi = lo + 0.08
        guard let mask = kernel.apply(extent: extent, arguments: [edges, lo, hi]) else {
            return sharpened
        }
        return filtered(
            "CIBlendWithMask",
            image: sharpened,
            values: [
                kCIInputBackgroundImageKey: original,
                kCIInputMaskImageKey: mask,
            ]
        ).cropped(to: extent)
    }

    static let edgeMaskKernel = CoreImageKernelLibrary.kit.colorKernel(named: "edgeMask")

    /// Mixes the filtered image back over the unfiltered one so a preset can be
    /// dialled in instead of being all-or-nothing.
    /// The profile's distortion and CA as one table in pixels, from whichever
    /// source each aspect uses — the maker's data in the file or Lensfun —
    /// at the strengths, with the manual Distortion folded in (16a §5). Nil
    /// when neither aspect has a profile source.
    static func lensCorrectionTable(
        of recipe: PhotoEditRecipe,
        source: PhotoRenderSourceInfo,
        extent: CGRect
    ) -> (table: LensCorrectionTable, center: CGPoint)? {
        guard let choice = recipe.lensProfile, recipe.adjustments.lensCorrection >= 0.5 else { return nil }
        let halfDiagonal = (extent.width * extent.width + extent.height * extent.height).squareRoot() / 2
        var center = CGPoint(x: extent.midX, y: extent.midY)
        var green: ((Double) -> Double)?
        var red: ((Double) -> Double)?
        var blue: ((Double) -> Double)?

        if choice.distortionSource == .embedded || choice.chromaticAberrationSource == .embedded,
           let embedded = EmbeddedLensDataCache.shared.correction(for: source.url) {
            let frame = LensFrame(correction: embedded, extent: extent)
            center = frame.center
            if choice.distortionSource == .embedded, let curve = embedded.distortion {
                green = { curve.value(at: $0 / frame.unit) }
            }
            if choice.chromaticAberrationSource == .embedded {
                if let curve = embedded.red { red = { curve.value(at: $0 / frame.unit) } }
                if let curve = embedded.blue { blue = { curve.value(at: $0 / frame.unit) } }
            }
        }
        if let lens = profileLens(of: recipe, source: source) {
            let norm = lensNormalizationRadius(
                extent: extent,
                lensCropFactor: lens.cropFactor,
                cameraCropFactor: choice.cameraCropFactor,
                calibrationAspect: lens.calibrationAspect
            )
            let focal = exifFocalLength(source.properties) ?? lens.distortion.first?.focal ?? lens.tca.first?.focal ?? 0
            if choice.distortionSource == .lensfun, let term = lens.distortion(atFocal: focal) {
                green = { term.scale(at: $0 / norm) }
            }
            if choice.chromaticAberrationSource == .lensfun, let tca = lens.chromaticAberration(atFocal: focal) {
                red = { tca.scales(at: $0 / norm).red }
                blue = { tca.scales(at: $0 / norm).blue }
            }
        }
        guard green != nil || red != nil || blue != nil else { return nil }
        let table = LensCorrectionTable.make(
            green: green, red: red, blue: blue,
            distortionStrength: min(max(recipe.adjustments.lensDistortionScale, 0), 2),
            chromaticAberrationStrength: min(max(recipe.adjustments.lensChromaticAberrationScale, 0), 2),
            manual: manualDistortionCoefficient(recipe.adjustments.lensManualDistortion),
            halfDiagonal: halfDiagonal,
            maximumRadius: halfDiagonal * 1.1
        )
        return (table, center)
    }

    /// The Lensfun lens this render corrects with: the switch on, a Lensfun
    /// source for some aspect, a lens the table still has — RAW and JPEG
    /// alike (FS-03.16a §2).
    static func profileLens(of recipe: PhotoEditRecipe, source: PhotoRenderSourceInfo) -> LensfunLens? {
        guard let choice = recipe.lensProfile, recipe.adjustments.lensCorrection >= 0.5,
              [choice.distortionSource, choice.vignettingSource, choice.chromaticAberrationSource].contains(.lensfun),
              let lensID = choice.lensID
        else { return nil }
        return LensProfileLibrary.shared.lens(id: lensID)
    }

    /// The f-number the photo was taken at, from its EXIF.
    static func exifAperture(_ properties: [CFString: Any]) -> Double? {
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return (exif?[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue
    }

    /// Lensfun's pa vignetting at the photo's focal and aperture, raised to
    /// the Vignetting strength (gain^s, 16a §5).
    static func applyProfileVignetting(
        of recipe: PhotoEditRecipe,
        source: PhotoRenderSourceInfo,
        to image: CIImage
    ) -> CIImage {
        // A RAW takes its vignetting in the decoder's linear slot, before
        // its tone curve (`profileVignettingFilter`).
        guard !source.isRAW, let lens = profileLens(of: recipe, source: source),
              let choice = recipe.lensProfile, choice.vignettingSource == .lensfun
        else { return image }
        let focal = exifFocalLength(source.properties) ?? lens.vignetting.first?.focal ?? 0
        let aperture = exifAperture(source.properties) ?? lens.vignetting.first?.aperture ?? 8
        guard let term = lens.vignetting(atFocal: focal, aperture: aperture) else { return image }
        return LensCorrectionPass.applyVignetting(
            term,
            strength: recipe.adjustments.lensVignettingScale,
            lensCropFactor: lens.cropFactor,
            cameraCropFactor: choice.cameraCropFactor,
            calibrationAspect: lens.calibrationAspect,
            to: image
        )
    }

    /// The profile's vignetting as the filter a RAW decoder runs in linear
    /// light, before its tone curve (16a §5) — nil when there is none.
    static func profileVignettingFilter(of recipe: PhotoEditRecipe, source: PhotoRenderSourceInfo) -> CIFilter? {
        if let choice = recipe.lensProfile, choice.vignettingSource == .embedded,
           recipe.adjustments.lensCorrection >= 0.5, recipe.adjustments.lensVignettingScale > 0.0001,
           let embedded = EmbeddedLensDataCache.shared.correction(for: source.url), embedded.hasVignetting {
            let filter = LensVignetteCurveFilter()
            filter.correction = embedded
            filter.strength = recipe.adjustments.lensVignettingScale
            return filter
        }
        guard let lens = profileLens(of: recipe, source: source),
              let choice = recipe.lensProfile, choice.vignettingSource == .lensfun,
              recipe.adjustments.lensVignettingScale > 0.0001
        else { return nil }
        let focal = exifFocalLength(source.properties) ?? lens.vignetting.first?.focal ?? 0
        let aperture = exifAperture(source.properties) ?? lens.vignetting.first?.aperture ?? 8
        guard let term = lens.vignetting(atFocal: focal, aperture: aperture) else { return nil }
        let filter = LensVignetteFilter()
        filter.term = term
        filter.strength = recipe.adjustments.lensVignettingScale
        filter.lensCropFactor = lens.cropFactor
        filter.cameraCropFactor = choice.cameraCropFactor
        filter.calibrationAspect = lens.calibrationAspect
        return filter
    }

    /// The recipe's lens profile, if it has one and the source is not RAW
    /// (the RAW decoder corrects its own lenses), plus the manual Distortion,
    /// which applies to every source. First of the geometry passes, so
    /// Geometry, the crop and the masks all work on the corrected frame.
    public static func applyLensProfile(
        of recipe: PhotoEditRecipe,
        source: PhotoRenderSourceInfo,
        to image: CIImage
    ) -> CIImage {
        let manual = recipe.adjustments.lensManualDistortion
        // The one Lens Correction switch turns the profile off with every
        // other source (FS-03.16a §6); the manual slider is not a profile.
        if let table = lensCorrectionTable(of: recipe, source: source, extent: image.extent) {
            return LensCorrectionPass.apply(table: table.table, center: table.center, to: image)
        }
        guard abs(manual) > 0.0001 else { return image }
        return applyLensProfile(
            LensDistortionTerm(model: .poly3, focal: 0, k1: 0),
            lensCropFactor: 1,
            cameraCropFactor: 1,
            manualDistortion: manual,
            to: image
        )
    }

    /// The recipe's look: its imported LUT when it has one, else its film look.
    /// A LUT whose file is gone renders as no look at all — not as the film
    /// look underneath it, which the user replaced when they chose the LUT.
    public static func applyLook(of recipe: PhotoEditRecipe, to image: CIImage) -> CIImage {
        if let lutID = recipe.lutID {
            guard let table = ImportedLUTFiles.table(for: lutID) else { return image }
            return applyLUT(table, intensity: recipe.filterIntensity, to: image)
        }
        return applyFilter(recipe.filter, intensity: recipe.filterIntensity, to: image)
    }

    public static func applyFilter(
        _ filter: PhotoFilter,
        intensity: Double,
        to input: CIImage
    ) -> CIImage {
        guard filter != .original else { return input }
        let output = applyFilter(filter, to: input)
        let amount = min(1, max(0, intensity))
        guard amount < 0.999 else { return output }
        guard amount > 0.001 else { return input }
        return filtered(
            "CIMix",
            image: output,
            values: [
                kCIInputBackgroundImageKey: input,
                "inputAmount": amount,
            ]
        ).cropped(to: input.extent)
    }

    public static func applyFilter(_ filter: PhotoFilter, to input: CIImage) -> CIImage {
        // Every film simulation is a lookup table. The ten original presets below
        // keep their hand-built Core Image chains, so a recipe saved before the
        // film looks existed still renders byte-for-byte the way it did.
        if let look = FilmLookLibrary.look(for: filter) {
            return applyFilmLook(look, key: filter.rawValue, to: input)
        }
        switch filter {
        case .original:
            return input
        case .vivid:
            return filtered(
                "CIColorControls",
                image: filtered("CIVibrance", image: input, values: ["inputAmount": 0.35]),
                values: [kCIInputSaturationKey: 1.2, kCIInputContrastKey: 1.08]
            )
        case .vividWarm:
            let vivid = applyFilter(.vivid, to: input)
            return filtered(
                "CITemperatureAndTint",
                image: vivid,
                values: [
                    "inputNeutral": CIVector(x: 6_500, y: 0),
                    "inputTargetNeutral": CIVector(x: 7_800, y: 12),
                ]
            )
        case .vividCool:
            let vivid = applyFilter(.vivid, to: input)
            return filtered(
                "CITemperatureAndTint",
                image: vivid,
                values: [
                    "inputNeutral": CIVector(x: 6_500, y: 0),
                    "inputTargetNeutral": CIVector(x: 5_200, y: -8),
                ]
            )
        case .dramatic, .dramaticWarm, .dramaticCool:
            var image = filtered(
                "CIColorControls",
                image: input,
                values: [kCIInputSaturationKey: 0.92, kCIInputContrastKey: 1.24]
            )
            image = filtered(
                "CIUnsharpMask",
                image: image,
                values: [kCIInputRadiusKey: 3, kCIInputIntensityKey: 0.35]
            )
            if filter == .dramaticWarm {
                image = filtered(
                    "CITemperatureAndTint",
                    image: image,
                    values: [
                        "inputNeutral": CIVector(x: 6_500, y: 0),
                        "inputTargetNeutral": CIVector(x: 7_600, y: 8),
                    ]
                )
            } else if filter == .dramaticCool {
                image = filtered(
                    "CITemperatureAndTint",
                    image: image,
                    values: [
                        "inputNeutral": CIVector(x: 6_500, y: 0),
                        "inputTargetNeutral": CIVector(x: 5_300, y: -8),
                    ]
                )
            }
            return image
        case .mono:
            return filtered("CIPhotoEffectMono", image: input)
        case .silvertone:
            return filtered("CIPhotoEffectTonal", image: input)
        case .noir:
            return filtered("CIPhotoEffectNoir", image: input)
        default:
            // Unreachable: everything else has a `FilmLook` and returned above.
            return input
        }
    }

    public static func filtered(
        _ name: String,
        image: CIImage,
        values: [String: Any] = [:]
    ) -> CIImage {
        guard let filter = CIFilter(name: name) else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        for (key, value) in values {
            filter.setValue(value, forKey: key)
        }
        return filter.outputImage ?? image
    }

    // MARK: Crop

    public static func applyCrop(_ crop: PhotoCropRecipe, to input: CIImage) -> CIImage {
        var image = input
        if crop.quarterTurns % 4 != 0 {
            image = image.oriented(
                forExifOrientation: crop.quarterTurns % 4 == 1
                    ? Int32(CGImagePropertyOrientation.right.rawValue)
                    : crop.quarterTurns % 4 == 2
                        ? Int32(CGImagePropertyOrientation.down.rawValue)
                        : Int32(CGImagePropertyOrientation.left.rawValue)
            )
        }
        if crop.flippedHorizontally {
            image = image.transformed(by:
                CGAffineTransform(
                    translationX: image.extent.maxX + image.extent.minX,
                    y: 0
                ).scaledBy(x: -1, y: 1)
            )
        }
        if abs(crop.straightenDegrees) > 0.001 {
            let radians = crop.straightenDegrees * .pi / 180
            let center = CGPoint(x: image.extent.midX, y: image.extent.midY)
            image = image.transformed(by:
                CGAffineTransform(translationX: center.x, y: center.y)
                    .rotated(by: radians)
                    .translatedBy(x: -center.x, y: -center.y)
            )
        }
        let normalized = crop.rect.cgRect
        let extent = image.extent
        let cropRect = CGRect(
            x: extent.minX + extent.width * normalized.minX,
            y: extent.minY + extent.height * (1 - normalized.maxY),
            width: extent.width * normalized.width,
            height: extent.height * normalized.height
        ).intersection(extent)
        if !cropRect.isNull, cropRect.width > 0, cropRect.height > 0 {
            image = image.cropped(to: cropRect)
        }
        return image
    }

    // MARK: Masks

    private func renderMask(
        _ mask: PhotoMask,
        over image: CIImage,
        rawSkyMatte: CIImage?,
        disparity: CIImage? = nil,
        cacheIdentity: String
    ) throws -> CIImage? {
        let extent = image.extent.integral
        var accumulated = blackMask(extent: extent)
        for component in mask.components {
            guard var incoming = try componentMask(
                component,
                image: image,
                rawSkyMatte: rawSkyMatte,
                disparity: disparity,
                cacheIdentity: cacheIdentity
            ) else { continue }
            incoming = incoming.cropped(to: extent)
            if component.isInverted, let kernel = Self.invertMaskKernel {
                incoming = kernel.apply(extent: extent, arguments: [incoming]) ?? incoming
            }
            if component.operation == .intersect {
                // Opacity softens the intersection itself, inside the kernel:
                // pre-scaling the area would cut the mask down instead.
                accumulated = Self.intersectMaskKernel?.apply(
                    extent: extent,
                    arguments: [accumulated, incoming, Float(min(1, max(0, component.opacity)))]
                ) ?? accumulated
                continue
            }
            if component.opacity < 0.999 {
                incoming = incoming.applyingFilter(
                    "CIColorMatrix",
                    parameters: [
                        "inputRVector": CIVector(
                            x: component.opacity,
                            y: 0,
                            z: 0,
                            w: 0
                        ),
                        "inputGVector": CIVector(
                            x: 0,
                            y: component.opacity,
                            z: 0,
                            w: 0
                        ),
                        "inputBVector": CIVector(
                            x: 0,
                            y: 0,
                            z: component.opacity,
                            w: 0
                        ),
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                    ]
                )
            }
            accumulated = combineMask(
                accumulated,
                with: incoming,
                operation: component.operation,
                extent: extent
            )
        }
        if mask.isInverted, let kernel = Self.invertMaskKernel {
            accumulated = kernel.apply(extent: extent, arguments: [accumulated]) ?? accumulated
        }
        return accumulated.cropped(to: extent)
    }

    /// The Depth Range band over a disparity map already normalized to 0…1
    /// (1 = nearest). Internal so the band maths can be tested on a synthetic
    /// map — no simulator photo carries depth.
    static func depthRangeMask(
        _ component: PhotoMaskComponent,
        disparity: CIImage,
        extent: CGRect
    ) -> CIImage? {
        luminanceMaskKernel?.apply(
            extent: extent,
            arguments: [
                disparity,
                component.depthMinimum,
                component.depthMaximum,
                max(0.005, component.feather * 0.25),
            ]
        )
    }

    private func componentMask(
        _ component: PhotoMaskComponent,
        image: CIImage,
        rawSkyMatte: CIImage?,
        disparity: CIImage?,
        cacheIdentity: String
    ) throws -> CIImage? {
        switch component.kind {
        case .depthRange:
            // The same band test Luminance Range runs, on the normalized depth
            // map instead of the picture — nearness is just another channel.
            guard let disparity else { return nil }
            return Self.depthRangeMask(component, disparity: disparity, extent: image.extent)
        case .people:
            let part = component.personPart ?? .entire
            let person = component.personIndex ?? 0
            return try cachedAutomaticMask(
                key: "\(cacheIdentity)|people|\(person)|\(part.rawValue)",
                componentID: component.id,
                image: image
            ) {
                try peopleMask(person: person, part: part, image: image)
            }
        case .faceSkin, .eyes, .lips:
            let kind = component.kind
            guard let hard = try cachedAutomaticMask(
                key: "\(cacheIdentity)|face|\(kind.rawValue)",
                componentID: component.id,
                image: image,
                build: { try faceMask(kind, image: image) }
            ) else { return nil }
            // Feather relative to the frame, like the gradients: a face part is
            // small, so the range tops out at a few percent of the short edge.
            let radius = component.feather * 0.015 * min(image.extent.width, image.extent.height)
            return Self.blurred(hard, radius: radius)
        case .brush:
            return brushMask(component.brushStrokes, extent: image.extent)
        case .linearGradient:
            return linearGradientMask(component, extent: image.extent)
        case .radialGradient:
            return radialGradientMask(component, extent: image.extent)
        case .subject:
            return try cachedAutomaticMask(
                key: "\(cacheIdentity)|subject|\(component.id)",
                componentID: component.id,
                image: image
            ) {
                try subjectMask(.subject, at: component.subjectPoint, image: image)
            }
        case .object:
            guard let point = component.objectPoint else { return nil }
            return try cachedAutomaticMask(
                key: "\(cacheIdentity)|object|\(component.id)|\(point.x)|\(point.y)",
                componentID: component.id,
                image: image
            ) {
                try subjectMask(.object, at: point, image: image)
            }
        case .sky:
            if let rawSkyMatte {
                return rawSkyMatte
                    .transformed(by:
                        CGAffineTransform(
                            scaleX: image.extent.width / rawSkyMatte.extent.width,
                            y: image.extent.height / rawSkyMatte.extent.height
                        )
                    )
                    .cropped(to: image.extent)
            }
            return try cachedAutomaticMask(
                key: "\(cacheIdentity)|sky|\(component.id)",
                componentID: component.id,
                image: image
            ) {
                try coreMLSkyMask(image: image)
            }
        case .luminanceRange:
            guard let kernel = Self.luminanceMaskKernel else { return nil }
            return kernel.apply(
                extent: image.extent,
                arguments: [
                    image,
                    component.luminanceMinimum,
                    component.luminanceMaximum,
                    max(0.005, component.feather * 0.25),
                ]
            )
        case .colorRange:
            guard let kernel = Self.colorMaskKernel else { return nil }
            return kernel.apply(
                extent: image.extent,
                arguments: [
                    image,
                    CIVector(
                        x: component.sampledRed,
                        y: component.sampledGreen,
                        z: component.sampledBlue
                    ),
                    component.colorTolerance,
                    max(0.005, component.feather * 0.25),
                ]
            )
        }
    }

    private func blackMask(extent: CGRect) -> CIImage {
        CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1))
            .cropped(to: extent)
    }

    private func maskCacheIdentity(
        source: PhotoRenderSourceInfo,
        recipe: PhotoEditRecipe
    ) -> String {
        let crop = recipe.crop
        return [
            source.persistentIdentity.map { Self.persistentMattePrefix + $0 } ?? source.url.path,
            "\(crop.rect.x),\(crop.rect.y),\(crop.rect.width),\(crop.rect.height)",
            "\(crop.quarterTurns),\(crop.straightenDegrees),\(crop.flippedHorizontally)",
        ].joined(separator: "|")
    }

    private func cachedAutomaticMask(
        key: String,
        componentID: UUID,
        image: CIImage,
        build: () throws -> CIImage?
    ) throws -> CIImage? {
        let extent = image.extent.integral
        let sizedKey = "\(key)|\(Int(extent.width))x\(Int(extent.height))"
        /// Vision failing, or finding nothing, is an empty matte — never a failed
        /// render.
        func attempt() -> CIImage? {
            do { return try build() } catch { return nil }
        }
        func markEmpty() -> CIImage? {
            emptyAutomaticComponents.insert(componentID)
            foundAutomaticComponents.remove(componentID)
            return nil
        }
        func markFound(_ mask: CIImage) -> CIImage {
            emptyAutomaticComponents.remove(componentID)
            foundAutomaticComponents.insert(componentID)
            return mask
        }
        if emptyAutomaticMaskKeys.contains(sizedKey) { return markEmpty() }
        guard max(extent.width, extent.height) <= 3_000 else {
            guard let mask = attempt() else { return markEmpty() }
            return markFound(mask)
        }
        if automaticMaskCache[sizedKey] == nil, key.hasPrefix(Self.persistentMattePrefix),
           let saved = matteStore?.read(key) {
            // Reopened: the matte from last time, scaled to this render.
            let stored = CIImage(cgImage: saved)
            automaticMaskCache[sizedKey] = stored.transformed(by: CGAffineTransform(
                scaleX: extent.width / stored.extent.width,
                y: extent.height / stored.extent.height
            ))
            automaticMaskCacheOrder.append(sizedKey)
            while automaticMaskCacheOrder.count > Self.automaticMaskCacheCapacity {
                automaticMaskCache.removeValue(forKey: automaticMaskCacheOrder.removeFirst())
            }
        }
        if let cached = automaticMaskCache[sizedKey] {
            return markFound(cached
                .transformed(
                    by: CGAffineTransform(
                        translationX: extent.minX - cached.extent.minX,
                        y: extent.minY - cached.extent.minY
                    )
                )
                .cropped(to: extent))
        }
        guard let mask = attempt(),
              let cgImage = context.createCGImage(
                  mask,
                  from: extent,
                  format: .L8,
                  colorSpace: CGColorSpaceCreateDeviceGray()
              )
        else {
            if emptyAutomaticMaskKeys.count > 64 { emptyAutomaticMaskKeys.removeAll() }
            emptyAutomaticMaskKeys.insert(sizedKey)
            return markEmpty()
        }
        let detached = CIImage(cgImage: cgImage)
        if key.hasPrefix(Self.persistentMattePrefix) { matteStore?.write(cgImage, for: key) }
        automaticMaskCache[sizedKey] = detached
        automaticMaskCacheOrder.append(sizedKey)
        while automaticMaskCacheOrder.count > Self.automaticMaskCacheCapacity {
            let evicted = automaticMaskCacheOrder.removeFirst()
            automaticMaskCache.removeValue(forKey: evicted)
        }
        return markFound(detached
            .transformed(
                by: CGAffineTransform(
                    translationX: extent.minX,
                    y: extent.minY
                )
            )
            .cropped(to: extent))
    }

    /// Where mattes worked out once are kept across launches; nil keeps them
    /// in memory only.
    private var matteStore: GeneratedMatteStore?

    public func setMatteStore(_ store: GeneratedMatteStore?) {
        matteStore = store
    }

    /// Keys that begin with this name a photo by `persistentIdentity`, so
    /// their mattes may be saved.
    static let persistentMattePrefix = "persist:"

    // MARK: Lens Blur depth (FS-03.15e §3)

    private var depthEstimator: (any DepthEstimating)?
    /// Estimated depth by photo, for this session; the matte store keeps it
    /// across launches.
    private var estimatedDepthCache: [String: CIImage] = [:]
    private var failedDepthEstimates: Set<String> = []
    /// How many times the model ran — what AC-56 counts.
    public private(set) var depthEstimations = 0

    public func setDepthEstimator(_ estimator: (any DepthEstimating)?) {
        depthEstimator = estimator
    }

    /// The side the model sees. Depth Anything V2 is trained at 518; a bigger
    /// picture costs time and adds nothing a quarter-resolution map had.
    static let depthEstimationEdge: CGFloat = 518

    private func depthKey(for source: PhotoRenderSourceInfo) -> String {
        (source.persistentIdentity.map { Self.persistentMattePrefix + $0 } ?? source.url.path) + "|estimatedDepth"
    }

    /// Where this photo's Lens Blur depth comes from, without working
    /// anything out.
    public func lensBlurDepth(for source: PhotoRenderSourceInfo) -> LensBlurDepth {
        if normalizedDisparity(at: source.url) != nil { return .captured }
        let key = depthKey(for: source)
        if failedDepthEstimates.contains(key) { return .failed }
        if estimatedDepthCache[key] != nil { return .estimated }
        if key.hasPrefix(Self.persistentMattePrefix), matteStore?.read(key) != nil { return .estimated }
        return .none
    }

    /// Works the depth out now if the photo needs it — when the Lens Blur
    /// group opens, so the first drag does not wait on the model.
    public func prepareLensBlurDepth(for source: PhotoRenderSourceInfo) throws -> LensBlurDepth {
        if normalizedDisparity(at: source.url) != nil { return .captured }
        guard depthEstimator != nil else { return .none }
        let options: [CIImageOption: Any] = [.applyOrientationProperty: true]
        guard let image = CIImage(contentsOf: source.url, options: options) else { return .failed }
        _ = lensBlurDepthMap(source: source, base: scaleDown(image, maximumDimension: Self.depthEstimationEdge))
        return lensBlurDepth(for: source)
    }

    /// The Lens Blur depth map cropped the way the recipe crops the photo —
    /// the frame the editor shows. Geometry is not replayed, as for the
    /// Depth Range mask.
    private func displayedLensBlurDepth(source: PhotoRenderSourceInfo, crop: PhotoCropRecipe) -> CIImage? {
        guard let map = normalizedDisparity(at: source.url) ?? estimatedDepthCache[depthKey(for: source)]
                ?? storedEstimatedDepth(for: source)
        else { return nil }
        // Up to the photo's own proportions first: a map is stored at its
        // own size, and a crop is a share of the photo.
        let photo = CGRect(x: 0, y: 0, width: max(source.pixelWidth, 1), height: max(source.pixelHeight, 1))
        let cropped = Self.applyCrop(crop, to: LensBlurRenderer.stretched(map, onto: photo))
        return cropped.extent.width > 0 && cropped.extent.height > 0 ? cropped : nil
    }

    /// The normalised depth under `point` (x right, y down, 0…1 of the frame
    /// the editor shows), for tap-to-focus — nil when there is no depth yet.
    public func lensBlurDepthValue(
        at point: NormalizedPoint,
        source: PhotoRenderSourceInfo,
        crop: PhotoCropRecipe
    ) -> Double? {
        guard let map = displayedLensBlurDepth(source: source, crop: crop) else { return nil }
        let extent = map.extent
        let x = extent.minX + CGFloat(min(max(point.x, 0), 1)) * (extent.width - 1)
        let y = extent.minY + CGFloat(1 - min(max(point.y, 0), 1)) * (extent.height - 1)
        var pixel = [Float](repeating: 0, count: 4)
        context.render(
            map, toBitmap: &pixel, rowBytes: 16,
            bounds: CGRect(x: floor(x), y: floor(y), width: 1, height: 1),
            format: .RGBAf, colorSpace: nil
        )
        return Double(pixel[0])
    }

    private func storedEstimatedDepth(for source: PhotoRenderSourceInfo) -> CIImage? {
        let key = depthKey(for: source)
        guard key.hasPrefix(Self.persistentMattePrefix), let saved = matteStore?.read(key) else { return nil }
        let image = CIImage(cgImage: saved, options: [.colorSpace: NSNull()])
        estimatedDepthCache[key] = image
        return image
    }

    /// Visualize Depth (FS-03.15e §1): the depth map in false colour, far
    /// blue to near yellow, with the sharp band lit — a view, never saved.
    /// Cropped like the photo, at `maximumDimension`.
    public func lensBlurDepthPicture(
        source: PhotoRenderSourceInfo,
        recipe editRecipe: PhotoEditRecipe,
        maximumDimension: CGFloat
    ) -> CGImage? {
        let recipe = editRecipe.lensBlur
        guard let map = displayedLensBlurDepth(source: source, crop: editRecipe.crop),
              let slice = LensBlurRenderer.sliceKernel
        else { return nil }
        let aspect = map.extent.width / map.extent.height
        let size = aspect >= 1
            ? CGSize(width: maximumDimension, height: (maximumDimension / aspect).rounded())
            : CGSize(width: (maximumDimension * aspect).rounded(), height: maximumDimension)
        let frame = CGRect(origin: .zero, size: size)
        let depth = LensBlurRenderer.stretched(map, onto: frame)
        let colored = depth.applyingFilter("CIFalseColor", parameters: [
            "inputColor0": CIColor(red: 0.1, green: 0.15, blue: 0.45),
            "inputColor1": CIColor(red: 1, green: 0.85, blue: 0.3),
        ]).cropped(to: frame)
        let low = min(recipe.focusFar, recipe.focusNear), high = max(recipe.focusFar, recipe.focusNear)
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: frame)
        guard let band = slice.apply(
            extent: frame,
            arguments: [white, depth, CIVector(x: low, y: high >= 1 ? 1.0001 : high)]
        ) else { return nil }
        let lit = band.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.45),
            "inputRVector": CIVector(x: 0.45, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0.45, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.45, w: 0),
        ]).composited(over: colored)
        return context.createCGImage(lit, from: frame)
    }

    /// The depth Lens Blur uses: the capture's own map, else one the model
    /// worked out — once per photo, saved to the matte store and read back
    /// on the next open. A failure is remembered and answers nil, which
    /// leaves the photo as shot (AC-59), never an alert.
    func lensBlurDepthMap(source: PhotoRenderSourceInfo, base: CIImage) -> CIImage? {
        if let captured = normalizedDisparity(at: source.url) { return captured }
        let key = depthKey(for: source)
        if let cached = estimatedDepthCache[key] { return cached }
        let persists = key.hasPrefix(Self.persistentMattePrefix)
        if persists, let saved = matteStore?.read(key) {
            let image = CIImage(cgImage: saved, options: [.colorSpace: NSNull()])
            estimatedDepthCache[key] = image
            return image
        }
        guard let depthEstimator, !failedDepthEstimates.contains(key) else { return nil }
        let small = scaleDown(base, maximumDimension: Self.depthEstimationEdge)
        guard let picture = context.createCGImage(small, from: small.extent.integral),
              let estimated = try? depthEstimator.depth(of: picture)
        else {
            failedDepthEstimates.insert(key)
            return nil
        }
        depthEstimations += 1
        if persists { matteStore?.write(estimated, for: key) }
        let image = CIImage(cgImage: estimated, options: [.colorSpace: NSNull()])
        estimatedDepthCache[key] = image
        return image
    }

    /// The automatic-matte cache with `build` standing in for Vision — what
    /// the tests use to count how often Vision would run.
    func automaticMatte(key: String, image: CIImage, build: () throws -> CIImage?) throws -> CIImage? {
        try cachedAutomaticMask(key: key, componentID: UUID(), image: image, build: build)
    }

    /// The matte of `mask` over `image`, for tests: no sky matte, no depth.
    func maskMatte(_ mask: PhotoMask, over image: CIImage) throws -> CIImage? {
        try renderMask(mask, over: image, rawSkyMatte: nil, cacheIdentity: "test-\(mask.id)")
    }

    private func combineMask(
        _ current: CIImage,
        with incoming: CIImage,
        operation: MaskBlendOperation,
        extent: CGRect
    ) -> CIImage {
        switch operation {
        case .add:
            return Self.addMaskKernel?.apply(extent: extent, arguments: [current, incoming]) ?? current
        case .subtract:
            return Self.subtractMaskKernel?.apply(extent: extent, arguments: [current, incoming]) ?? current
        case .intersect:
            return Self.intersectMaskKernel?.apply(extent: extent, arguments: [current, incoming, Float(1)]) ?? current
        }
    }

    private func brushMask(_ strokes: [BrushStroke], extent: CGRect) -> CIImage {
        guard !strokes.isEmpty,
              let context = CGContext(
                  data: nil,
                  width: max(1, Int(extent.width.rounded(.up))),
                  height: max(1, Int(extent.height.rounded(.up))),
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceGray(),
                  bitmapInfo: CGImageAlphaInfo.none.rawValue
              )
        else { return blackMask(extent: extent) }

        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(origin: .zero, size: extent.size))
        let shortEdge = min(extent.width, extent.height)

        // Each stroke carries its own soft edge — see `BrushStrokeRasterizer` for
        // why the single Gaussian this replaces made zoom-painted detail disappear.
        BrushStrokeRasterizer.draw(strokes, in: context, shortEdge: shortEdge) { point in
            let mapped = Self.imagePoint(point, extent: extent)
            return CGPoint(x: mapped.x - extent.minX, y: mapped.y - extent.minY)
        }
        guard let cgImage = context.makeImage() else { return blackMask(extent: extent) }
        return CIImage(cgImage: cgImage)
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
    }

    private func linearGradientMask(
        _ component: PhotoMaskComponent,
        extent: CGRect
    ) -> CIImage? {
        let start = Self.imagePoint(component.startPoint, extent: extent)
        let end = Self.imagePoint(component.endPoint, extent: extent)
        return CIFilter(
            name: "CILinearGradient",
            parameters: [
                "inputPoint0": CIVector(cgPoint: start),
                "inputPoint1": CIVector(cgPoint: end),
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black,
            ]
        )?.outputImage?.cropped(to: extent)
    }

    private func radialGradientMask(
        _ component: PhotoMaskComponent,
        extent: CGRect
    ) -> CIImage? {
        let center = Self.imagePoint(component.center, extent: extent)
        let radiusX = max(1, component.radiusX * extent.width)
        let radiusY = max(1, component.radiusY * extent.height)
        let inner = max(0, 1 - component.feather)
        return CIFilter(
            name: "CIRadialGradient",
            parameters: [
                kCIInputCenterKey: CIVector(x: 0, y: 0),
                "inputRadius0": inner,
                "inputRadius1": 1,
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black,
            ]
        )?.outputImage?
            .transformed(by: CGAffineTransform(scaleX: radiusX, y: radiusY))
            .transformed(
                by: CGAffineTransform(
                    translationX: center.x,
                    y: center.y
                )
            )
            .cropped(to: extent)
    }

    private func subjectMask(_ kind: PhotoMaskComponentKind, at point: NormalizedPoint, image: CIImage) throws -> CIImage? {
        let normalizedImage = image.transformed(by:
            CGAffineTransform(
                translationX: -image.extent.minX,
                y: -image.extent.minY
            )
        )
        let request = VNGenerateForegroundInstanceMaskRequest()
        Self.preferCPUOnSimulator(request)
        let handler = VNImageRequestHandler(ciImage: normalizedImage)
        try handler.perform([request])
        guard let observation = request.results?.first else { return nil }
        guard let selected = Self.foregroundInstances(
            for: kind,
            instanceAtPoint: instanceIndex(at: point, in: observation.instanceMask),
            all: observation.allInstances
        ) else { return nil }
        let pixelBuffer = try observation.generateScaledMaskForImage(
            forInstances: selected,
            from: handler
        )
        return CIImage(cvPixelBuffer: pixelBuffer)
            .transformed(by:
                CGAffineTransform(
                    translationX: image.extent.minX,
                    y: image.extent.minY
                )
            )
            .cropped(to: image.extent)
    }

    /// Where the semantic mattes of the photo being masked are read from.
    private var semanticMatteSource: (url: URL, crop: PhotoCropRecipe)?

    /// A People area over `image`: everyone (person 0) or Person n, largest
    /// first; whole, or one part. Face parts are the landmark masks cut to the
    /// person; hair, skin, teeth and glasses are the capture's semantic mattes
    /// cut to the person; Body Skin is skin less Face Skin. Nil when there is
    /// no such person, or the file has no such matte.
    private func peopleMask(person: Int, part: PhotoPersonPart, image: CIImage) throws -> CIImage? {
        let extent = image.extent
        let normalizedImage = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let request = VNGeneratePersonInstanceMaskRequest()
        Self.preferCPUOnSimulator(request)
        let handler = VNImageRequestHandler(ciImage: normalizedImage)
        try handler.perform([request])
        guard let observation = request.results?.first else { return nil }
        let order = Self.peopleByArea(Self.instanceAreas(observation.instanceMask))
        let selected: IndexSet
        if person == 0 {
            selected = observation.allInstances
        } else {
            guard order.indices.contains(person - 1) else { return nil }
            selected = IndexSet(integer: order[person - 1])
        }
        guard !selected.isEmpty else { return nil }
        let buffer = try observation.generateScaledMaskForImage(forInstances: selected, from: handler)
        let personMatte = CIImage(cvPixelBuffer: buffer)
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
        switch part {
        case .entire:
            return personMatte
        case .faceSkin, .eyes, .lips:
            let kind: PhotoMaskComponentKind = part == .faceSkin ? .faceSkin : part == .eyes ? .eyes : .lips
            guard let face = try faceMask(kind, image: image) else { return nil }
            return Self.multiplied(face, personMatte, extent: extent)
        case .hair, .teeth, .glasses:
            guard let matte = semanticMatte(part, extent: extent) else { return nil }
            return Self.multiplied(matte, personMatte, extent: extent)
        case .bodySkin:
            guard let skin = semanticMatte(.bodySkin, extent: extent) else { return nil }
            let body = Self.multiplied(skin, personMatte, extent: extent)
            guard let face = try faceMask(.faceSkin, image: image), let subtract = Self.subtractMaskKernel else { return body }
            return subtract.apply(extent: extent, arguments: [body, face]) ?? body
        }
    }

    private static func multiplied(_ a: CIImage, _ b: CIImage, extent: CGRect) -> CIImage {
        a.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: b]).cropped(to: extent)
    }

    /// The semantic matte for `part` from the photo being masked, cropped and
    /// scaled onto `extent` the way the depth map is.
    private func semanticMatte(_ part: PhotoPersonPart, extent: CGRect) -> CIImage? {
        guard let (url, crop) = semanticMatteSource,
              let option = Self.semanticMatteOption(part),
              let matte = CIImage(contentsOf: url, options: [option: true, .applyOrientationProperty: true])
        else { return nil }
        let cropped = Self.applyCrop(crop, to: matte)
        guard cropped.extent.width > 0, cropped.extent.height > 0 else { return nil }
        let placed = CGAffineTransform(translationX: -cropped.extent.minX, y: -cropped.extent.minY)
            .concatenating(CGAffineTransform(scaleX: extent.width / cropped.extent.width, y: extent.height / cropped.extent.height))
            .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY))
        return cropped.transformed(by: placed).clampedToExtent().cropped(to: extent)
    }

    private static func semanticMatteOption(_ part: PhotoPersonPart) -> CIImageOption? {
        switch part {
        case .hair: .auxiliarySemanticSegmentationHairMatte
        case .bodySkin: .auxiliarySemanticSegmentationSkinMatte
        case .teeth: .auxiliarySemanticSegmentationTeethMatte
        case .glasses: .auxiliarySemanticSegmentationGlassesMatte
        default: nil
        }
    }

    /// Which semantic-matte parts the file at `url` can make — the People
    /// rows that are live. Reads the auxiliary data headers only.
    public static func availableSemanticParts(at url: URL) -> Set<PhotoPersonPart> {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [] }
        let types: [(PhotoPersonPart, CFString)] = [
            (.hair, kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte),
            (.bodySkin, kCGImageAuxiliaryDataTypeSemanticSegmentationSkinMatte),
            (.teeth, kCGImageAuxiliaryDataTypeSemanticSegmentationTeethMatte),
            (.glasses, kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte),
        ]
        return Set(types.compactMap { part, type in
            CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, type) != nil ? part : nil
        })
    }

    /// Instance ids, largest first, at most four — Person 1…4 (FS-03.15d §3).
    static func peopleByArea(_ areas: [Int: Int]) -> [Int] {
        Array(areas.filter { $0.key > 0 && $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map(\.key)
            .prefix(4))
    }

    /// Pixel count per instance id in Vision's instance mask.
    static func instanceAreas(_ buffer: CVPixelBuffer) -> [Int: Int] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8
        else { return [:] }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var areas: [Int: Int] = [:]
        for y in 0..<height {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width { areas[Int(row[x]), default: 0] += 1 }
        }
        return areas
    }

    /// How many people Vision separates in `image`, at most four — the
    /// People list's Person rows. Zero when Vision finds none or cannot run.
    public static func personCount(in image: CGImage) -> Int {
        let request = VNGeneratePersonInstanceMaskRequest()
        preferCPUOnSimulator(request)
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let observation = request.results?.first else { return 0 }
        return peopleByArea(instanceAreas(observation.instanceMask)).count
    }

    /// A face-part mask over every face Vision finds in `image`.
    private func faceMask(_ kind: PhotoMaskComponentKind, image: CIImage) throws -> CIImage? {
        let normalizedImage = image.transformed(by:
            CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)
        )
        let faces = try Self.faceLandmarks(in: normalizedImage)
        guard !faces.isEmpty,
              let cgImage = FaceLandmarkMaskBuilder.mask(kind, faces: faces, size: image.extent.size)
        else { return nil }
        return CIImage(cgImage: cgImage)
            .transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY))
            .cropped(to: image.extent)
    }

    /// Vision's face landmarks as normalized, bottom-left-origin polygons.
    static func faceLandmarks(in image: CIImage) throws -> [FaceLandmarks] {
        let request = VNDetectFaceLandmarksRequest()
        Self.preferCPUOnSimulator(request)
        let handler = VNImageRequestHandler(ciImage: image)
        try handler.perform([request])
        return (request.results ?? []).compactMap { face in
            guard let landmarks = face.landmarks else { return nil }
            // Landmark points are normalised to the face's bounding box, the
            // box to the image: composed here into image-normalised points.
            // (On the simulator's CPU path Vision's landmarks come back
            // clustered mid-face whichever way they are read; on a Mac and on
            // device they land on the eyes and lips — checked 2026-09-23.)
            let box = face.boundingBox
            func points(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
                (region?.normalizedPoints ?? []).map {
                    CGPoint(x: box.minX + $0.x * box.width, y: box.minY + $0.y * box.height)
                }
            }
            return FaceLandmarks(
                boundingBox: face.boundingBox,
                leftEye: points(landmarks.leftEye),
                rightEye: points(landmarks.rightEye),
                leftEyebrow: points(landmarks.leftEyebrow),
                rightEyebrow: points(landmarks.rightEyebrow),
                outerLips: points(landmarks.outerLips),
                faceContour: points(landmarks.faceContour)
            )
        }
    }

    /// How many faces a picture has — the gate that greys out the three face
    /// masks before they are made, rather than after they come back empty.
    /// Rectangles only, on the small preview: a fraction of the landmark pass.
    /// Nil when Vision could not run: that is "don't know", and must not be
    /// told to the user as "no face found".
    public static func faceCount(in image: CGImage) -> Int? {
        let request = VNDetectFaceRectanglesRequest()
        preferCPUOnSimulator(request)
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        return request.results?.count ?? 0
    }

    /// The simulator has no Neural Engine, and Vision's default device there
    /// fails with "Could not create inference context" — which read as no
    /// subject and no face. On device the default stays; on the simulator the
    /// request is pinned to the CPU so the feature can actually be tried.
    static func preferCPUOnSimulator(_ request: VNRequest) {
        #if targetEnvironment(simulator)
        // Only where the request lists the CPU for that stage: subject
        // segmentation does not, and pinning it anyway turned "no inference
        // context" into "unsupported compute device".
        guard let stages = try? request.supportedComputeStageDevices else { return }
        for (stage, devices) in stages {
            guard let cpu = devices.first(where: {
                if case .cpu = $0 { return true }
                return false
            }) else { continue }
            request.setComputeDevice(cpu, for: stage)
        }
        #endif
    }

    /// Which of Vision's foreground instances an area takes (FS-03.15d §3):
    /// Subject is always every one of them, no tap needed; Object is the one
    /// under the tap, and background under the tap is nothing. Nil is nothing
    /// to select.
    static func foregroundInstances(
        for kind: PhotoMaskComponentKind,
        instanceAtPoint: Int,
        all: IndexSet
    ) -> IndexSet? {
        guard !all.isEmpty else { return nil }
        switch kind {
        case .object:
            return instanceAtPoint > 0 && all.contains(instanceAtPoint) ? IndexSet(integer: instanceAtPoint) : nil
        default:
            return all
        }
    }

    private func instanceIndex(at point: NormalizedPoint, in buffer: CVPixelBuffer) -> Int {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let x = min(width - 1, max(0, Int(point.x * Double(width))))
        let y = min(height - 1, max(0, Int(point.y * Double(height))))
        let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer))
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_OneComponent8:
            return Int(row.assumingMemoryBound(to: UInt8.self)[x])
        case kCVPixelFormatType_OneComponent16Half:
            let bits = row.assumingMemoryBound(to: UInt16.self)[x]
            return Int(Float(Float16(bitPattern: bits)).rounded())
        case kCVPixelFormatType_OneComponent32Float:
            return Int(row.assumingMemoryBound(to: Float.self)[x].rounded())
        default:
            return 0
        }
    }

    private func coreMLSkyMask(image: CIImage) throws -> CIImage? {
        let model = try loadSkyModel()
        let modelSize = CGSize(width: 448, height: 448)
        let extent = image.extent
        let scale = min(modelSize.width / extent.width, modelSize.height / extent.height)
        let fittedSize = CGSize(width: extent.width * scale, height: extent.height * scale)
        let fittedOrigin = CGPoint(
            x: (modelSize.width - fittedSize.width) / 2,
            y: (modelSize.height - fittedSize.height) / 2
        )
        let normalized = image
            .transformed(by:
                CGAffineTransform(
                    translationX: -extent.minX,
                    y: -extent.minY
                )
            )
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by:
                CGAffineTransform(
                    translationX: fittedOrigin.x,
                    y: fittedOrigin.y
                )
            )
        let canvas = normalized.composited(
            over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: modelSize))
        )

        var pixelBuffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        guard CVPixelBufferCreate(
            kCFAllocatorDefault,
            448,
            448,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &pixelBuffer
        ) == kCVReturnSuccess, let pixelBuffer else {
            throw PhotoEditingError.cannotRender
        }
        context.render(
            canvas,
            to: pixelBuffer,
            bounds: CGRect(origin: .zero, size: modelSize),
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
        )
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            "image": MLFeatureValue(pixelBuffer: pixelBuffer)
        ])
        let prediction = try model.prediction(from: provider)
        guard let array = prediction.featureValue(for: "semanticPredictions")?.multiArrayValue
        else { return nil }
        let skyIndices = skyClassIndices(for: model)
        guard !skyIndices.isEmpty else { return nil }

        var pixels = [UInt8](repeating: 0, count: 448 * 448)
        if array.dataType == .int32, array.shape.count == 2 {
            let values = array.dataPointer.bindMemory(
                to: Int32.self,
                capacity: array.count
            )
            let rowStride = array.strides[0].intValue
            let columnStride = array.strides[1].intValue
            for y in 0..<448 {
                for x in 0..<448 {
                    let value = Int(values[y * rowStride + x * columnStride])
                    pixels[y * 448 + x] = skyIndices.contains(value) ? 255 : 0
                }
            }
        } else {
            for y in 0..<448 {
                for x in 0..<448 {
                    let value = array[[NSNumber(value: y), NSNumber(value: x)]].intValue
                    pixels[y * 448 + x] = skyIndices.contains(value) ? 255 : 0
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let maskImage = CGImage(
            width: 448,
            height: 448,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: 448,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ) else {
            throw PhotoEditingError.cannotRender
        }

        let fittedRect = CGRect(origin: fittedOrigin, size: fittedSize)
        let modelMask = CIImage(cgImage: maskImage).cropped(to: fittedRect)
        let restored = modelMask
            .transformed(by:
                CGAffineTransform(
                    translationX: -fittedRect.minX,
                    y: -fittedRect.minY
                )
            )
            .transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
            .transformed(by:
                CGAffineTransform(
                    translationX: extent.minX,
                    y: extent.minY
                )
            )
        return restored
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 1.5 / scale])
            .cropped(to: extent)
    }

    private func loadSkyModel() throws -> MLModel {
        if let skyModel { return skyModel }
        guard let url = Bundle.main.url(
            forResource: "DETRResnet50SemanticSegmentationF16P8",
            withExtension: "mlmodelc"
        ) else {
            throw PhotoEditingError.unavailable
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        let model = try MLModel(contentsOf: url, configuration: configuration)
        skyModel = model
        return model
    }

    private func skyClassIndices(for model: MLModel) -> Set<Int> {
        guard let metadata = model.modelDescription.metadata[.creatorDefinedKey]
                as? [String: Any],
              let raw = metadata["com.apple.coreml.model.preview.params"] as? String,
              let data = raw.data(using: .utf8),
              let dictionary = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let labels = dictionary["labels"] as? [String]
        else { return [] }
        return Set(labels.enumerated().compactMap { index, label in
            label.lowercased().contains("sky") ? index : nil
        })
    }

    private func blend(adjusted: CIImage, original: CIImage, mask: CIImage) -> CIImage {
        Self.filtered(
            "CIBlendWithMask",
            image: adjusted,
            values: [
                kCIInputBackgroundImageKey: original,
                kCIInputMaskImageKey: mask,
            ]
        )
    }

    private func overlayMask(_ mask: CIImage, on image: CIImage) -> CIImage {
        // Red, not the UI accent: the overlay has to be obviously a temporary
        // stand-in for the selected area, and a blue tint reads as part of the
        // photo's own colour once the user starts moving sliders.
        //
        // A flat 45% wash went muddy over dark subjects — the very places a mask
        // is usually drawn. Screening a red in first lifts the shadows into the
        // hue, then the vivid wash on top keeps it saturated everywhere, which is
        // what makes Lightroom's overlay readable at a glance.
        let glow = CIImage(
            color: CIColor(red: 0.62, green: 0, blue: 0.02, alpha: 1)
        ).cropped(to: image.extent)
        let lifted = Self.filtered(
            "CIScreenBlendMode",
            image: glow,
            values: [kCIInputBackgroundImageKey: image]
        )
        let tint = CIImage(
            color: CIColor(red: 1, green: 0.08, blue: 0.13, alpha: 0.52)
        ).cropped(to: image.extent)
        let washed = tint.composited(over: lifted).cropped(to: image.extent)
        let overlay = blend(adjusted: washed, original: image, mask: mask)
        return overlay.cropped(to: image.extent)
    }

    /// Static so the Clean Up stage — which also runs from the Live Photo frame
    /// processor, outside the actor — maps points exactly the way the mask
    /// rasterizer does instead of carrying a third copy of the y flip.
    public static func imagePoint(_ point: NormalizedPoint, extent: CGRect) -> CGPoint {
        CGPoint(
            x: extent.minX + extent.width * point.x,
            y: extent.minY + extent.height * (1 - point.y)
        )
    }

    /// The longest edge a preview still decodes whole and scales in Core
    /// Image: the Metal texture limit.
    static let largestLazilyScaledEdge = 16_384

    /// The photo decoded by ImageIO straight at `maximumDimension`, upright.
    static func decodedThumbnail(of url: URL, maximumDimension: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maximumDimension.rounded()),
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    private func scaleDown(_ image: CIImage, maximumDimension: CGFloat) -> CIImage {
        let longEdge = max(image.extent.width, image.extent.height)
        guard longEdge > maximumDimension else { return image }
        let scale = maximumDimension / longEdge
        return lanczosScale(image, scale: scale)
    }

    private func lanczosScale(_ image: CIImage, scale: CGFloat) -> CIImage {
        guard abs(scale - 1) > 0.000_001 else { return image }
        return image.applyingFilter(
            "CILanczosScaleTransform",
            parameters: [
                kCIInputScaleKey: scale,
                kCIInputAspectRatioKey: 1,
            ]
        )
    }

    private func clampedUnit(_ value: Double) -> Float {
        Float(min(1, max(0, value)))
    }
}
