import CryptoKit
import Foundation
import GRDB
import ImageIO
@testable import ShotDex
import ShotDexKit
import Testing
import UniformTypeIdentifiers

/// FS-05 on the Mac: the layers its page makes, their Undo, the photo's own
/// values in a text, and a folder photo's copy. A temporary folder and a
/// database of its own; never the Photos library.
@MainActor
@Suite(.serialized) struct MacMarkupTests {
    @MainActor private struct Bench {
        let folder: URL
        let database: AppDatabase
        let sourceId: String
        let photoId: String
        let model: MarkupModel
        var original: URL { folder.appending(path: "DSCF4127.jpg") }

        static func make() async throws -> Bench {
            let folder = FileManager.default.temporaryDirectory.appending(path: "MacMarkup-\(UUID().uuidString)/2026 Japan", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try picture().write(to: folder.appending(path: "DSCF4127.jpg"))
            let database = try AppDatabase.makeEmpty()
            let sourceId = try SourceStore(database: database).addFolder(name: "2026 Japan", bookmark: Data(), includesSubfolders: true,
                                                                         pairsRawAndJpeg: true)
            try index(folder, sourceId, database)
            let photoId = try #require(try await database.reader.read { try String.fetchOne($0, sql: "SELECT id FROM photos") })
            let service = PhotoEditingService(temporaryRoot: folder.deletingLastPathComponent())
            service.savedFileRecipe = { _ in nil }
            service.readsWholeFileRecipe = { _ in true }
            let metadata = try LibraryQueries(database: database).metadata(assetId: photoId)
            let model = MarkupModel(origin: .fileCopy(FileCopyPhoto(photoId: photoId, url: folder.appending(path: "DSCF4127.jpg"))),
                                    service: service, metadata: metadata)
            await model.load()
            return Bench(folder: folder, database: database, sourceId: sourceId, photoId: photoId, model: model)
        }

        static func index(_ folder: URL, _ sourceId: String, _ database: AppDatabase) throws {
            let composer = MetadataComposer(sensorLookup: SensorLookup(records: [], customMappings: []))
            _ = try FolderSourceIndexer(database: database, composer: composer)
                .index(sourceId: sourceId, root: folder, includesSubfolders: true, pairsRawAndJpeg: true)
        }

        /// The files of the library's rows.
        func names() throws -> [String] {
            try database.reader.read { try String.fetchAll($0, sql: "SELECT originalFilename FROM photo_metadata ORDER BY originalFilename") }
        }

        func clean() {
            model.close()
            try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
        }

        /// 600 × 400, one grey, from an X-T5 at 56 mm f/1.4.
        static func picture() throws -> Data {
            let context = try #require(CGContext(data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(CGColor(gray: 0.3, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
            let data = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, try #require(context.makeImage()), [
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:09:28 16:42:10",
                                                 kCGImagePropertyExifFocalLength: 56, kCGImagePropertyExifFNumber: 1.4],
                kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "FUJIFILM", kCGImagePropertyTIFFModel: "X-T5"],
            ] as CFDictionary)
            try #require(CGImageDestinationFinalize(destination))
            return data as Data
        }
    }

    private static func pixels(_ url: URL) throws -> [UInt8] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    /// Only what the Mac can draw has a button: no pen, highlighter or signature.
    @Test func theAddTilesAreTheMacsLayers() {
        #expect(MacMarkupInspector.Kind.allCases.map(\.rawValue)
            == ["text", "image", "rectangle", "oval", "speechBubble", "arrow", "line", "magnifier"])
    }

    /// Each kind is one layer, picked, and one Undo step; Redo brings it back.
    @Test func everyKindAddsAndUndoes() async throws {
        let bench = try await Bench.make()
        defer { bench.clean() }
        let model = bench.model
        #expect(model.loadFailure == nil && model.preview != nil && !model.hasChanges)
        let adds: [() -> Void] = [
            { model.addText(); model.commitText("Seljalandsfoss") }, { model.addImage(id: UUID(), assetIdentifier: nil) },
            { model.addShape(.rectangle) }, { model.addShape(.oval) }, { model.addShape(.speechBubble) },
            { model.addShape(.arrow) }, { model.addShape(.line) }, { model.addMagnifier() },
        ]
        for (index, add) in adds.enumerated() {
            add()
            #expect(model.recipe.overlays.count == index + 1)
            #expect(model.selectedLayerID == model.recipe.overlays.last?.id)
        }
        let all = model.recipe.overlays.map(\.id)
        for count in (0..<adds.count).reversed() {
            model.undo()
            #expect(model.recipe.overlays.map(\.id) == Array(all.prefix(count)))
        }
        #expect(!model.canUndo && !model.hasChanges)
        for _ in adds { model.redo() }
        #expect(model.recipe.overlays.map(\.id) == all && !model.canRedo)
    }

    /// AC-50, AC-51: the list says the camera, the layer keeps `{camera}`.
    @Test func theListReadsTheValues() async throws {
        let bench = try await Bench.make()
        defer { bench.clean() }
        bench.model.addText()
        bench.model.commitText("{camera} · {focal} · {aperture}")
        let layer = try #require(bench.model.selectedLayer)
        #expect(layer.text == "{camera} · {focal} · {aperture}")
        let detail = MacMarkupWords.detail(layer, text: bench.model.resolved(layer.text), shortEdgePixels: bench.model.shortEdgePixels)
        #expect(detail.hasPrefix("X-T5 · 56mm · f/1.4 · "))
        #expect(bench.model.numberedName(of: layer) == "Text 1")
    }

    /// AC-51: `{camera}` is drawn as "X-T5" in the file, not as typed.
    @Test func theSavedFileHasTheValues() async throws {
        let bench = try await Bench.make()
        defer { bench.clean() }
        var files: [URL] = []
        for words in ["{camera}", "X-T5", "{camera"] {
            bench.model.addText()
            bench.model.commitText(words)
            guard case .file(let url)? = await bench.model.saveCopy(format: .jpeg, metadata: .all)?.result else {
                Issue.record("not saved: \(bench.model.errorMessage ?? "-")")
                return
            }
            files.append(url)
            bench.model.undo()
        }
        let drawn = try files.map(Self.pixels), plain = try Self.pixels(bench.original)
        #expect(drawn[0] == drawn[1])
        #expect(drawn[0] != drawn[2] && drawn[0] != plain)
    }

    /// AC-88: the copy is a file beside the original and a photo of its own
    /// once the folder is read; the original's bytes stay.
    @Test func aFolderCopyIsAPhotoOfItsOwn() async throws {
        let bench = try await Bench.make()
        defer { bench.clean() }
        #expect(!bench.model.canChangePhoto && !bench.model.isInPhotos)
        let before = SHA256.hash(data: try Data(contentsOf: bench.original))
        bench.model.addShape(.rectangle)
        guard case .file(let url)? = await bench.model.saveCopy(format: .heic, metadata: .noLocation)?.result else {
            Issue.record("not saved: \(bench.model.errorMessage ?? "-")")
            return
        }
        #expect(url.deletingLastPathComponent().lastPathComponent == "2026 Japan")
        #expect(url.lastPathComponent == "DSCF4127 (edited).heic")
        try Bench.index(bench.folder, bench.sourceId, bench.database)
        #expect(try bench.names() == ["DSCF4127 (edited).heic", "DSCF4127.jpg"])
        #expect(SHA256.hash(data: try Data(contentsOf: bench.original)) == before)
        // The viewer reads the copy's file and draws it as it is.
        #expect(MacViewerPhoto.read(url, maxPixel: 0)?.width == 600)
    }
}
