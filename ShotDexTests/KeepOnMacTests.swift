import CoreGraphics
import Foundation
import GRDB
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ShotDex

/// Keep on This Mac (intent 2026-10-19-keep-offline Q7, INTENTS_LOOP row 25):
/// which photos it takes, what the sheet says about the rest, and how a
/// drive or server copy becomes a kept file. The Mac runs this code; the
/// tests run on iOS, where the same files build.
/// Main actor: `PhotoMarksStoreTests.record` is main-actor isolated.
@MainActor
@Suite(.serialized)
struct KeepOnMacTests {

    // MARK: Which photos

    @Test func onlyPhotosAwayFromThisMacAreKeepable() {
        #expect(KeepEligibility.isKeepableOnMac(sourceKinds: ["server"]))
        #expect(KeepEligibility.isKeepableOnMac(sourceKinds: ["drive"]))
        #expect(KeepEligibility.isKeepableOnMac(sourceKinds: ["drive", "server"]))
        // A copy in Photos Library or a folder on this Mac: already here.
        #expect(!KeepEligibility.isKeepableOnMac(sourceKinds: ["photos", "server"]))
        #expect(!KeepEligibility.isKeepableOnMac(sourceKinds: ["drive", "folder"]))
        #expect(!KeepEligibility.isKeepableOnMac(sourceKinds: ["photos"]))
        // No copy known: nothing to fetch it from.
        #expect(!KeepEligibility.isKeepableOnMac(sourceKinds: []))
    }

    /// Of a selection of six: two only on the NAS (one a video), one only on
    /// the drive, one also in Photos, one in a folder here, one kept already.
    /// The sheet keeps three, says two are here and one is kept, and names no
    /// single source because the three come from two.
    @Test func theSelectionSaysWhatItLeavesOut() throws {
        let database = try AppDatabase.makeEmpty()
        try seed(database, copies: [
            ("nas1", "nas"), ("nas2", "nas"), ("t7", "drive"),
            ("both", "nas"), ("both", "photos"), ("here", "folder"), ("kept", "nas"),
        ])
        try MetadataStore(database: database).saveBatch(["nas1", "nas2"].map { PhotoMarksStoreTests.record($0) }, cursorAssetId: nil)
        try database.writer.write { db in
            try db.execute(sql: "UPDATE photo_metadata SET mediaType = 2 WHERE assetId = 'nas2'")
            // The index write also records a Photos copy for each row; these two
            // are NAS-only photos, so that copy goes (else they count as on this Mac).
            try db.execute(sql: "DELETE FROM photo_copies WHERE sourceId = ? AND photoId IN ('nas1', 'nas2')",
                           arguments: [PhotoLibrarySource.id])
        }
        try KeptStore(database: database).add([KeptItem(id: "kept", isVideo: false, quality: .viewingCopy, albumId: nil)])

        let selection = try KeepSelectionQueries(database: database).read(["nas1", "nas2", "t7", "both", "here", "kept", "nas1"])

        #expect(selection.keepable == ["nas1", "nas2", "t7"])
        #expect(selection.videoIds == ["nas2"])
        #expect(selection.alreadyLocal == 2)
        #expect(selection.alreadyKept == 1)
        #expect(selection.sourceName == nil)
    }

    @Test func oneSourceIsNamed() throws {
        let database = try AppDatabase.makeEmpty()
        try seed(database, copies: [("a", "nas"), ("b", "nas"), ("c", "photos")])

        let selection = try KeepSelectionQueries(database: database).read(["a", "b", "c"])

        #expect(selection.keepable == ["a", "b"])
        #expect(selection.sourceName == "NAS Home")
        #expect(selection.alreadyLocal == 1)
    }

    // MARK: The kept file

