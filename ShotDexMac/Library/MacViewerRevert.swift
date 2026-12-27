import Observation
import ShotDexKit
import SwiftUI

/// Where the edits the viewer names are; nil: the photo is as it came.
struct MacViewerEditState: Equatable {
    /// A recipe here, over a file that is never written.
    var inShotDex: Bool
    /// An edit saved into the Photos library, ShotDex's or another app's.
    var inPhotos: Bool

    /// A recipe of a Photos-only picture is an unfinished draft, not an edit
    /// anyone sees: it does not count.
    init?(_ edits: PhotoReverter.Edits, keepsRecipe: Bool) {
        inShotDex = edits.inShotDex && keepsRecipe
        inPhotos = edits.inPhotos
        guard inShotDex || inPhotos else { return nil }
    }
}

/// Revert to Original on the photo open in the viewer: one state for the
/// inspector's Edits section and for Edit › Revert to Original…, so the menu
/// row works with the inspector hidden and in full screen (FS-18.01b §2).
@MainActor
@Observable
final class MacViewerRevert {
    /// The photo `state`, `failure` and `reverted` are about.
    private(set) var loadedFor: String?
    private(set) var state: MacViewerEditState?
    /// Why the last revert did not go, for the inspector.
    private(set) var failure: String?
    /// "Reverted to original" where the section was, until the photo changes.
    private(set) var reverted = false
    /// The confirmation is asked for (`MacViewerRevertHost` shows it).
    var asks = false

    /// The menu row is on: the photo on screen was read, and has an edit.
    func canRevert(_ photoId: String?) -> Bool {
        photoId != nil && loadedFor == photoId && state != nil
    }

    func load(_ id: String, dependencies: MacDependencies) async {
        if loadedFor != id { (state, failure, reverted, asks) = (nil, nil, false, false) }
        let found = await dependencies.photoReverter.edits(of: id)
        let keepsRecipe = await Self.keepsRecipe(id, database: dependencies.database)
        guard !Task.isCancelled else { return }
        loadedFor = id
        state = MacViewerEditState(found, keepsRecipe: keepsRecipe)
        if state != nil { reverted = false }
    }

    /// Reverts `id`. The inspector says how it ended; hidden, `say` does.
    func revert(_ id: String, rotator: MacPhotoRotator) async -> PhotoReverter.Outcome {
        failure = nil
        let outcome = await rotator.revert(id)
        guard id == loadedFor else { return outcome }
        switch outcome {
        case .reverted: (state, reverted) = (nil, true)
        case .cancelled: break
        case .failed(let reason): failure = Self.failureWords(reason)
        }
        return outcome
    }

    static func failureWords(_ reason: String) -> String {
        String(localized: "Couldn’t revert. \(reason)", comment: "Mac viewer: Revert to Original failed; the reason, a full sentence")
    }

    /// The recipe store holds the edits of file copies; a Photos-only item
    /// keeps its own in Photos. The demo's photos have no copies and keep
    /// recipes, except where they stand in for Photos pictures.
    private static func keepsRecipe(_ id: String, database: AppDatabase) async -> Bool {
        #if DEBUG
        if MacDemoLibrary.isOn { return MacDemoLibrary.section != "editPhotos" }
        #endif
        return !(await MacPhotoFiles.isPhotosOnly(id, database: database))
    }
}

/// Reads the edits of the photo in the viewer and asks before a revert,
/// whichever control asked. On the window: the inspector may be hidden.
struct MacViewerRevertHost: ViewModifier {
    let menu: MacPhotoMenu?
    let viewerId: String?
    let showsInspector: Bool

    func body(content: Content) -> some View {
        if let menu {
            content.modifier(Host(menu: menu, viewerId: viewerId, showsInspector: showsInspector))
        } else {
            content
        }
    }

    private struct Host: ViewModifier {
        let menu: MacPhotoMenu
        let viewerId: String?
        let showsInspector: Bool
        @Environment(MacDependencies.self) private var dependencies

        /// Read again when Rotate, a revert or a mark changed the photo.
        private var loadKey: String {
            guard let viewerId else { return "" }
            return "\(viewerId)-\(menu.marksGeneration)-\(dependencies.rotations.drawKey(of: viewerId))"
        }

        func body(content: Content) -> some View {
            @Bindable var revert = menu.revert
            content
                .task(id: loadKey) {
                    if let viewerId { await revert.load(viewerId, dependencies: dependencies) }
                }
                .confirmationDialog(String(localized: "Revert to the Original?", comment: "Mac viewer: Revert to Original confirmation title"),
                                    isPresented: $revert.asks) {
                    Button(String(localized: "Revert to Original", comment: "Mac viewer: drop the ShotDex edit"), role: .destructive) { go() }
                    Button(String(localized: "Cancel", comment: "Mac sheet: cancel"), role: .cancel) {}
                } message: {
                    if revert.state?.inPhotos == true {
                        Text("This throws away every edit saved to this photo, including edits made in Photos. This can’t be undone.",
                             comment: "Mac viewer: what Revert to Original does to a Photos library photo")
                    } else {
                        Text("This throws away every edit saved to this photo. This can’t be undone. The image file itself was never changed.",
                             comment: "Mac viewer: what Revert to Original does to a folder photo")
                    }
                }
        }

        private func go() {
            let revert = menu.revert, menu = menu
            // The photo the dialog was about, not one stepped to since.
            guard let id = viewerId, revert.canRevert(id), !dependencies.photoReverter.isBusy else { return }
            let isSaidInline = showsInspector
            Task {
                let outcome = await revert.revert(id, rotator: menu.rotator)
                guard !isSaidInline else { return }
                switch outcome {
                case .reverted:
                    MacDependencies.showToast(String(localized: "Reverted to original", comment: "Mac viewer: Revert to Original finished"))
                case .cancelled: break
                case .failed(let reason): menu.failure = MacViewerRevert.failureWords(reason)
                }
            }
        }
    }
}
