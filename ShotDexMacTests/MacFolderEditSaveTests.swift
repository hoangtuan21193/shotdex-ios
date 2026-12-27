import CryptoKit
import Foundation
import GRDB
import ImageIO
@testable import ShotDex
import ShotDexKit
import Testing
import UniformTypeIdentifiers

/// FS-18.03 §2 — an edit of a folder photo on the Mac (Rotate, or a look made
/// before the photo editor went): kept in the library and in the sidecar
/// beside the file, never in the file (AC-43); Revert to Original takes it
/// out of both (AC-46).
///
/// Everything runs in a temporary folder on a database file of its own: no
/// real photo, no user folder, no Photos library. The "RAW" is a small TIFF
/// named `DSCF4127.RAF`, which is all the indexer and the hash look at.
@Suite struct MacFolderEditSaveTests {
    /// A folder source with one photo, `DSCF4127.RAF`, indexed into a
    /// database file under the same temporary folder.
    struct Fixture {
        let base: URL
        let folder: URL
        let databaseURL: URL
        let database: AppDatabase
        let sourceId: String
        let photoId: String
        let queue: SidecarWriteQueue

        var file: URL { folder.appending(path: "DSCF4127.RAF") }
        var sidecar: URL { folder.appending(path: "DSCF4127.xmp") }
        var store: PhotoRecipeStore { PhotoRecipeStore(database: database) }

        /// The sidecar writer the Mac app builds (`MacDependencies`), with
        /// the folder resolved here instead of through a bookmark. On
        /// regardless of the host's Settings: the switch is not what is tested.
        static func queue(database: AppDatabase, folder: URL, delay: Duration = SidecarWriteQueue.defaultDelay) -> SidecarWriteQueue {
            var writer = SidecarWriter(database: database) { _, path in folder.appending(path: path) }
            writer.isEnabled = { true }
            return SidecarWriteQueue(writer: writer, delay: delay)
        }

        static func make() throws -> Fixture {
            let base = FileManager.default.temporaryDirectory.appending(path: "MacFolderEditSave-\(UUID().uuidString)", directoryHint: .isDirectory)
            let folder = base.appending(path: "2026 Japan", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try MacFolderEditSaveTests.rawStandIn().write(to: folder.appending(path: "DSCF4127.RAF"))
            let databaseURL = base.appending(path: "ShotDex.sqlite")
            let database = try AppDatabase(DatabaseQueue(path: databaseURL.path))
            let sourceId = try SourceStore(database: database).addFolder(name: "2026 Japan", bookmark: Data(), includesSubfolders: true,
                                                                         pairsRawAndJpeg: true)
            let composer = MetadataComposer(sensorLookup: SensorLookup(records: [], customMappings: []))
            _ = try FolderSourceIndexer(database: database, composer: composer)
                .index(sourceId: sourceId, root: folder, includesSubfolders: true, pairsRawAndJpeg: true)
            let photoId = try #require(try database.reader.read { db in try String.fetchOne(db, sql: "SELECT id FROM photos") })
            return Fixture(base: base, folder: folder, databaseURL: databaseURL, database: database, sourceId: sourceId,
                           photoId: photoId, queue: queue(database: database, folder: folder))
        }

        func remove() { try? FileManager.default.removeItem(at: base) }

        /// ⌘Q and open again: a new database connection on the same file.
        func reopened() throws -> AppDatabase {
            try AppDatabase(DatabaseQueue(path: databaseURL.path))
        }
    }

    /// 96×64 pixels of gradient, TIFF-encoded: an image file the indexer
    /// reads, small enough to hash in a blink.
    static func rawStandIn() throws -> Data {
        let width = 96, height = 64
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                bytes[offset] = UInt8(x * 255 / (width - 1))
                bytes[offset + 1] = UInt8(y * 255 / (height - 1))
                bytes[offset + 2] = 96
            }
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                         space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:09:28 16:42:10"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "FUJIFILM", kCGImagePropertyTIFFModel: "X-T5"],
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func sha256(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    /// The recipe the sidecar carries, as another Mac reading the folder
    /// fresh would get it (nil: the sidecar has none).
    static func recipeInSidecar(of folder: URL) throws -> PhotoEditRecipe? {
        let database = try AppDatabase.makeEmpty()
        let sourceId = try SourceStore(database: database).addFolder(name: "2026 Japan", bookmark: Data(), includesSubfolders: true,
                                                                     pairsRawAndJpeg: true)
        let composer = MetadataComposer(sensorLookup: SensorLookup(records: [], customMappings: []))
        _ = try FolderSourceIndexer(database: database, composer: composer)
            .index(sourceId: sourceId, root: folder, includesSubfolders: true, pairsRawAndJpeg: true)
        return try database.reader.read { db in
            try Data.fetchOne(db, sql: "SELECT recipe FROM photo_recipes").map { try JSONDecoder().decode(PhotoEditRecipe.self, from: $0) }
        }
    }

    /// Seven sliders moved: the viewer's "Edited in ShotDex · 7 adjustments".
    static var sevenSettings: PhotoEditRecipe {
        var recipe = PhotoEditRecipe()
        recipe.adjustments.exposure = 0.65
        recipe.adjustments.contrast = 0.12
        recipe.adjustments.highlights = -0.4
        recipe.adjustments.shadows = 0.3
        recipe.adjustments.whites = 0.1
        recipe.adjustments.saturation = -0.2
        recipe.adjustments.vibrance = 0.25
        return recipe
    }

    // MARK: AC-43

    /// Rotate on a folder photo edited earlier, as `MacPhotoRotator` writes it:
    /// the look stays with the turn, in the library after a relaunch and in the
    /// sidecar another Mac reads; the RAF's SHA-256 is what it was, and nothing
    /// but the `.xmp` was added beside it.
    @Test func aTurnKeepsTheLookAndTheRawIsUntouched() async throws {
        let fixture = try Fixture.make()
        defer { fixture.remove() }
        let before = try Self.sha256(fixture.file)
        try fixture.store.save(Self.sevenSettings, photoId: fixture.photoId)

        let turned = try fixture.store.turn(photoId: fixture.photoId, .clockwise)
        await fixture.queue.schedule([fixture.photoId])
        await fixture.queue.flush()

        #expect(turned != Self.sevenSettings)
        #expect(turned.adjustments == Self.sevenSettings.adjustments)
        // ⌘Q, open again: the recipe is read back from the database file.
        #expect(try PhotoRecipeStore(database: try fixture.reopened()).recipe(photoId: fixture.photoId) == turned)
        #expect(try Self.recipeInSidecar(of: fixture.folder) == turned)

        #expect(try Self.sha256(fixture.file) == before)
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.folder.path).sorted()
        #expect(names == ["DSCF4127.RAF", "DSCF4127.xmp"])
    }

