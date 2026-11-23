import Foundation
import Testing
@testable import ShotDex

/// FS-03.17 §5 D13: the text row's Size stepper, in photo pixels.
struct TextOverlaySizeStepTests {
    /// AC-14: short edge 4000 px, "200 px" → + → "240 px", stored 0.06.
    @Test func plusOnAFourThousandPixelEdgeGoesFromTwoHundredToTwoHundredForty() {
        let edge = 4_000.0
        #expect(TextOverlaySizeStep.label(for: 0.05, shortEdge: edge) == "200 px")
        let larger = TextOverlaySizeStep.stepped(0.05, direction: 1)
        #expect(abs(larger - 0.06) < 1e-12)
        #expect(TextOverlaySizeStep.label(for: larger, shortEdge: edge) == "240 px")
    }

    @Test func minusStepsDownOnePercent() {
        #expect(abs(TextOverlaySizeStep.stepped(0.05, direction: -1) - 0.04) < 1e-12)
    }

    /// A size typed in pixels lands between steps; the next tap rejoins the
    /// 1% grid instead of carrying the odd remainder forever.
    @Test func offGridSizesRejoinTheGridOnTheNextStep() {
        #expect(abs(TextOverlaySizeStep.stepped(0.0537, direction: 1) - 0.06) < 1e-12)
        #expect(abs(TextOverlaySizeStep.stepped(0.0537, direction: -1) - 0.05) < 1e-12)
        #expect(abs(TextOverlaySizeStep.stepped(0.0562, direction: 1) - 0.06) < 1e-12)
        #expect(abs(TextOverlaySizeStep.stepped(0.0562, direction: -1) - 0.05) < 1e-12)
    }

    @Test func stepsStopAtTheRange() {
        #expect(TextOverlaySizeStep.stepped(0.30, direction: 1) == 0.30)
        #expect(TextOverlaySizeStep.stepped(0.01, direction: -1) == 0.01)
        #expect(!TextOverlaySizeStep.canStep(0.30, direction: 1))
        #expect(!TextOverlaySizeStep.canStep(0.01, direction: -1))
        #expect(TextOverlaySizeStep.canStep(0.05, direction: 1))
    }

    @Test func typedPixelsBecomeAFractionOfTheShortEdge() {
        #expect(TextOverlaySizeStep.size(forPixels: 300, shortEdge: 4_000) == 0.075)
        #expect(TextOverlaySizeStep.size(forPixels: 0, shortEdge: 4_000) == nil)
        #expect(TextOverlaySizeStep.size(forPixels: 300, shortEdge: 0) == nil)
        #expect(TextOverlaySizeStep.size(forPixels: 99_999, shortEdge: 4_000) == 0.30)
    }

    /// The edge is the cropped one, and the size is what the renderer gets:
    /// the same fraction × the same edge as `TextOverlayLayout.pointSize`.
    @Test func shortEdgeIsTheCroppedShortEdge() {
        #expect(TextOverlaySizeStep.shortEdge(
            pixelWidth: 6_000, pixelHeight: 4_000, cropWidth: 1, cropHeight: 1
        ) == 4_000)
        #expect(TextOverlaySizeStep.shortEdge(
            pixelWidth: 6_000, pixelHeight: 4_000, cropWidth: 0.5, cropHeight: 1
        ) == 3_000)
        #expect(TextOverlaySizeStep.shortEdge(
            pixelWidth: 0, pixelHeight: 4_000, cropWidth: 1, cropHeight: 1
        ) == 0)
    }

    @Test func labelFallsBackToPercentWithoutAPixelSize() {
        #expect(TextOverlaySizeStep.label(for: 0.05, shortEdge: 0) == "5%")
    }

    @Test func stepsNearTheTopClampAndPixelsRound() {
        #expect(TextOverlaySizeStep.stepped(0.295, direction: 1) == 0.30)
        #expect(TextOverlaySizeStep.stepped(0, direction: 1) == 0.01)
        #expect(TextOverlaySizeStep.label(for: 0.0125, shortEdge: 4_000) == "50 px")
    }
}
