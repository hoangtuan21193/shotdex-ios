import AppKit
import SwiftUI

/// ShotDex's own albums on the Mac (FS-19.05 §6, AC-61; boards
/// `MAC_Collections`, `MAC_ContextMenu`): they hold photos from every
/// source and live in the index, never in Photos. Listed first under
/// Albums in the sidebar and in Collections › My Albums, offered first in
/// Add to Album; the store is the iOS one (`ShotDexAlbumStore`).
enum MacShotDexAlbum {
    /// The two-squares glyph: the sidebar row's icon and the tile's badge
    /// (the iOS `AddToCollectionSheet.shotDexAlbumSymbol`).
    static let symbol = "square.on.square"
    /// The tile badge's dark disc (DESIGN.md §9, ShotDex album badge).
    static let badgeSide: CGFloat = 24
    /// The darkness of every mark disc on an Albums cover: this badge, the pin and the smart album's gear.
    static let badgeOpacity = 0.45
}

/// Rename… and Delete Album… on a ShotDex album — its sidebar row and its
/// Albums tile. The window asks (`MacPhotoMenuHost`).
struct MacShotDexAlbumActions: View {
    let album: ShotDexAlbumStore.Album
    let rename: (ShotDexAlbumStore.Album) -> Void
    let delete: (ShotDexAlbumStore.Album) -> Void

    var body: some View {
        Button(String(localized: "Rename Album…", comment: "Mac Albums: tile menu")) { rename(album) }
        Button(String(localized: "Delete Album…", comment: "Mac Albums: tile menu"), role: .destructive) { delete(album) }
    }
}

extension MacPhotoMenu {
    /// Keeps `shotDexAlbums` and `newAlbumKind` on their tables: an album
    /// made, filled, renamed or deleted from any window (or the iPhone,
    /// through a shared index) shows at once. Reads run off the main actor.
    func followShotDexAlbums() async {
        let database = dependencies.database
        await readShotDexAlbums()
        for await _ in DatabaseChangeSignal.changes(in: database,
                                                    tables: ["shotdex_albums", "shotdex_album_members", "photo_copies", "sources"]) {
            guard !Task.isCancelled else { return }
            await readShotDexAlbums()
        }
    }

    private func readShotDexAlbums() async {
        let store = ShotDexAlbumStore(database: dependencies.database)
        // A failed read keeps what was read last: an empty list would close the open album.
        let read = await Task.detached(priority: .utility) { (try? store.albums(), try? store.newAlbumKind()) }.value
        guard !Task.isCancelled else { return }
        if let albums = read.0, albums != shotDexAlbums { shotDexAlbums = albums }
        if let kind = read.1, kind != newAlbumKind { newAlbumKind = kind }
    }

