import CoreGraphics
import Foundation
import GRDB
import ImageIO
import os
import ShotDexKit
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import ShotDex

/// The turn of a photo whose edit is kept in ShotDex, on screen and on the
/// way out (FS-02.04 §9d, AC-19…AC-21).
@Suite(.serialized)
struct PhotoTurnsTests {
    /// Corner colours clockwise from the top left, 40×20: a turn moves them round.
    private static let corners = ["red", "green", "blue", "white"]

    private static func picture() -> CGImage {
        let context = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let colors: [(CGFloat, CGFloat, CGFloat)] = [(1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 1)]
        let origins = [CGPoint(x: 0, y: 10), CGPoint(x: 20, y: 10), CGPoint(x: 20, y: 0), CGPoint(x: 0, y: 0)]
        for (color, origin) in zip(colors, origins) {
            context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
            context.fill(CGRect(origin: origin, size: CGSize(width: 20, height: 10)))
        }
        return context.makeImage()!
    }

    /// The corners as drawn, clockwise from the top left.
    private static func corners(_ image: CGImage) -> [String] {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let points = [(width / 4, height / 4), (width * 3 / 4, height / 4), (width * 3 / 4, height * 3 / 4), (width / 4, height * 3 / 4)]
        return points.map { x, y in
            let i = (y * width + x) * 4
            switch (bytes[i] > 128, bytes[i + 1] > 128, bytes[i + 2] > 128) {
            case (true, false, false): return "red"
            case (false, true, false): return "green"
            case (false, false, true): return "blue"
            case (true, true, true): return "white"
            default: return "?"
            }
        }
    }

    private static func turned(_ turns: Int) -> [String] { (0..<4).map { corners[($0 - turns + 4) % 4] } }

