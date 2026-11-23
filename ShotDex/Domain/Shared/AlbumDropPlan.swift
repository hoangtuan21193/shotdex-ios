import Foundation

/// Photos dragged onto an album in the sidebar (FS-18.01b §5, AC-26): what the
/// drop adds, and what Edit › Undo Add to Album takes back out.
///
/// A drop only ever *adds* — the photos stay where they were. A photo already
/// in the album is left alone, and Undo removes only the photos this drop
/// put there, so undoing never takes out a photo the album held before. A
/// Photos album takes only photos that are in Photos (`addable`); the rest
/// are skipped and counted, so the window can say so.
struct AlbumDropPlan: Equatable, Sendable {
    /// The photos to add, in the order they were dragged, each once.
    var toAdd: [String]
    /// Dragged photos the album already holds: nothing to do for them.
    var alreadyInAlbum: Int
    /// Dragged photos the album cannot take (not in Photos, for a Photos album).
    var notAddable: Int = 0

    /// Nothing new for the album: the drop changes nothing and leaves no Undo.
    var isEmpty: Bool { toAdd.isEmpty }

    /// What Undo takes out again — exactly what the drop added.
    var undoRemoves: [String] { toAdd }

    /// `addable` nil: the album takes any photo (a ShotDex album).
    static func plan(dragged: [String], albumMembers: Set<String>, addable: Set<String>? = nil) -> AlbumDropPlan {
        var seen = Set<String>(), toAdd: [String] = [], already = 0, refused = 0
        for id in dragged where seen.insert(id).inserted {
            if let addable, !addable.contains(id) {
                refused += 1
            } else if albumMembers.contains(id) {
                already += 1
            } else {
                toAdd.append(id)
            }
        }
        return AlbumDropPlan(toAdd: toAdd, alreadyInAlbum: already, notAddable: refused)
    }

    /// What the window says after the drop (a toast), or nil when every
    /// dragged photo went in — the album's count already says that.
    /// "Added 3 photos. 2 were already in the album. 1 isn't in Photos."
    var outcomeLine: String? {
        guard alreadyInAlbum > 0 || notAddable > 0 else { return nil }
        if toAdd.isEmpty && notAddable == 0 {
            return String(localized: "These photos are already in the album.",
                          comment: "Every chosen photo is already in the album — a Mac sidebar drop or iOS Add to Collection")
        }
        if toAdd.isEmpty && alreadyInAlbum == 0 {
            return Self.noneInPhotos
        }
        var parts: [String] = []
        parts.append(toAdd.isEmpty
            ? String(localized: "Nothing added.", comment: "Mac: a drop on a sidebar album added no photo; reasons follow")
            : String(AttributedString(localized: "Added ^[\(toAdd.count) photo](inflect: true).",
                                      comment: "Mac: photos a drop on a sidebar album added; reasons for the others follow").characters))
        if alreadyInAlbum > 0 {
            parts.append(alreadyInAlbum == 1
                ? String(localized: "1 was already in the album.", comment: "Mac: one dropped photo was already in the album")
                : String(localized: "\(alreadyInAlbum) were already in the album.", comment: "Mac: dropped photos already in the album; the argument is how many"))
        }
        if notAddable > 0 {
            parts.append(notAddable == 1
                ? String(localized: "1 isn’t in your Photos Library and was skipped.", comment: "Mac: one dropped photo is only in a folder or on a server, so a Photos album can't take it")
                : String(localized: "\(notAddable) aren’t in your Photos Library and were skipped.", comment: "Mac: dropped photos only in a folder or on a server, so a Photos album can't take them; the argument is how many"))
        }
        return parts.joined(separator: " ")
    }

    /// Why a Photos album takes none of the dragged photos, and what to do:
    /// the drop's toast, and the hover's when the row refuses the drag.
    static var noneInPhotos: String {
        String(localized: "None of these photos are in your Photos Library, so a Photos album can’t take them. Add them to a ShotDex album, or copy them to Photos Library first.",
               comment: "Mac: photos dragged onto a Photos album are all only in folders or on servers; what to do instead")
    }
}

/// The pasteboard types a photo dragged out of a ShotDex grid carries.
/// Private on purpose — an id means nothing to another app (iOS:
/// `PhotoDragItem.assetIdentifierType`).
enum PhotoDragType {
    /// One photo id per pasteboard item (a drag up to `bulkLimit` photos,
    /// each item also a file promise for Finder).
    static let assetIdentifier = "com.hoangtuan.shotdex.asset-identifier"
    /// Every id of a bigger drag in one item, a line each: thousands of
    /// pasteboard items (and drag images) would hold the drag's start for
    /// seconds. Such a drag goes to an album only — no file promises; the
    /// window says so as it starts (`bulkNote`).
    static let assetIdentifiers = "com.hoangtuan.shotdex.asset-identifiers"

    /// Above this many photos a drag is one pasteboard item (`assetIdentifiers`).
    static let bulkLimit = 500

    static func isBulk(count: Int) -> Bool { count > bulkLimit }

    /// Said as a bulk drag starts: Finder will not take it.
    static var bulkNote: String {
        String(localized: "More than \(bulkLimit) photos can be dragged onto an album, not into Finder. To save them as files, drag them in smaller batches.",
               comment: "Mac toast: a drag of a very large selection carries no files; the argument is the limit, 500")
    }

    static func bulkData(_ ids: [String]) -> Data { Data(ids.joined(separator: "\n").utf8) }

    static func ids(fromBulk data: Data) -> [String] {
        String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }
}
