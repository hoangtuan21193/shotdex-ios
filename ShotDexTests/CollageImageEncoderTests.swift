import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import ShotDex

/// "Keep EXIF of first photo" keeps the camera and the place, never the
/// first photo's orientation or size: a portrait frame's Orientation 6 on
/// an upright collage turned it 90° in Photos.
struct CollageImageEncoderTests {

    private func portraitFrameProperties() -> [CFString: Any] {
        [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyPixelWidth: 4032,
            kCGImagePropertyPixelHeight: 3024,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFOrientation: 6, kCGImagePropertyTIFFModel: "X-T5"] as [CFString: Any],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifPixelXDimension: 4032,
                kCGImagePropertyExifPixelYDimension: 3024,
                kCGImagePropertyExifISOSpeedRatings: [400],
            ] as [CFString: Any],
        ]
    }

    @Test func theFirstPhotosOrientationAndSizeAreDropped() {
        let out = CollageImageEncoder.sanitized(portraitFrameProperties())
        #expect(out[kCGImagePropertyOrientation] as? Int == 1)
        #expect(out[kCGImagePropertyPixelWidth] == nil)
        #expect(out[kCGImagePropertyPixelHeight] == nil)
        let tiff = out[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFOrientation] as? Int == 1)
        let exif = out[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifPixelXDimension] == nil)
    }

    @Test func theCameraAndExposureStay() {
        let out = CollageImageEncoder.sanitized(portraitFrameProperties())
        let tiff = out[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFModel] as? String == "X-T5")
        let exif = out[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifISOSpeedRatings] as? [Int] == [400])
    }

    @Test func anEncodedCollageReadsBackUpright() throws {
        let context = try #require(CGContext(
            data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let data = try #require(CollageImageEncoder.encode(image, format: .jpeg, quality: 80, metadata: portraitFrameProperties()))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 40)
    }

    @Test func noMetadataStaysEmpty() {
        #expect(CollageImageEncoder.sanitized(nil).isEmpty)
    }
}
