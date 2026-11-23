import Foundation

/// Photos dragged onto an album in the sidebar (FS-18.01b §5, AC-26): what the
/// drop adds, and what Edit › Undo Add to Album takes back out.
///
/// A drop only ever *adds* — the photos stay where they were. A photo already
/// in the album is left alone, and Undo removes only the photos this drop
/// put there, so undoing never takes out a photo the album held before.
struct AlbumDropPlan: Equatable, Sendable {
    /// The photos to add, in the order they were dragged, each once.
    var toAdd: [String]
    /// Dragged photos the album already holds: nothing to do for them.
    var alreadyInAlbum: Int

    /// Nothing new for the album: the drop changes nothing and leaves no Undo.
    var isEmpty: Bool { toAdd.isEmpty }

    /// What Undo takes out again — exactly what the drop added.
    var undoRemoves: [String] { toAdd }

    static func plan(dragged: [String], albumMembers: Set<String>) -> AlbumDropPlan {
        var seen = Set<String>(), toAdd: [String] = [], already = 0
        for id in dragged where seen.insert(id).inserted {
            if albumMembers.contains(id) { already += 1 } else { toAdd.append(id) }
        }
        return AlbumDropPlan(toAdd: toAdd, alreadyInAlbum: already)
    }
}

/// The pasteboard type a photo dragged out of a ShotDex grid carries: its
/// photo id, one pasteboard item per photo. Private on purpose — an id means
/// nothing to another app (iOS: `PhotoDragItem.assetIdentifierType`).
enum PhotoDragType {
    static let assetIdentifier = "com.hoangtuan.shotdex.asset-identifier"
}
