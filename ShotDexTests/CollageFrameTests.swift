import CoreGraphics
import Testing
@testable import ShotDex

/// FS-21.02b §2, AC-57 (plan task 50): the Collage tool in the iPad frame —
/// where the Set Aside photos sit, which drop sets a cell aside, and the
/// toolbar's second line.
struct CollageFrameTests {
    /// Landscape 1016 × 1008 (beside the 360 inspector) → the left panel;
    /// portrait 672 × 1352 → the strip under the canvas (boards `IP_Collage`,
    /// `IPP21_Collage`).
    @Test func trayGoesWhereTheRoomIs() {
        #expect(CollageFrame.traySide(forWorkArea: CGSize(width: 1016, height: 1008)) == .leading)
        #expect(CollageFrame.traySide(forWorkArea: CGSize(width: 672, height: 1352)) == .bottom)
    }

    /// Above the canvas is the phone's gesture and keeps working everywhere;
    /// the frame's side counts as well, and nothing else does.
    @Test func dropOnTheTraySideSetsAside() {
        let canvas = CGSize(width: 760, height: 760)
        let above = CGPoint(x: 300, y: -10)
        let left = CGPoint(x: -40, y: 300)
        let below = CGPoint(x: 300, y: 800)
        let inside = CGPoint(x: 300, y: 300)

        #expect(CollageFrame.isOverTray(above, canvasSize: canvas, side: .top))
        #expect(!CollageFrame.isOverTray(left, canvasSize: canvas, side: .top))
        #expect(!CollageFrame.isOverTray(below, canvasSize: canvas, side: .top))

        #expect(CollageFrame.isOverTray(left, canvasSize: canvas, side: .leading))
        #expect(CollageFrame.isOverTray(above, canvasSize: canvas, side: .leading))
        #expect(!CollageFrame.isOverTray(below, canvasSize: canvas, side: .leading))

        #expect(CollageFrame.isOverTray(below, canvasSize: canvas, side: .bottom))
        #expect(!CollageFrame.isOverTray(left, canvasSize: canvas, side: .bottom))

        for side in [CollageFrame.TraySide.top, .leading, .bottom] {
            #expect(!CollageFrame.isOverTray(inside, canvasSize: canvas, side: side))
        }
    }

    /// The drop target lights only the band beside the canvas: a square
    /// collage in 1016 × 1008 leaves a 39pt sliver (too thin for a banner;
    /// above the canvas still takes it); a 1:2 one leaves a wide band.
    @Test func gutterIsTheRoomBesideTheCanvas() {
        let work = CGSize(width: 1016, height: 1008)
        #expect(CollageFrame.gutter(forWorkArea: work, aspectRatio: 1, inset: 35, side: .leading) == 39)
        #expect(CollageFrame.gutter(forWorkArea: work, aspectRatio: 0.5, inset: 35, side: .leading) == 273.5)
        let tall = CGSize(width: 672, height: 1352)
        #expect(CollageFrame.gutter(forWorkArea: tall, aspectRatio: 1, inset: 35, side: .bottom) == 375)
    }

    @Test func subtitleSaysWhatTheBoardSays() {
        #expect(CollageFrame.subtitle(photoCount: 6, placedCount: 4, aspect: "1:1", isSaved: false)
            == "6 photos · 4 in cells · 1:1 · Not saved yet")
        #expect(CollageFrame.subtitle(photoCount: 4, placedCount: 4, aspect: "4:5", isSaved: true)
            == "4 photos · 4 in cells · 4:5")
    }
}
