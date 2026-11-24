import CoreGraphics
import Foundation

/// The Collage tool inside the iPad frame (FS-21.02b §2, plan task 50,
/// boards `IP_Collage`, `IPP21_Collage`): where the photos set aside sit and
/// what the toolbar's second line says. Pure, so each rule has a test.
enum CollageFrame {
    /// Where the Set Aside photos are drawn beside the canvas.
    enum TraySide: Equatable, Sendable {
        /// The phone and the Duo: a strip above the canvas.
        case top
        /// The frame in landscape: a panel in the sidebar's place, left.
        case leading
        /// The frame in portrait: a strip under the canvas.
        case bottom
    }

    /// The frame's side for a work area `size` (the part left of the
    /// inspector): a panel on the left when it is wider than tall, a strip
    /// along the bottom when not — the height is the spare dimension there.
    static func traySide(forWorkArea size: CGSize) -> TraySide {
        size.width >= size.height ? .leading : .bottom
    }

    /// Whether a lifted cell let go at `location` (canvas coordinates) is
    /// set aside rather than swapped. Above the canvas always counts — the
    /// phone's gesture — and so does the side the tray is drawn on, so the
    /// panel the user drags toward is the one that takes it.
    static func isOverTray(_ location: CGPoint, canvasSize: CGSize, side: TraySide) -> Bool {
        if location.y < 0 { return true }
        switch side {
        case .top: return false
        case .leading: return location.x < 0
        case .bottom: return location.y > canvasSize.height
        }
    }

    /// The empty band beside the fitted canvas on the tray's side — where a
    /// "drop here" target can be drawn without covering a cell, so the place
    /// that lights is the place `isOverTray` takes. `inset` is the padding
    /// between the work area and the canvas's own box.
    static func gutter(forWorkArea size: CGSize, aspectRatio: Double, inset: CGFloat, side: TraySide) -> CGFloat {
        let width = max(0, size.width - 2 * inset)
        let height = max(0, size.height - 2 * inset)
        guard aspectRatio > 0, width > 0, height > 0 else { return 0 }
        let canvasWidth = min(width, height * aspectRatio)
        let canvasHeight = canvasWidth / aspectRatio
        switch side {
        case .top, .bottom: return (size.height - canvasHeight) / 2
        case .leading: return (size.width - canvasWidth) / 2
        }
    }

    /// The toolbar's second line: "6 photos · 4 in cells · 1:1 · Not saved
    /// yet" (board `IP_Collage`). A collage reopened from Collages was saved
    /// before, so it says nothing about saving.
    static func subtitle(photoCount: Int, placedCount: Int, aspect: String, isSaved: Bool) -> String {
        let photos = String(localized: "\(photoCount) photos", comment: "Collage toolbar subtitle: photos in the collage, placed or set aside")
        let placed = String(localized: "\(placedCount) in cells", comment: "Collage toolbar subtitle: photos placed in a cell")
        var parts = [photos, placed, aspect]
        if !isSaved {
            parts.append(String(localized: "Not saved yet", comment: "Collage toolbar subtitle: the collage has not been exported"))
        }
        return parts.joined(separator: " · ")
    }
}
