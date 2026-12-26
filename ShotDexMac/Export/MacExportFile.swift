import Foundation
import ShotDexKit

/// One export: everything worked out on the main actor, so the file work
/// needs nothing else.
struct MacExportRequest: Sendable {
    var output: MacExportOutput
    var mode: FileExportMode
    var version: FileExportVersion
    var preset: ResizePreset
    var format: PhotoOutputFormat
    var quality: Double
    var colorSpace: ExportColorSpace
    var metadata: MetadataLevel
    var template: FileNameTemplate
    var policy: FileExportConflictPolicy
    var dateFolders: Bool
    /// Export Files: the folder, resolved and reachable.
    var folder: URL?
    var folderTitle: String
    var watermark: WatermarkStamp?

    /// The original's bytes as they are.
    var copiesOriginal: Bool { output == .files && mode == .unmodifiedOriginal }
    /// The picture it reads. Save as Copy is the edit, by name: `(edited)`.
    var source: FileExportVersion { output == .copy ? .edited : copiesOriginal ? .original : version }
}

/// The picture an export reads: a file, what is drawn on it, and the photo's
/// own file, which no export ever replaces.
struct MacExportPicture: Sendable {
    let info: PhotoRenderSourceInfo
    let recipe: PhotoEditRecipe
    /// The photo's file in its folder or drive; nil for a photo only in Photos.
    let homeFile: URL?

    var url: URL { info.url }
    /// What must never be written over.
    var original: URL { homeFile ?? url }
}

/// An export's names and files (FS-18.03 §4), off the main actor.
enum MacExportFile {
    /// Saves a finished copy into the Photos library, under a name.
    typealias AddToPhotos = @Sendable (URL, String) async throws -> Void

    /// A photo the index has no date for is dated by its file, never by today.
    private static func dated(_ item: FileExportItem, picture: MacExportPicture) -> FileExportItem {
        guard item.captureDate == .distantPast else { return item }
        let values = try? picture.url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return FileExportItem(id: item.id, filename: item.filename,
                              captureDate: values?.creationDate ?? values?.contentModificationDate ?? Date(),
                              camera: item.camera, lens: item.lens, kind: item.kind, files: item.files,
                              pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight)
    }

    private static func renderExtension(_ item: FileExportItem, _ request: MacExportRequest) -> String {
        KitExportRenderer.format(for: item, requested: request.format).fileExtension
    }

    /// The names, worked out against the folder as it is now. The original
    /// itself is never a name to replace: in its own folder a clash with it
    /// is always numbered (Keep Both), whatever the sheet says.
    private static func plan(_ request: MacExportRequest, item: FileExportItem, picture: MacExportPicture,
                     folder: URL) -> (plan: FileExportPlan, directory: URL, keepsOriginal: Bool) {
        let sub = FileExportPlan.folder(for: item, dateFolders: request.dateFolders)
        let directory = sub.isEmpty ? folder : folder.appendingPathComponent(sub, isDirectory: true)
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
        let renderExtension = renderExtension(item, request)
        func make(_ policy: FileExportConflictPolicy) -> FileExportPlan {
            FileExportPlan.make(items: [item], mode: request.mode, template: request.template, policy: policy,
                                dateFolders: request.dateFolders, includesLivePhotoVideo: false,
                                renderExtension: { _ in renderExtension }, existing: [sub: existing])
        }
        let original = picture.original.lastPathComponent.lowercased()
        let stem = (original as NSString).deletingPathExtension
        let isOriginalsFolder = sameItem(directory, picture.original.deletingLastPathComponent())
        let plan = make(request.policy)
        // The JPEG a camera wrote beside its RAW is an original too.
        let isPairedOriginal = { (output: FileExportPlan.Output) in
            output.replaces && PairingRule.isRaw(original) && (output.name.lowercased() as NSString).deletingPathExtension == stem
        }
        if isOriginalsFolder, plan.entries.contains(where: { entry in entry.outputs.contains { $0.name.lowercased() == original || isPairedOriginal($0) } }) {
            return (make(.keepBoth), directory, true)
        }
        return (plan, directory, false)
    }

    /// How many files this export would write over (Replace asks first, FS-03.07b §6).
    static func clashes(_ request: MacExportRequest, item: FileExportItem, picture: MacExportPicture) -> Int {
        guard request.output == .files, request.policy == .replace, let folder = request.folder else { return 0 }
        let isAccessing = folder.startAccessingSecurityScopedResource()
        defer { if isAccessing { folder.stopAccessingSecurityScopedResource() } }
        return plan(request, item: dated(item, picture: picture), picture: picture, folder: folder).plan.replaceCount
    }

