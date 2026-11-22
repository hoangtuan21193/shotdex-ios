import Foundation
import UniformTypeIdentifiers

/// The name Photo Info shows on its Format row: "JPEG", "HEIC", "DNG",
/// "RAW (ARW)" — never a type identifier like `public.jpeg` (FS-02.03 §2).
/// A RAW is named by its camera maker's extension because "RAW" alone does
/// not say which converter can read it; DNG keeps its own name, it is a
/// format people pick on purpose (ProRAW, Lightroom exports).
enum FileFormatName {
    static func name(uniformTypeIdentifier: String?, filename: String?) -> String? {
        let fileExtension = filename.map { ($0 as NSString).pathExtension.uppercased() } ?? ""
        let type = uniformTypeIdentifier.flatMap { $0.isEmpty ? nil : UTType($0) }

        if fileExtension == "DNG" || type == UTType("com.adobe.raw-image") { return "DNG" }
        if FileTypeBadge.isRAW(extension: fileExtension) { return "RAW (\(fileExtension))" }
        if let type, type.conforms(to: .rawImage) {
            let typeExtension = type.preferredFilenameExtension?.uppercased()
            return typeExtension.map { "RAW (\($0))" } ?? "RAW"
        }
        if let identifier = uniformTypeIdentifier, let known = byIdentifier[identifier] { return known }
        if let known = byExtension[fileExtension] { return known }
        if let typeExtension = type?.preferredFilenameExtension?.uppercased(),
           let known = byExtension[typeExtension] {
            return known
        }
        if !fileExtension.isEmpty { return fileExtension }
        if let typeExtension = type?.preferredFilenameExtension, !typeExtension.isEmpty {
            return typeExtension.uppercased()
        }
        // A type with no extension and no file name: the system's own name
        // for it beats the reverse-DNS string.
        return type?.localizedDescription ?? uniformTypeIdentifier.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static let byIdentifier: [String: String] = [
        "public.jpeg": "JPEG",
        "public.heic": "HEIC",
        "public.heif": "HEIF",
        "public.png": "PNG",
        "public.tiff": "TIFF",
        "com.compuserve.gif": "GIF",
        "org.webmproject.webp": "WebP",
        "public.avif": "AVIF",
        "com.microsoft.bmp": "BMP",
        "com.apple.quicktime-movie": "MOV",
        "public.mpeg-4": "MP4",
        "public.heics": "HEICS",
    ]

    private static let byExtension: [String: String] = [
        "JPG": "JPEG", "JPEG": "JPEG", "JPE": "JPEG",
        "HEIC": "HEIC", "HEIF": "HEIF", "HIF": "HEIF",
        "PNG": "PNG",
        "TIF": "TIFF", "TIFF": "TIFF",
        "GIF": "GIF",
        "WEBP": "WebP",
        "AVIF": "AVIF",
        "BMP": "BMP",
        "MOV": "MOV", "QT": "MOV",
        "MP4": "MP4", "M4V": "MP4",
    ]
}
