import Photos
import SwiftUI

/// What the photo menu (`MacPhotoMenu`) asks of the window: Move to Trash
/// runs the delete flow with its prompts (FS-19.04, the same gate as a smart
/// album's Delete), and New Album asks for a name.
struct MacPhotoMenuHost: ViewModifier {
    let menu: MacPhotoMenu
    let library: LibraryModel?
    /// Read again when a star, flag or favorite changes (the inspector).
    var selection: MacSelectionModel?

    @Environment(MacDependencies.self) private var dependencies
    @State private var deletion = PhotoDeletionFlow()
    @State private var sourceDeletion: DeletionTargetQueries.Request?
    @State private var deleteError: String?
    @State private var albumName = ""
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.undoManager) private var undoManager
    /// The plan of a Move to Trash is being read: a second one waits for it.
    @State private var isReadingPlan = false
    /// A Move / Delete waiting on which copies go (`MacDeleteCopiesSheet`).
    @State private var copiesRequest: MacDeleteCopiesRequest?
    /// Confirmed in the checklist; runs once its sheet has gone, so the
    /// red no-Trash dialog is never presented over a closing sheet.
    @State private var confirmedCopies: DeletionTargetQueries.Request?
    /// Hidden or unhidden while this window was behind: reload when it comes forward.
    @State private var missedHiddenChange = false

    func body(content: Content) -> some View {
        @Bindable var menu = menu
        content
            .photoDeletionPrompts(deletion)
            .sourceDeletion($sourceDeletion, context: dependencies.sourceDeletion) { removed, _ in
                library?.removeDeleted(ids: removed)
            }
            // A window closed mid-dismiss drops the confirmed run: nothing is deleted.
            .sheet(item: $copiesRequest, onDismiss: {
                if let confirmed = confirmedCopies {
                    confirmedCopies = nil
                    sourceDeletion = confirmed
                }
            }) { pending in
                MacDeleteCopiesSheet(copies: pending.copies, photoCount: pending.photoIds.count, fileName: pending.fileName,
                                     cancel: { copiesRequest = nil },
                                     confirm: { picked in
                                         // Photos not indexed yet (no copy row) go with the Photos part, as without the checklist.
                                         let destinations = picked.map { $0.map(\.destination) }
                                             + pending.photosOnly.map { _ in [DeletionDestination.recentlyDeleted] }
                                         var plan = MixedDeletionPlan(photos: destinations, selection: .photos)
                                         plan.trashName = MixedDeletionPlan.macTrashName
                                         var request = DeletionTargetQueries.Request(photoIds: pending.photoIds, targets: picked,
                                                                                      photosOnly: pending.photosOnly, plan: plan)
                                         request.isConfirmed = true
                                         confirmedCopies = request
                                         copiesRequest = nil
                                     })
                .id(pending.id)
            }
            // File › Keep on This Mac… or the photo menu's row (board `MAC_KeepOnMac`).
            .sheet(item: $menu.keepRequest) { request in
                MacKeepSheet(request: request) { menu.keepRequest = nil }
            }
            // File › Save and Export… (board `MAC_Export`).
            .sheet(item: $menu.exportRequest) { MacExportSheet(model: $0) }
            .alert(String(localized: "Couldn't Delete", comment: "Mac: a delete failed"),
                   isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
                Button(String(localized: "OK", comment: "Delete: dismiss"), role: .cancel) {}
            } message: {
                Text(deleteError ?? "")
            }
            .alert(String(localized: "New Album", comment: "Mac: name a new album, title"),
                   isPresented: Binding(get: { menu.albumRequest != nil }, set: { if !$0 { menu.albumRequest = nil } }),
                   presenting: menu.albumRequest) { request in
                TextField(String(localized: "Album Name", comment: "Mac: new album name field"), text: $albumName)
                Button(String(localized: "Cancel", comment: "Mac: new album, dismiss"), role: .cancel) { albumName = "" }
                Button(String(localized: "Create", comment: "Mac: new album, create it")) {
                    let name = albumName.trimmingCharacters(in: .whitespacesAndNewlines)
                    albumName = ""
                    menu.createAlbum(named: name, ids: request.ids, kind: request.kind)
                }
                .disabled(albumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: { request in
                Text(request.kind == .shotDex
                     // Where it lives and what it takes: never in Photos, any source (FS-19.05 §6).
                     ? String(localized: "New albums are ShotDex albums: they hold photos from any source and are not added to the Photos app.",
                              comment: "Add to Collection: footer under New Album once the library has a source besides Photos")
                     : request.photosCount == 0
                     ? String(localized: "The album is made in Photos.", comment: "Mac: new empty album")
                     : request.photosCount == 1
                     ? String(localized: "The selected photo goes into a new album in Photos.", comment: "Mac: new album with one photo")
                     : String(localized: "\(request.photosCount) selected photos go into a new album in Photos.",
                              comment: "Mac: new album with the selection; only photos in Photos go in (plural)"))
            }
            // A ShotDex album's Rename… and Delete Album… (sidebar row, Albums tile).
            .alert(String(localized: "Rename Album", comment: "Mac Albums: rename, title"),
                   isPresented: Binding(get: { menu.shotDexAlbumToRename != nil }, set: { if !$0 { menu.shotDexAlbumToRename = nil } }),
                   presenting: menu.shotDexAlbumToRename) { album in
                TextField(String(localized: "Album Name", comment: "Mac Albums: rename field"), text: $albumName)
                Button(String(localized: "Cancel", comment: "Mac Albums: rename, dismiss"), role: .cancel) { albumName = "" }
                Button(String(localized: "Rename", comment: "Mac Albums: rename, confirm")) {
                    let name = albumName
                    albumName = ""
                    menu.renameShotDexAlbum(album.id, to: name)
                }
                // Blank or unchanged: nothing to rename.
                .disabled([ "", album.name ].contains(albumName.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            .confirmationDialog(String(localized: "Delete “\(menu.shotDexAlbumToDelete?.name ?? "")”?", comment: "Mac Albums: delete album, title"),
                                isPresented: Binding(get: { menu.shotDexAlbumToDelete != nil }, set: { if !$0 { menu.shotDexAlbumToDelete = nil } }),
                                presenting: menu.shotDexAlbumToDelete) { album in
                Button(String(localized: "Delete Album", comment: "Mac Albums: delete album, confirm"), role: .destructive) { menu.deleteShotDexAlbum(album.id) }
                Button(String(localized: "Cancel", comment: "Mac Albums: delete album, dismiss"), role: .cancel) {}
            } message: { _ in
                Text("The photos stay in your library.", comment: "ShotDex album: what Delete Album leaves")
            }
            .alert(String(localized: "Couldn’t Finish", comment: "Mac photo menu: an action failed, title"),
                   isPresented: Binding(get: { menu.failure != nil }, set: { if !$0 { menu.failure = nil } })) {
                Button(String(localized: "OK", comment: "Mac photo menu: dismiss"), role: .cancel) {}
            } message: {
                Text(menu.failure ?? "")
            }
            .confirmationDialog(hideTitle(menu.hideRequest),
                                isPresented: Binding(get: { menu.hideRequest != nil }, set: { if !$0 { menu.hideRequest = nil } }),
                                presenting: menu.hideRequest) { request in
                // The safe choice first and on Return: Hide in ShotDex Only changes nothing in Photos.
                ForEach(request.commands.sorted { $0 == .hideInShotDexOnly && $1 != .hideInShotDexOnly }, id: \.title) { command in
                    if command == .hideInShotDexOnly {
                        Button(command.title) { menu.hide(command, ids: request.ids, touchesPhotos: request.touchesPhotos, undoManager: undoManager) }
                            .keyboardShortcut(.defaultAction)
                    } else {
                        Button(command.title) { menu.hide(command, ids: request.ids, touchesPhotos: request.touchesPhotos, undoManager: undoManager) }
                    }
                }
                Button(String(localized: "Cancel", comment: "Mac hide: dismiss"), role: .cancel) {}
            } message: { request in
                Text(request.commands.count > 1
                     ? String(localized: "Hidden photos leave All Photos, albums and search; unhide them in Collections › Hidden. Hide in Photos also puts their Photos copies in the Hidden album of the Photos app, on every device; to bring those back, use the Photos app.",
                              comment: "Mac hide: photos both in Photos and elsewhere")
                     : request.touchesPhotos
                     ? String(localized: "Hidden photos leave All Photos, albums and search; unhide them in Collections › Hidden. Photos items also go to the Hidden album of the Photos app, on every device; to bring them back there, use the Photos app.",
                              comment: "Mac hide: photos only in Photos")
                     : String(localized: "Hidden photos leave All Photos, albums and search; unhide them in Collections › Hidden. Their files are not changed.",
                              comment: "Mac hide: photos only in folders or on servers"))
            }
            // One model serves every window: the front one reloads it; the
            // rebuilt grid drops the hidden photos from its own selection.
            .onReceive(NotificationCenter.default.publisher(for: .macHiddenChanged)) { _ in
                guard appearsActive else { missedHiddenChange = true; return }
                library?.reload()
            }
            .onChange(of: appearsActive) { _, isActive in
                guard isActive, missedHiddenChange else { return }
                missedHiddenChange = false
                library?.reload()
            }
            .onChange(of: menu.trashRequest) { _, ids in
                guard let ids else { return }
                menu.trashRequest = nil
                delete(ids, selection: menu.trashSelection)
            }
            .task(id: dependencies.photoLibrary.assetChangeToken) { await menu.loadAlbums() }
            .task { await menu.followShotDexAlbums() }
            // Rename starts from the album's name, as Finder's does.
            .onChange(of: menu.shotDexAlbumToRename?.id) { albumName = menu.shotDexAlbumToRename?.name ?? "" }
            .onChange(of: menu.marksGeneration) { selection?.reload() }
            // Nothing on screen (a filter or place with no photos): nothing selected.
            .onChange(of: library?.items.isEmpty == true) { _, isEmpty in if isEmpty { selection?.set([]) } }
    }

    private func hideTitle(_ request: MacHideRequest?) -> String {
        let count = request?.ids.count ?? 0
        return count == 1 ? String(localized: "Hide 1 Photo?", comment: "Mac hide: confirm, one photo")
                          : String(localized: "Hide \(count) Photos?", comment: "Mac hide: confirm, several photos")
    }

    /// Folder and server photos have no PHAsset: PhotoKit alone would drop
    /// them and report success (FS-19.04 §2), so their plan is read first —
    /// off the main actor.
    private func delete(_ ids: [String], selection: MixedDeletionPlan.Selection) {
        // One at a time: a checklist open, confirmed or running blocks a second.
        guard let library, !deletion.isChecking, !isReadingPlan, copiesRequest == nil, confirmedCopies == nil,
              sourceDeletion == nil else { NSSound.beep(); return }
        isReadingPlan = true
        Task {
            defer { isReadingPlan = false }
            // A failed read must not fall through to the PhotoKit-only path,
            // which would drop folder and server copies and call it done.
            let queries = dependencies.sourceDeletion.makeQueries()
            // Every copy, read once; the plain request only when no photo
            // has a choice of copies.
            let read = await Task.detached(priority: .userInitiated) {
                Result { () -> (DeletionTargetQueries.Request?, [[DeletionTarget]]) in
                    let copies = try queries.allCopies(photoIds: ids)
                    if copies.contains(where: { $0.count > 1 }) { return (nil, copies) }
                    return (try queries.request(photoIds: ids, selection: selection), copies)
                }
            }.value
            let request: DeletionTargetQueries.Request?
            let copies: [[DeletionTarget]]
            switch read {
            case .success(let found): (request, copies) = found
            case .failure(let error):
                deleteError = error.localizedDescription
                return
            }
            // A photo in more than one place: which copies go is the user's
            // pick (FS-19.04 §1), the one it opens from checked.
            if copies.contains(where: { $0.count > 1 }) {
                let covered = Set(copies.compactMap(\.first?.photoId))
                let name = ids.count == 1 ? copies.first?.compactMap(\.relativePath).first.map { ($0 as NSString).lastPathComponent } : nil
                copiesRequest = MacDeleteCopiesRequest(photoIds: ids, copies: copies, photosOnly: ids.filter { !covered.contains($0) },
                                                       fileName: name)
                return
            }
            if var request {
                request.plan.trashName = MixedDeletionPlan.macTrashName
                sourceDeletion = request
                return
            }
            #if DEBUG
            // The demo's photos are rows, not Photos assets: never ask PhotoKit to delete.
            if MacDemoLibrary.isOn {
                deleteError = String(localized: "The demo library's photos can't be deleted.", comment: "Mac: Move to Trash in the demo library")
                return
            }
            #endif
            deletion.delete(ids, gate: dependencies.photoDeletionGate, perform: { targets in
                try await library.deleteAssets(ids: Set(targets), checkingServer: false)
            }, finished: { result in
                switch result {
                case .success, .failure(is CancellationError): break
                case .failure(let error):
                    if (error as? PHPhotosError)?.code != .userCancelled { deleteError = error.localizedDescription }
                }
            })
        }
    }
}

/// The host once the window has made its menu.
struct MacPhotoMenuHostIfReady: ViewModifier {
    let menu: MacPhotoMenu?
    let library: LibraryModel?
    let selection: MacSelectionModel?

    func body(content: Content) -> some View {
        if let menu {
            content.modifier(MacPhotoMenuHost(menu: menu, library: library, selection: selection))
        } else {
            content
        }
    }
}
