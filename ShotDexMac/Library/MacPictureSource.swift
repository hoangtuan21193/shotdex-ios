import Foundation
import Photos
import ShotDexKit

/// The picture a copy of one photo is made from (Resize, Save and Export): a
/// file, and what is still to be drawn on it.
struct MacPictureSource: Sendable {
    let url: URL
    let recipe: PhotoEditRecipe
    /// Written for this run or preview, in a folder of its own: removed after use.
    let isTemporary: Bool
    /// The photo's own file in its folder or drive, which no copy ever
    /// replaces; nil for a photo that is only in Photos.
    let homeFile: URL?
    /// `url` is the untouched original: no edit is in the file.
    var isOriginal = true

    var homeFolder: URL? { homeFile?.deletingLastPathComponent() }

    nonisolated func discard() {
        guard isTemporary else { return }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    /// The picture the user sees (FS-18.04 §4a): Photos' own picture of the
    /// photo when it is there with an edit, or is only there; else its folder
    /// or drive file. Throws when that picture cannot be had — the photo then
    /// fails and keeps its original.
    @MainActor
    static func open(_ row: MacResizeModel.Row, dependencies: MacDependencies) async throws -> MacPictureSource {
        let id = row.id, database = dependencies.database
        let turns = dependencies.rotations.turns(of: id)
        #if DEBUG
        if MacDemoLibrary.isOn {
            return try await Task.detached(priority: .userInitiated) {
                guard let url = MacDemoLibrary.pictureFiles(for: [id]).first else { throw PhotoEditingError.missingSource }
                return MacPictureSource(url: url, recipe: try recipe(id, fromPhotos: row.kind == .photos, turns: turns, database: database),
                                       isTemporary: false, homeFile: row.kind == .photos ? nil : url)
            }.value
        }
        #endif
        guard row.kind != .server else { throw PhotoEditingError.missingSource }
        if let (url, isEdited) = try await photosPicture(row.photosId ?? id, row.kind == .photos ? .shown : .onlyEdited) {
            let file = row.kind == .photos ? nil : await MacPhotoFiles.resolve(id, dependencies: dependencies)
            do {
                return MacPictureSource(url: url, recipe: try recipe(id, fromPhotos: true, turns: turns, database: database),
                                       isTemporary: true, homeFile: file?.url, isOriginal: !isEdited)
            } catch {
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                throw error
            }
        }
        // An edit made on the JPEG of a RAW + JPEG pair belongs to that file.
        guard row.kind != .photos,
              let file = await MacPhotoFiles.resolve(id, dependencies: dependencies, prefersPairedJPEG: MacEditingDefaults.editsTwin(id)),
              !file.isPlaceholder else {
            throw PhotoEditingError.missingSource
        }
        return try await Task.detached(priority: .userInitiated) {
            MacPictureSource(url: file.url, recipe: try recipe(id, fromPhotos: false, turns: turns, database: database),
                            isTemporary: false, homeFile: file.url)
        }.value
    }

    /// The photo as the camera made it, with nothing drawn on it: its folder
    /// or drive file, else Photos' original.
    @MainActor
    static func openOriginal(_ row: MacResizeModel.Row, dependencies: MacDependencies) async throws -> MacPictureSource {
        #if DEBUG
        if MacDemoLibrary.isOn {
            let id = row.id
            guard let url = await Task.detached(operation: { MacDemoLibrary.pictureFiles(for: [id]).first }).value else {
                throw PhotoEditingError.missingSource
            }
            return MacPictureSource(url: url, recipe: .identity, isTemporary: false, homeFile: row.kind == .photos ? nil : url)
        }
        #endif
        switch row.kind {
        case .server: throw PhotoEditingError.missingSource
        case .photos:
            guard let (url, _) = try await photosPicture(row.photosId ?? row.id, .original) else { throw PhotoEditingError.missingSource }
            return MacPictureSource(url: url, recipe: .identity, isTemporary: true, homeFile: nil)
        case .file, .drive:
            guard let file = await MacPhotoFiles.resolve(row.id, dependencies: dependencies), !file.isPlaceholder else {
                throw PhotoEditingError.missingSource
            }
            return MacPictureSource(url: file.url, recipe: .identity, isTemporary: false, homeFile: file.url)
        }
    }

    /// What is drawn on the file. Photos' picture has its edit in it already,
    /// so it takes only the turn the app shows; a folder file takes the whole
    /// edit kept in ShotDex, its text fields filled in.
    nonisolated static func recipe(_ id: String, fromPhotos: Bool, turns: Int, database: AppDatabase) throws -> PhotoEditRecipe {
        guard !fromPhotos else {
            var recipe = PhotoEditRecipe.identity
            recipe.crop.quarterTurns = QuarterTurn.normalized(turns)
            return recipe
        }
        guard let recipe = try PhotoRecipeStore(database: database).wholeRecipe(photoId: id) else { return .identity }
        guard !recipe.overlays.isEmpty else { return recipe }
        return recipe.expandingTokens(OverlayTokenValues(metadata: try? LibraryQueries(database: database).metadata(assetId: id)))
    }

    private enum PhotosPicture {
        /// The edited picture when it is edited, else its original.
        case shown
        case onlyEdited
        case original
    }

    /// The Photos picture written to a temporary file, and whether it is the
    /// edited one. Nil when the photo is not in Photos, or is not edited
    /// there and only an edit was asked for.
    nonisolated private static func photosPicture(_ assetId: String, _ wanted: PhotosPicture) async throws -> (URL, isEdited: Bool)? {
        let found = try await Task.detached(priority: .userInitiated) { () -> (PhotosResource, isEdited: Bool)? in
            guard let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first else { return nil }
            let resources = PHAssetResource.assetResources(for: asset)
            let isEdited = wanted == .original ? false
                : try ResizeSource.startsFromEdit(resources: resources.map(\.type), hasAdjustments: asset.hasAdjustments)
            guard isEdited || wanted != .onlyEdited else { return nil }
            return resources.first { $0.type == (isEdited ? .fullSizePhoto : .photo) }.map { (PhotosResource(resource: $0), isEdited) }
        }.value
        guard let (resource, isEdited) = found else { return nil }
        let folder = MacPhotosExport.folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(resource.resource.originalFilename)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        do {
            try await PHAssetResourceManager.default().writeData(for: resource.resource, toFile: url, options: options)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            try Task.checkCancellation()
            throw PhotoEditingError.missingSource
        }
        return (url, isEdited)
    }

    /// `@unchecked`: PHAssetResource never changes.
    private struct PhotosResource: @unchecked Sendable {
        let resource: PHAssetResource
    }
}
