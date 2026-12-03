import CoreGraphics
import CoreML
import Foundation
import os
import Photos
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import Vision

/// Measures one grouped photo for the scoring pass (FS-06.06 §5–§6): a 512px
/// rendition for sharpness, clipping and faces, plus the EXIF block of a
/// local rendition for exposure compensation and Software. A protocol so the
/// pass can be driven by a stub in tests.
protocol DuplicateQualityReading: Sendable {
    /// `nil` when the photo is no longer in the library.
    func measure(assetId: String, allowNetwork: Bool) async -> DuplicateQualityRecord?
    /// Whether this reader's feature prints can be trusted on this device.
    var readsFeaturePrints: Bool { get }
}

extension DuplicateQualityReading {
    var readsFeaturePrints: Bool { false }
}

struct DuplicateQualityReader: DuplicateQualityReading {
    var readsFeaturePrints: Bool { Self.printsTellPicturesApart }

    func measure(assetId: String, allowNetwork: Bool) async -> DuplicateQualityRecord? {
        guard let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first else { return nil }
        return await measure(asset, allowNetwork: allowNetwork)
    }

    func measure(_ asset: PHAsset, allowNetwork: Bool) async -> DuplicateQualityRecord {
        async let exif = ExifReader().readExifFromLocalDerivative(for: asset)
        var score = DuplicateQualityScore(sharpness: nil)
        var print: Data?
        if let image = await Self.rendition(for: asset, allowNetwork: allowNetwork), let cgImage = image.cgImage,
           !Self.isProxy(cgImage, of: asset) {
            score = Self.score(cgImage)
            // Empty when Vision refused: read, so not re-queued every run.
            print = Self.featurePrint(cgImage) ?? Data()
        }
        var raw: RawExif?
        if case .success(let read) = await exif { raw = read }
        return DuplicateQualityRecord(
            assetId: asset.localIdentifier,
            modificationDate: asset.modificationDate.map { Int($0.timeIntervalSince1970) },
            score: score,
            exposureBias: raw?.exposureBias,
            software: raw?.software,
            scoredAt: Int(Date().timeIntervalSince1970),
            featurePrint: print
        )
    }

    /// Optimize Storage leaves a small proxy on the device that PhotoKit hands
    /// over as final: scoring it against a full rendition of a sibling would
    /// rank on resolution, not on the shot. Unread instead; a networked run
    /// tries again.
    static func isProxy(_ image: CGImage, of asset: PHAsset) -> Bool {
        let want = min(Double(DuplicateQuality.thumbnailEdge), Double(max(asset.pixelWidth, asset.pixelHeight)))
        return Double(max(image.width, image.height)) < want * 0.9
    }

