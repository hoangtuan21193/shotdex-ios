import AppKit
import Photos
import ShotDexKit

/// One photo open in Markup on the Mac (FS-05.05 §2): the shared
/// `MarkupModel`, and what the page says of the photo.
@MainActor
final class MacMarkupSession: Identifiable {
    /// Why Markup did not open.
    enum Refusal: Error, Equatable {
        case video
        /// Its folder, drive or server is out of reach, or the file is still in the cloud.
        case fileIsAway(name: String)
        case unreadableRAW(name: String, UnsupportedRAWMessage)
        /// Which version? was answered with Cancel.
        case cancelled

        var title: String {
            switch self {
            case .video: String(localized: "Markup opens photos, not videos", comment: "Mac Markup: alert title")
            case .fileIsAway(let name), .unreadableRAW(let name, _):
                String(localized: "Can't Open \(name)", comment: "Markup: alert title, the argument is a file name")
            case .cancelled: ""
            }
        }

        var text: String {
            switch self {
            case .video: String(localized: "Select one photo, then choose Markup again.", comment: "Mac Markup: what to select")
            case .fileIsAway:
                String(localized: "Markup opens photos in Photos and in folders you can reach now. Connect the drive or folder and try again.",
                       comment: "Markup: why a photo kept only on a drive, in a folder or on a server did not open")
            case .unreadableRAW(_, let message): message.text
            case .cancelled: ""
            }
        }
    }

    let id = UUID()
    let photoId: String
    let details: MacPhotoDetails
    let model: MarkupModel
    /// Where the photo is: Photos Library, or its folder's or drive's name.
    let sourceName: String

    init(photoId: String, details: MacPhotoDetails, model: MarkupModel, sourceName: String) {
        self.photoId = photoId
        self.details = details
        self.model = model
        self.sourceName = sourceName
    }

