import CoreGraphics
import Testing
@testable import ShotDex

/// FS-26 §4 Compare row, AC-7: board `IP_ExternalScreen` content `compare`.
struct ExternalCompareLayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    /// The board: 3:2 photos 960×640 at y 220, labels at y 876, A left, B right.
    @Test func boardPair() {
        let a = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 6000, height: 4000), in: screen)
        let b = ExternalCompareLayout.pane(1, photoSize: CGSize(width: 6000, height: 4000), in: screen)
        #expect(a.photo == CGRect(x: 0, y: 220, width: 960, height: 640))
        #expect(b.photo == CGRect(x: 960, y: 220, width: 960, height: 640))
        #expect(a.labelTop == CGPoint(x: 480, y: 876))
        #expect(b.labelTop == CGPoint(x: 1440, y: 876))
    }

    /// A portrait photo would fill the height: it shrinks to keep its label
    /// on screen.
    @Test func portraitKeepsItsLabelOnScreen() {
        let pane = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 4000, height: 6000), in: screen)
        // Fitted into 960×980 (50pt kept above and below): 653.3×980 at y 50.
        #expect(abs(pane.photo.width - 980.0 * 2 / 3) < 0.01 && pane.photo.height == 980)
        #expect(pane.photo.minY == 50 && pane.photo.midX == 480)
        #expect(pane.labelTop.y == 1046)
    }

    /// The centred full-height fit is kept exactly while the label still
    /// fits under it ((1080 + 1012) / 2 + 16 + 18 = 1080), and given up one
    /// point later.
    @Test func labelRoomBoundary() {
        let fits = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 960, height: 1012), in: screen)
        #expect(fits.photo.height == 1012)
        let over = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 960, height: 1013), in: screen)
        #expect(over.photo.height == 980)
    }

    /// Any photo stays inside its own half, centred, with its label on
    /// screen; a degenerate size falls back to the 3:2 frame.
    @Test(arguments: [CGSize(width: 1000, height: 1), CGSize(width: 1, height: 1000), CGSize(width: 1, height: 1),
                      CGSize(width: -5, height: 10), CGSize(width: 0, height: 10), CGSize(width: 10, height: 0)])
    func anyPhotoStaysInItsHalf(size: CGSize) {
        for side in 0...1 {
            let pane = ExternalCompareLayout.pane(side, photoSize: size, in: screen)
            let column = CGRect(x: CGFloat(side) * 960, y: 0, width: 960, height: 1080)
            #expect(column.insetBy(dx: -0.01, dy: -0.01).contains(pane.photo), "\(size) side \(side)")
            #expect(pane.labelTop.x == column.midX)
            #expect(pane.labelTop.y + 18 <= 1080.01)
        }
        if size.width <= 0 || size.height <= 0 {
            #expect(ExternalCompareLayout.pane(0, photoSize: size, in: screen).photo
                    == CGRect(x: 0, y: 220, width: 960, height: 640))
        }
    }

    /// A screen of another height scales the band, gap and label with it:
    /// the DEBUG picture-in-picture (480×270) is the board at a quarter.
    @Test func scalesWithTheScreen() {
        let small = CGRect(x: 0, y: 0, width: 480, height: 270)
        let a = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 3, height: 2), in: small)
        #expect(a.photo == CGRect(x: 0, y: 55, width: 240, height: 160))
        #expect(a.labelTop == CGPoint(x: 120, y: 219))
        let square = ExternalCompareLayout.pane(1, photoSize: CGSize(width: 1, height: 1), in: small)
        #expect(square.photo.width == 240 && square.labelTop.y + 4.5 <= 270)
        #expect(ExternalCompareLayout.scale(for: small) == 0.25)
    }

    @Test func zeroHeightScaleIsOne() {
        #expect(ExternalCompareLayout.scale(for: CGRect(x: 0, y: 0, width: 100, height: 0)) == 1)
    }

    /// The screen's own origin is honoured (a scene inset).
    @Test func offsetBounds() {
        let pane = ExternalCompareLayout.pane(1, photoSize: CGSize(width: 3, height: 2),
                                             in: CGRect(x: 100, y: 50, width: 1920, height: 1080))
        #expect(pane.photo == CGRect(x: 1060, y: 270, width: 960, height: 640))
    }

    /// Not loaded yet: a 3:2 frame, so the label is already where it lands.
    @Test func placeholderIsThreeByTwo() {
        let pane = ExternalCompareLayout.pane(1, photoSize: nil, in: screen)
        #expect(pane.photo == CGRect(x: 960, y: 220, width: 960, height: 640))
    }
}
