import CoreGraphics
import Foundation

/// One thing the external screen can show (FS-26 §4). The iPad side reports
/// these as the user moves through the Viewer, the Editor, Compare, the
/// slideshow and the Video Studio; the external scene draws them.
enum ExternalProjectionItem: Equatable, Sendable {
    /// A photo in the Viewer. `region` is the part of the photo visible on
    /// the device, in unit coordinates of the photo (0…1 on both axes) —
    /// `nil` is the whole photo (Fit, or Match iPad Zoom off).
    case photo(assetId: String, region: CGRect?)
    /// A video in the Viewer (row 28f plays it on the external scene).
    case video(assetId: String)
    /// The edit in progress, without tool overlays (row 28g).
    case edit(assetId: String)
    /// Compare A/B, the pair side by side (row 28g).
    case compare(a: String, b: String)
    /// The slideshow's current photo (row 28h).
    case slideshow(assetId: String)
    /// The Video Studio preview frame of a project (row 28i); the id is the
    /// project's (`VideoStudioModel.creationID`).
    case videoStudio(projectId: String)
}

/// What the external screen shows right now.
enum ExternalProjectionContent: Equatable, Sendable {
    /// Black: nothing shown since launch, Blank Display, or a private album
    /// (Hidden, Recently Deleted) on the device.
    case black
    case item(ExternalProjectionItem)
}

/// The rules of FS-26 §4 for what the external screen shows, as a value
/// with no UIKit in it. `ExternalDisplayModel` owns one for the app's
/// lifetime and never persists it: a fresh launch starts black (AC-21).
///
/// - Showing an item makes it the screen's content and the "last shown".
/// - Leaving the Viewer (grid, Collections, Utilities, Settings, any tool
///   that opens no photo) reports nothing, so the last shown item stays up,
///   still at the zoom region it had (Q2, user 2026-11-26).
/// - While any private context is open (Hidden; Recently Deleted when the
///   app has a screen for it) the screen is black, and items reported from
///   inside it are dropped — not kept, so they never come back once the
///   private album closes; the item shown before it does (AC-15, Q3).
/// - Blank Display is a switch of the session, independent of the
///   connection: it stays on across an unplug and a re-plug (AC-11).
struct ExternalProjection: Equatable, Sendable {
    /// The last item shown outside a private context; `nil` until the
    /// first one since launch.
    private(set) var lastShown: ExternalProjectionItem?
    /// Blank Display (menu item, key `B`).
    var isBlank = false
    /// The private contexts open now. A set of tokens, not a flag: a
    /// Hidden grid and the viewer over it can both hold one, and each
    /// releases its own.
    private(set) var privateContexts: Set<UUID> = []

    var isInPrivateContext: Bool { !privateContexts.isEmpty }

    var content: ExternalProjectionContent {
        if isBlank || isInPrivateContext { return .black }
        guard let lastShown else { return .black }
        return .item(lastShown)
    }

    /// The device now shows `item`. Dropped while a private context is
    /// open: a Hidden photo is never kept, so it cannot reappear later.
    mutating func show(_ item: ExternalProjectionItem) {
        guard !isInPrivateContext else { return }
        lastShown = item
    }

    mutating func enterPrivateContext(_ token: UUID) {
        privateContexts.insert(token)
    }

    mutating func leavePrivateContext(_ token: UUID) {
        privateContexts.remove(token)
    }

    mutating func toggleBlank() {
        isBlank.toggle()
    }

    /// `item` can no longer be drawn (a closed Video Studio project whose
    /// player went with an unplugged display or a private album): if it is
    /// the last shown, the screen goes black rather than promise it back.
    mutating func forget(_ item: ExternalProjectionItem) {
        if lastShown == item { lastShown = nil }
    }

    /// Photos that just left the user's view — hidden or deleted (Recently
    /// Deleted is never shown, §4). If the last shown item uses one, the
    /// screen goes black rather than keep it up after the viewer closes.
    mutating func withdraw(_ assetIds: Set<String>) {
        guard let lastShown, !assetIds.isDisjoint(with: lastShown.assetIds) else { return }
        self.lastShown = nil
    }
}

extension ExternalProjectionItem {
    /// The photos this item puts on screen (none for a Video Studio frame:
    /// a project is not a library photo).
    var assetIds: Set<String> {
        switch self {
        case .photo(let id, _), .video(let id), .edit(let id), .slideshow(let id): [id]
        case .compare(let a, let b): [a, b]
        case .videoStudio: []
        }
    }
}

/// Geometry of the external screen (FS-26 §4: the photo is fitted to the
/// display's real frame on black, never filled, never stretched).
enum ExternalProjectionGeometry {
    /// The rect, in `bounds`' coordinates, that an image of `imageSize`
    /// takes when fitted into `bounds` and centred. Zero for a degenerate
    /// size. AC-1: 6000×4000 into 3840×2160 → 3240×2160 at x 300.
    static func fit(_ imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    /// The pixel size to decode a photo at for a display of `displayPixels`
    /// (FS-26 §7): the fitted size, never larger than the photo itself.
    static func decodeSize(for imageSize: CGSize, displayPixels: CGSize) -> CGSize {
        let fitted = fit(imageSize, in: CGRect(origin: .zero, size: displayPixels)).size
        guard fitted.width > 0 else { return .zero }
        return fitted.width > imageSize.width ? imageSize : CGSize(width: fitted.width.rounded(),
                                                                   height: fitted.height.rounded())
    }
}