    /// "DSCF4127.RAF · X-T5 · Photos Library".
    var subtitle: String {
        [details.fileName, details.camera, sourceName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: Opening

    /// The photo ready to open. A photo in Photos opens from there, whatever
    /// folder it is in too; every other one from its file.
    static func make(photoId: String, dependencies: MacDependencies,
                     askVersion: @MainActor (EditSourceChoice) -> PhotoEditSource? = askVersion) async throws(Refusal) -> MacMarkupSession {
        let database = dependencies.database
        let (row, details, metadata) = await Task.detached(priority: .userInitiated) {
            (MacResizeModel.readRows([photoId], database: database).first, MacPhotoDetails.read(photoId, database: database),
             try? LibraryQueries(database: database).metadata(assetId: photoId))
        }.value
        // The rows are photos only.
        guard let row else { throw .video }
        let service = await service(photoId: photoId, dependencies: dependencies)

        #if DEBUG
        // The demo's Photos pictures are files: PhotoKit is never asked.
        if MacDemoLibrary.isOn {
            guard row.kind == .photos else {
                return try await fileSession(row, details: details, metadata: metadata, service: service, dependencies: dependencies)
            }
            guard let url = await Task.detached(operation: { MacDemoLibrary.pictureFiles(for: [photoId]).first }).value else {
                throw .fileIsAway(name: row.name)
            }
            service.savedFileRecipe = { MacDemoPhotosEditor.committed[$0] }
            let model = MarkupModel(origin: .fileCopy(FileCopyPhoto(photoId: photoId, url: url)), service: service, metadata: metadata)
            model.demoPhotos = MacDemoLibrary.markupPhotos(photoId: photoId, dependencies: dependencies)
            return MacMarkupSession(photoId: photoId, details: details, model: model, sourceName: photosName)
        }
        #endif

        let assetId = row.photosId ?? photoId
        let found = await Task.detached(priority: .userInitiated) { FoundAsset(assetId) }.value
        guard let asset = found.asset else {
            return try await fileSession(row, details: details, metadata: metadata, service: service, dependencies: dependencies)
        }
        guard asset.mediaType == .image else { throw .video }
        let index = dependencies.unsupportedRAWIndex
        if let message = index.message(for: assetId) { throw .unreadableRAW(name: row.name, message) }
        let choice = EditSourceChoice(resources: found.resources, rawIsReadable: !index.isCameraUnreadable(assetId: assetId))
        var source: PhotoEditSource?
        // Only the picture has another app's edit: no file to choose (AC-94).
        if choice.isPair, !(await service.isEditedElsewhere(asset)) {
            source = askVersion(choice)
            if source == nil { throw .cancelled }
        }
        let model = MarkupModel(origin: .asset(asset), service: service, metadata: metadata, requestedSource: source,
                                shotDexTurns: dependencies.rotations.turns(of: photoId))
        return MacMarkupSession(photoId: photoId, details: details, model: model, sourceName: photosName)
    }

    private static let photosName = String(localized: "Photos Library", comment: "Mac Markup subtitle: the photo is in Photos")

    /// A folder or drive photo, from the file the viewer shows.
    private static func fileSession(_ row: MacResizeModel.Row, details: MacPhotoDetails, metadata: PhotoMetadata?,
                                    service: PhotoEditingService, dependencies: MacDependencies) async throws(Refusal) -> MacMarkupSession {
        var url: URL?
        #if DEBUG
        if MacDemoLibrary.isOn, !MacDemoLibrary.isOwnFile(row.id) { url = MacDemoLibrary.pictureFiles(for: [row.id]).first }
        #endif
        if url == nil, row.kind != .server, row.kind != .photos {
            let file = await MacPhotoFiles.resolve(row.id, dependencies: dependencies, prefersPairedJPEG: MacEditingDefaults.editsTwin(row.id))
            if let file, !file.isPlaceholder { url = file.url }
        }
        guard let url, await Task.detached(operation: { FileManager.default.isReadableFile(atPath: url.path) }).value else {
            throw .fileIsAway(name: row.name)
        }
        let name = url.lastPathComponent
        if FileTypeBadge.isRAW(filename: name), let message = await Task.detached(operation: {
            PhotoRenderService.canDecodeRAW(at: url) ? nil : RAWFileCamera.error(for: url, filename: name).message
        }).value {
            throw .unreadableRAW(name: name, message)
        }
        let model = MarkupModel(origin: .fileCopy(FileCopyPhoto(photoId: row.id, url: url)), service: service, metadata: metadata)
        return MacMarkupSession(photoId: row.id, details: details, model: model, sourceName: row.sourceName)
    }

    private static func service(photoId: String, dependencies: MacDependencies) async -> PhotoEditingService {
        let pipeline = dependencies.indexPipeline
        let service = PhotoEditingService(
            indexNewAsset: { _ = await pipeline.indexSingle(assetId: $0) },
            publishCreatedAsset: { [weak dependencies] _ in dependencies?.photoLibrary.publishAppCreatedAsset() },
            publishChangedAsset: { [weak dependencies] _ in dependencies?.pictureChanged(photoId) }
        )
        let recipes = PhotoRecipeStore(database: dependencies.database)
        service.savedFileRecipe = { (try? recipes.recipe(photoId: $0)) ?? nil }
        service.readsWholeFileRecipe = { id in
            do { _ = try recipes.wholeRecipe(photoId: id) } catch { return false }
            return true
        }
        return service
    }

    /// *Edit which version?* of a RAW + JPEG pair in Photos.
    static func askVersion(_ choice: EditSourceChoice) -> PhotoEditSource? {
        let alert = NSAlert()
        alert.messageText = choice.title
        alert.informativeText = choice.rawReason ?? ""
        alert.addButton(withTitle: String(localized: "Edit RAW", comment: "Action sheet: open the RAW of a pair")).isEnabled = choice.offersRAW
        alert.addButton(withTitle: String(localized: "Edit JPEG", comment: "Action sheet: open the JPEG of a pair"))
        alert.addButton(withTitle: String(localized: "Cancel", comment: "Mac sheet: cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .raw
        case .alertSecondButtonReturn: return .rendered
        default: return nil
        }
    }

    // MARK: Leaving

    /// The session on screen, for Quit to ask about.
    static private(set) weak var open: MacMarkupSession?

    func isShown(_ shown: Bool) {
        if shown { Self.open = self } else if Self.open === self { Self.open = nil }
    }

    /// Layers not saved, or a save still writing: the page does not go by itself.
    var holdsThePage: Bool { model.hasChanges || model.isSaving }

    /// Asks before unsaved layers go (another place, or Quit). A save under
    /// way is never cut off: false, without a question.
    func confirmLeaving() -> Bool {
        guard !model.isSaving else { NSSound.beep(); return false }
        guard model.hasChanges else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Discard changes?")
        alert.addButton(withTitle: String(localized: "Keep Editing"))
        alert.addButton(withTitle: String(localized: "Discard Changes", comment: "Markup: close without saving")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func say(_ refusal: Refusal) {
        guard refusal != .cancelled else { return }
        let alert = NSAlert()
        alert.messageText = refusal.title
        alert.informativeText = refusal.text
        alert.runModal()
    }

    /// `@unchecked`: a fetched PHAsset never changes.
    private struct FoundAsset: @unchecked Sendable {
        let asset: PHAsset?
        let resources: [EditSourceChoice.Resource]

        nonisolated init(_ id: String) {
            asset = PhotoLibraryService.fetchAssets(ids: [id]).first
            resources = asset.map { PHAssetResource.assetResources(for: $0) }?
                .filter { $0.type == .photo || $0.type == .alternatePhoto }
                .map { SystemRAWDecoderProbe.isRAW($0) ? .raw : .rendered } ?? []
        }
    }
}
