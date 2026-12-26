import CoreImage
import ShotDexKit

/// Renders an edit to a file for `ServerExportModel`, without an editor on
/// screen: `PhotoEditingService` drives the whole save.
@MainActor
enum ServerPhotoRenderer {
    /// A pasted Upright mode solved on this photo's own pixels, once, before
    /// the save — so the saved recipe carries the transform and reopening it
    /// solves nothing (FS-03.15b AC-28).
    static func resolvingUpright(
        _ recipe: PhotoEditRecipe,
        source: LoadedPhotoEditSource,
        service: PhotoEditingService
    ) async throws -> PhotoEditRecipe {
        guard recipe.upright.needsSolving else { return recipe }
        var identity = PhotoEditRecipe.identity
        identity.source = recipe.source
        identity.sourceFilename = recipe.sourceFilename
        let original = try await service.renderer.renderPreview(
            source: source.info,
            recipe: identity,
            maximumDimension: CGFloat(UprightAnalyzer.analysisSide * 2)
        )
        return UprightResolver.resolve(recipe, on: CIImage(cgImage: original), context: Self.uprightContext)
    }

    private static let uprightContext = CIContext(options: [.cacheIntermediates: false])

    /// A server photo's edit rendered to a file for export (FS-17.06 §6): the
    /// steps of a save, with a file in `folder` at the end instead of Photos.
    /// The file is named the way it lands — `<name>_edited.<ext>` — so a
    /// share carries a real name too.
    static func renderToFile(
        _ photo: FetchedServerPhoto,
        recipe: PhotoEditRecipe,
        service: PhotoEditingService,
        format: PhotoOutputFormat,
        metadata: MetadataLevel,
        resize: ResizePreset? = nil,
        watermark: WatermarkStamp? = nil,
        into folder: URL
    ) async throws -> URL {
        let session = try await service.beginSession(for: .serverFile(photo))
        defer { service.endSession(session) }
        guard let option = session.preferredSource(for: recipe) else {
            throw PhotoEditingError.missingSource
        }
        let source = try await service.loadSource(option, in: session)
        var recipe = recipe
        recipe.source = option.source
        recipe.sourceFilename = option.filename
        recipe = try await resolvingUpright(recipe, source: source, service: service)
        let written = format == .heic && !PhotoEditingService.supportsHEICEncoding ? .jpeg : format
        let name = ServerUploadPath.editedFilename(original: photo.photo.primary.name, rendered: "x.\(written.fileExtension)")
        let url = folder.appendingPathComponent(name)
        try await service.writeRender(
            source: source,
            recipe: recipe.expandingTokens(OverlayTokenValues(metadata: nil)),
            format: written,
            metadata: metadata,
            resize: resize,
            watermark: watermark,
            to: url
        )
        return url
    }
}
