import Testing
import ShotDexKit
@testable import ShotDex

struct AutoLightTests {

    /// A histogram with every pixel spread evenly over `range` (0…1).
    private func histogram(_ range: ClosedRange<Double>, bins: Int = 256) -> [Double] {
        (0..<bins).map { index in
            let centre = (Double(index) + 0.5) / Double(bins)
            return range.contains(centre) ? 1 : 0
        }
    }

    @Test func emptyHistogramChangesNothing() {
        let result = AutoLight.adjustments(luminance: [])
        #expect(result.values.allSatisfy { $0 == 0 })
        #expect(Set(result.keys) == Set(AutoLight.kinds))
        #expect(AutoLight.adjustments(luminance: Array(repeating: 0, count: 256)).values.allSatisfy { $0 == 0 })
    }

    @Test func darkFrameIsBrightenedAndShadowsOpened() {
        let result = AutoLight.adjustments(luminance: histogram(0.02...0.3))
        #expect(result[.exposure]! > 0.5)
        #expect(result[.shadows]! > 0)
        #expect(result[.highlights]! == 0)
    }

    @Test func brightFrameIsDarkenedAndHighlightsPulledBack() {
        let result = AutoLight.adjustments(luminance: histogram(0.6...1.0))
        #expect(result[.exposure]! < 0)
        #expect(result[.highlights]! < 0)
        #expect(result[.whites]! <= 0)
    }

    @Test func wellExposedFullRangeFrameIsBarelyTouched() {
        let result = AutoLight.adjustments(luminance: histogram(0.0...0.95))
        #expect(abs(result[.exposure]!) < 0.2)
        #expect(result[.contrast]! == 0)
        #expect(result[.shadows]! == 0)
    }

    @Test func flatFrameGetsContrast() {
        let result = AutoLight.adjustments(luminance: histogram(0.35...0.6))
        #expect(result[.contrast]! > 0)
    }

    @Test func everyValueStaysInsideItsSliderRange() {
        for range in [0.0...0.05, 0.95...1.0, 0.0...1.0, 0.4...0.42] {
            for (kind, value) in AutoLight.adjustments(luminance: histogram(range)) {
                #expect(kind.range.contains(value), "\(kind) \(value) for \(range)")
            }
        }
    }

    @Test func sameHistogramGivesSameSliders() {
        let input = histogram(0.1...0.5)
        #expect(AutoLight.adjustments(luminance: input) == AutoLight.adjustments(luminance: input))
    }
}