    /// Read and Write .xmp Sidecars off: the edit stays in the library, and
    /// nothing is written beside the file.
    @Test func sidecarsOffWritesOnlyTheLibrary() async throws {
        let fixture = try Fixture.make()
        defer { fixture.remove() }
        var writer = SidecarWriter(database: fixture.database) { _, path in fixture.folder.appending(path: path) }
        writer.isEnabled = { false }
        let queue = SidecarWriteQueue(writer: writer, delay: .seconds(3600))

        let turned = try fixture.store.turn(photoId: fixture.photoId, .clockwise)
        await queue.schedule([fixture.photoId])
        await queue.flush()
        #expect(!FileManager.default.fileExists(atPath: fixture.sidecar.path))
        #expect(try fixture.store.recipe(photoId: fixture.photoId) == turned)
    }

    // MARK: AC-46

    /// AC-46: a folder photo edited in seven settings, Revert to Original,
    /// confirmed. The seven are back at their defaults (no recipe — the
    /// viewer's "Edited in ShotDex" has nothing to show); the sidecar holds
    /// no recipe any more, so the edit cannot come back from it; the image
    /// file is the same bytes.
    @MainActor @Test func revertClearsRecipe() async throws {
        let fixture = try Fixture.make()
        defer { fixture.remove() }
        let before = try Self.sha256(fixture.file)
        let recipe = Self.sevenSettings
        try fixture.store.save(recipe, photoId: fixture.photoId)
        await fixture.queue.schedule([fixture.photoId])
        await fixture.queue.flush()
        #expect(try Self.recipeInSidecar(of: fixture.folder) == recipe)

        // The viewer's Revert to Original: `PhotoReverter`, never PhotoKit in a test.
        let reverter = PhotoReverter(database: fixture.database, sidecarQueue: fixture.queue,
                                     photos: .init(isEdited: { _ in false }, revert: { _ in Issue.record("asked Photos") }))
        #expect(MacViewerEditState(await reverter.edits(of: fixture.photoId), keepsRecipe: true) != nil)
        #expect(await reverter.revert(fixture.photoId) == .reverted)
        #expect(MacViewerEditState(await reverter.edits(of: fixture.photoId), keepsRecipe: true) == nil)
        await fixture.queue.flush()

        let store = PhotoRecipeStore(database: try fixture.reopened())
        #expect(try store.recipe(photoId: fixture.photoId) == nil)
        let rows = try await fixture.database.reader.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_recipes") }
        #expect(rows == 0)
        #expect(try Self.recipeInSidecar(of: fixture.folder) == nil)
        #expect(try Self.sha256(fixture.file) == before)
    }

    /// Revert to Original (or a turn), then ⌘Q at once: the sidecar is written
    /// before the app goes, so the old edit cannot come back from it.
    @MainActor @Test func quittingRightAfterAChangeWritesTheSidecar() async throws {
        let fixture = try Fixture.make()
        defer { fixture.remove() }
        // A queue whose beat never comes during the test: only the quit can write.
        let queue = Fixture.queue(database: fixture.database, folder: fixture.folder, delay: .seconds(3600))
        try fixture.store.save(Self.sevenSettings, photoId: fixture.photoId)
        let turned = try fixture.store.turn(photoId: fixture.photoId, .clockwise)
        await queue.schedule([fixture.photoId])
        queue.flushBeforeQuit()
        #expect(try Self.recipeInSidecar(of: fixture.folder) == turned)

        let reverter = PhotoReverter(database: fixture.database, sidecarQueue: queue,
                                     photos: .init(isEdited: { _ in false }, revert: { _ in Issue.record("asked Photos") }))
        #expect(await reverter.revert(fixture.photoId) == .reverted)
        #expect(try Self.recipeInSidecar(of: fixture.folder) == turned)
        queue.flushBeforeQuit()
        #expect(try Self.recipeInSidecar(of: fixture.folder) == nil)
    }
}
