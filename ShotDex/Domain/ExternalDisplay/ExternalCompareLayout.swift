import CoreGraphics

/// Compare A/B on the external screen (FS-26 §4 Compare row, AC-7; board
/// `IP_ExternalScreen` content `compare`): each photo fitted to its half of
/// the screen, `A` / `B` 15pt under each, 16pt below the photo. A tall photo
/// is fitted above room for its label, so the label never leaves the screen.
/// The board is 1080pt tall; a screen of another height (a 720p TV, the
/// DEBUG picture-in-picture) scales the label, gap and band with it.
enum ExternalCompareLayout {
    /// Room kept above and below a photo's half for the label line.
    static let labelBand: CGFloat = 50
    /// Label top below the photo's bottom edge.
    static let labelGap: CGFloat = 16
    /// The label's line height, and its point size.
    static let labelHeight: CGFloat = 18
    static let labelSize: CGFloat = 15
    /// The board's screen height.
    static let boardHeight: CGFloat = 1080

    /// Board points to this screen's points.
    static func scale(for bounds: CGRect) -> CGFloat {
        bounds.height > 0 ? bounds.height / boardHeight : 1
    }

    struct Pane: Equatable {
        /// Where the photo is drawn.
        var photo: CGRect
        /// The label's top-centre point.
        var labelTop: CGPoint
    }

    /// The pane of `side` 0 (A, left) or 1 (B, right). `photoSize` nil (not
    /// loaded yet) → a 3:2 placeholder frame, so the label does not jump.
    static func pane(_ side: Int, photoSize: CGSize?, in bounds: CGRect) -> Pane {
        let half = bounds.width / 2
        let column = CGRect(x: bounds.minX + CGFloat(side) * half, y: bounds.minY, width: half, height: bounds.height)
        let scale = scale(for: bounds)
        let room = column.insetBy(dx: 0, dy: min(labelBand * scale, column.height / 4))
        let size = photoSize.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil } ?? CGSize(width: 3, height: 2)
        var photo = ExternalProjectionGeometry.fit(size, in: room)
        // Fitted to the half's full height when the band is not needed (the
        // board's 3:2 photo: 960×640 at y 220).
        let full = ExternalProjectionGeometry.fit(size, in: column)
        if full.maxY + (labelGap + labelHeight) * scale <= column.maxY { photo = full }
        return Pane(photo: photo, labelTop: CGPoint(x: column.midX, y: photo.maxY + labelGap * scale))
    }
}
