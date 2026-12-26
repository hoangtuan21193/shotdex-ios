import Foundation
import GRDB
import os
import Photos
import ShotDexKit
import Testing
@testable import ShotDex

/// Revert to Original from the viewer (FS-02.04 §9b, AC-12…AC-15).
@MainActor
struct PhotoReverterTests {
    private struct Refused: LocalizedError { var errorDescription: String? { "Photos said no." } }

    /// Photos as the test says, counting the reverts asked of it.
    private static func photos(edited: Bool, asked: OSAllocatedUnfairLock<[String]> = .init(initialState: []),
                               error: (any Error & Sendable)? = nil) -> PhotoReverter.PhotosEdits {
        .init(isEdited: { _ in edited }, revert: { id in
            asked.withLock { $0.append(id) }
            if let error { throw error }
        })
    }

    private static func queue(_ database: AppDatabase) -> SidecarWriteQueue {
        SidecarWriteQueue(writer: SidecarWriter(database: database) { _, _ in nil })
    }

    private static func edited() -> PhotoEditRecipe {
        var recipe = PhotoEditRecipe.identity
        recipe.adjustments.exposure = 0.5
        return recipe
    }

    /// AC-14: a folder photo's row goes, and the edit leaves its sidecar too
    /// — a later read of the folder cannot bring it back.
    @Test func folderPhotoLosesItsRecipeAndItsSidecar() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Revert-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try MetadataFixture.encode(.tiff, options: MetadataFixture.Options()).write(to: root.appendingPathComponent("A.ARW"))
        let database = try AppDatabase.makeEmpty()
        let sourceId = try SourceStore(database: database).addFolder(name: "Trip", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        _ = try FolderSourceIndexer(database: database, composer: FolderSourceIndexTests.composer)
            .index(sourceId: sourceId, root: root, includesSubfolders: true, pairsRawAndJpeg: true)
        let id = try #require(try await database.reader.read { try String.fetchOne($0, sql: "SELECT photoId FROM photo_copies") })
        let queue = SidecarWriteQueue(writer: SidecarWriter(database: database, fileURL: { _, path in root.appendingPathComponent(path) },
                                                            isEnabled: { true }))
        let sidecar = root.appendingPathComponent("A.xmp")
        let store = PhotoRecipeStore(database: database)
        try store.save(Self.edited(), photoId: id)
        await queue.schedule([id])
        await queue.flush()
        #expect(SidecarReader.read(sidecarAt: sidecar)?.recipe != nil)

        let asked = OSAllocatedUnfairLock<[String]>(initialState: [])
        let reverter = PhotoReverter(database: database, sidecarQueue: queue, photos: Self.photos(edited: false, asked: asked))
        #expect(await reverter.edits(of: id) == .init(inPhotos: false, inShotDex: true))
        #expect(await reverter.revert(id) == .reverted)
        await queue.flush()
        #expect(try store.recipe(photoId: id) == nil)
        #expect(SidecarReader.read(sidecarAt: sidecar)?.recipe == nil)
        #expect(await !reverter.edits(of: id).isEdited)
        #expect(asked.withLock { $0 }.isEmpty, "nothing in Photos to revert")
        #expect(!reverter.isBusy)
    }

