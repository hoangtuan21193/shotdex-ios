import ImageIO
import Photos
import UIKit

/// Decodes the projected photo for the external screen (FS-26 §7) — at the
/// display's pixel size, never above the photo's own — with requests of its
/// own outside the Viewer's detail cache: a 4K decode is ~28 MB and must not
/// push the Viewer's neighbouring pages out.
///
/// The ladder, as the Viewer's (row 28e):
/// - The photo on screen stays up until the next one is ready, so browsing
///   never flashes black on the client's TV.
/// - PhotoKit's quick local rendition (an iCloud preview, an Optimize
///   Storage proxy) is drawn only if the final is slow — 250 ms — so a local
///   photo never pops from soft to sharp. It is never taken as the final: a
///   "final" with too few pixels for the display is drawn as a preview and
///   asked for once more at twice the size, as the Viewer does.
/// - A download that fails keeps this photo's preview if there is one, else
///   black — never the previous photo while the iPad shows this one — and is
///   tried again on the next library change or the next time it is shown.
/// - A photo with no PhotoKit asset (a folder or drive file, a photo kept on
///   This iPad) is read from its file by ImageIO at the same size.
/// - Zoomed in (Match iPad Zoom), the region is drawn from the whole-photo
///   decode while it moves; once it holds still, `sharpen` decodes just that
///   region at the display's size (FS-26 §9).
@MainActor
@Observable
final class ExternalPhotoLoader {
    struct Request: Equatable {
        let assetId: String
        let pixelSize: CGSize
        /// The turn of an edit kept in ShotDex, drawn as the Viewer draws it.
        var turns = 0
    }

    /// A sharper decode of one region of the photo on screen.
    struct Crop {
        let assetId: String
        let region: CGRect
        let image: UIImage
    }

    /// How long a final may take before the preview is shown.
    static let degradedGrace: Duration = .milliseconds(250)
    /// The share of the display-size pixels a final needs to count as sharp
    /// (the Viewer's `hasDisplayResolution` bar).
    nonisolated static let sharpRatio: CGFloat = 0.9

    /// What is drawn now, and which photo it is.
    private(set) var image: UIImage?
    private(set) var imageAssetId: String?
    /// The photo's own pixels (for the zoom region's sharpen decode).
    private(set) var photoPixels: CGSize = .zero
    /// The turn `image` is drawn with.
    @ObservationIgnored private var shownTurns = 0
    /// `image` is the sharp final of `imageAssetId`.
    private(set) var isFinal = false
    private(set) var crop: Crop?
    /// The last request's download failed; `retry()` tries it again.
    private(set) var hasFailed = false

    /// The file of a photo with no PhotoKit asset; set by the screen from
    /// `PhotoLibraryService` (kept file first, then its folder or drive).
    @ObservationIgnored var fileURL: @Sendable (String) -> URL? = { _ in nil }

    @ObservationIgnored private var current: Request?
    @ObservationIgnored private var requestId = PHInvalidImageRequestID
    @ObservationIgnored private var cropRequestId = PHInvalidImageRequestID
    @ObservationIgnored private var hasRetriedLarger = false
    /// A preview that arrived inside the grace period and is waiting.
    @ObservationIgnored private var pendingPreview: UIImage?
    /// Bumped by every load and clear: a callback already queued behind the
    /// main-actor hop for an older request is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var cropGeneration = 0
    /// A folder or drive file being read, and the preview grace timer:
    /// stopped with the request they belong to.
    @ObservationIgnored private var fileTask: Task<Void, Never>?
    @ObservationIgnored private var graceTask: Task<Void, Never>?

