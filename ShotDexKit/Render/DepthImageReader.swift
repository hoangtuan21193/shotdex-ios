import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reads the depth map a Portrait photo carries alongside its pixels.
///
/// A Portrait capture stores a low-resolution disparity map as auxiliary image
/// data in the same file. Core Image can hand it back directly, which is what
/// `CIDepthBlurEffect` wants — no `AVDepthData` conversion, no pixel-buffer
/// juggling.
public enum DepthImageReader {

    /// The disparity map as a `CIImage`, oriented like the photo.
    ///
    /// Disparity rather than depth: the two are reciprocals, and Core Image's
    /// depth blur is written against disparity. Asking for the disparity
    /// option lets Core Image do that conversion for a file that only stores
    /// depth.
    public static func disparity(at url: URL) -> CIImage? {
        CIImage(
            contentsOf: url,
            options: [
                .auxiliaryDisparity: true,
                .applyOrientationProperty: true,
            ]
        ) ?? CIImage(
            contentsOf: url,
            options: [
                .auxiliaryDepth: true,
                .applyOrientationProperty: true,
            ]
        )
    }
}
