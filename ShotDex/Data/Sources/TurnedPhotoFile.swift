import CoreGraphics
import Foundation
import ImageIO
import ShotDexKit
import UniformTypeIdentifiers

/// A photo's file with its Rotate in it (FS-02.04 §9d), for a share: the
/// original is only read. JPEG, HEIC, PNG and TIFF keep every pixel and every
/// tag — only the orientation tag changes; a RAW, whose file is never
/// written, leaves as a full-size JPEG, and so does any other type.
enum TurnedPhotoFile {
    enum Failure: Error { case unreadable, cannotWrite }

    /// Writes `file` turned into `folder`, under its own name. A turn that
    /// cannot be written throws: the photo never leaves unturned unsaid.
    static func write(_ file: URL, turns: Int, in folder: URL) throws -> URL {
        let target = folder.appendingPathComponent(file.lastPathComponent)
        if try turnLosslessly(file, turns: turns, to: target) { return target }
        let jpeg = folder.appendingPathComponent(file.deletingPathExtension().lastPathComponent + ".jpg")
        try renderJPEG(from: file, turns: turns, to: jpeg)
        return jpeg
    }

    /// Changes the orientation tag and nothing else. False when ImageIO
    /// cannot rewrite the type (a RAW, a WebP).
    static func turnLosslessly(_ file: URL, turns: Int, to target: URL) throws -> Bool {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let type = CGImageSourceGetType(source) else {
            throw Failure.unreadable
        }
        guard UTType(type as String)?.conforms(to: .rawImage) != true,
              MetadataRewriter.heifTypes.contains(type as String)
                || [UTType.jpeg, .png, .tiff].contains(where: { $0.identifier == type as String }),
              let destination = CGImageDestinationCreateWithURL(target as CFURL, type, CGImageSourceGetCount(source), nil)
        else { return false }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let stored = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let options = [kCGImageDestinationOrientation: QuarterTurn.orientation(stored, turns: turns)] as CFDictionary
        guard CGImageDestinationCopyImageSource(destination, source, options, nil) else {
            try? FileManager.default.removeItem(at: target)
            return false
        }
        return true
    }

    /// Full size, with the file's own metadata.
    static func renderJPEG(from file: URL, turns: Int, to target: URL) throws {
        let source = CGImageSourceCreateWithURL(file as CFURL, nil)
        let type = source.flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
        if type?.conforms(to: .rawImage) != false {
            return try ShareRAWRenderer.renderJPEG(from: file, to: target, level: .all, turns: turns)
        }
        guard let source, let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadable }
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure.cannotWrite
        }
        var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let stored = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        properties[kCGImagePropertyOrientation] = QuarterTurn.orientation(stored, turns: turns)
        properties[kCGImageDestinationLossyCompressionQuality] = ShareRAWRenderer.quality
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotWrite }
    }
}
