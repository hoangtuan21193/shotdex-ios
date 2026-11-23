import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension NSPasteboard.PasteboardType {
    /// A photo dragged out of the grid: its id (`PhotoDragType`).
    static let shotDexPhoto = NSPasteboard.PasteboardType(PhotoDragType.assetIdentifier)
}

extension UTType {
    /// The same type as SwiftUI's drop machinery sees it.
    static let shotDexPhoto = UTType(exportedAs: PhotoDragType.assetIdentifier)
}

/// An album row in the sidebar taking photos dragged from the grid (FS-18.01b
/// §5, AC-26): while they hover, the row turns amber with the number of photos
/// on a badge; on release they are added (`MacPhotoMenu.dropOnAlbum`).
struct MacAlbumRowDrop: DropDelegate {
    let albumId: String
    /// The album the drag hovers, and how many photos it carries — the row draws them.
    @Binding var target: MacAlbumDropTarget?
    let drop: @MainActor ([String]) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.shotDexPhoto])
    }

    func dropEntered(info: DropInfo) {
        target = MacAlbumDropTarget(albumId: albumId, count: info.itemProviders(for: [.shotDexPhoto]).count)
    }

    func dropExited(info: DropInfo) {
        if target?.albumId == albumId { target = nil }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        target = nil
        let providers = info.itemProviders(for: [.shotDexPhoto])
        guard !providers.isEmpty else { return false }
        let drop = drop
        Task { @MainActor in
            var ids: [String] = []
            for provider in providers {
                if let id = await provider.shotDexPhotoId() { ids.append(id) }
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
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(MacTheme.accentFill)
            .padding(.horizontal, 6)
            .frame(minWidth: 18, minHeight: 16)
            .background(Capsule().fill(MacTheme.onAccentFill))
    }
}

private extension NSItemProvider {
    /// The photo id a grid drag item carries, or nil.
    func shotDexPhotoId() async -> String? {
        await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(forTypeIdentifier: PhotoDragType.assetIdentifier) { data, _ in
                continuation.resume(returning: data.map { String(decoding: $0, as: UTF8.self) })
            }
        }
    }
}
