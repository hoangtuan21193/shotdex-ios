import Foundation
import Photos
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import Vision

/// What one photo was found to contain.
struct SubjectObservation: Equatable, Sendable {
    let assetId: String
    /// Faces found. Zero is a real answer, not "unknown" — the row records
    /// that the photo was looked at.
    let faceCount: Int
    /// Cats or dogs found.
    let animalCount: Int
    /// False when no rendition could be obtained at all; the row is left
    /// pending so a later scan retries it.
    let didRead: Bool
}

/// Reads one photo, named by asset id rather than by `PHAsset`, so the
/// pipeline above it can be driven from a test — `PHAsset` cannot be
/// constructed, only fetched from a real library.
protocol SubjectVisionReading: Sendable {
    func observe(assetId: String, allowNetwork: Bool) async -> SubjectObservation
}

/// Counts faces and animals in a photo, from a small PhotoKit rendition.
///
/// Faces only, never identities: Vision has no public face-embedding request,
/// so an app cannot tell one person from another, let alone name them. This
/// answers "does this photo have people in it", which is what the API allows
/// and what the Collections tab promises.
struct SubjectVisionReader: SubjectVisionReading {
    /// Rendition edge. Faces below roughly 20px are missed either way, and a
    /// bigger rendition would mean decoding originals for a whole library.
    static let renditionEdge: CGFloat = 512

    /// Where a folder or drive photo's file is, by photo id; nil for every
    /// other photo. Without it a file photo is never read and stays pending,
    /// so a library of folders never reaches "every photo scanned" — on the
    /// Mac, where most of a library is folders and drives, the scan would
    /// cover only the Photos part of it.
    var fileURL: @Sendable (String) -> URL? = { _ in nil }

    func observe(assetId: String, allowNetwork: Bool) async -> SubjectObservation {
        guard let cgImage = await image(for: assetId, allowNetwork: allowNetwork) else {
            return SubjectObservation(
                assetId: assetId,
                faceCount: 0,
                animalCount: 0,
                didRead: false
            )
        }

        let faces = VNDetectFaceRectanglesRequest()
        let animals = VNRecognizeAnimalsRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        // One handler, both requests: the image is decoded and prepared once.
        try? handler.perform([faces, animals])

        return SubjectObservation(
            assetId: assetId,
            faceCount: faces.results?.count ?? 0,
            animalCount: animals.results?.count ?? 0,
            didRead: true
        )
    }

    private func image(for assetId: String, allowNetwork: Bool) async -> CGImage? {
        // One fetch per photo, not per batch: it costs microseconds beside the
        // decode and the two Vision requests that follow it.
        if let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first {
            guard asset.mediaType == .image else { return nil }
            return await Self.rendition(for: asset, allowNetwork: allowNetwork)?.cgImage
        }
        // A file photo: ImageIO's thumbnail path, never the full frame — on
        // a GCD thread, so a slow drive blocks no Swift concurrency thread.
        guard !Task.isCancelled, let url = fileURL(assetId) else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                // A RAW: its embedded JPEG scaled, never a full demosaic.
                let thumbnail = EmbeddedPreview.thumbnail(ofFileAt: url, maxPixelSize: Int(Self.renditionEdge),
                                                          prefersEmbedded: EmbeddedPreview.isRAW(url))
                continuation.resume(returning: thumbnail?.image)
            }
        }
    }

    private static func rendition(for asset: PHAsset, allowNetwork: Bool) async -> PlatformImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            // One callback, never a degraded-then-final pair, so the
            // continuation resumes exactly once.
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = allowNetwork
            options.version = .current
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: renditionEdge, height: renditionEdge),
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}

extension SubjectVisionReader {
    /// A reader that also opens folder and drive photos from their files.
    /// Server photos are not read: that would download every original.
    init(database: AppDatabase, roots: FolderSourceRoots) {
        let copies = OpenCopyQueries(database: database)
        self.fileURL = { id in
            guard let copy = try? copies.openCopy(photoId: id), copy.kind == "file",
                  let path = copy.relativePath else { return nil }
            return roots.fileURL(sourceId: copy.sourceId, relativePath: path)
        }
    }
}