    /// Vision's feature print of the rendition, archived — what confirms a
    /// look-alike the 64-bit hash only nominated (`DuplicateVerifier`).
    static func featurePrint(_ image: CGImage) -> Data? {
        guard printsTellPicturesApart else { return nil }
        return autoreleasepool {
            guard let observation = rawPrint(image) else { return nil }
            return try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true)
        }
    }

    /// Whether Vision's prints on this device tell pictures apart at all.
    /// The simulator's CPU path hands back one and the same vector for every
    /// image (measured 2026-11-10: every pair at distance 0) — trusted, it
    /// would call any two photos the same picture. Checked once per process
    /// on two synthetic images that share nothing.
    static let printsTellPicturesApart: Bool = {
        guard let first = rawPrint(probeImage(seed: 1)), let second = rawPrint(probeImage(seed: 7)) else { return false }
        var distance: Float = 0
        guard (try? first.computeDistance(&distance, to: second)) != nil else { return false }
        return distance > 0.05
    }()

    private static func probeImage(seed: Int) -> CGImage {
        let side = 256
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let index = (y * side + x) * 4
                pixels[index] = UInt8((x * (seed + 1) + y * seed * 3) % 256)
                pixels[index + 1] = UInt8((y * (seed + 2)) % 256)
                pixels[index + 2] = UInt8(((x ^ y) * seed) % 256)
            }
        }
        let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        return context!.makeImage()!
    }

    /// Vision's print of `image` — the Neural Engine first, the CPU when it
    /// refuses.
    private static func rawPrint(_ image: CGImage) -> VNFeaturePrintObservation? {
        for cpuOnly in [false, true] {
            let request = VNGenerateImageFeaturePrintRequest()
            request.revision = VNGenerateImageFeaturePrintRequestRevision2
            if cpuOnly {
                let cpu = (try? request.supportedComputeStageDevices)?[.main]?.first {
                    if case .cpu = $0 { return true } else { return false }
                }
                guard let cpu else { continue }
                request.setComputeDevice(cpu, for: .main)
            }
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            if (try? handler.perform([request])) != nil, let observation = request.results?.first { return observation }
        }
        return nil
    }

    /// Luma measures plus faces. Runs off the main actor; no pixels kept.
    /// Drained per photo: a pool thread does not empty its autorelease pool
    /// between iterations of a long task, and Vision's results are autoreleased.
    static func score(_ image: CGImage) -> DuplicateQualityScore {
        autoreleasepool { measure(image) }
    }

    private static func measure(_ image: CGImage) -> DuplicateQualityScore {
        // `.fast` resizing may hand back more than asked; never decode past 512.
        let scale = min(1, Double(DuplicateQuality.thumbnailEdge) / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        var luma = [UInt8](repeating: 0, count: width * height)
        let drawn = luma.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return DuplicateQualityScore(sharpness: nil) }
        var score = DuplicateQuality.measure(luma: luma, width: width, height: height)
        let faces = Self.faces(in: image)
        score.eyesOpen = faces.eyesOpen
        score.eyeConfidence = faces.confidence
        score.faceRect = faces.largest
        return score
    }

    /// A face smaller than this share of the image width is a bystander:
    /// its eyes say nothing about the shot.
    static let minimumFaceWidth = 0.08

    /// Eye openness from Vision's landmarks: the eye outline's height over
    /// its width, mapped so a closed eye is ~0 and an open one ~1. Vision has
    /// no "eyes closed" classifier; the landmark confidence is the gate, and
    /// the threshold (`DuplicateQuality.eyeConfidenceThreshold`) is set on
    /// the safe side until the device spike (§12) measures it.
    private static func faces(in image: CGImage) -> (eyesOpen: Double?, confidence: Double?, largest: CGRect?) {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let observations = request.results, !observations.isEmpty else {
            return (nil, nil, nil)
        }
        let subjects = observations.filter { $0.boundingBox.width >= minimumFaceWidth }
        var openness: [Double] = [], confidences: [Double] = []
        for face in subjects {
            guard let landmarks = face.landmarks,
                  let left = landmarks.leftEye.map(eyeRatio), let right = landmarks.rightEye.map(eyeRatio)
            else { continue }
            openness.append(min(1, max(0, (min(left, right) - 0.10) / 0.18)))
            confidences.append(Double(landmarks.confidence) * Double(face.confidence))
        }
        // Vision's box is bottom-left origin; the stored rect is top-left.
        let largest = observations.max { $0.boundingBox.width < $1.boundingBox.width }.map { face in
            CGRect(x: face.boundingBox.minX, y: 1 - face.boundingBox.maxY,
                   width: face.boundingBox.width, height: face.boundingBox.height)
        }
        guard let worst = openness.min(), let sure = confidences.min() else { return (nil, nil, largest) }
        return (worst, sure, largest)
    }

    private static func eyeRatio(_ region: VNFaceLandmarkRegion2D) -> Double {
        let points = region.normalizedPoints
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(), maxX > minX
        else { return 0 }
        return Double((maxY - minY) / (maxX - minX))
    }

    /// An iCloud original may take minutes; the pass gives up on a photo
    /// after this and retries it on a later run.
    static let renditionTimeout: Duration = .seconds(20)

    /// The 512px rendition. Cancelling the task cancels the PhotoKit request,
    /// and a request that never calls back resumes with `nil` at the timeout.
    private static func rendition(for asset: PHAsset, allowNetwork: Bool) async -> PlatformImage? {
        let requestId = OSAllocatedUnfairLock<PHImageRequestID?>(initialState: nil)
        let resumed = OSAllocatedUnfairLock(initialState: false)
        let timeout = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<PlatformImage?, Never>) in
                func finish(_ image: PlatformImage?) {
                    let first = resumed.withLock { done -> Bool in
                        defer { done = true }
                        return !done
                    }
                    if first {
                        timeout.withLock { $0?.cancel() }
                        continuation.resume(returning: image)
                    }
                }
                let options = PHImageRequestOptions()
                // One final callback; cancel and error arrive through it too.
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .fast
                options.isNetworkAccessAllowed = allowNetwork
                options.version = .current
                let edge = CGFloat(DuplicateQuality.thumbnailEdge)
                let id = PHImageManager.default().requestImage(
                    for: asset, targetSize: CGSize(width: edge, height: edge), contentMode: .aspectFit, options: options
                ) { image, info in
                    if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                    finish(image)
                }
                requestId.withLock { $0 = id }
                if Task.isCancelled {
                    PHImageManager.default().cancelImageRequest(id)
                    finish(nil)
                    return
                }
                let sleeper = Task {
                    try? await Task.sleep(for: renditionTimeout)
                    guard !Task.isCancelled else { return }
                    PHImageManager.default().cancelImageRequest(id)
                    finish(nil)
                }
                timeout.withLock { $0 = sleeper }
            }
        } onCancel: {
            if let id = requestId.withLock({ $0 }) { PHImageManager.default().cancelImageRequest(id) }
        }
    }
}

