import Foundation
import os
import Photos
import ShotDexKit

/// A Photos library picture opened for editing: the file the editor renders
/// and the edit Photos holds for it (ShotDex's adjustment data), if any.
struct MacPhotosOpened: Sendable {
    let url: URL
    let committed: PhotoEditRecipe?
    /// `committed` is all of the edit: no layer was dropped as unreadable.
    var isWhole = true
    /// When Photos last changed the picture: a draft written after it is
    /// work the user did here and never got into Photos (a crash, a failed
    /// close); one written before it is older than Photos.
    var modified: Date?
}

/// How a Photos library picture is read and written back. Done writes the
/// edit into the asset (FS-03.06 §2 Save Changes): Photos and the iPhone see
/// it, Photos' own Revert still works. The demo has its own, which never
/// reaches PhotoKit.
@MainActor
protocol MacPhotosEditing: AnyObject {
    func open(_ assetId: String) async throws -> MacPhotosOpened
    /// Writes `recipe` into the asset, its picture drawn from `renderRecipe`
    /// (the same edit, its text fields filled in). Once Photos took it, it does not
    /// throw: the picture is opened again for the next Done, best effort —
    /// the new file when that went, nil when it did not (the next Done opens it).
    func done(_ assetId: String, recipe: PhotoEditRecipe, renderRecipe: PhotoEditRecipe) async throws -> URL?
    func close(_ assetId: String)
    /// The editor went: every session and its temporary original goes too.
    func releaseAll()
}

/// The real one: `PhotoEditingService`, the iPhone's Save Changes.
@MainActor
final class MacPhotosLibraryEditor: MacPhotosEditing {
    private let service: PhotoEditingService
    /// The first edit of a RAW + JPEG pair opens its JPEG. Off unless the
    /// owner says so: the session's own choice, the RAW. Asked at each open.
    private let prefersJPEG: () -> Bool
    private var sessions: [String: (session: PhotoEditingSession, source: LoadedPhotoEditSource)] = [:]

    init(renderer: PhotoRenderService, prefersJPEG: @escaping () -> Bool = { false }) {
        self.prefersJPEG = prefersJPEG
        service = PhotoEditingService(renderer: renderer)
    }

    func open(_ assetId: String) async throws -> MacPhotosOpened {
        // The fetch reads the library: off the main actor.
        let box = await Task.detached(priority: .userInitiated) {
            MacAssetBox(asset: PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil).firstObject)
        }.value
        guard let asset = box.asset else { throw PhotoEditingError.unavailable }
        let session = try await service.beginSession(for: asset, isOnCanvas: true)
        // An edit already made keeps its file.
        let preferred = session.recalledRecipe == nil && prefersJPEG()
            ? session.sourceOptions.first { !$0.isRAW } : nil
        guard let option = preferred ?? session.preferredSource(for: session.recalledRecipe) else { throw PhotoEditingError.missingSource }
        let source = try await service.loadSource(option, in: session)
        sessions[assetId] = (session, source)
        return MacPhotosOpened(url: source.info.url, committed: session.recalledRecipe, isWhole: session.recallsWholeEdit, modified: asset.modificationDate)
    }

    func done(_ assetId: String, recipe: PhotoEditRecipe, renderRecipe: PhotoEditRecipe) async throws -> URL? {
        // A Done whose reopen failed left no session: open it now.
        if sessions[assetId] == nil { _ = try await open(assetId) }
        guard let open = sessions[assetId] else { throw PhotoEditingError.unavailable }
        _ = try await service.saveChanges(session: open.session, source: open.source, recipe: recipe, renderRecipe: renderRecipe, requestedFormat: .preserve)
        // The write retired that session; the canvas still reads its file
        // until the new one is in, so it is not released here.
        sessions[assetId] = nil
        return try? await self.open(assetId).url
    }

    func close(_ assetId: String) {
        sessions[assetId] = nil
    }

    func releaseAll() {
        sessions = [:]
        service.releaseCachedSessions()
    }
}

/// A fetched asset carried out of the detached fetch. PHAsset is immutable
/// once fetched; it is only read on the main actor after this.
private struct MacAssetBox: @unchecked Sendable {
    let asset: PHAsset?
}

#if DEBUG
/// The demo's Photos library: the demo picture as the original, and what
/// Done wrote kept for this launch. Never PhotoKit — the user's library is
/// never touched by a test (user 2026-11-06). `-ShotDexDemoDoneFails`
/// makes Done fail, to see the error and that the edit stays.
@MainActor
final class MacDemoPhotosEditor: MacPhotosEditing {
    /// Behind a lock: `PhotoReverter` reads it off the main actor.
    private nonisolated static let store = OSAllocatedUnfairLock<[String: PhotoEditRecipe]>(initialState: [:])
    nonisolated static var committed: [String: PhotoEditRecipe] { store.withLock { $0 } }

    nonisolated static func commit(_ recipe: PhotoEditRecipe?, for assetId: String) {
        store.withLock { $0[assetId] = recipe }
    }

    func open(_ assetId: String) async throws -> MacPhotosOpened {
        guard let url = await Task.detached(operation: { MacDemoLibrary.pictureFiles(for: [assetId]).first }).value else {
            throw PhotoEditingError.missingSource
        }
        return MacPhotosOpened(url: url, committed: Self.committed[assetId])
    }

    func done(_ assetId: String, recipe: PhotoEditRecipe, renderRecipe: PhotoEditRecipe) async throws -> URL? {
        // About what a Photos write takes, so the spinner on Done is seen.
        try await Task.sleep(for: .milliseconds(600))
        if ProcessInfo.processInfo.arguments.contains("-ShotDexDemoDoneFails") { throw PhotoEditingError.cannotEncode }
        Self.commit(recipe, for: assetId)
        return try? await open(assetId).url
    }

    func close(_ assetId: String) {}
    func releaseAll() {}
}

extension PhotoReverter.PhotosEdits {
    /// The demo's Photos edits. `-ShotDexFailRevert` makes the revert fail,
    /// as on the iPhone, to see the reason in the inspector.
    static let macDemo = Self(
        isEdited: { id in MacDemoPhotosEditor.committed[id].map { !$0.isIdentity } ?? false },
        revert: { id in
            if ProcessInfo.processInfo.arguments.contains("-ShotDexFailRevert") { throw PhotoReverter.Failure.notAllowed }
            MacDemoPhotosEditor.commit(nil, for: id)
        }
    )
}
#endif
