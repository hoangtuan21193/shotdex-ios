import Testing
@testable import ShotDex

/// Photo Info's Format row names the format, never the type identifier.
struct FileFormatNameTests {

    @Test func commonFormatsFromTheTypeIdentifier() {
        #expect(FileFormatName.name(uniformTypeIdentifier: "public.jpeg", filename: "IMG_0001.JPG") == "JPEG")
        #expect(FileFormatName.name(uniformTypeIdentifier: "public.heic", filename: "IMG_0002.HEIC") == "HEIC")
        #expect(FileFormatName.name(uniformTypeIdentifier: "public.png", filename: "Screenshot.png") == "PNG")
        #expect(FileFormatName.name(uniformTypeIdentifier: "public.tiff", filename: "scan.tif") == "TIFF")
        #expect(FileFormatName.name(uniformTypeIdentifier: "com.compuserve.gif", filename: nil) == "GIF")
        #expect(FileFormatName.name(uniformTypeIdentifier: "com.apple.quicktime-movie", filename: "IMG_0003.MOV") == "MOV")
    }

    @Test func rawNamesItsContainer() {
        #expect(FileFormatName.name(uniformTypeIdentifier: "com.sony.arw-raw-image", filename: "DSC01234.ARW") == "RAW (ARW)")
        #expect(FileFormatName.name(uniformTypeIdentifier: "com.canon.cr3-raw-image", filename: "IMG_1234.CR3") == "RAW (CR3)")
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: "DSCF0001.raf") == "RAW (RAF)")
        #expect(FileFormatName.name(uniformTypeIdentifier: "com.nikon.raw-image", filename: nil) == "RAW (NEF)")
    }

    @Test func dngKeepsItsOwnName() {
        #expect(FileFormatName.name(uniformTypeIdentifier: "com.adobe.raw-image", filename: "IMG_0004.DNG") == "DNG")
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: "export.dng") == "DNG")
        #expect(FileFormatName.name(uniformTypeIdentifier: "com.adobe.raw-image", filename: nil) == "DNG")
    }

    /// The Mac reads only the file name.
    @Test func fileNameAloneIsEnough() {
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: "photo.jpg") == "JPEG")
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: "photo.jpeg") == "JPEG")
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: "photo.hif") == "HEIF")
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: "photo.webp") == "WebP")
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: "notes.xyz") == "XYZ")
    }

    @Test func neverShowsAReverseDNSIdentifierForAKnownType() {
        let name = FileFormatName.name(uniformTypeIdentifier: "public.jpeg", filename: nil)
        #expect(name == "JPEG")
        #expect(FileFormatName.name(uniformTypeIdentifier: nil, filename: nil) == nil)
        #expect(FileFormatName.name(uniformTypeIdentifier: "", filename: "") == nil)
    }
}
