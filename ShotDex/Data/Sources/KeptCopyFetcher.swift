import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Why a kept copy could not be fetched from a server or a drive.
enum KeptCopyFailure: Error, Equatable {
    /// The photo has no server or file copy any more.
    case unavailable
    /// Its drive is unplugged or its folder cannot be opened now.
    case sourceOffline
    case notEnoughSpace
}

/// Brings a kept item's bytes from its server or drive copy into a scratch
/// folder: the file as it is (Originals), or a viewing copy drawn here —
/// photos at 2732 px through ImageIO, videos at 1080p (intent
/// 2026-10-19-keep-offline, question 2). The Mac's Keep on This Mac runs on
/// it; a Photos Library item is not its business (on a Mac it is already
/// here, and on iOS `KeepRunner` fetches it through PhotoKit).
struct KeptCopyFetcher: Sendable {
    let openCopies: OpenCopyQueries
    let folderRoots: FolderSourceRoots
    let serverLoader: ServerOriginalLoader
    /// Free bytes on this disk; nil when unknown.
    var freeSpace: @Sendable () -> Int64? = { KeptFileStore.freeSpace() }

    struct Result: Sendable, Equatable {
        let url: URL
        let name: String
    }

    func fetch(_ item: KeptItem, into work: URL, progress: @escaping @Sendable (Double?) -> Void) async throws -> Result {
        if DeviceSpaceCheck.shortfall(for: 0, free: freeSpace()) != nil { throw KeptCopyFailure.notEnoughSpace }
        guard let copy = try openCopies.openCopy(photoId: item.id) else { throw KeptCopyFailure.unavailable }
        switch copy.kind {
        case "server":
            let original: ServerOriginal
            do {
                original = try await serverLoader.load(copyId: copy.copyId) { _ in progress(nil) }
            } catch ServerOriginalLoader.Failure.notEnoughSpace {
                throw KeptCopyFailure.notEnoughSpace
            }
            defer { original.discard() }
            return try await Self.finish(from: original.url, item: item, into: work)
        case "file":
            guard let path = copy.relativePath,
                  let url = folderRoots.fileURL(sourceId: copy.sourceId, relativePath: path),
                  FileManager.default.fileExists(atPath: url.path)
            else { throw KeptCopyFailure.sourceOffline }
            progress(nil)
            return try await Self.finish(from: url, item: item, into: work)
        default:
            throw KeptCopyFailure.unavailable
        }
    }

    /// An original already on this disk (a server copy in a scratch folder,
    /// a drive's file): copied as it is, or drawn as a viewing copy.
    static func finish(from source: URL, item: KeptItem, into work: URL) async throws -> Result {
        let name = source.lastPathComponent
        let base = (name as NSString).deletingPathExtension
        switch (item.quality, item.isVideo) {
        case (.original, _):
            let url = work.appending(path: KeptFileStore.safeName(name))
            try FileManager.default.copyItem(at: source, to: url)
            return Result(url: url, name: name)
        case (.viewingCopy, false):
            let url = work.appending(path: "\(KeptFileStore.safeName(base)).heic")
            try drawViewingCopy(of: source, to: url)
            return Result(url: url, name: url.lastPathComponent)
        case (.viewingCopy, true):
            let url = work.appending(path: "\(KeptFileStore.safeName(base)).mp4")
            guard let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPreset1920x1080) else {
                throw KeptCopyFailure.unavailable
            }
            try await export(session, to: url)
            return Result(url: url, name: url.lastPathComponent)
        }
    }

    /// The Mac's floor (macOS 15) has the async export; iOS 17 does not.
    private static func export(_ session: AVAssetExportSession, to url: URL) async throws {
        if #available(iOS 18.0, *) {
            try await session.export(to: url, as: .mp4)
        } else {
            #if os(iOS)
            session.outputURL = url
            session.outputFileType = .mp4
            await session.export()
            if let error = session.error { throw error }
            guard session.status == .completed else { throw CancellationError() }
            #endif
        }
    }

    /// ImageIO at 2732 px — a RAW's embedded preview when it is big enough,
    /// never a full decode — written as HEIC.
    static func drawViewingCopy(of source: URL, to url: URL) throws {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: KeepQuality.viewingLongSide,
              ] as CFDictionary),
              let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil)
        else { throw KeptCopyFailure.unavailable }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw KeptCopyFailure.unavailable }
    }
}