/// Progress of the scoring pass, for "Checking sharpness…".
struct DuplicateScoringProgress: Equatable, Sendable {
    var processed: Int
    var total: Int
}

/// The scoring pass (FS-06.06 §3 step 5): only photos already in a group,
/// written in small batches so a cancel keeps what was scored, one photo at
/// a time while the user is scrolling or the device is warm (NF-01 rule 5).
actor DuplicateQualityPass {
    static let batchSize = 24

    private let store: DuplicateQualityStore
    private let reader: any DuplicateQualityReading
    private let shouldPause: @Sendable () -> Bool
    private var isRunning = false
    /// Bumped by each `run`; an older run waiting for its turn gives up.
    private var generation = 0

    init(store: DuplicateQualityStore, reader: any DuplicateQualityReading, shouldPause: @escaping @Sendable () -> Bool) {
        self.store = store
        self.reader = reader
        self.shouldPause = shouldPause
    }

    /// Scores what `groups` still lacks. Cancel by cancelling the calling
    /// task; the photo in flight finishes, its batch is written, and the run
    /// returns. `onStart` says how many photos the run will read (its
    /// progress total) before the first one; `onBatch` hands over each
    /// written batch.
    func run(
        groups: [DuplicateGroup],
        allowNetwork: Bool,
        onStart: @escaping @Sendable (Int) -> Void = { _ in },
        onBatch: @escaping @Sendable ([DuplicateQualityRecord], DuplicateScoringProgress) -> Void
    ) async throws {
        // Queue behind a cancelled run still finishing its photo, rather than
        // refusing — leaving and re-entering the screen restarts the pass.
        generation += 1
        let mine = generation
        while isRunning {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled || generation != mine { return }
        }
        isRunning = true
        defer { isRunning = false }
        try store.pruneOrphans()
        // Screenshots too: their feature print is what confirms a group
        // (`DuplicateVerifier`), even where sharpness says nothing.
        let ids = groups.flatMap { $0.members.map(\.assetId) }
        let pending = try store.pendingAssetIds(among: ids, retryingFailed: allowNetwork,
                                                retryingEmptyPrints: reader.readsFeaturePrints)
        onStart(pending.count)
        var processed = 0
        for start in stride(from: 0, to: pending.count, by: Self.batchSize) {
            if Task.isCancelled { return }
            let batch = Array(pending[start..<min(start + Self.batchSize, pending.count)])
            var records: [DuplicateQualityRecord] = []
            for assetId in batch {
                if Task.isCancelled { break }
                while shouldPause() || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
                    try? await Task.sleep(for: .milliseconds(300))
                    if Task.isCancelled { break }
                }
                if Task.isCancelled { break }
                let record = await reader.measure(assetId: assetId, allowNetwork: allowNetwork)
                // Cancelled mid-request: the empty answer is not a verdict on
                // the photo, so nothing is written for it.
                if Task.isCancelled { break }
                if let record { records.append(record) }
            }
            try store.upsert(records)
            processed += records.count
            onBatch(records, DuplicateScoringProgress(processed: processed, total: pending.count))
        }
    }
}
