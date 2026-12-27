#if canImport(UIKit)
import UIKit

/// The platform's image type (FS-18 K2): `UIImage` on iOS, `NSImage` on the
/// Mac. Shared code that hands an image to a view uses this; new Domain code
/// takes and returns `CGImage` instead.
typealias PlatformImage = UIImage
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#else
import AppKit

typealias PlatformImage = NSImage
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont

extension NSImage {
    /// `UIImage(cgImage:)`'s spelling, at the image's pixel size.
    convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    /// `UIImage.cgImage`'s spelling.
    var cgImage: CGImage? {
        cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// `UIImage(data:)` already exists as `NSImage(data:)`; this is `size`
    /// in pixels for the one caller that reads `scale`.
    var scale: CGFloat { 1 }
}
#endif
