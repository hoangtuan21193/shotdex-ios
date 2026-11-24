import Photos
import UIKit

/// The long-press menu on a single grid tile, modelled on the one iOS Photos
/// shows: the tile lifts into a preview and the actions that make sense for one
/// photo hang off it.
///
/// A `UIMenu` rather than SwiftUI's `.contextMenu` because the grid is a
/// `UICollectionView`; the menu is built here once and handed to every screen
/// that shows a grid, so Library, Album Detail, Smart Album Detail and On This
/// Day cannot drift apart.
///
/// Rows whose closure is `nil` are omitted — Album Detail is the only screen
/// with "Remove from Album", On This Day is the only one with "Show in Library".
@MainActor
struct PhotoTileContextMenu {
    let assetId: String
    let isVideo: Bool
    let actions: AssetActionsCoordinator

    var onShare: () -> Void
    var onAddToCollection: () -> Void
    var onDuplicate: () -> Void
    var onDelete: () -> Void
    var onEdit: (() -> Void)?
    var onShowInLibrary: (() -> Void)?
    var onRemoveFromAlbum: (() -> Void)?
    /// Right-click on a picked row of the Library list (FS-21.02 §1, row
    /// 22f4): every row acts on these photos, not the one under the pointer.
    /// The closures above are the selection's then; Edit and Copy, which
    /// take one photo, drop out.
    var selection: [String]? = nil

    /// The photos the rows act on.
    private var ids: [String] { selection ?? [assetId] }
    private var isSingle: Bool { ids.count == 1 }

    /// Favorite or Unfavorite: Unfavorite only when every photo is one.
    /// A selection larger than a fetch worth doing at a right-click says
    /// Favorite (the row sets them all).
    private var areAllFavorites: Bool {
        guard ids.count <= Self.favoriteCheckLimit else { return false }
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        return !assets.isEmpty && assets.allSatisfy(\.isFavorite)
    }

    private static let favoriteCheckLimit = 500

    /// The rows and their groups come from the catalog (FS-21 K5, AC-38),
    /// so the iPad frame's right-click and the phone's long-press are one list.
    func makeMenu() -> UIMenu {
        UIMenu(children: CommandCatalog.sections(of: .tileMenu).map { section in
            UIMenu(options: .displayInline, children: section.flatMap(elements))
        })
    }

    /// The catalog rows `elements(for:)` draws (held to the catalog by
    /// `CommandCatalogTests`).
    static let handledCommands: Set<AppCommand> = [
        .favorite, .marks, .edit, .share, .copy, .addToCollection, .duplicate, .adjustDate, .adjustLocation,
        .showInLibrary, .hide, .removeFromAlbum, .delete,
    ]

    /// One catalog row; empty where this tile or screen does not offer it.
    private func elements(for command: AppCommand) -> [UIMenuElement] {
        switch command {
        case .favorite:
            let isFavorite = areAllFavorites
            let ids = ids
            return [UIAction(
                title: isFavorite ? "Unfavorite" : "Favorite",
                image: UIImage(systemName: isFavorite ? "heart.slash" : "heart")
            ) { _ in
                actions.setFavorite(!isFavorite, ids: ids)
            }]
        case .marks:
            // Rating ▸ and Flag ▸ right after Favorite (FS-01.12 §6).
            guard let marks = actions.photoMarks else { return [] }
            return PhotoMarkMenus.uiMenus(ids: ids, marks: marks)
        case .edit:
            guard let onEdit, isSingle else { return [] }
            return [action(.edit) { onEdit() }]
        case .share:
            return [action(.share) { onShare() }]
        case .copy:
            // A video's frames are not something the pasteboard can hold.
            guard !isVideo, selection == nil else { return [] }
            return [action(.copy) { actions.copyToPasteboard(id: assetId) }]
        case .addToCollection:
            return [action(.addToCollection) { onAddToCollection() }]
        case .duplicate:
            return [action(.duplicate) { onDuplicate() }]
        case .adjustDate:
            let ids = ids
            return [action(.adjustDate) { actions.presentAdjustDate(ids: ids) }]
        case .adjustLocation:
            let ids = ids
            return [action(.adjustLocation) { actions.presentAdjustLocation(ids: ids) }]
        case .showInLibrary:
            guard let onShowInLibrary else { return [] }
            return [UIAction(
                title: "Show in Library",
                image: UIImage(systemName: "photo.on.rectangle.angled")
            ) { _ in onShowInLibrary() }]
        case .hide:
            // Hide by where the photo lives (FS-19.04 §3): one row, or Hide in
            // Photos and Hide in ShotDex Only for a photo in both.
            let ids = ids
            return actions.hideCommands(ids: ids).map { command in
                UIAction(
                    title: command.title,
                    image: UIImage(systemName: "eye.slash"),
                    attributes: .destructive
                ) { _ in actions.hide(command, ids: ids) }
            }
        case .removeFromAlbum:
            guard let onRemoveFromAlbum else { return [] }
            return [UIAction(
                title: "Remove from Album",
                image: UIImage(systemName: "minus.circle"),
                attributes: .destructive
            ) { _ in onRemoveFromAlbum() }]
        case .delete:
            return [UIAction(
                title: "Delete",
                image: UIImage(systemName: "trash"),
                attributes: .destructive
            ) { _ in onDelete() }]
        default:
            return []
        }
    }

    private func action(_ command: PhotoCommand, perform: @escaping () -> Void) -> UIAction {
        UIAction(title: command.title, image: UIImage(systemName: command.systemImage)) { _ in perform() }
    }
}
