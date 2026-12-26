import Foundation
import Photos
import ShotDexKit
import Testing
import UniformTypeIdentifiers
@testable import ShotDex

/// FS-03.07 AC-17…AC-19: the resized copy is the picture the user sees, not
/// the original under it — Delete Originals makes that copy the only one.
///
/// Against the simulator's own photo library: which file Photos hands over for
/// an edited photo is the whole question. Each run leaves a few 40×20 pictures.
@MainActor
@Suite(.serialized) struct ResizeShownPictureTests {
    private struct NoPhotoAccess: Error {}

    private static func needAccess() throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            Issue.record("no photo access: grant it on this simulator and run again; skipping proves nothing")
            throw NoPhotoAccess()
        }
    }

    /// A photo in Photos: the four corner colours, and — with `edit` — that
    /// picture turned half round as the edit `identifier`'s app left.
    private static func makePhoto(edit identifier: String?) async throws -> PHAsset {
        try needAccess()
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("IMG_RESIZE.jpg"), edited = folder.appendingPathComponent("edited.jpg")
        try PhotoTurnsTests.write(.jpeg, to: original)
        try PhotoTurnsTests.write(.jpeg, to: edited, picture: QuarterTurn.image(PhotoTurnsTests.picture(), turns: 2))
        var id: String?, failure: Error?
        try await PHPhotoLibrary.shared().performChanges {
            let creation = PHAssetCreationRequest.forAsset()
            creation.addResource(with: .photo, fileURL: original, options: nil)
            guard let placeholder = creation.placeholderForCreatedAsset else { return }
            id = placeholder.localIdentifier
            guard let identifier else { return }
            let output = PHContentEditingOutput(placeholderForCreatedAsset: placeholder)
            do {
                try FileManager.default.copyItem(at: edited, to: output.renderedContentURL(for: .jpeg))
                output.adjustmentData = PHAdjustmentData(
                    formatIdentifier: identifier, formatVersion: PhotoEditRecipe.formatVersion,
                    data: try JSONEncoder().encode(PhotoTurnsTests.recipe(2))
                )
                creation.contentEditingOutput = output
            } catch { failure = error }
        }
        if let failure { throw failure }
        let made = try #require(id)
        return try #require(PHAsset.fetchAssets(withLocalIdentifiers: [made], options: nil).firstObject)
    }

    /// The corners of a photo's file in Photos.
    private static func corners(ofPhoto id: String) async throws -> [String] {
        let asset = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        let resource = try #require(PHAssetResource.assetResources(for: asset).first { $0.type == .photo })
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: nil)
        return PhotoTurnsTests.corners(try PhotoTurnsTests.shown(url))
    }

    private static let options = PhotoExportOptions(format: .jpeg, quality: 1, preset: .original, metadata: .all, cropAnchor: .center)

    /// Edited in ShotDex, or in another app: the copy has the edit.
    @Test(arguments: [PhotoEditRecipe.formatIdentifier, "com.example.otherapp"])
    func anEditedPhotoIsResizedAsEdited(_ identifier: String) async throws {
        let asset = try await Self.makePhoto(edit: identifier)
        let result = try await PhotoEditingService().compress(asset: asset, quarterTurns: 0, options: Self.options, album: nil)
        #expect(try await Self.corners(ofPhoto: result.assetID) == PhotoTurnsTests.turned(2))
    }

    /// Not edited: the original, as before.
    @Test func anUntouchedPhotoIsResizedFromItsOriginal() async throws {
        let asset = try await Self.makePhoto(edit: nil)
        let result = try await PhotoEditingService().compress(asset: asset, quarterTurns: 0, options: Self.options, album: nil)
        #expect(try await Self.corners(ofPhoto: result.assetID) == PhotoTurnsTests.turned(0))
    }

    /// Also in a folder and turned there: Photos does not know the turn. On
    /// top of an edit Photos holds, both show.
    @Test(arguments: [nil, "com.example.otherapp"]) func aTurnKeptInShotDexIsInTheCopy(_ edit: String?) async throws {
        let asset = try await Self.makePhoto(edit: edit)
        let result = try await PhotoEditingService().compress(asset: asset, quarterTurns: 1, options: Self.options, album: nil)
        #expect(try await Self.corners(ofPhoto: result.assetID) == PhotoTurnsTests.turned(edit == nil ? 1 : 3))
        let copy = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [result.assetID], options: nil).firstObject)
        #expect(copy.pixelWidth == 20 && copy.pixelHeight == 40)
    }

    /// Downloaded first by the preparation (the current version): the same copy.
    @Test func aDownloadedPhotoIsTurnedToo() async throws {
        let asset = try await Self.makePhoto(edit: PhotoEditRecipe.formatIdentifier)
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = OriginalItem(asset: asset), url = folder.appendingPathComponent(item.filename)
        try await PhotoKitOriginalFetcher().fetch(item, to: url) { _ in }
        let result = try await PhotoEditingService().compress(
            asset: asset, quarterTurns: 1, options: Self.options, album: nil, preparedOriginal: url
        )
        #expect(try await Self.corners(ofPhoto: result.assetID) == PhotoTurnsTests.turned(3))
    }

    /// An edit Photos has no picture of fails that photo, so its original is
    /// kept; it never falls back to the original.
    @Test func anEditWithNoPictureIsNotReplacedByTheOriginal() throws {
        #expect(try ResizeSource.startsFromEdit(resources: [.photo, .alternatePhoto, .adjustmentData, .fullSizePhoto], hasAdjustments: true))
        #expect(try !ResizeSource.startsFromEdit(resources: [.photo, .alternatePhoto], hasAdjustments: false))
        #expect(throws: ResizeSource.EditUnavailable.self) {
            try ResizeSource.startsFromEdit(resources: [.photo, .adjustmentData], hasAdjustments: true)
        }
    }

    /// The form's numbers and previews follow the turn.
    @Test func theFormShowsTheTurnedSize() {
        let controller = CompressionController(
            photos: [OriginalItem(id: "a", filename: "a.jpg", photo: PixelSize(width: 60, height: 40))],
            operations: ResizeOperations(compress: { _, _, _ in throw PhotoEditingError.unavailable },
                                         deleteOriginals: { _ in }, removeCreated: { _ in }),
            fetcher: PhotoKitOriginalFetcher(), quarterTurns: { _ in 1 }
        )
        #expect(controller.exportPixelSize(of: controller.photos[0]) == CGSize(width: 40, height: 60))
    }
}
