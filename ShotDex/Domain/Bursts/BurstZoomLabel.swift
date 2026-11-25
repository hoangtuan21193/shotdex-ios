import CoreGraphics
import Foundation

/// The frame picker's Zoom popup on iPad (board `IP_BurstFrames`, row 22i11):
/// Fit · 100% · 200%, with the label saying where the frame is now.
/// Scales are the scroll view's, so 1 is Fit.
enum BurstZoomLabel {
    static var fitTitle: String {
        String(localized: "Fit", comment: "Frame picker zoom popup: the whole frame on screen")
    }

    /// The frame's deepest zoom (`ZoomableImageView`'s maximum).
    static let maximumZoomScale: CGFloat = 5
    /// Wide enough for "1,000%" so the bar does not shift while pinching.
    static let labelMinWidth: CGFloat = 52

    /// Whether the frame is at `factor` × 100%, within a percent.
    static func isAt(factor: CGFloat, zoomScale: CGFloat, actualScale: CGFloat) -> Bool {
        guard !isFit(zoomScale), actualScale > 0 else { return false }
        return abs(zoomScale / actualScale - factor) < 0.01
    }

    /// Within a hair of Fit — float error from a pinch that came back.
    static func isFit(_ zoomScale: CGFloat) -> Bool {
        abs(zoomScale - 1) < 0.01
    }

    /// The zoom scale that puts one photo pixel on one screen pixel of a
    /// frame fitted into `area` (points).
    static func actualScale(pixelSize: CGSize, area: CGSize, displayScale: CGFloat) -> CGFloat {
        guard pixelSize.width > 0, pixelSize.height > 0, area.width > 0, area.height > 0 else { return 1 }
        let fit = min(area.width / pixelSize.width, area.height / pixelSize.height)
        let fittedPixels = pixelSize.width * fit * max(displayScale, 1)
        return pixelSize.width / fittedPixels
    }

    /// `factor` of 100% as the popup prints it: "100%", "200%".
    static func percent(_ factor: CGFloat) -> String {
        (Double(factor)).formatted(.percent.precision(.fractionLength(0)))
    }

    /// "Fit" at Fit, otherwise the zoom as a percent of 100%, rounded.
    static func title(zoomScale: CGFloat, actualScale: CGFloat) -> String {
        guard !isFit(zoomScale), actualScale > 0 else { return fitTitle }
        return percent(zoomScale / actualScale)
    }
}
