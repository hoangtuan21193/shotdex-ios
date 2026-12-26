import CoreGraphics
import Foundation
import ShotDexKit

/// Save and Export of one photo (FS-18.03 §4): opened with a photo id from
/// the viewer or the grid, it finds the picture the user sees — or the
/// untouched original, once that is chosen — and writes it. The editor hands
/// it the picture it already has open.
@MainActor
@Observable
final class MacExportModel: Identifiable {
    enum Load: Equatable {
        case loading
        case ready
        /// Why there is nothing to export, said in the footer.
        case unavailable(String)
    }

    let id = UUID()
    let photoId: String
    private(set) var details = MacPhotoDetails()
    /// Save as Copy adds a new picture to Photos: the photo has no file of its own.
    let savesToPhotos: Bool
    /// The editor's session, which keeps saving once it could (FS-27 AC-27).
    let session: GateSession?

    private var loads: [FileExportVersion: Load] = [:]
    private var previews: [FileExportVersion: CGImage] = [:]
    @ObservationIgnored private var pictures: [FileExportVersion: MacExportPicture] = [:]
    @ObservationIgnored private var sources: [MacPictureSource] = []
    /// Where the photo is; nil when the editor handed the picture over.
    @ObservationIgnored private let row: MacResizeModel.Row?
    @ObservationIgnored private let dependencies: MacDependencies
    /// Its own renderer: a full-size render never queues in front of another page's previews.
    @ObservationIgnored private let renderer = PhotoRenderService()
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var hasStarted = false

    /// Nil when the photo cannot be exported here: a video, or one no longer in the index.
    static func make(photoId: String, dependencies: MacDependencies) async -> MacExportModel? {
        let database = dependencies.database
        let (row, details) = await Task.detached(priority: .userInitiated) {
            (MacResizeModel.readRows([photoId], database: database).first, MacPhotoDetails.read(photoId, database: database))
        }.value
        return row.map { MacExportModel(row: $0, details: details, dependencies: dependencies) }
    }

    private init(row: MacResizeModel.Row, details: MacPhotoDetails, dependencies: MacDependencies) {
        photoId = row.id
        self.row = row
        self.details = details
        self.dependencies = dependencies
        savesToPhotos = row.kind == .photos
        session = nil
    }

    /// The editor's photo, with the edit on its canvas.
    init(photoId: String, dependencies: MacDependencies, details: MacPhotoDetails, source: PhotoRenderSourceInfo,
         recipe: PhotoEditRecipe, isPhotosLibrary: Bool, preview: CGImage?, session: GateSession) {
        self.photoId = photoId
        row = nil
        self.details = details
        self.dependencies = dependencies
        savesToPhotos = isPhotosLibrary
        self.session = session
        let home = isPhotosLibrary ? nil : source.url
        pictures = [.edited: MacExportPicture(info: source, recipe: recipe, homeFile: home),
                    .original: MacExportPicture(info: source, recipe: .identity, homeFile: home)]
        loads = [.edited: .ready, .original: .ready]
        previews[.edited] = preview
    }

    func load(_ version: FileExportVersion) -> Load { loads[version] ?? .loading }
    func preview(_ version: FileExportVersion) -> CGImage? { previews[version] }

    // MARK: Opening

    /// Finds the picture for `version`. The sheet's `.task` cancels it when
    /// another version is chosen; asked again, it starts over.
    func open(_ version: FileExportVersion) async {
        if pictures[version] == nil, let row {
            loads[version] = .loading
            do {
                let source = try await version == .edited ? MacPictureSource.open(row, dependencies: dependencies)
                    : MacPictureSource.openOriginal(row, dependencies: dependencies)
                guard !isClosed, !Task.isCancelled else { return discard(source) }
                let info: PhotoRenderSourceInfo
                do {
                    info = try await renderer.inspectSource(at: source.url)
                } catch {
                    discard(source)
                    throw error
                }
                guard !isClosed, !Task.isCancelled else { return discard(source) }
                sources.append(source)
                pictures[version] = MacExportPicture(info: info, recipe: source.recipe, homeFile: source.homeFile)
                loads[version] = .ready
                // No edit in the file: the original is this file with nothing drawn on it.
                if version == .edited, source.isOriginal {
                    pictures[.original] = MacExportPicture(info: info, recipe: .identity, homeFile: source.homeFile)
                    loads[.original] = .ready
                }
            } catch {
                guard !isClosed, !Task.isCancelled else { return }
                loads[version] = .unavailable(await unavailableReason(error, row: row))
                return
            }
        }
        guard previews[version] == nil, let picture = pictures[version] else { return }
        let image = try? await renderer.renderPreview(source: picture.info, recipe: picture.recipe, maximumDimension: 480)
        guard !isClosed, let image else { return }
        previews[version] = image
    }

