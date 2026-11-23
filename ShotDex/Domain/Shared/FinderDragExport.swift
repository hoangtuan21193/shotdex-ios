import Foundation
import ShotDexKit

/// A photo dragged from the Mac grid or list to Finder or another app
/// (FS-18.01b §5, AC-27): which bytes land, under which name.
///
/// - ⌥ held at the drop: the original file, byte for byte, always.
/// - A video: the original — video metadata is never rewritten (FS-08.06 §2).
/// - Edited in ShotDex (a recipe) or in Photos: the edit, at the Settings
///   metadata level (FS-08.06 §4 "Kéo sang app khác").
/// - Unedited at All Metadata: the original bytes.
/// - Unedited at a lower level: the file written again without what the
///   level removes; a RAW cannot be, so it leaves as a full-size JPEG
///   (FS-08.06 §5 — a drag has nowhere to ask).
///
/// Never a `.xmp` beside it: the recipe stays in ShotDex.
enum FinderDragExport {
    enum Output: Equatable, Sendable {
        /// The original file's bytes.
        case original
        /// The original with only what the level keeps (`MetadataRewriter`).
        case rewrite(MetadataLevel)
        /// The recipe rendered and written in `format` at the level.
        case render(PhotoOutputFormat, MetadataLevel)
        /// Photos' own edit (its full-size render), at the level.
        case photosEdit(MetadataLevel)
    }

    /// What the drop knows about one photo.
    struct Photo: Equatable, Sendable {
        var originalFilename: String
        var isVideo = false
        /// A recipe in ShotDex that is not identity.
        var hasRecipe = false
        /// Photos holds an edit of it (`PHAsset.hasAdjustments`) and no recipe is kept for it here.
        var hasPhotosEdit = false
    }

    struct Plan: Equatable, Sendable {
        var output: Output
        /// The name the file lands with: the original's, its extension the
        /// written format's.
        var fileName: String
    }

    static let rawExtensions: Set<String> = ["ARW", "CR2", "CR3", "NEF", "NRW", "RAF", "ORF", "RW2", "DNG", "PEF", "SRW", "3FR", "IIQ", "RWL", "X3F"]

    static func isRAW(_ filename: String) -> Bool {
        rawExtensions.contains((filename as NSString).pathExtension.uppercased())
    }

    static func plan(_ photo: Photo, level: MetadataLevel, optionHeld: Bool) -> Plan {
        let name = photo.originalFilename
        let ext = (name as NSString).pathExtension.lowercased()
        if optionHeld || photo.isVideo { return Plan(output: .original, fileName: name) }
        if photo.hasRecipe {
            let format = renderFormat(sourceExtension: ext, level: level)
            return Plan(output: .render(format, level), fileName: renamed(name, extension: format.fileExtension))
        }
        if photo.hasPhotosEdit {
            // Photos' render is a JPEG or HEIC; a HEIC leaves as JPEG at No Metadata.
            return Plan(output: .photosEdit(level), fileName: name)
        }
        if level == .all { return Plan(output: .original, fileName: name) }
        if isRAW(name) {
            return Plan(output: .render(.jpeg, level), fileName: renamed(name, extension: PhotoOutputFormat.jpeg.fileExtension))
        }
        let becomesJPEG = level == .noMetadata && (ext == "heic" || ext == "heif")
        return Plan(output: .rewrite(level), fileName: becomesJPEG ? renamed(name, extension: "jpg") : name)
    }

    /// A HEIC stays HEIC (JPEG at No Metadata, FS-08.06 §3); anything else,
    /// a RAW included, renders to JPEG.
    static func renderFormat(sourceExtension ext: String, level: MetadataLevel) -> PhotoOutputFormat {
        (ext == "heic" || ext == "heif") && level != .noMetadata ? .heic : .jpeg
    }

    /// `DSCF4127.RAF` → `DSCF4127.jpg`.
    static func renamed(_ name: String, extension ext: String) -> String {
        let base = (name as NSString).deletingPathExtension
        return (base.isEmpty ? "Photo" : base) + "." + ext
    }

    /// The name a file gets in a folder that may hold one already, as Finder
    /// names a copy: `IMG_1.jpg`, then `IMG_1 2.jpg`, `IMG_1 3.jpg`…
    static func availableName(_ name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var number = 2
        while true {
            let candidate = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            if !isTaken(candidate) { return candidate }
            number += 1
        }
    }
}