    /// What the folder will do to this export's name, said before the click:
    /// Skip leaves it out; a name that is the original's own is numbered.
    static func outcome(_ request: MacExportRequest, item: FileExportItem, picture: MacExportPicture) -> String? {
        guard request.output == .files, let folder = request.folder else { return nil }
        let isAccessing = folder.startAccessingSecurityScopedResource()
        defer { if isAccessing { folder.stopAccessingSecurityScopedResource() } }
        let item = dated(item, picture: picture)
        let (plan, _, keepsOriginal) = plan(request, item: item, picture: picture, folder: folder)
        guard let entry = plan.entries.first else { return nil }
        let name = entry.outputs.first?.name ?? item.filename
        if entry.isSkipped {
            return String(localized: "“\(name)” is already in the folder: Skip leaves this photo out.",
                          comment: "Mac export footer: If a File Exists is Skip and the name is taken")
        }
        if keepsOriginal {
            return String(localized: "Saved as “\(name)”: the original keeps its name.",
                          comment: "Mac export footer: numbered so the original is never replaced")
        }
        return nil
    }

    /// Writes the export and says what came of it. Stop cancels the task it runs in.
    static func write(_ request: MacExportRequest, item: FileExportItem, picture: MacExportPicture,
                      renderer: PhotoRenderService, addToPhotos: AddToPhotos) async -> MacExportNote {
        let manager = FileManager.default
        let item = dated(item, picture: picture)
        do {
            switch request.output {
            case .copy:
                let fileExtension = OutputNaming.copyExtension(of: item.filename, format: request.format,
                                                               encodesHEIC: KitExportRenderer.supportsHEICEncoding)
                let format: PhotoOutputFormat = fileExtension == "heic" ? .heic : .jpeg
                guard let home = picture.homeFile else {
                    // Only in Photos: the copy is a new picture there.
                    let name = OutputNaming.editedCopy(of: item.filename, fileExtension: fileExtension, existing: [])
                    let folder = manager.temporaryDirectory.appendingPathComponent("ShotDexExport-\(UUID().uuidString)", isDirectory: true)
                    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                    defer { try? manager.removeItem(at: folder) }
                    let file = folder.appendingPathComponent(name)
                    try await render(request, picture: picture, renderer: renderer, format: format, to: file)
                    try Task.checkCancellation()
                    do {
                        try await addToPhotos(file, name)
                    } catch {
                        throw PhotosRefused()
                    }
                    return .addedToPhotos(name)
                }
                let folder = home.deletingLastPathComponent()
                let existing = Set((try? manager.contentsOfDirectory(atPath: folder.path)) ?? [])
                let target = folder.appendingPathComponent(
                    OutputNaming.editedCopy(of: item.filename, fileExtension: fileExtension, existing: existing))
                try await place(target, replacing: false, original: home) { part in
                    try await render(request, picture: picture, renderer: renderer, format: format, to: part)
                }
                return .written(target)
            case .files:
                guard let folder = request.folder else {
                    return .failed(String(localized: "Choose a folder to export to.", comment: "Mac export: no folder"))
                }
                let isAccessing = folder.startAccessingSecurityScopedResource()
                defer { if isAccessing { folder.stopAccessingSecurityScopedResource() } }
                let (plan, directory, _) = plan(request, item: item, picture: picture, folder: folder)
                guard let entry = plan.entries.first else { return .failed(cantWrite) }
                if entry.isSkipped {
                    return .skipped(String(localized: "Skipped — \(item.filename) is already in the folder.",
                                           comment: "Mac export: If a File Exists is Skip and the name is taken"))
                }
                let renderExtension = renderExtension(item, request)
                var last: URL?
                for output in entry.outputs {
                    let target = directory.appendingPathComponent(output.name)
                    try await place(target, replacing: output.replaces, original: picture.original) { part in
                        if output.source != nil {
                            // Unmodified Original: the bytes as they are.
                            try manager.copyItem(at: picture.url, to: part)
                        } else {
                            try await render(request, picture: picture, renderer: renderer,
                                             format: renderExtension == "heic" ? .heic : .jpeg, to: part)
                        }
                    }
                    last = target
                }
                return last.map(MacExportNote.written) ?? .failed(cantWrite)
            }
        } catch is CancellationError {
            return .skipped(String(localized: "Stopped — nothing was written.", comment: "Mac export: Stop was clicked"))
        } catch {
            return .failed(failure(error, output: request.output))
        }
    }