    /// A file as any app shows it: its orientation tag applied.
    private static func shown(_ url: URL) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary))
    }

    private static func write(_ type: UTType, to url: URL, orientation: Int = 1) throws {
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, picture(), [
            kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 1,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifISOSpeedRatings: [400]],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 35.6, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 139.7, kCGImagePropertyGPSLongitudeRef: "E"],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }

    private static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Turns-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func recipe(_ turns: Int) -> PhotoEditRecipe {
        var recipe = PhotoEditRecipe.identity
        recipe.crop.quarterTurns = turns
        return recipe
    }

    // MARK: AC-19 — on screen

    @Test(arguments: 0..<4) func thePictureTurnsClockwise(_ turns: Int) throws {
        #expect(Self.corners(QuarterTurn.image(Self.picture(), turns: turns)) == Self.turned(turns))
        // The one the grid and the viewer draw: the same pixels under another orientation.
        let image = QuarterTurn.image(UIImage(cgImage: Self.picture()), turns: turns)
        #expect(image.size == QuarterTurn.size(CGSize(width: 40, height: 20), turns: turns))
        let drawn = UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }
        #expect(Self.corners(try #require(drawn.cgImage)) == Self.turned(turns))
        // Mirrored pictures turn the same way.
        let mirrored = UIImage(cgImage: Self.picture(), scale: 1, orientation: .leftMirrored)
        let flat = UIGraphicsImageRenderer(size: mirrored.size).image { _ in mirrored.draw(at: .zero) }
        let twice = QuarterTurn.image(mirrored, turns: turns)
        let twiceDrawn = UIGraphicsImageRenderer(size: twice.size).image { _ in twice.draw(at: .zero) }
        #expect(Self.corners(try #require(twiceDrawn.cgImage)) == Self.corners(QuarterTurn.image(try #require(flat.cgImage), turns: turns)))
    }

    /// A black-and-white scan turns too: its grey colour space does not fit an RGB bitmap.
    @Test func aGreyPictureTurns() throws {
        let context = try #require(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let turned = QuarterTurn.image(try #require(context.makeImage()), turns: 1)
        #expect(turned.width == 20 && turned.height == 40)
    }

    /// Match iPad Zoom asks PhotoKit for the region of the photo before its turn.
    @Test func aRegionIsFoundInTheUnturnedPicture() {
        // The top right of the picture turned clockwise was its top left.
        let region = QuarterTurn.unturned(CGRect(x: 0.75, y: 0, width: 0.25, height: 0.5), turns: 1)
        #expect(region == CGRect(x: 0, y: 0, width: 0.5, height: 0.25))
        #expect(QuarterTurn.unturned(CGRect(x: 0, y: 0, width: 0.25, height: 0.5), turns: 2) == CGRect(x: 0.75, y: 0.5, width: 0.25, height: 0.5))
    }

    /// Read from the library; a Photos-only photo is left to Photos; a turn
    /// made meanwhile, and the ones to draw again, are told.
    @MainActor @Test func turnsAreReadAndFollowed() async throws {
        let database = try AppDatabase.makeEmpty(), store = PhotoRecipeStore(database: database)
        try store.save(Self.recipe(1), photoId: "file")
        try store.save(Self.recipe(2), photoId: "photos")
        try await database.writer.write { db in
            let source = try #require(try String.fetchOne(db, sql: "SELECT id FROM sources WHERE kind = 'photos'"))
            try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId) VALUES ('c', 'photos', ?, 'photos', 'photos')", arguments: [source])
        }
        let turns = PhotoTurns()
        var changed: [String] = []
        turns.onChange = { changed += $0 }
        await turns.reload(database)
        #expect(turns.turns == ["file": 1])
        #expect(changed == ["file"])

        async let reading: Void = turns.reload(database)
        await Task.yield()
        turns.set("file", recipe: Self.recipe(2))
        await reading
        #expect(turns.turns(of: "file") == 2, "a turn made during a read stays")
        turns.set("file", recipe: nil)
        #expect(turns.turns.isEmpty)
        #expect(changed == ["file", "file", "file"])
        await turns.reload(database)
        #expect(turns.turns == ["file": 1], "a sidecar's turn comes in with the next read")
    }

    // MARK: AC-20 — share

    /// Only the orientation tag changes: pixels, GPS and exposure stay.
    @Test(arguments: [UTType.jpeg, .heic, .png, .tiff], [1, 6]) func aFileLeavesTurnedAndWhole(_ type: UTType, orientation: Int) throws {
        guard type != .heic || KitExportRenderer.supportsHEICEncoding else { return }
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A.\(type.preferredFilenameExtension ?? "img")")
        try Self.write(type, to: file, orientation: orientation)
        let before = try Data(contentsOf: file)
        let out = folder.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let written = try TurnedPhotoFile.write(file, turns: 1, in: out)
        #expect(written.lastPathComponent == file.lastPathComponent)
        #expect(Self.corners(try Self.shown(written)) == Self.turned(orientation == 6 ? 2 : 1))
        #expect(MetadataFixture.dictionary(kCGImagePropertyGPSDictionary, of: written) != nil)
        #expect((MetadataFixture.dictionary(kCGImagePropertyExifDictionary, of: written)?[kCGImagePropertyExifISOSpeedRatings] as? [Int]) == [400])
        #expect(try Data(contentsOf: file) == before, "the original is only read")
    }

    /// Folder photos: as they are, or the turned copy; one that cannot be turned or reached is named, never sent unturned.
    @Test func folderPhotosAreGathered() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let plain = folder.appendingPathComponent("A.jpg"), broken = folder.appendingPathComponent("B.jpg")
        try Self.write(.jpeg, to: plain)
        try Data("not a photo".utf8).write(to: broken)
        let prepared = PhotoShareSheet.gatherFiles([(plain, "A.jpg", 0), (plain, "A.jpg", 3), (broken, "B.jpg", 1), (nil, "Unplugged.jpg", 0)])
        defer { prepared.removeFiles() }
        #expect(prepared.items.count == 2)
        #expect(prepared.items.first as? URL == plain)
        let turned = try #require(prepared.items.last as? URL)
        #expect(turned != plain && turned.lastPathComponent == "A.jpg")
        #expect(Self.corners(try Self.shown(turned)) == Self.turned(3))
        #expect(prepared.failed == ["B.jpg", "Unplugged.jpg"])
    }

    /// A photo also in Photos: turned at every level, what the level removes gone.
    @Test(arguments: MetadataLevel.allCases) func aLibraryShareIsTurnedAtEveryLevel(_ level: MetadataLevel) async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A.jpg")
        try Self.write(.jpeg, to: file)
        let pipeline = ShareExportPipeline(reader: LocalFileShareReader(files: ["A": file]),
                                           folder: try ShareExportPipeline.makeFolder(in: folder), level: level)
        let result = await pipeline.export([ShareSource(id: "A", kind: .photo, filename: "A.jpg").turned(1)])
        let written = try #require(result.files.first)
        #expect(Self.corners(try Self.shown(written)) == Self.turned(1))
        #expect((MetadataFixture.dictionary(kCGImagePropertyGPSDictionary, of: written) != nil) == (level == .all))
        #expect(try FileManager.default.contentsOfDirectory(atPath: written.deletingLastPathComponent().path) == ["A.jpg"])
    }

    /// A RAW's file cannot carry the turn: it leaves as a JPEG, and the share asks nothing about RAW.
    @Test func aTurnedRAWIsAJPEG() async throws {
        let source = ShareSource(id: "R", kind: .raw, filename: "DSC1.ARW", uniformType: "com.sony.arw-raw-image").turned(5)
        #expect(source.kind == .photo && source.filename == "DSC1.jpg" && source.uniformType == UTType.jpeg.identifier)
        #expect(source.quarterTurns == 1)
        #expect(!ShareBatchPlan(sources: [source], level: .noLocation).asksAboutRAW)
        #expect(ShareDragPlan(source: source, level: .all).type == .jpeg)
        let movie = ShareSource(id: "V", kind: .video, filename: "V.MOV")
        #expect(movie.turned(1) == movie)

        guard let raw = RAWFixtures.available(RAWFixtures.sony) else { return }
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pipeline = ShareExportPipeline(reader: LocalFileShareReader(files: ["R": raw]),
                                           folder: try ShareExportPipeline.makeFolder(in: folder), level: .all)
        let plain = folder.appendingPathComponent("plain.jpg")
        try ShareRAWRenderer.renderJPEG(from: raw, to: plain, level: .all)
        let written = try #require(await pipeline.export([source]).files.first)
        let size = try Self.shown(plain), turned = try Self.shown(written)
        #expect(turned.width == size.height && turned.height == size.width)
    }

    // MARK: AC-21 — Export to Files

    /// Current Version is turned; Original and Unmodified Original are as shot.
    @Test func anExportIsTurned() async throws {
        let fixture = ExportFixture()
        defer { fixture.cleanUp() }
        let file = fixture.root.appendingPathComponent("A.jpg")
        try Self.write(.jpeg, to: file)
        let source = try fixture.file("A", "A.jpg", role: .photo, data: Data(contentsOf: file))
        let item = FileExportItem(id: "A", filename: "A.jpg", captureDate: ExportFixture.date(), kind: .photo, files: [source],
                                  pixelWidth: 40, pixelHeight: 20, quarterTurns: 1)
        for (mode, version, turns) in [(FileExportMode.currentVersion, FileExportVersion.edited, 1), (.currentVersion, .original, 0),
                                       (.unmodifiedOriginal, .edited, 0)] {
            try? FileManager.default.removeItem(at: fixture.destination.appendingPathComponent("A.jpg"))
            let report = await fixture.runner().run(FileExportJob(plan: try fixture.plan([item], mode: mode), mode: mode, version: version))
            #expect(report.writtenCount == 1)
            #expect(Self.corners(try Self.shown(fixture.destination.appendingPathComponent("A.jpg"))) == Self.turned(turns), "\(mode) \(version)")
        }
    }
}
