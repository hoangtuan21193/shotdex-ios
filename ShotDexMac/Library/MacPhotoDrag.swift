import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension NSPasteboard.PasteboardType {
    /// A photo dragged out of the grid: its id (`PhotoDragType`).
    static let shotDexPhoto = NSPasteboard.PasteboardType(PhotoDragType.assetIdentifier)
    /// A drag of more than `PhotoDragType.bulkLimit` photos: every id, one item.
    static let shotDexPhotos = NSPasteboard.PasteboardType(PhotoDragType.assetIdentifiers)
}

extension UTType {
    /// The same types as SwiftUI's drop machinery sees them.
    static let shotDexPhoto = UTType(exportedAs: PhotoDragType.assetIdentifier)
    static let shotDexPhotos = UTType(exportedAs: PhotoDragType.assetIdentifiers)
}

/// The pasteboard item a drag of `ids` carries when it is too big for one
/// item per photo: every id in one item, no file promise.
@MainActor
enum MacPhotoBulkDrag {
    static func item(_ ids: [String]) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setData(PhotoDragType.bulkData(ids), forType: .shotDexPhotos)
        return item
    }
}

/// The photo drag under way in this app, as the grid or list started it:
/// which photos, and how many of them are in Photos — read off the main
/// actor as the drag begins, so an album row can refuse a drag Photos
/// cannot take while it hovers (a drop's items can only be read once it
/// lands).
@MainActor
enum MacPhotoDragSession {
    struct Contents: Equatable {
        var ids: [String]
        /// How many are in Photos; nil until read, or when the read failed.
        var photosCount: Int?
        /// A Photos album has said why it refuses this drag (once a drag).
        var hasExplainedRefusal = false
    }

    private(set) static var current: Contents?
    private static var read: Task<Void, Never>?

    static func began(_ ids: [String], database: AppDatabase) {
        read?.cancel()
        guard !ids.isEmpty else { current = nil; return }
        current = Contents(ids: ids)
        read = Task {
            let inPhotos = await Task.detached(priority: .userInitiated) { MacAlbumDropFacts.inPhotos(ids, database: database) }.value
            // A failed read stays unknown: the drop goes ahead and `dropOnAlbum` says what it could not read.
            guard !Task.isCancelled, current?.ids == ids, let inPhotos else { return }
            current?.photosCount = inPhotos.count
        }
    }

    /// The refusal's reason, once a drag: a Photos album cannot say it in its row.
    static func explainRefusal() {
        guard current?.hasExplainedRefusal == false else { return }
        current?.hasExplainedRefusal = true
        MacDependencies.showToast(AlbumDropPlan.noneInPhotos)
    }

    static func ended() {
        read?.cancel()
        read = nil
        current = nil
    }
}

/// Which photos a Photos album can take: those with a copy in Photos.
enum MacAlbumDropFacts {
    /// nil when the index could not be read.
    nonisolated static func inPhotos(_ ids: [String], database: AppDatabase) -> Set<String>? {
        let facts = MacPhotoMenu.Facts.read(ids, database: database)
        guard facts.isKnown else { return nil }
        var result = facts.photosIds
        #if DEBUG
        // The demo's albums take its plain rows (no copy anywhere) as Photos would.
        if MacDemoLibrary.isOn { result.formUnion(MacDemoLibrary.rowsWithoutCopies(ids, database: database)) }
        #endif
        return result
    }
}

/// An album row in the sidebar taking photos dragged from the grid (FS-18.01b
/// §5, AC-26): while they hover, the row turns amber with the number of photos
/// on a badge; on release they are added (`MacPhotoMenu.dropOnAlbum`). A
/// Photos album refuses (`.forbidden`, no amber) a drag none of whose photos
/// are in Photos; a ShotDex album takes any photo.
struct MacAlbumRowDrop: DropDelegate {
    let albumId: String
    /// A ShotDex album: every photo, from any source.
    var takesAnyPhoto = false
    /// The album the drag hovers, and how many photos it carries — the row draws them.
    @Binding var target: MacAlbumDropTarget?
    let drop: @MainActor ([String]) -> Void

    private static let types: [UTType] = [.shotDexPhoto, .shotDexPhotos]

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: Self.types)
    }

    /// What the row does with the drag under it.
    private enum Hover: Equatable {
        /// Amber, with how many photos it adds.
        case adds(Int)
        /// Takes it, number not known yet (the Photos count is still being read, or a bulk item from elsewhere).
        case takes
        /// None of the photos can go in: `.forbidden`.
        case refuses
    }

    @MainActor private func hover(_ info: DropInfo) -> Hover {
        guard let session = MacPhotoDragSession.current else {
            // A drag from elsewhere: one item per photo; a bulk item's count is unknown.
            let count = info.itemProviders(for: [.shotDexPhoto]).count
            if count > 0 { return .adds(count) }
            return .takes
        }
        if takesAnyPhoto { return .adds(session.ids.count) }
        // No amber until the count is known: it would flicker off a moment later.
        guard let photos = session.photosCount else { return .takes }
        return photos > 0 ? .adds(photos) : .refuses
    }

    func dropEntered(info: DropInfo) {
        let hover = MainActor.assumeIsolated { hover(info) }
        show(hover)
        if hover == .refuses { MainActor.assumeIsolated { MacPhotoDragSession.explainRefusal() } }
    }

    func dropExited(info: DropInfo) {
        if target?.albumId == albumId { target = nil }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        // The Photos count may arrive while the drag hovers.
        let hover = MainActor.assumeIsolated { hover(info) }
        show(hover)
        if hover == .refuses { MainActor.assumeIsolated { MacPhotoDragSession.explainRefusal() } }
        return DropProposal(operation: hover == .refuses ? .forbidden : .copy)
    }

    private func show(_ hover: Hover) {
        if case .adds(let count) = hover {
            let next = MacAlbumDropTarget(albumId: albumId, count: count)
            if target != next { target = next }
        } else if target?.albumId == albumId {
            target = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        target = nil
        let session = MainActor.assumeIsolated { MacPhotoDragSession.current }
        if !takesAnyPhoto, session?.photosCount == 0 { return false }
        let singles = info.itemProviders(for: [.shotDexPhoto])
        let bulk = info.itemProviders(for: [.shotDexPhotos])
        guard !singles.isEmpty || !bulk.isEmpty else { return false }
        let drop = drop
        Task { @MainActor in
            var ids: [String] = []
            for provider in bulk {
                if let data = await provider.data(for: PhotoDragType.assetIdentifiers) { ids += PhotoDragType.ids(fromBulk: data) }
            }
            for provider in singles {
                if let data = await provider.data(for: PhotoDragType.assetIdentifier) { ids.append(String(decoding: data, as: UTF8.self)) }
            }
            drop(ids)
        }
        return true
    }
}

/// The album a drag hovers in the sidebar, and its photo count.
struct MacAlbumDropTarget: Equatable {
    var albumId: String
    var count: Int
}

/// The amber badge a hovered album row shows: how many photos the drop adds.
struct MacAlbumDropBadge: View {
    let count: Int

    var body: some View {
        Text(count.formatted())
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(MacTheme.accentFill)
            .padding(.horizontal, 6)
            .frame(minWidth: 18, minHeight: 16)
            .background(Capsule().fill(MacTheme.onAccentFill))
    }
}

private extension NSItemProvider {
    /// The bytes a grid drag item carries for `type`, or nil.
    func data(for type: String) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }
}