    private func unavailableReason(_ error: Error, row: MacResizeModel.Row) async -> String {
        if error is PhotoRecipeStore.UnreadableRecipe {
            return String(localized: "This photo has an edit ShotDex can’t read. Export the original, or Revert to Original first.",
                          comment: "Mac export footer: the stored edit does not decode")
        }
        switch row.kind {
        case .server:
            return String(localized: "This photo is only on \(row.sourceName). Its original isn’t on this Mac.",
                          comment: "Mac Resize: a server-only photo has no preview")
        case .photos:
            return String(localized: "ShotDex couldn’t read this photo from Photos. If it is in iCloud, check the connection, then try again.",
                          comment: "Mac export footer: a Photos picture could not be read")
        case .file, .drive:
            if let file = await MacPhotoFiles.resolve(photoId, dependencies: dependencies), file.isPlaceholder {
                return String(localized: "This photo is in \(file.provider) and not on this Mac yet. Download it, then export it.",
                              comment: "Mac export footer: the original is a cloud placeholder; the argument is the provider")
            }
            return String(localized: "The file isn’t reachable. Connect its drive, then try again.",
                          comment: "Mac export footer: a file photo whose drive is away")
        }
    }

    private func discard(_ source: MacPictureSource) {
        Task.detached { source.discard() }
    }

    /// The sheet went. An export under way still reads the pictures; it lets them go itself.
    func close() {
        isClosed = true
        if !hasStarted { discardAll() }
    }

    private func discardAll() {
        sources.forEach(discard)
        sources = []
    }

    // MARK: What the file will be

    /// The photo as the plan sees it. No file stat here: this runs on the
    /// main actor, and a slow mount must not hold it.
    private func item(_ picture: MacExportPicture) -> FileExportItem {
        FileExportItem(
            id: photoId, filename: details.fileName.isEmpty ? picture.url.lastPathComponent : details.fileName,
            captureDate: details.captureDate ?? .distantPast,
            camera: details.camera, lens: details.lens, kind: .photo,
            // The bytes are the file read: its own name and extension.
            files: [FileExportSourceFile(key: "photo", filename: picture.url.lastPathComponent, role: .photo, isRAW: picture.info.isRAW)],
            pixelWidth: picture.info.pixelWidth, pixelHeight: picture.info.pixelHeight)
    }

    /// The folder Save as Copy writes into; nil for Photos.
    func copyFolder(_ version: FileExportVersion) -> URL? { pictures[version]?.homeFile?.deletingLastPathComponent() }

    /// The pixel size a choice writes: the photo as turned and cropped, at the preset.
    func pixelSize(_ preset: ResizePreset, version: FileExportVersion) -> CGSize? {
        pictures[version].flatMap { Self.pixelSize(of: $0.info, crop: $0.recipe.crop, preset: preset) }
    }

    nonisolated static func pixelSize(of source: PhotoRenderSourceInfo, crop: PhotoCropRecipe, preset: ResizePreset) -> CGSize? {
        var width = Double(source.pixelWidth), height = Double(source.pixelHeight)
        switch source.orientation {
        case .left, .leftMirrored, .right, .rightMirrored: swap(&width, &height)
        default: break
        }
        // The crop is of the photo already turned.
        if QuarterTurn.swapsSides(crop.quarterTurns) { swap(&width, &height) }
        width *= crop.rect.width
        height *= crop.rect.height
        guard width >= 1, height >= 1 else { return nil }
        let target = preset.targetPixelSize(sourceWidth: Int(width.rounded()), sourceHeight: Int(height.rounded()))
        return target.width > 0 && target.height > 0 ? target : CGSize(width: width.rounded(), height: height.rounded())
    }

