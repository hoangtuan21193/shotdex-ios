import AppKit
import GRDB
import Photos
import ShotDexKit
import UniformTypeIdentifiers

/// One photo dragged from the grid or the list: a file promise Finder and
/// other apps take, and the photo's id (`PhotoDragType`) the sidebar's
/// albums take (FS-18.01b §5, AC-26, AC-27).
final class MacPhotoPromise: NSFilePromiseProvider {
    var photoId = ""
    var originalFilename = ""
    var isVideo = false
    /// ⌥ was down at the drop: the original's bytes.
    var optionHeld = false
    /// Decided when the drop asks for the name (⌥ is read then); written by the promise.
    var plan: FinderDragExport.Plan?

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        super.writableTypes(for: pasteboard) + [.shotDexPhoto]
    }

    override func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        type == .shotDexPhoto ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        type == .shotDexPhoto ? Data(photoId.utf8) : super.pasteboardPropertyList(forType: type)
    }
}

/// Photos dragged out of the Mac grid or list to Finder or another app
/// (FS-18.01b §5, AC-27): the edit rendered at the FS-08.06 metadata level,
/// the original's bytes with ⌥ held, never a `.xmp`. Each file lands under
/// its original name, numbered as Finder numbers a copy when the folder
/// already holds one. One photo is written at a time: a 48 MP render each
/// at once would take gigabytes.
@MainActor
final class MacFinderDrag: NSObject, NSFilePromiseProviderDelegate {
    private let dependencies: MacDependencies
    /// What each dragged photo needs, read off the main actor as the drag begins.
    private var facts: [String: Facts] = [:]
    nonisolated private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        queue.name = "ShotDex drag to Finder"
        return queue
    }()

    struct Facts: Sendable {
        var hasRecipe = false
        /// Photos is the only copy.
        var isPhotosOnly = false
        var hasPhotosAdjustments = false
    }

    init(dependencies: MacDependencies) {
        self.dependencies = dependencies
    }

    /// The index a drag's photos are read from (`MacPhotoDragSession`).
    var database: AppDatabase { dependencies.database }

    /// The pasteboard item for one photo.
    func writer(for row: LibraryGridItem) -> any NSPasteboardWriting {
        let name = row.originalFilename ?? "Photo.jpg"
        let type = UTType(filenameExtension: (name as NSString).pathExtension)?.identifier ?? UTType.image.identifier
        let promise = MacPhotoPromise(fileType: type, delegate: self)
        promise.photoId = row.assetId
        promise.originalFilename = name
        promise.isVideo = MediaKind(storedValue: row.mediaType) == .video
        return promise
    }

    /// The drag began: what the drop will need is read now, not while Finder
    /// waits — again for every drag, so a photo rotated or edited since the
    /// last one drags as it is now.
    func prepare(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let database = dependencies.database
        Task {
            let read = await Task.detached(priority: .userInitiated) { Self.read(ids, database: database) }.value
            facts.merge(read) { _, new in new }
        }
    }

    /// Says why a drop wrote nothing (the window shows it).
    var report: (String) -> Void = { _ in }

    func reportFailure(_ name: String, _ error: Error) {
        report(String(localized: "“\(name)” couldn’t be dragged out. \(error.localizedDescription)",
                      comment: "Mac: a photo dragged to Finder or another app could not be written; the argument is the reason"))
    }

    // MARK: NSFilePromiseProviderDelegate

    /// Asked on the main thread at the drop: the plan is made here, with ⌥ as it is now.
    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        let box = MacPromiseBox(promise: filePromiseProvider as? MacPhotoPromise)
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        let name = { @MainActor () -> String in
            guard let promise = box.promise else { return "Photo" }
            let plan = self.plan(for: promise, optionHeld: optionHeld)
            promise.plan = plan
            promise.optionHeld = optionHeld
            return plan.fileName
        }
        // AppKit asks on the main thread; anywhere else waits for it.
        return Thread.isMainThread ? MainActor.assumeIsolated { name() } : DispatchQueue.main.sync { MainActor.assumeIsolated { name() } }
    }

    nonisolated func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { queue }

    /// On `queue`, one photo after the other: this thread waits for the file,
    /// ten minutes at most (an iCloud download that never ends must not stall
    /// every drop after it).
    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                                         completionHandler: @escaping (Error?) -> Void) {
        let box = MacPromiseBox(promise: filePromiseProvider as? MacPhotoPromise)
        let done = DispatchSemaphore(value: 0)
        let result = MacPromiseResult()
        let task = Task { @MainActor in
            defer { done.signal() }
            guard let promise = box.promise else { result.error = CocoaError(.fileWriteUnknown); return }
            let plan = promise.plan ?? self.plan(for: promise, optionHeld: false)
            do {
                let written = try await self.write(promise.photoId, originalFilename: promise.originalFilename, plan: plan,
                                                   optionHeld: promise.optionHeld, to: url)
                MacFinderDragLog.wrote(written)
            } catch {
                result.error = error
                if !(error is CancellationError) {
                    self.reportFailure(promise.originalFilename, error)
                }
            }
        }
        if done.wait(timeout: .now() + .seconds(600)) == .timedOut {
            task.cancel()
            completionHandler(CocoaError(.userCancelled))
            return
        }
        completionHandler(result.error)
    }

    // MARK: Writing

    func plan(for promise: MacPhotoPromise, optionHeld: Bool) -> FinderDragExport.Plan {
        let facts = facts[promise.photoId] ?? Self.read([promise.photoId], database: dependencies.database)[promise.photoId] ?? Facts()
        let photo = FinderDragExport.Photo(originalFilename: promise.originalFilename, isVideo: promise.isVideo,
                                           hasRecipe: facts.hasRecipe,
                                           hasPhotosEdit: facts.isPhotosOnly && facts.hasPhotosAdjustments && !facts.hasRecipe)
        return FinderDragExport.plan(photo, level: MetadataLevel.sharingDefault(), optionHeld: optionHeld)
    }

    /// Writes one photo at `url` (the place and name the drop asked for) and
    /// returns the file: beside it under a Finder-style number when that
    /// name is taken, or under its real extension when Photos' edit is
    /// another type. Nothing is left behind on failure.
    func write(_ id: String, originalFilename: String, plan: FinderDragExport.Plan, optionHeld: Bool, to url: URL) async throws -> URL {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexDrag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        var plan = plan
        let source = try await sourceFile(id, originalFilename: originalFilename, plan: &plan, optionHeld: optionHeld, scratch: scratch)
        var name = plan.fileName
        // Photos' edit is the type Photos rendered; a HEIC leaves as JPEG at No Metadata.
        if case .photosEdit(let level) = plan.output {
            let ext = source.pathExtension.lowercased()
            let jpeg = level == .noMetadata && (ext == "heic" || ext == "heif")
            name = FinderDragExport.renamed(plan.fileName, extension: jpeg ? "jpg" : (ext.isEmpty ? "jpg" : ext))
        }
        let part = scratch.appendingPathComponent("out-" + name)
        let database = dependencies.database
        try Task.checkCancellation()
        switch plan.output {
        case .original:
            // A video can be gigabytes: copied off the main actor.
            try await Task.detached(priority: .userInitiated) { try FileManager.default.copyItem(at: source, to: part) }.value
        case .rewrite(let level), .photosEdit(let level):
            // Throws rather than hand back the original: never a leaked location (FS-08.06 §5).
            try await Task.detached(priority: .userInitiated) { try MetadataRewriter.rewrite(source, to: part, level: level) }.value
        case .render(let format, let level):
            let recipe = try await Task.detached(priority: .userInitiated) { try Self.recipe(id, database: database) }.value
            let renderer = PhotoRenderService()
            do {
                let info = try await renderer.inspectSource(at: source)
                let result = try await renderer.render(source: info, recipe: recipe)
                try await renderer.write(result, to: part, format: format, quality: 1, metadata: level)
            } catch {
                await renderer.releaseDecodedOriginal(of: source)
                throw error
            }
            await renderer.releaseDecodedOriginal(of: source)
        }
        try Task.checkCancellation()
        let folder = url.deletingLastPathComponent()
        // The promised name, at the promised place, unless the folder already holds one.
        return try await Task.detached(priority: .userInitiated) {
            let target = folder.appendingPathComponent(FinderDragExport.availableName(name) {
                FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
            })
            try FileManager.default.moveItem(at: part, to: target)
            return target
        }.value
    }

    /// The whole edit the drop draws, as Resize and Save and Export draw it.
    /// An edit ShotDex cannot read fails the drop with the way out: the
    /// original must never land as if it were the edited picture.
    nonisolated static func recipe(_ id: String, database: AppDatabase) throws -> PhotoEditRecipe {
        do {
            return try MacPictureSource.recipe(id, fromPhotos: false, turns: 0, database: database)
        } catch is PhotoRecipeStore.UnreadableRecipe {
            throw NSError(domain: "ShotDex", code: 2, userInfo: [NSLocalizedDescriptionKey: String(
                localized: "It has an edit ShotDex can’t read. Hold Option as you drop to take the original, or Revert to Original first.",
                comment: "Mac: why a photo dragged to Finder was not written; follows “X couldn’t be dragged out.”")])
        }
    }

    /// The bytes the drop starts from: the file copy (or its kept copy), the
    /// demo's picture, or the Photos asset's resource. Photos is only read,
    /// never written. A Photos asset edited since it was indexed drags as its
    /// edit (the asset says so now, not the index); an edit Photos cannot
    /// hand over fails the drop instead of giving the original.
    private func sourceFile(_ id: String, originalFilename: String, plan: inout FinderDragExport.Plan, optionHeld: Bool,
                            scratch: URL) async throws -> URL {
        #if DEBUG
        if MacDemoLibrary.isOn {
            guard let url = await Task.detached(operation: { MacDemoLibrary.pictureFiles(for: [id]).first }).value else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            return url
        }
        #endif
        if let file = await MacPhotoFiles.resolveOrKept(id, dependencies: dependencies) { return file.url }
        let assetIds = await Task.detached(priority: .userInitiated) { [database = dependencies.database] in
            (try? database.reader.read { db in
                try String.fetchAll(db, sql: "SELECT photoKitId FROM photo_copies WHERE photoId = ? AND kind = 'photos' AND missingSince IS NULL AND photoKitId IS NOT NULL", arguments: [id])
            }) ?? []
        }.value
        guard let asset = await Task.detached(priority: .userInitiated, operation: {
            MacPromiseAssetBox(asset: PhotoLibraryService.fetchAssets(ids: assetIds.isEmpty ? [id] : assetIds).first)
        }).value.asset else {
            // Not in what Photos lets ShotDex see: say how to allow it.
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            guard status == .authorized else {
                throw NSError(domain: "ShotDex", code: 1, userInfo: [NSLocalizedDescriptionKey: String(
                    localized: "ShotDex can’t read it from Photos. Allow access in System Settings › Privacy & Security › Photos.",
                    comment: "Mac: a photo dragged to Finder is in Photos but outside what ShotDex may read")])
            }
            throw CocoaError(.fileReadNoSuchFile)
        }
        let resources = PHAssetResource.assetResources(for: asset)
        let fullSize = resources.first { $0.type == .fullSizePhoto }
        // Edited in Photos (now, whatever the index read): its edit, unless ⌥ asked for the original.
        if !optionHeld, fullSize != nil, asset.mediaType == .image {
            switch plan.output {
            case .original, .rewrite: plan.output = .photosEdit(MetadataLevel.sharingDefault())
            default: break
            }
        }
        let resource: PHAssetResource
        if case .photosEdit = plan.output {
            guard let fullSize else { throw CocoaError(.fileReadNoSuchFile) }
            resource = fullSize
        } else {
            // The original whose name the row carries (a RAW + JPEG pair holds two), else the first.
            let originals = resources.filter { $0.type == .photo || $0.type == .video || $0.type == .alternatePhoto }
            guard let found = originals.first(where: { $0.originalFilename == originalFilename })
                    ?? originals.first(where: { $0.type == .photo || $0.type == .video }) else { throw CocoaError(.fileReadNoSuchFile) }
            resource = found
        }
        let url = scratch.appendingPathComponent(resource.originalFilename)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
        return url
    }

    nonisolated private static func read(_ ids: [String], database: AppDatabase) -> [String: Facts] {
        var facts: [String: Facts] = [:]
        try? database.reader.read { db in
            for start in stride(from: 0, to: ids.count, by: 900) {
                let chunk = Array(ids[start..<min(ids.count, start + 900)])
                let marks = databaseQuestionMarks(count: chunk.count)
                let rows = try Row.fetchAll(db, sql: """
                    SELECT m.assetId, COALESCE(m.hasAdjustments, 0) AS adjusted,
                           EXISTS (SELECT 1 FROM photo_recipes r WHERE r.photoId = m.assetId) AS hasRecipe,
                           (SELECT group_concat(c.kind) FROM photo_copies c WHERE c.photoId = m.assetId AND c.missingSince IS NULL) AS kinds
                    FROM photo_metadata m WHERE m.assetId IN (\(marks))
                    """, arguments: StatementArguments(chunk))
                for row in rows {
                    guard let id: String = row["assetId"] else { continue }
                    let kinds = (row["kinds"] as String?).map { $0.split(separator: ",").map(String.init) } ?? []
                    facts[id] = Facts(hasRecipe: row["hasRecipe"] ?? false,
                                      isPhotosOnly: PhotoRotation.route(copyKinds: kinds, isVideo: false) == .photoKit,
                                      hasPhotosAdjustments: row["adjusted"] ?? false)
                }
            }
        }
        return facts
    }
}

/// What the promise's waiting thread hands back.
private final class MacPromiseResult: @unchecked Sendable {
    var error: Error?
}

/// The promise carried onto the main actor; only read there.
private struct MacPromiseBox: @unchecked Sendable {
    let promise: MacPhotoPromise?
}

private struct MacPromiseAssetBox: @unchecked Sendable {
    let asset: PHAsset?
}

/// The files a drag wrote, for the demo probe and the log (category `agent`).
enum MacFinderDragLog {
    nonisolated static func wrote(_ url: URL) {
        #if DEBUG
        MacAgentProbe.log.notice("finder drag wrote \(url.lastPathComponent, privacy: .public)")
        #endif
    }
}