    /// Starts decoding the photo unless it is already the one loading or
    /// shown. The image on screen stays until the new one arrives — or, when
    /// it was decoded ahead (a slideshow's next photo), goes up at once.
    func load(assetId: String, pixelSize: CGSize, turns: Int = 0) {
        let request = Request(assetId: assetId, pixelSize: pixelSize, turns: turns)
        guard request != current else { return }
        if let ahead, ahead.request == request, let image = ahead.image, !Self.isHiddenNow(assetId) {
            // Taken over, not copied: the slot empties as the photo goes up,
            // so the old photo and this one are the only two alive.
            self.ahead = nil
            cancelRequests()
            current = request
            hasFailed = false
            hasRetriedLarger = false
            pendingPreview = nil
            show(image, assetId: assetId, pixels: ahead.pixels, isFinal: true)
            return
        }
        if ahead?.request == request, aheadRequestId != PHInvalidImageRequestID {
            // Next before the decode ahead finished: that decode becomes the
            // load (the photo up stays until it lands), not a second one.
            cancelRequests()
            current = request
            hasFailed = false
            hasRetriedLarger = false
            pendingPreview = nil
            ahead?.promotes = true
            return
        }
        dropAhead()
        start(request)
    }

    // MARK: Decode ahead (slideshow, FS-26 §7)

    /// One photo decoded ahead of time at the display's size — a slideshow's
    /// next one — so the next change is immediate. One slot: asking for
    /// another drops it first (`ExternalSlideshowPrefetch` decides when).
    private struct Ahead {
        let request: Request
        var image: UIImage?
        var pixels: CGSize = .zero
        /// The photo was asked for while this decode ran: it goes up as the
        /// load's final when it lands.
        var promotes = false
    }

    @ObservationIgnored private var ahead: Ahead?
    @ObservationIgnored private var aheadRequestId = PHInvalidImageRequestID
    @ObservationIgnored private var aheadGeneration = 0

    /// The photo held (or being decoded) ahead.
    var aheadAssetId: String? { ahead?.request.assetId }

    /// Decodes `assetId` ahead at the display's size, PhotoKit's final only
    /// (a preview is never kept ahead). A file photo is not decoded ahead —
    /// it is read when it comes up.
    func prefetch(assetId: String, pixelSize: CGSize, turns: Int = 0) {
        let request = Request(assetId: assetId, pixelSize: pixelSize, turns: turns)
        // A decode the current photo took over is not the slot's to give up.
        guard ahead?.request != request, request != current, ahead?.promotes != true else { return }
        dropAhead()
        guard let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first, !asset.isHidden else { return }
        let pixels = CGSize(width: asset.pixelWidth, height: asset.pixelHeight)
        let target = ExternalProjectionGeometry.decodeSize(for: pixels, displayPixels: pixelSize)
        guard target.width > 0 else { return }
        ahead = Ahead(request: request)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        let generation = aheadGeneration
        aheadRequestId = PHImageManager.default().requestImage(
            for: asset, targetSize: target, contentMode: .aspectFit, options: options,
            resultHandler: Self.handler(for: self, generation: generation, slot: .ahead) { loader, image, isDegraded, _ in
                guard !isDegraded else { return }
                loader.aheadRequestId = PHInvalidImageRequestID
                // Only a sharp final is kept ahead; anything else is decoded
                // the usual way when its turn comes.
                guard loader.ahead?.request == request else { return }
                let promotes = loader.ahead?.promotes == true
                guard let image, Self.isSharp(image, target: target) else {
                    loader.ahead = nil
                    // Asked for meanwhile: decoded the usual way (preview,
                    // retry, failure handling) after all.
                    if promotes { loader.start(request) }
                    return
                }
                if promotes {
                    loader.ahead = nil
                    // Hidden while it decoded: never drawn (FS-26 §4).
                    guard !Self.isHiddenNow(request.assetId) else { return loader.showNothing() }
                    loader.show(image, assetId: request.assetId, pixels: pixels, isFinal: true)
                    return
                }
                loader.ahead?.image = image
                loader.ahead?.pixels = pixels
            }
        )
    }