    /// AC-14: another app rated the photo in its sidecar since ShotDex wrote
    /// it. The stars are taken; the edit still in there does not come back.
    @Test func anEditInASidecarAnotherAppWroteDoesNotComeBack() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Revert-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try MetadataFixture.encode(.tiff, options: MetadataFixture.Options()).write(to: root.appendingPathComponent("A.ARW"))
        let database = try AppDatabase.makeEmpty()
        let sourceId = try SourceStore(database: database).addFolder(name: "Trip", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true)
        _ = try FolderSourceIndexer(database: database, composer: FolderSourceIndexTests.composer)
            .index(sourceId: sourceId, root: root, includesSubfolders: true, pairsRawAndJpeg: true)
        let id = try #require(try await database.reader.read { try String.fetchOne($0, sql: "SELECT photoId FROM photo_copies") })
        let queue = SidecarWriteQueue(writer: SidecarWriter(database: database, fileURL: { _, path in root.appendingPathComponent(path) },
                                                            isEnabled: { true }))
        let sidecar = root.appendingPathComponent("A.xmp"), store = PhotoRecipeStore(database: database)
        try store.save(Self.edited(), photoId: id)
        await queue.schedule([id])
        await queue.flush()
        var patch = XMPPatch()
        patch.rating = .set(4)
        try SidecarWriter.write(patch, to: sidecar)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -5)], ofItemAtPath: sidecar.path)
        #expect(SidecarReader.read(sidecarAt: sidecar)?.recipe != nil)

        let reverter = PhotoReverter(database: database, sidecarQueue: queue, photos: Self.photos(edited: false))
        #expect(await reverter.revert(id) == .reverted)
        let summary = await queue.flush()
        #expect(summary.reread == [id])
        #expect(try !store.hasEdit(photoId: id))
        #expect(SidecarReader.read(sidecarAt: sidecar)?.recipe == nil)
        #expect(SidecarReader.read(sidecarAt: sidecar)?.rating == 4)
    }

    /// AC-12: the row shows only for an edit; a recipe that does not decode
    /// is one, an identity recipe is not.
    @Test func onlyAnEditCountsAsEdited() async throws {
        let database = try AppDatabase.makeEmpty(), store = PhotoRecipeStore(database: database)
        let reverter = PhotoReverter(database: database, sidecarQueue: Self.queue(database), photos: Self.photos(edited: false))
        #expect(await !reverter.edits(of: "p").isEdited)
        let identity = try JSONEncoder().encode(PhotoEditRecipe.identity)
        for (data, isEdit) in [(identity, false), (Data("not a recipe".utf8), true)] {
            try await database.writer.write { db in
                try db.execute(sql: "INSERT OR REPLACE INTO photo_recipes (photoId, recipe, updatedAt) VALUES ('p', ?, 1)", arguments: [data])
            }
            #expect(try store.hasEdit(photoId: "p") == isEdit)
        }
        #expect(await reverter.revert("p") == .reverted)
        #expect(try !store.hasEdit(photoId: "p"))
        let inPhotos = PhotoReverter(database: database, sidecarQueue: Self.queue(database), photos: Self.photos(edited: true))
        #expect(await inPhotos.edits(of: "p") == .init(inPhotos: true, inShotDex: false))
    }

    /// AC-13: an item in Photos is reverted there; one that also has a recipe loses both.
    @Test func photosEditAndRecipeBothGo() async throws {
        let database = try AppDatabase.makeEmpty(), store = PhotoRecipeStore(database: database)
        try store.save(Self.edited(), photoId: "both")
        let asked = OSAllocatedUnfairLock<[String]>(initialState: [])
        let reverter = PhotoReverter(database: database, sidecarQueue: Self.queue(database), photos: Self.photos(edited: true, asked: asked))
        #expect(await reverter.revert("both") == .reverted)
        #expect(asked.withLock { $0 } == ["both"])
        #expect(try store.recipe(photoId: "both") == nil)
    }

    /// AC-15: a refusal is told with its reason and changes nothing;
    /// declining the system's question is not a failure.
    @Test func refusalIsToldAndCancelIsQuiet() async throws {
        let database = try AppDatabase.makeEmpty(), store = PhotoRecipeStore(database: database)
        try store.save(Self.edited(), photoId: "p")
        let refused = PhotoReverter(database: database, sidecarQueue: Self.queue(database), photos: Self.photos(edited: true, error: Refused()))
        #expect(await refused.revert("p") == .failed("Photos said no."))
        #expect(try store.recipe(photoId: "p") != nil)
        #expect(!refused.isBusy)
        let cancelled = PhotoReverter(database: database, sidecarQueue: Self.queue(database),
                                      photos: Self.photos(edited: true, error: PHPhotosError(.userCancelled)))
        #expect(await cancelled.revert("p") == .cancelled)
        #expect(try store.recipe(photoId: "p") != nil)
    }

    /// A folder photo whose row cannot be removed says so too.
    @Test func failedLibraryWriteIsTold() async throws {
        let database = try AppDatabase.makeEmpty()
        try PhotoRecipeStore(database: database).save(Self.edited(), photoId: "p")
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER keep BEFORE DELETE ON photo_recipes BEGIN SELECT RAISE(ABORT, 'locked'); END")
        }
        let reverter = PhotoReverter(database: database, sidecarQueue: Self.queue(database), photos: Self.photos(edited: false))
        guard case .failed = await reverter.revert("p") else { Issue.record("a failed delete was not reported"); return }
    }
}