    @Test func anOriginalIsCopiedAsItIs() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "DSC01234.JPG")
        try Self.writeJPEG(width: 640, height: 480, to: source)
        let work = folder.appending(path: "work", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let item = KeptItem(id: "p", isVideo: false, quality: .original, albumId: nil)
        let result = try await KeptCopyFetcher.finish(from: source, item: item, into: work)

        #expect(result.name == "DSC01234.JPG")
        #expect(try Data(contentsOf: result.url) == Data(contentsOf: source))
        // The source is the user's: it stays.
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func aViewingCopyIsDrawnAt2732() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "IMG_0001.JPG")
        try Self.writeJPEG(width: 4000, height: 3000, to: source)
        let work = folder.appending(path: "work", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let item = KeptItem(id: "p", isVideo: false, quality: .viewingCopy, albumId: nil)
        let result = try await KeptCopyFetcher.finish(from: source, item: item, into: work)

        #expect(result.name == "IMG_0001.heic")
        let image = try #require(CGImageSourceCreateWithURL(result.url as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == KeepQuality.viewingLongSide)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 2049)
    }

    /// A drive that is unplugged (its folder cannot be opened) fails with a
    /// reason the page can say, and nothing is written.
    @Test func anUnpluggedDriveSaysSo() async throws {
        let database = try AppDatabase.makeEmpty()
        try seed(database, copies: [("t7", "drive")])
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fetcher = Self.fetcher(database, freeSpace: 500_000_000_000)

        await #expect(throws: KeptCopyFailure.sourceOffline) {
            _ = try await fetcher.fetch(KeptItem(id: "t7", isVideo: false, quality: .original, albumId: nil), into: folder) { _ in }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    /// Under the headroom nothing starts (`DeviceSpaceCheck`, 1 GB).
    @Test func aFullDiskStartsNothing() async throws {
        let database = try AppDatabase.makeEmpty()
        try seed(database, copies: [("a", "nas")])
        let fetcher = Self.fetcher(database, freeSpace: 200_000_000)

        await #expect(throws: KeptCopyFailure.notEnoughSpace) {
            _ = try await fetcher.fetch(KeptItem(id: "a", isVideo: false, quality: .viewingCopy, albumId: nil),
                                        into: FileManager.default.temporaryDirectory) { _ in }
        }
    }

    /// A photo whose only copy is in Photos is not this fetcher's.
    @Test func aPhotosItemIsNotFetchedHere() async throws {
        let database = try AppDatabase.makeEmpty()
        try seed(database, copies: [("a", "photos")])
        let fetcher = Self.fetcher(database, freeSpace: 500_000_000_000)

        await #expect(throws: KeptCopyFailure.unavailable) {
            _ = try await fetcher.fetch(KeptItem(id: "a", isVideo: false, quality: .viewingCopy, albumId: nil),
                                        into: FileManager.default.temporaryDirectory) { _ in }
        }
    }

    // MARK: Fixtures

    /// Sources `nas` (server "NAS Home"), `drive` ("T7 RAW Archive", a
    /// bookmark that opens nothing), `folder` ("2026 Japan") and `photos`;
    /// one copy per (photo, source).
    private func seed(_ database: AppDatabase, copies: [(photo: String, source: String)]) throws {
        try database.writer.write { db in
            for (id, kind, name) in [("nas", "server", "NAS Home"), ("drive", "drive", "T7 RAW Archive"),
                                     ("folder", "folder", "2026 Japan"), ("photos", "photos", "Photos Library")] {
                try db.execute(sql: "INSERT OR REPLACE INTO sources (id, kind, name, bookmark, createdAt) VALUES (?, ?, ?, ?, 1)",
                               arguments: [id, kind, name, kind == "drive" || kind == "folder" ? Data([0, 1, 2]) : nil])
            }
            for (index, copy) in copies.enumerated() {
                let kind = switch copy.source { case "nas": "server"; case "photos": "photos"; default: "file" }
                try db.execute(sql: "INSERT OR IGNORE INTO photos (id, createdAt) VALUES (?, 1)", arguments: [copy.photo])
                try db.execute(sql: """
                    INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """, arguments: ["c\(index)", copy.photo, copy.source, kind,
                                     kind == "photos" ? copy.photo : nil,
                                     kind == "photos" ? nil : "Kyoto/\(copy.photo).ARW",
                                     kind == "photos" ? nil : "kyoto/\(copy.photo).arw"])
            }
        }
    }

    private static func fetcher(_ database: AppDatabase, freeSpace: Int64) -> KeptCopyFetcher {
        KeptCopyFetcher(openCopies: OpenCopyQueries(database: database),
                        folderRoots: FolderSourceRoots(database: database),
                        serverLoader: ServerOriginalLoader(database: database,
                                                           servers: FileServerStore(database: database, passwords: InMemoryPasswordStore())),
                        freeSpace: { freeSpace })
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "KeepOnMac-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A gradient JPEG — no faces.
    static func writeJPEG(width: Int, height: Int, to url: URL) throws {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  colors: [CGColor(red: 0.2, green: 0.35, blue: 0.6, alpha: 1), CGColor(red: 0.9, green: 0.7, blue: 0.5, alpha: 1)] as CFArray,
                                  locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}