    private static var cantWrite: String {
        String(localized: "ShotDex couldn't write the file. Check the folder and try again.", comment: "Mac export: the write failed")
    }

    /// What went wrong, in words that say what to do.
    private static func failure(_ error: Error, output: MacExportOutput) -> String {
        if error is WouldTouchOriginal {
            return String(localized: "Not written: that name is the original photo. Pick another name or folder.",
                          comment: "Mac export: the export would have written over the original")
        }
        if error is PhotosRefused {
            return String(localized: "Photos didn’t take the copy. Check ShotDex’s access in System Settings › Privacy & Security › Photos, then try again.",
                          comment: "Mac export: Save as Copy of a Photos picture could not be added to Photos")
        }
        if error is PhotoEditingError {
            return String(localized: "ShotDex couldn't render this photo. Try another format.",
                          comment: "Mac export: the render or encode failed")
        }
        switch (error as? CocoaError)?.code {
        case .fileWriteOutOfSpace?:
            return String(localized: "The disk is full. Free some space or choose another folder.", comment: "Mac export: no space")
        case .fileWriteNoPermission?, .fileWriteVolumeReadOnly?:
            return output == .copy
                ? String(localized: "The original's folder is read-only. Use Export Files to write somewhere else.",
                         comment: "Mac export: Save as Copy cannot write beside the original")
                : String(localized: "This folder is read-only. Choose another folder.", comment: "Mac export: no permission")
        case .fileNoSuchFile?, .fileWriteUnknown?:
            return output == .copy
                ? String(localized: "The original's folder isn't reachable. Connect its drive and try again.",
                         comment: "Mac export: Save as Copy, the drive went away")
                : String(localized: "The folder isn't reachable. Connect its drive or choose another folder.",
                         comment: "Mac export: the destination went away")
        default:
            return cantWrite
        }
    }

    /// One file or folder, however it is reached — a symlink, a second mount
    /// path — by its file-system identity; by path when that is unreadable.
    static func sameItem(_ a: URL, _ b: URL) -> Bool {
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        if let left = try? a.resourceValues(forKeys: key).fileResourceIdentifier,
           let right = try? b.resourceValues(forKeys: key).fileResourceIdentifier {
            return left.isEqual(right)
        }
        return a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private struct WouldTouchOriginal: Error {}
    private struct PhotosRefused: Error {}

    /// Written under a hidden part name of its own and moved into place, so a
    /// failure never leaves half a file under the real name. Replace swaps
    /// the new file in whole (`replaceItemAt`): the old one goes only once
    /// the new one is there (FS-03.07b §6). The original is never a target.
    private static func place(_ target: URL, replacing: Bool, original: URL,
                              write: (URL) async throws -> Void) async throws {
        let manager = FileManager.default
        guard !sameItem(target, original) else { throw WouldTouchOriginal() }
        // Date Folders: made only now, so a skip or a failed render leaves no empty folder.
        try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let part = target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString.prefix(8)).shotdex-part")
        do {
            try await write(part)
            try Task.checkCancellation()
            if replacing, manager.fileExists(atPath: target.path) {
                _ = try manager.replaceItemAt(target, withItemAt: part)
            } else {
                try manager.moveItem(at: part, to: target)
            }
        } catch {
            try? manager.removeItem(at: part)
            throw error
        }
    }

    /// The edit, then the size, the stamp and the Color Space — last, so the
    /// stamp is drawn in the profile written (FS-03.07b §3a).
    private static func render(_ request: MacExportRequest, picture: MacExportPicture,
                       renderer: PhotoRenderService, format: PhotoOutputFormat, to url: URL) async throws {
        var result = try await renderer.render(source: picture.info, recipe: picture.recipe)
        if request.preset.kind != .original {
            result = await renderer.resize(result, preset: request.preset, cropAnchor: .center)
        }
        result.watermark = request.watermark
        if let space = request.colorSpace.cgColorSpace { result = result.converted(to: space) }
        try Task.checkCancellation()
        try await renderer.write(result, to: url, format: format, quality: request.quality, metadata: request.metadata)
    }
}
