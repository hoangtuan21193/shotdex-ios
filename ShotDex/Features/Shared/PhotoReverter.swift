import Foundation
import os
import Photos
import ShotDexKit

/// Revert to Original from the viewer's ⋯ and the iPad menu bar (FS-02.04
/// §9b): drops every edit of one photo or video, wherever it is kept.
///
/// An item in Photos — an edited photo, a trimmed video — goes back to its
/// original there, edits made in Photos included. A folder or server photo
/// keeps its edit as a recipe in `photo_recipes`: the row goes, and its
/// sidecar is rewritten so the edit cannot come back from the folder. An item
/// with both loses both. A failure comes back as words for an alert, never
/// silently; declining the system's own question is not a failure.
@MainActor
@Observable
final class PhotoReverter {
    /// Where an item's edits are.
    struct Edits: Equatable, Sendable {
        var inPhotos = false
        var inShotDex = false
        /// Revert to Original has something to drop.
        var isEdited: Bool { inPhotos || inShotDex }
    }

    enum Outcome: Equatable, Sendable {
        case reverted
        case cancelled
        case failed(String)
    }

    enum Failure: LocalizedError {
        case notAllowed

        var errorDescription: String? {
            String(localized: "Photos doesn’t let ShotDex change this item.",
                   comment: "Revert to Original failed: the item is missing or cannot be edited (a shared album's photo)")
        }
    }

    /// The Photos half, so tests run without a photo library.
    struct PhotosEdits: Sendable {
        var isEdited: @Sendable (String) -> Bool
        var revert: @Sendable (String) async throws -> Void
    }

    @ObservationIgnored private let database: AppDatabase
    @ObservationIgnored private let sidecarQueue: SidecarWriteQueue
    @ObservationIgnored private let photos: PhotosEdits
    /// A revert is being written: the row waits.
    private(set) var isBusy = false

    init(database: AppDatabase, sidecarQueue: SidecarWriteQueue, photos: PhotosEdits = .live) {
        self.database = database
        self.sidecarQueue = sidecarQueue
        self.photos = photos
    }

    /// The Photos item behind `id`: its own, or the Photos copy of a photo
    /// that goes by a folder's id.
    private nonisolated static func assetId(of id: String, _ database: AppDatabase) -> String {
        ((try? PhotoAliasResolver(database: database).libraryAssetId(for: id)) ?? nil) ?? id
    }

    /// Off the main actor: listing an asset's resources can wait on PhotoKit.
    func edits(of id: String) async -> Edits {
        let store = PhotoRecipeStore(database: database), photos = photos, database = database
        return await Task.detached(priority: .utility) {
            Edits(inPhotos: photos.isEdited(Self.assetId(of: id, database)), inShotDex: (try? store.hasEdit(photoId: id)) ?? false)
        }.value
    }

    func revert(_ id: String) async -> Outcome {
        guard !isBusy else { return .cancelled }
        isBusy = true
        defer { isBusy = false }
        let edits = await edits(of: id)
        do {
            // Photos first: it may ask and be declined, and then nothing changed.
            if edits.inPhotos { try await photos.revert(Self.assetId(of: id, database)) }
            if edits.inShotDex {
                let store = PhotoRecipeStore(database: database)
                try await Task.detached(priority: .userInitiated) { try store.save(.identity, photoId: id) }.value
                await sidecarQueue.schedule([id], dropsEdit: true)
            }
            return .reverted
        } catch {
            let failure = error as NSError
            if failure.domain == PHPhotosErrorDomain, failure.code == PHPhotosError.userCancelled.rawValue { return .cancelled }
            Self.log.error("revert failed: \(error.localizedDescription, privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }

    private static let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "revert")
}

extension PhotoReverter.PhotosEdits {
    static let live = Self(
        isEdited: { id in
            guard let asset = PhotoLibraryService.fetchAssets(ids: [id]).first else { return false }
            return PhotoLibraryService.hasEdits(asset)
        },
        revert: { id in
            #if DEBUG
            // The failure alert on a simulator, where Photos never refuses.
            if ProcessInfo.processInfo.arguments.contains("-ShotDexFailRevert") { throw PhotoReverter.Failure.notAllowed }
            #endif
            guard let asset = PhotoLibraryService.fetchAssets(ids: [id]).first, asset.canPerform(.content) else {
                throw PhotoReverter.Failure.notAllowed
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: asset).revertAssetContentToOriginal()
            }
        }
    )
}
