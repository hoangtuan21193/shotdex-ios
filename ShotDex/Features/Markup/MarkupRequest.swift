import Photos
import ShotDexKit
import SwiftUI

/// Markup asked for on one photo (FS-05.05 §2). The root presents it for a
/// selection, the menu bar and Utilities; the viewer presents its own.
struct MarkupRequest: Identifiable {
    let id = UUID()
    let origin: PhotoEditOrigin
    var metadata: PhotoMetadata?
    var album: PHAssetCollection?
    var source: PhotoEditSource?
    /// Runs once Markup has closed.
    var onSaved: (MarkupModel.Saved.Result) -> Void = { _ in }

    /// The photo ready to open: its RAW reads, and a RAW + JPEG pair has been
    /// asked about. Nil when the user was told why not, or cancelled.
    @MainActor
    static func make(
        photoId: String, album: PHAssetCollection? = nil, dependencies: AppDependencies,
        onSaved: @escaping (MarkupModel.Saved.Result) -> Void
    ) async -> MarkupRequest? {
        let metadata = try? dependencies.libraryQueries.metadata(assetId: photoId)
        guard let asset = PhotoLibraryService.fetchAssets(ids: [photoId]).first else {
            let url = dependencies.photoLibrary.filePhotoURL(photoId)
            guard let url, await Task.detached(operation: { FileManager.default.isReadableFile(atPath: url.path) }).value else {
                await MarkupPrompt.say(.fileIsAway(name: metadata?.originalFilename))
                return nil
            }
            if let refusal = await refusal(of: url) {
                await MarkupPrompt.say(refusal)
                return nil
            }
            return MarkupRequest(origin: .fileCopy(FileCopyPhoto(photoId: photoId, url: url)), metadata: metadata, onSaved: onSaved)
        }
        guard asset.mediaType == .image else { return nil }
        let index = dependencies.unsupportedRAWIndex
        if let message = index.message(for: photoId) {
            let downloads = dependencies.originalDownloads
            await MarkupPrompt.say(.unreadableRAW(name: metadata?.originalFilename, message)) {
                Task { await PhotoShareSheet.share(assets: [asset], downloads: downloads, unreadableRAW: [photoId]) }
            }
            return nil
        }
        let choice = EditSourceChoice(
            resources: EditSourcePrompt.resources(of: asset), rawIsReadable: !index.isCameraUnreadable(assetId: photoId)
        )
        // Only the picture has another app's edit: no file to choose (AC-94).
        if choice.isPair, await dependencies.photoEditing.isEditedElsewhere(asset) {
            return MarkupRequest(origin: .asset(asset), metadata: metadata, album: album, onSaved: onSaved)
        }
        guard let source = await pick(choice) else { return nil }
        return MarkupRequest(origin: .asset(asset), metadata: metadata, album: album, source: source.value, onSaved: onSaved)
    }

    /// The same two questions of a server original already on this device.
    @MainActor
    static func source(of photo: FetchedServerPhoto) async -> Picked? {
        let refusal = await refusal(of: photo.rawURL ?? photo.primaryURL)
        let isPair = photo.rawURL != nil && photo.files.count > 1
        if let refusal, !isPair {
            await MarkupPrompt.say(refusal)
            return nil
        }
        return await pick(EditSourceChoice(resources: isPair ? [.rendered, .raw] : [.rendered], rawIsReadable: refusal == nil))
    }

    /// The file to open; `value` is nil when the photo has only one.
    struct Picked { let value: PhotoEditSource? }

    @MainActor
    private static func pick(_ choice: EditSourceChoice) async -> Picked? {
        guard choice.isPair else { return Picked(value: nil) }
        await MarkupPrompt.menuIsGone()
        return await EditSourcePrompt.ask(choice).map(Picked.init)
    }

    /// Asked of the file itself, before Markup shows anything.
    static func refusal(of url: URL) async -> MarkupPrompt.Refusal? {
        let name = url.lastPathComponent
        guard FileTypeBadge.isRAW(filename: name) else { return nil }
        return await Task.detached {
            PhotoRenderService.canDecodeRAW(at: url) ? nil
                : .unreadableRAW(name: name, RAWFileCamera.error(for: url, filename: name).message)
        }.value
    }
}

