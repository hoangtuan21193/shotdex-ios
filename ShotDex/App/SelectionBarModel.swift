import SwiftUI

/// The data + actions the root tab view needs to render the floating selection
/// chrome (`SelectionOverlay`). Published by the screen that's currently
/// selecting via `AppNavigation.selectionBar`, so one full-screen overlay serves
/// every screen (Library, Album Detail, Smart Album Detail, On This Day) and the
/// native tab/nav bars can hide beneath it.
///
/// Not `Equatable` (it holds closures and a service): the root tab view animates
/// on `selectionBar != nil`, and screens republish it from an Equatable snapshot
/// of their own selection state — never by diffing this. Storing closures in an
/// `@Observable` is fine; observation only instruments property access. The
/// closures capture the screen's `@State` (stable heap storage), so they act on
/// the current selection even though the screen struct is a value.
///
/// Optional closures (`onCompare`, `onCollage`, …) are `nil` when the hosting
/// screen doesn't offer that action at all (the control is omitted). Presence is
/// per-screen; enablement is per-count and computed by the overlay from the
/// counts below — an offered-but-out-of-range control dims in place rather than
/// disappearing.
@MainActor
struct SelectionBarModel {
    var selectionCount: Int
    /// How many of the selected assets are images — Collage / Compress / Export
    /// EXIF gate on this (`selectionCount` also counts videos).
    var imageSelectionCount: Int = 0
    /// Selected asset ids in pick order — the size caption sums their indexed bytes.
    var selectedIds: [String]
    let photoLibrary: PhotoLibraryService
    /// Reads indexed byte totals for the selection size caption.
    let libraryQueries: LibraryQueries
    var isDeleting: Bool = false

    // Top row (always present).
    /// Gathers the selection and raises the system share sheet.
    var onShare: () -> Void
    /// Leaves selection mode.
    var onClose: () -> Void
    /// Removes one id — the Selected Items sheet deselects by tapping a tile.
    var onDeselect: (String) -> Void
    /// Clears the whole selection without leaving selection mode.
    var onDeselectAll: () -> Void

    // Bottom clusters (`nil` = screen doesn't offer it).
    /// Create cluster — combine the picked images into a collage.
    var onCollage: (() -> Void)? = nil
    /// Create cluster — build a video from the picked photos/videos.
    var onVideo: (() -> Void)? = nil
    /// Create cluster — Markup, for exactly one photo.
    var onMarkup: (() -> Void)? = nil
    /// Middle cluster — side-by-side compare (valid from `CompareSession.minimumCount` up).
    var onCompare: (() -> Void)? = nil
    /// Middle cluster — resize / compress the picked images.
    var onCompress: (() -> Void)? = nil
    /// Middle cluster — compress the picked videos to HEVC (FS-24). Enabled
    /// when the selection holds at least one video.
    var onCompressVideos: (() -> Void)? = nil
    /// Opens the editor on the whole selection — one photo on the canvas, the
    /// rest in a filmstrip under it.
    var onEdit: (() -> Void)? = nil
    /// Writes the copied look onto every selected photo without opening the
    /// editor. Nil where there is nothing on the clipboard to paste.
    var onPasteEdits: (() -> Void)? = nil
    /// Combines the selection into one photo — one row of the Combine Photos
    /// submenu (`CombinePurpose`): focus stack, panorama, stacked exposures.
    var onCombine: ((CombinePurpose) -> Void)? = nil
    /// Trailing standalone button — delete the selection (confirmed by PhotoKit).
    var onDelete: () -> Void
    /// The Hidden section (FS-19.04 §3): the trailing slot reads "Unhide N
    /// Photos" instead of Delete — what that screen is for.
    var onUnhide: (() -> Void)? = nil
    /// On This iPhone: the trailing slot reads "Remove from iPhone" — the
    /// kept copies go, the photos stay in the library.
    var onRemoveFromDevice: (() -> Void)? = nil

    // ⋯ More menu (each `nil` omits its row; all `nil` hides the ⋯ button).
    var onAddToCollection: (() -> Void)? = nil
    var onExportEXIF: (() -> Void)? = nil
    var onDuplicate: (() -> Void)? = nil
    /// Keep on This iPhone… — asks Viewing Copies or Originals, then keeps
    /// the selection for offline use.
    var onKeepOnDevice: (() -> Void)? = nil
    /// Sends the originals to a file server (FS-15.02), starting on the
    /// connection picked in the menu or on the Add form.
    var onUploadToServer: ((ServerUploadTarget) -> Void)? = nil
    /// Offers *Caption & Keywords…* after Add to Collection — Library, album
    /// and smart album; never On This Day (FS-02.07 §5), never below iOS 27.
    var offersCaptionKeywords = false
    /// Offers *Export…* right under Resize — Library, album, smart album and
    /// On This Day (FS-03.07b §3).
    var offersFileExport = false

    /// Favorite / Hide / Adjust Date & Time / Adjust Location / Copy. One
    /// object instead of five closures: every screen offers the identical set
    /// on the identical payload (`selectedIds`), and the sheets two of them
    /// raise are hosted once by the root tab view.
    var assetActions: AssetActionsCoordinator? = nil
    /// Picks every item the hosting screen is showing. `nil` on a screen whose
    /// list is unbounded or not yet loaded.
    var onSelectAll: (() -> Void)? = nil
    /// Album Detail only: take the photos out of this album without deleting
    /// them from the library.
    var onRemoveFromAlbum: (() -> Void)? = nil
    /// The commands ride the iPad frame's toolbar (FS-21.01 §5): the frame
    /// draws no floating bar for this selection. Every grid that selects sets
    /// it in the frame — Library, albums, smart albums, On This Day, On This
    /// iPad, Hidden (rows 22d, 22i6, 22i10); the phone and the Duo keep the bar.
    var isOnToolbar = false

    /// Whether every picked asset is already a favorite — flips the menu row
    /// between "Favorite" and "Unfavorite" the way Photos does.
    var isSelectionAllFavorites: Bool {
        assetActions?.areAllFavorites(ids: selectedIds) ?? false
    }

    /// Whether every picked asset is already hidden.
    var isSelectionAllHidden: Bool {
        assetActions?.areAllHidden(ids: selectedIds) ?? false
    }
}