    /// Lets the photo held ahead go (and stops its decode).
    func dropAhead() {
        let wasPromoted = ahead?.promotes == true
        aheadGeneration += 1
        if aheadRequestId != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(aheadRequestId)
            aheadRequestId = PHInvalidImageRequestID
        }
        ahead = nil
        // The photo on screen was waiting for that decode: load it the
        // usual way rather than leave it never drawn.
        if wasPromoted, let current { start(current) }
    }

    /// The asset is hidden now (a photo decoded ahead may have been hidden
    /// since).
    private static func isHiddenNow(_ assetId: String) -> Bool {
        PhotoLibraryService.fetchAssets(ids: [assetId]).first?.isHidden == true
    }

    /// The failed download, once more (library change, network back).
    func retry() {
        guard hasFailed, let current else { return }
        start(current)
    }

    /// Black: every request stops and the decoded images are released.
    func clear() {
        cancelRequests()
        current = nil
        dropAhead()
        image = nil
        imageAssetId = nil
        photoPixels = .zero
        isFinal = false
        crop = nil
        hasFailed = false
        pendingPreview = nil
    }

    private func start(_ request: Request) {
        cancelRequests()
        current = request
        hasFailed = false
        hasRetriedLarger = false
        pendingPreview = nil
        if imageAssetId != request.assetId { crop = nil }
        if let asset = PhotoLibraryService.fetchAssets(ids: [request.assetId]).first {
            // Belt and braces for FS-26 §4: a photo hidden since it was shown
            // is not drawn.
            guard !asset.isHidden else { return showNothing() }
            let pixels = CGSize(width: asset.pixelWidth, height: asset.pixelHeight)
            let target = ExternalProjectionGeometry.decodeSize(for: pixels, displayPixels: request.pixelSize)
            guard target.width > 0 else { return showNothing() }
            requestPhoto(asset, pixels: pixels, target: target)
        } else if let url = fileURL(request.assetId) {
            loadFile(url, assetId: request.assetId, displayPixels: request.pixelSize)
        } else {
            // No asset and no file here (yet): black, and tried again on the
            // next library change.
            hasFailed = true
            showNothing()
        }
    }

    /// Nothing to draw for the photo the iPad shows: black, not the last one.
    private func showNothing() {
        image = nil
        imageAssetId = nil
        isFinal = false
        crop = nil
    }

    private func cancelRequests() {
        generation += 1
        fileTask?.cancel()
        fileTask = nil
        graceTask?.cancel()
        graceTask = nil
        if requestId != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(requestId)
            requestId = PHInvalidImageRequestID
        }
        cancelCrop()
    }

    /// The zoom went back to Fit: the region's crop is not wanted any more.
    func endSharpen() {
        cancelCrop()
        crop = nil
    }

    private func cancelCrop() {
        cropGeneration += 1
        if cropRequestId != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(cropRequestId)
            cropRequestId = PHInvalidImageRequestID
        }
    }

    // MARK: PhotoKit

    private func requestPhoto(_ asset: PHAsset, pixels: CGSize, target: CGSize) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        let assetId = asset.localIdentifier
        requestId = PHImageManager.default().requestImage(
            for: asset, targetSize: target, contentMode: .aspectFit, options: options,
            resultHandler: Self.handler(for: self, generation: generation) { loader, image, isDegraded, isFailure in
                loader.receive(image, isDegraded: isDegraded, isFailure: isFailure,
                               assetId: assetId, pixels: pixels, target: target, asset: asset)
            }
        )
    }

    private func receive(_ image: UIImage?, isDegraded: Bool, isFailure: Bool,
                         assetId: String, pixels: CGSize, target: CGSize, asset: PHAsset) {
        guard isDegraded else {
            requestId = PHInvalidImageRequestID
            if let image, Self.isSharp(image, target: target) {
                show(image, assetId: assetId, pixels: pixels, isFinal: true)
                return
            }
            if let image {
                // A soft "final" — an Optimize Storage proxy PhotoKit calls
                // done. Drawn as a preview, never kept as the final; one more
                // request at twice the size, as the Viewer's retry.
                if !isSmallerThanShown(image, assetId: assetId) {
                    preview(image, assetId: assetId, pixels: pixels, immediately: true)
                }
                if !hasRetriedLarger {
                    hasRetriedLarger = true
                    // Twice the size, never past the photo's own pixels — a
                    // target it cannot reach would never count as sharp.
                    requestPhoto(asset, pixels: pixels,
                                 target: ExternalProjectionGeometry.decodeSize(
                                     for: pixels, displayPixels: CGSize(width: target.width * 2, height: target.height * 2)))
                }
                return
            }
            // Failed (offline, iCloud refused): this photo's preview if one
            // came, else black.
            hasFailed = true
            if let pendingPreview {
                preview(pendingPreview, assetId: assetId, pixels: pixels, immediately: true)
            } else if imageAssetId != assetId {
                showNothing()
            }
            return
        }
        // Never a step down: the retry's own quick rendition is softer than
        // the soft final already up.
        guard let image, !(isFinal && imageAssetId == assetId),
              !isSmallerThanShown(image, assetId: assetId) else { return }
        preview(image, assetId: assetId, pixels: pixels, immediately: false)
    }

    /// `image` has fewer pixels than what is drawn of the same photo now.
    private func isSmallerThanShown(_ image: UIImage, assetId: String) -> Bool {
        guard imageAssetId == assetId, let shown = self.image else { return false }
        // The long side: what is shown may be turned, a fresh rendition is not.
        return max(image.size.width, image.size.height) * image.scale < max(shown.size.width, shown.size.height) * shown.scale
    }

    /// Draws a preview of the current photo: at once, or after the grace
    /// if the final has not come by then.
    private func preview(_ image: UIImage, assetId: String, pixels: CGSize, immediately: Bool) {
        guard !immediately else {
            pendingPreview = nil
            show(image, assetId: assetId, pixels: pixels, isFinal: false)
            return
        }
        pendingPreview = image
        let generation = generation
        graceTask?.cancel()
        graceTask = Task {
            try? await Task.sleep(for: Self.degradedGrace)
            guard !Task.isCancelled, generation == self.generation, let pending = pendingPreview,
                  !(isFinal && imageAssetId == assetId) else { return }
            pendingPreview = nil
            show(pending, assetId: assetId, pixels: pixels, isFinal: false)
        }
    }

    private func show(_ image: UIImage, assetId: String, pixels: CGSize, isFinal: Bool) {
        if isFinal { pendingPreview = nil }
        let turns = current?.turns ?? 0
        self.image = QuarterTurn.image(image, turns: turns)
        if imageAssetId != assetId || turns != shownTurns { crop = nil }
        imageAssetId = assetId
        shownTurns = turns
        photoPixels = QuarterTurn.size(pixels, turns: turns)
        self.isFinal = isFinal
    }

    /// Enough pixels for the display: the Viewer's 90 % bar, on sorted axes
    /// so an EXIF rotation cannot swap the verdict.
    nonisolated static func isSharp(_ image: UIImage, target: CGSize) -> Bool {
        let got = [image.size.width * image.scale, image.size.height * image.scale].sorted()
        let want = [target.width, target.height].sorted()
        guard want[1] > 0 else { return true }
        return got[1] >= want[1] * sharpRatio && got[0] >= want[0] * sharpRatio
    }

    // MARK: Zoom region

    /// The region of the photo on screen holds still: decode just that part
    /// at the display's size when the whole-photo decode is too soft for it.
    /// No-op for a file photo (its whole decode is drawn), at Fit, or when
    /// the crop for this region is already up.
    func sharpen(region: CGRect, displayPixels: CGSize) {
        guard let assetId = imageAssetId, isFinal, let image else { return }
        if let crop, crop.assetId == assetId, crop.region == region { return }
        let decoded = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard let target = ExternalZoomMapping.sharpenTarget(photoPixels: photoPixels, region: region,
                                                            displayPixels: displayPixels, decodedPixels: decoded),
              let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first else { return }
        cancelCrop()
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        // Unit rect, origin top-left of the photo as displayed.
        let turns = shownTurns
        options.normalizedCropRect = QuarterTurn.unturned(region, turns: turns)
        let generation = cropGeneration
        cropRequestId = PHImageManager.default().requestImage(
            for: asset, targetSize: QuarterTurn.size(target, turns: turns), contentMode: .aspectFit, options: options,
            resultHandler: Self.handler(for: self, generation: generation, slot: .crop) { loader, image, isDegraded, _ in
                guard !isDegraded else { return }
                loader.cropRequestId = PHInvalidImageRequestID
                guard let image, loader.imageAssetId == assetId, loader.shownTurns == turns else { return }
                loader.crop = Crop(assetId: assetId, region: region, image: QuarterTurn.image(image, turns: turns))
            }
        )
    }

    // MARK: Files

    private func loadFile(_ url: URL, assetId: String, displayPixels: CGSize) {
        let generation = generation
        fileTask = Task {
            // Not detached: cancelling `fileTask` reaches the decode, which
            // checks before it starts the thumbnail.
            let decoded = await Self.decodeFileOffMain(url, displayPixels: displayPixels)
            guard generation == self.generation, !Task.isCancelled else { return }
            guard let decoded else {
                hasFailed = true
                if imageAssetId != assetId { showNothing() }
                return
            }
            show(decoded.image, assetId: assetId, pixels: decoded.pixels, isFinal: true)
        }
    }

    private nonisolated static func decodeFileOffMain(_ url: URL, displayPixels: CGSize) async -> DecodedFile? {
        guard !Task.isCancelled else { return nil }
        return decodeFile(url, displayPixels: displayPixels)
    }

    /// Unchecked: the image is made once by ImageIO, handed over once, and
    /// only read on the main actor after that.
    private struct DecodedFile: @unchecked Sendable {
        let image: UIImage
        let pixels: CGSize
    }

    /// The file read at the display's size by ImageIO (a RAW's embedded
    /// preview when that is big enough), never a full decode.
    private nonisolated static func decodeFile(_ url: URL, displayPixels: CGSize) -> DecodedFile? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        // Orientations 5–8 turn the photo a quarter: its display size swaps.
        let orientation = properties[kCGImagePropertyOrientation] as? UInt32 ?? 1
        let pixels = orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        let target = ExternalProjectionGeometry.decodeSize(for: pixels, displayPixels: displayPixels)
        guard target.width > 0,
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: Int(max(target.width, target.height).rounded()),
              ] as CFDictionary),
              !Task.isCancelled else { return nil }
        return DecodedFile(image: UIImage(cgImage: cgImage), pixels: pixels)
    }

    // MARK: PhotoKit callbacks

    /// PhotoKit calls back on a queue of its own, so the handler is built
    /// outside the main actor and hops onto it; a callback for an older
    /// request is dropped there.
    private nonisolated static func handler(
        for loader: ExternalPhotoLoader,
        generation: Int,
        slot: Slot = .photo,
        then deliver: @escaping @MainActor (ExternalPhotoLoader, UIImage?, Bool, Bool) -> Void
    ) -> @Sendable (UIImage?, [AnyHashable: Any]?) -> Void {
        return { [weak loader] image, info in
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            let isFailure = info?[PHImageErrorKey] != nil
            guard !isCancelled else { return }
            // PhotoKit hands the image over once and keeps no reference.
            let delivery = Delivery(image: image, deliver: deliver)
            Task { @MainActor in
                guard let loader, generation == loader.generation(of: slot) else { return }
                delivery.deliver(loader, delivery.image, isDegraded, isFailure)
            }
        }
    }

    /// Which request a PhotoKit callback belongs to: each has its own
    /// generation, bumped when that request is cancelled.
    private enum Slot: Sendable { case photo, crop, ahead }

    private func generation(of slot: Slot) -> Int {
        switch slot {
        case .photo: generation
        case .crop: cropGeneration
        case .ahead: aheadGeneration
        }
    }

    /// Unchecked: PhotoKit hands the image over once and keeps no
    /// reference; the closure is main-actor and only runs there.
    private struct Delivery: @unchecked Sendable {
        let image: UIImage?
        let deliver: @MainActor (ExternalPhotoLoader, UIImage?, Bool, Bool) -> Void
    }
}
