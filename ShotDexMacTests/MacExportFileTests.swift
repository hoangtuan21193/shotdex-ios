import CoreGraphics
import Foundation
import ImageIO
@testable import ShotDex
import ShotDexKit
import Testing
import UniformTypeIdentifiers

/// FS-18.03 §4: Save and Export writes a file from a photo's own file and its
/// stored edit, with no editor open, and never over an original.
@Suite struct MacExportFileTests {
    private actor PhotosInbox {
        private(set) var names: [String] = []
        private(set) var pictures: [CGImage] = []
        func take(_ file: URL, _ name: String) throws {
            names.append(name)
            pictures.append(try MacExportFileTests.decoded(file))
        }
    }

    private struct Refused: Error {}

    private static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MacExportFileTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A plain mid-grey photo.
    private static func photo(_ name: String, in folder: URL, width: Int = 600, height: Int = 400) throws -> URL {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let url = folder.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    private static func decoded(_ url: URL) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        // Decoded now: the file may be gone by the time its pixels are read.
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary))
    }

    /// The brightest red value in the bottom (or top) third.
    private static func brightest(_ image: CGImage, bottom: Bool) -> UInt8 {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let rows = bottom ? (height * 2 / 3)..<height : 0..<(height / 3)
        return rows.flatMap { y in stride(from: y * width * 4, to: (y + 1) * width * 4, by: 4).map { bytes[$0] } }.max() ?? 0
    }

    private static var watermark: WatermarkStamp {
        var text = PhotoOverlay.text()
        text.text = "© TEST"
        text.size = 0.1
        return WatermarkStamp(preset: SignaturePreset(id: UUID(), name: "Test", createdAt: Date(), layers: [text], sourceAspect: 1.5),
                              placement: WatermarkPlacement(anchor: .bottomRight, margin: 0.03, size: 0.12, opacity: 1))
    }

    private static func request(_ output: MacExportOutput, folder: URL? = nil, mode: FileExportMode = .currentVersion,
                                policy: FileExportConflictPolicy = .keepBoth, watermark: WatermarkStamp? = nil) -> MacExportRequest {
        MacExportRequest(output: output, mode: mode, version: .edited, preset: .original, format: .jpeg, quality: 0.9,
                         colorSpace: .original, metadata: .all, template: FileNameTemplate("{original}"), policy: policy,
                         dateFolders: false, folder: folder, folderTitle: "", watermark: watermark)
    }

    private static func item(_ url: URL) -> FileExportItem {
        FileExportItem(id: "p", filename: url.lastPathComponent, captureDate: Date(timeIntervalSince1970: 1_790_000_000), camera: nil, lens: nil,
                       kind: .photo, files: [FileExportSourceFile(key: "photo", filename: url.lastPathComponent, role: .photo, isRAW: false)],
                       pixelWidth: 600, pixelHeight: 400)
    }

    private static func picture(_ url: URL, recipe: PhotoEditRecipe = .identity, homeFile: URL?) async throws -> MacExportPicture {
        MacExportPicture(info: try await PhotoRenderService().inspectSource(at: url), recipe: recipe, homeFile: homeFile)
    }

    private static let noPhotos: MacExportFile.AddToPhotos = { _, _ in Issue.record("Photos was written to") }

    @Test func aFolderPhotoIsExportedWithItsEditAndWatermark() async throws {
        let home = try Self.folder(), out = try Self.folder()
        defer { for folder in [home, out] { try? FileManager.default.removeItem(at: folder) } }
        let url = try Self.photo("A.jpg", in: home)
        let before = try Data(contentsOf: url)
        var edit = PhotoEditRecipe.identity
        edit.crop.quarterTurns = 1
        let note = await MacExportFile.write(Self.request(.files, folder: out, watermark: Self.watermark), item: Self.item(url),
                                             picture: try await Self.picture(url, recipe: edit, homeFile: url),
                                             renderer: PhotoRenderService(), addToPhotos: Self.noPhotos)
        guard case .written(let file) = note else { Issue.record("\(note)"); return }
        let image = try Self.decoded(file)
        #expect(file.lastPathComponent == "A.jpg" && image.width == 400 && image.height == 600)
        #expect(Self.brightest(image, bottom: true) > 200 && Self.brightest(image, bottom: false) < 120)
        #expect(try Data(contentsOf: url) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path) == ["A.jpg"])
    }

    @Test func aCopyOfAFolderPhotoGoesBesideItsFile() async throws {
        let home = try Self.folder(), temporary = try Self.folder()
        defer { for folder in [home, temporary] { try? FileManager.default.removeItem(at: folder) } }
        let original = try Self.photo("A.jpg", in: home)
        // The picture read is Photos' edited one, elsewhere: the copy still goes home.
        let read = try Self.photo("FullSizeRender.jpg", in: temporary)
        let note = await MacExportFile.write(Self.request(.copy), item: Self.item(original),
                                             picture: try await Self.picture(read, homeFile: original),
                                             renderer: PhotoRenderService(), addToPhotos: Self.noPhotos)
        guard case .written(let file) = note else { Issue.record("\(note)"); return }
        #expect(file.lastPathComponent == "A (edited).jpg" && MacExportFile.sameItem(file.deletingLastPathComponent(), home))
        #expect(try FileManager.default.contentsOfDirectory(atPath: temporary.path) == ["FullSizeRender.jpg"])
    }

    @Test func aCopyOfAPhotosPictureIsAddedToPhotos() async throws {
        let temporary = try Self.folder()
        defer { try? FileManager.default.removeItem(at: temporary) }
        let read = try Self.photo("A.jpg", in: temporary)
        let inbox = PhotosInbox()
        let picture = try await Self.picture(read, homeFile: nil)
        let request = Self.request(.copy, watermark: Self.watermark)
        let note = await MacExportFile.write(request, item: Self.item(read), picture: picture, renderer: PhotoRenderService()) { try await inbox.take($0, $1) }
        #expect(note == .addedToPhotos("A (edited).jpg"))
        #expect(await inbox.names == ["A (edited).jpg"])
        let image = try #require(await inbox.pictures.first)
        #expect(Self.brightest(image, bottom: true) > 200)
        #expect(try FileManager.default.contentsOfDirectory(atPath: temporary.path) == ["A.jpg"])

        let refused = await MacExportFile.write(request, item: Self.item(read), picture: picture, renderer: PhotoRenderService()) { _, _ in throw Refused() }
        guard case .failed(let words) = refused else { Issue.record("\(refused)"); return }
        #expect(words.contains("Photos"))
    }

    /// Replace into the photo's own folder still numbers the name: neither
    /// the original nor the JPEG its camera wrote beside a RAW is replaced.
    @Test func replaceNeverTakesAnOriginal() async throws {
        let home = try Self.folder()
        defer { try? FileManager.default.removeItem(at: home) }
        let url = try Self.photo("A.jpg", in: home)
        let before = try Data(contentsOf: url)
        let raw = home.appendingPathComponent("A.RAF")
        try before.write(to: raw)
        for file in [url, raw] {
            let picture = try await Self.picture(url, homeFile: file)
            let request = Self.request(.files, folder: home, policy: .replace)
            #expect(MacExportFile.clashes(request, item: Self.item(file), picture: picture) == 0)
            let note = await MacExportFile.write(request, item: Self.item(file), picture: picture, renderer: PhotoRenderService(), addToPhotos: Self.noPhotos)
            guard case .written(let written) = note else { Issue.record("\(note)"); return }
            #expect(written.lastPathComponent.hasPrefix("A (") && written.pathExtension == "jpg")
        }
        #expect(try Data(contentsOf: url) == before)
        #expect(try Data(contentsOf: raw) == before)
    }

    @Test func theUnmodifiedOriginalIsTheSameBytes() async throws {
        let home = try Self.folder(), out = try Self.folder()
        defer { for folder in [home, out] { try? FileManager.default.removeItem(at: folder) } }
        let url = try Self.photo("A.jpg", in: home)
        let request = Self.request(.files, folder: out, mode: .unmodifiedOriginal)
        #expect(request.source == .original)
        _ = await MacExportFile.write(request, item: Self.item(url), picture: try await Self.picture(url, homeFile: url),
                                      renderer: PhotoRenderService(), addToPhotos: Self.noPhotos)
        #expect(try Data(contentsOf: out.appendingPathComponent("A.jpg")) == Data(contentsOf: url))
    }

    /// The size said in the sheet is the size written.
    @Test func thePixelSizeFollowsTheTurn() async throws {
        let home = try Self.folder()
        defer { try? FileManager.default.removeItem(at: home) }
        let info = try await PhotoRenderService().inspectSource(at: try Self.photo("A.jpg", in: home))
        var crop = PhotoEditRecipe.identity.crop
        #expect(MacExportModel.pixelSize(of: info, crop: crop, preset: .original) == CGSize(width: 600, height: 400))
        crop.quarterTurns = 1
        #expect(MacExportModel.pixelSize(of: info, crop: crop, preset: .original) == CGSize(width: 400, height: 600))
    }

    /// One Save and Export at a time; its note stays after the sheet is gone.
    @MainActor @Test func oneExportRunsAtATime() async throws {
        let exports = MacExportActivity()
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        #expect(exports.exportPhoto(title: "", detail: "", name: "A") {
            for await _ in stream { break }
            return .addedToPhotos("A")
        })
        #expect(!exports.exportPhoto(title: "", detail: "", name: "B") { .addedToPhotos("B") })
        continuation.yield()
        while exports.isExportingPhoto { try await Task.sleep(for: .milliseconds(5)) }
        #expect(exports.photoNote == .addedToPhotos("A"))
        exports.dismissPhotoNote()
        #expect(exports.photoNote == nil)
    }

    /// Quit's question is about a file under way: Save and Export or Resize
    /// (FS-18.03 §4). Stop and Quit stops both and waits until they are out.
    @MainActor @Test func quitWaitsForTheExportsItStops() async throws {
        let exports = MacExportActivity()
        #expect(!exports.isWriting)
        var isCleanedUp = false
        #expect(exports.exportPhoto(title: "", detail: "", name: "A") {
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            isCleanedUp = true
            return .skipped("A")
        })
        var stopsResize = false
        let resize = exports.begin(title: "", detail: "", name: "", isResize: true) { stopsResize = true }
        let ending = Task {
            while !stopsResize { try? await Task.sleep(for: .milliseconds(5)) }
            exports.finish(resize, title: "", detail: "", failed: false)
        }
        #expect(exports.isWriting && exports.isResizing)
        await exports.stopAll()
        await ending.value
        #expect(isCleanedUp && stopsResize)
        #expect(!exports.isWriting)
    }

    /// Compress Videos, a collage and a panorama have their own page and no
    /// row in Activity: Quit asks about them too.
    @MainActor @Test func quitWaitsForAPagesOwnWork() async {
        let exports = MacExportActivity()
        let work = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) } }
        exports.hold(isVideo: true, stop: { work.cancel() }, until: { await work.value })
        #expect(exports.isWriting && exports.isOnlyCompressing && exports.runs.isEmpty)
        exports.hold(stop: {}, until: {})
        #expect(!exports.isOnlyCompressing)
        await exports.stopAll()
        #expect(work.isCancelled && !exports.isWriting)
    }

    /// A run that never answers does not hold the quit for good.
    @MainActor @Test func quitDoesNotWaitForever() async {
        let exports = MacExportActivity()
        _ = exports.begin(title: "", detail: "", name: "") {}
        await exports.stopAll(limit: .milliseconds(60))
        #expect(!exports.isWriting)
    }
}