    /// About how many bytes the file will be.
    func estimatedBytes(_ request: MacExportRequest) async -> Int64? {
        guard let picture = pictures[request.source] else { return nil }
        if request.copiesOriginal {
            let url = picture.url
            return await Task.detached(priority: .utility) {
                (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
            }.value
        }
        let options = PhotoExportOptions(format: request.format == .preserve ? .jpeg : request.format, quality: request.quality,
                                         preset: request.preset, metadata: request.metadata, cropAnchor: .center)
        return (try? await renderer.estimatedEncodedByteCount(source: picture.info, recipe: picture.recipe, options: options)).map(Int64.init)
    }

    /// The words a watermark's tokens are filled with for this photo.
    var tokenValues: OverlayTokenValues {
        OverlayTokenValues(
            camera: details.camera, lens: details.lens,
            focal: details.focalLength.map { "\(Int($0.rounded())) mm" },
            aperture: details.aperture.map { "f/\($0.formatted(.number.precision(.fractionLength(0...1))))" },
            shutter: details.shutter.map { "\($0) s" },
            iso: details.iso.map { "ISO \($0)" },
            date: details.captureDate.map { $0.formatted(date: .abbreviated, time: .omitted) },
            filename: details.fileName)
    }

    func clashes(_ request: MacExportRequest) async -> Int {
        guard let picture = pictures[request.source] else { return 0 }
        let item = item(picture)
        return await Task.detached(priority: .userInitiated) { MacExportFile.clashes(request, item: item, picture: picture) }.value
    }

    func outcome(_ request: MacExportRequest) async -> String? {
        guard let picture = pictures[request.source] else { return nil }
        let item = item(picture)
        return await Task.detached(priority: .utility) { MacExportFile.outcome(request, item: item, picture: picture) }.value
    }

    // MARK: Running

    /// An edit made in ShotDex goes into the file: that is what ShotDex
    /// Unlock is for (FS-27 §3.2). The original and an unedited photo are free.
    func needsUnlock(_ request: MacExportRequest) -> Bool {
        request.source == .edited && pictures[.edited]?.recipe.isIdentity == false
    }

    /// Renders and writes the photo off the main actor. The run outlives the
    /// sheet and a photo change. False when nothing started.
    @discardableResult
    func run(_ request: MacExportRequest) -> Bool {
        guard let picture = pictures[request.source] else { return false }
        let item = item(picture), renderer = renderer
        let addToPhotos = Self.addToPhotos(dependencies)
        let isCopy = request.output == .copy
        let started = dependencies.exports.exportPhoto(
            title: isCopy
                ? String(localized: "Saving a copy of \(item.filename)", comment: "Mac Activity › Background: Save as Copy is writing")
                : String(localized: "Exporting \(item.filename)", comment: "Mac Activity › Background: Export Files is writing"),
            detail: !isCopy ? request.folderTitle
                : savesToPhotos ? String(localized: "To Photos", comment: "Mac Activity › Background: where Save as Copy writes a Photos picture")
                : String(localized: "Beside the original", comment: "Mac Activity › Background: where Save as Copy writes"),
            name: item.filename) {
                // `write` is nonisolated: it runs off the main actor, and Stop
                // (the task's cancel) reaches its cancellation checks.
                let note = await MacExportFile.write(request, item: item, picture: picture, renderer: renderer, addToPhotos: addToPhotos)
                self.discardAll()
                return note
            }
        if started { hasStarted = true }
        return started
    }

    private static func addToPhotos(_ dependencies: MacDependencies) -> MacExportFile.AddToPhotos {
        #if DEBUG
        // The demo never writes to Photos: its copies go to a folder of its own.
        if MacDemoLibrary.isOn {
            return { file, name in
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexExportTest/Photos", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let target = folder.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: file, to: target)
            }
        }
        #endif
        let library = dependencies.photoLibrary
        return { file, name in _ = try await library.saveImageFile(at: file, filename: name) }
    }
}
