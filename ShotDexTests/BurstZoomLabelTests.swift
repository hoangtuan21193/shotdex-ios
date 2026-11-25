import CoreGraphics
import Testing
@testable import ShotDex

/// The iPad frame picker's Zoom popup (board `IP_BurstFrames`, row 22i11).
struct BurstZoomLabelTests {
    @Test func fitReadsFitAndPinchedReadsAPercent() {
        #expect(BurstZoomLabel.title(zoomScale: 1, actualScale: 3) == BurstZoomLabel.fitTitle)
        #expect(BurstZoomLabel.title(zoomScale: 1.004, actualScale: 3) == BurstZoomLabel.fitTitle)
        #expect(BurstZoomLabel.title(zoomScale: 3, actualScale: 3) == BurstZoomLabel.percent(1))
        #expect(BurstZoomLabel.title(zoomScale: 6, actualScale: 3) == BurstZoomLabel.percent(2))
    }

    @Test func hundredPercentIsOnePhotoPixelPerScreenPixel() {
        // 6000×4000 into 1376×800 at 2x: height-bound, 1200 pt wide = 2400 px.
        let scale = BurstZoomLabel.actualScale(
            pixelSize: CGSize(width: 6000, height: 4000),
            area: CGSize(width: 1376, height: 800),
            displayScale: 2
        )
        #expect(abs(scale - 2.5) < 0.0001)
        // Nothing to measure yet → Fit.
        #expect(BurstZoomLabel.actualScale(pixelSize: .zero, area: CGSize(width: 1, height: 1), displayScale: 2) == 1)
    }

    @Test func checkmarkFollowsTheScaleNotTheString() {
        #expect(BurstZoomLabel.isAt(factor: 1, zoomScale: 3, actualScale: 3))
        #expect(!BurstZoomLabel.isAt(factor: 2, zoomScale: 3, actualScale: 3))
        #expect(!BurstZoomLabel.isAt(factor: 1, zoomScale: 1, actualScale: 1))
    }
}