/// Why Markup did not open. UIKit, so every way in says it the same way.
enum MarkupPrompt {
    enum Refusal: Equatable, Sendable {
        case unreadableRAW(name: String?, UnsupportedRAWMessage)
        case fileIsAway(name: String?)

        var title: String {
            switch self {
            case .unreadableRAW(let name?, _), .fileIsAway(let name?):
                String(localized: "Can't Open \(name)", comment: "Markup: alert title, the argument is a file name")
            case .unreadableRAW(nil, let message): message.title
            case .fileIsAway(nil): String(localized: "Can't Open This Photo", comment: "Markup: alert title")
            }
        }

        var text: String {
            switch self {
            case .unreadableRAW(_, let message): message.text
            case .fileIsAway:
                String(localized: "Markup opens photos in Photos and in folders you can reach now. Connect the drive or folder and try again.",
                       comment: "Markup: why a photo kept only on a drive, in a folder or on a server did not open")
            }
        }
    }

    @MainActor
    static func say(_ refusal: Refusal, shareOriginal: (() -> Void)? = nil) async {
        await menuIsGone()
        guard let presenter = PhotoShareSheet.topPresenter() else { return }
        let alert = UIAlertController.accented(title: refusal.title, message: refusal.text, preferredStyle: .alert)
        if case .unreadableRAW(_, let message) = refusal, message.offersShareOriginal, let shareOriginal {
            alert.addAction(UIAlertAction(
                title: String(localized: "Share Original", comment: "Alert button: share the original file of a RAW iOS can't read"),
                style: .default
            ) { _ in shareOriginal() })
        }
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .cancel))
        presenter.present(alert, animated: true)
    }

    /// The menu or picker that asked for Markup may still be closing, and
    /// nothing can be presented from it.
    @MainActor
    static func menuIsGone() async {
        for _ in 0..<20 {
            if let presenter = PhotoShareSheet.topPresenter(), !presenter.isBeingDismissed, !presenter.isBeingPresented { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

extension AppNavigation {
    /// Opens Markup over the whole window on the one photo chosen.
    func openMarkup(
        _ photoId: String?, album: PHAssetCollection? = nil, dependencies: AppDependencies,
        onSaved: @escaping (MarkupModel.Saved.Result) -> Void
    ) {
        guard let photoId else { return }
        Task { @MainActor in
            markupRequest = await .make(photoId: photoId, album: album, dependencies: dependencies, onSaved: onSaved)
        }
    }
}

extension View {
    func markupPresenter(_ request: Binding<MarkupRequest?>) -> some View {
        modifier(MarkupPresenter(request: request))
    }
}

private struct MarkupPresenter: ViewModifier {
    @Environment(AppDependencies.self) private var dependencies
    @Binding var request: MarkupRequest?
    /// Kept for `onDismiss`: the viewer pages and the grid opens a photo only
    /// once the cover is gone.
    @State private var finished: Finished?

    private struct Finished {
        let request: MarkupRequest
        let result: MarkupModel.Saved.Result
    }

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $request, onDismiss: finish) { request in
            MarkupScreen(
                origin: request.origin, metadata: request.metadata, sourceAlbum: request.album, requestedSource: request.source,
                onSaved: { finished = Finished(request: request, result: $0.result) }
            )
        }
    }

    private func finish() {
        guard let finished else { return }
        self.finished = nil
        if case .file(let url) = finished.result {
            dependencies.banner.show(String(localized: "Saved \(url.lastPathComponent) next to the original.",
                                            comment: "Editor banner after Save as Copy on a file photo"))
            // The folder is read again so the new file is in the library.
            let copies = OpenCopyQueries(database: dependencies.database), sources = dependencies.sources
            if let id = finished.request.origin.fileCopy?.photoId, let source = try? copies.openCopy(photoId: id)?.sourceId {
                Task { await sources.readWhenFree(sourceId: source) }
            }
        }
        finished.request.onSaved(finished.result)
    }
}