    /// New Album… or New Album with Selection once the library has a source
    /// besides Photos: one transaction, so a failed add leaves no empty album.
    func createShotDexAlbum(named name: String, ids: [String]) {
        let store = ShotDexAlbumStore(database: dependencies.database)
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { _ = try store.create(name: name, adding: ids) }.value
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// Add to Album › a ShotDex album: every photo goes in, from any source,
    /// and Edit › Undo Add to Album takes out exactly the ones that were new.
    func add(_ ids: [String], toShotDexAlbum albumId: String, undoManager: UndoManager? = nil) {
        let store = ShotDexAlbumStore(database: dependencies.database)
        let undoManager = undoManager ?? NSApp.keyWindow?.undoManager
        Task {
            do {
                let added = try await Task.detached(priority: .userInitiated) { try store.addNew(photoIds: ids, to: albumId) }.value
                NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
                Self.registerShotDexUndo(undoManager, added: true, ids: added, albumId: albumId, store: store)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// Remove from Album in an open ShotDex album: the photos stay in the
    /// library; Edit › Undo Remove from Album puts them back.
    func remove(_ ids: [String], fromShotDexAlbum albumId: String, undoManager: UndoManager? = nil) {
        let store = ShotDexAlbumStore(database: dependencies.database)
        let undoManager = undoManager ?? NSApp.keyWindow?.undoManager
        Task {
            do {
                let removed = try await Task.detached(priority: .userInitiated) { try store.remove(photoIds: ids, from: albumId) }.value
                NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
                Self.registerShotDexUndo(undoManager, added: false, ids: Array(removed),
                                         albumId: albumId, store: store)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// Photos dragged onto a ShotDex album in the sidebar (FS-18.01b §5,
    /// AC-26 for Photos albums): the ones not yet in it go in, from any
    /// source, and Edit › Undo Add to Album takes exactly those out again.
    func dropOnShotDexAlbum(_ ids: [String], albumId: String, undoManager: UndoManager?) {
        guard !ids.isEmpty else { return }
        let store = ShotDexAlbumStore(database: dependencies.database)
        Task {
            do {
                // Members after aliases, read and written in one transaction: Undo takes out only what this drop added.
                let added = try await Task.detached(priority: .userInitiated) { try store.addNew(photoIds: ids, to: albumId) }.value
                // Whatever did not go in was there already: a ShotDex album takes every photo.
                let dragged = Set(ids).count
                let outcome = AlbumDropPlan(toAdd: added, alreadyInAlbum: max(0, dragged - added.count))
                if let line = outcome.outcomeLine { MacDependencies.showToast(line) }
                guard !added.isEmpty else { return }
                NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
                Self.registerShotDexUndo(undoManager, added: true, ids: added, albumId: albumId, store: store)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    func renameShotDexAlbum(_ albumId: String, to name: String) {
        let store = ShotDexAlbumStore(database: dependencies.database)
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try store.rename(albumId, to: name) }.value
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// The album and its memberships go; the photos stay where they are.
    func deleteShotDexAlbum(_ albumId: String) {
        let store = ShotDexAlbumStore(database: dependencies.database)
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try store.delete(albumId) }.value
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// The last ShotDex album Undo/Redo write; the next waits for it.
    private static var shotDexUndoChain: Task<Void, Never>?

    /// Edit › Undo Add to Album / Undo Remove from Album on a ShotDex album:
    /// the opposite write on the same photos, and its own redo.
    static func registerShotDexUndo(_ undoManager: UndoManager?, added: Bool, ids: [String], albumId: String, store: ShotDexAlbumStore) {
        guard let undoManager, !ids.isEmpty else { return }
        undoManager.registerUndo(withTarget: MacHideUndoTarget.shared) { _ in
            // AppKit runs Edit › Undo / Redo on the main thread.
            MainActor.assumeIsolated {
                // Read now: by the time the write fails, the Undo has long returned.
                let isUndo = undoManager.isUndoing
                let previous = shotDexUndoChain
                shotDexUndoChain = Task { @MainActor in
                    await previous?.value
                    do {
                        try await Task.detached(priority: .userInitiated) {
                            // An album deleted since gets nothing back (`addNew` checks it is there).
                            if added { _ = try store.remove(photoIds: ids, from: albumId) } else { _ = try store.addNew(photoIds: ids, to: albumId) }
                        }.value
                    } catch {
                        MacDependencies.showToast(isUndo
                            ? String(localized: "Couldn’t undo. \(error.localizedDescription)", comment: "Mac toast: an Edit › Undo on an album failed; the argument is the reason")
                            : String(localized: "Couldn’t redo. \(error.localizedDescription)", comment: "Mac toast: an Edit › Redo on an album failed; the argument is the reason"))
                    }
                    NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
                }
                registerShotDexUndo(undoManager, added: !added, ids: ids, albumId: albumId, store: store)
            }
        }
        undoManager.setActionName(added ? String(localized: "Add to Album", comment: "Mac: Edit › Undo Add to Album (photos dragged onto a sidebar album)")
                                        : String(localized: "Remove from Album", comment: "Mac photo menu: take the photos out of the open album"))
    }

    /// The Add to Album menu's last line (board `MAC_ContextMenu`): why the
    /// Photos albums above are dimmed — 11pt secondary, wrapped, not a row.
    static func noteItem(_ text: String) -> NSMenuItem {
        let item = NSMenuItem()
        item.isEnabled = false
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.isSelectable = false
        label.preferredMaxLayoutWidth = noteWidth
        let height = ceil(label.fittingSize.height)
        label.frame = NSRect(x: noteInset, y: 3, width: noteWidth, height: height)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: noteInset + noteWidth + 10, height: height + 6))
        view.addSubview(label)
        view.setAccessibilityElement(false)
        label.setAccessibilityRole(.staticText)
        item.view = view
        item.setAccessibilityIdentifier("photoMenu.album.photosLimit")
        return item
    }

    /// The note's text column: under the rows' titles, as wide as the board's menu allows.
    private static let noteInset: CGFloat = 16
    private static let noteWidth: CGFloat = 192
}
