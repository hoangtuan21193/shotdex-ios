import Foundation
import ShotDexKit

/// Light's **Auto** button (board `IP1_Edit`, editor-look): one tap that
/// places the photo's tones the way a photographer would start — middle grey
/// near the middle, highlights pulled back from the edge, shadows opened when
/// the frame is dark, a flat frame given some contrast.
///
/// It reads the *unedited* photo's luminance, so pressing it twice gives the
/// same sliders, and it only writes the five tone sliders it can reason
/// about. Pure: the editor hands in a 256-bin luminance histogram.
enum AutoLight {
    /// The sliders Auto sets. Everything else in Light is left as it is.
    static let kinds: [PhotoAdjustmentKind] = [.exposure, .contrast, .highlights, .shadows, .whites]

    /// Where the median luminance (sRGB, 0…1) is moved to.
    static let targetMedian = 0.46

    /// The five slider values for a luminance histogram of any bin count
    /// (bin *i* covers luminance i/n … (i+1)/n). An empty or all-zero
    /// histogram gives zeros: Auto on nothing does nothing.
    static func adjustments(luminance histogram: [Double]) -> [PhotoAdjustmentKind: Double] {
        let zero = Dictionary(uniqueKeysWithValues: kinds.map { ($0, 0.0) })
        let total = histogram.reduce(0, +)
        guard histogram.count >= 2, total > 0 else { return zero }

        func percentile(_ p: Double) -> Double {
            let goal = total * p
            var running = 0.0
            for (index, count) in histogram.enumerated() {
                running += count
                if running >= goal {
                    return (Double(index) + 0.5) / Double(histogram.count)
                }
            }
            return 1
        }

        let low = percentile(0.005)
        let quarter = percentile(0.25)
        let median = percentile(0.5)
        let high = percentile(0.995)
        let p10 = percentile(0.10)
        let p90 = percentile(0.90)

        // Exposure: a third of the way to the target in stops of display
        // brightness (2.2 is sRGB's gamma), and less going down than up. A
        // night scene is meant to be dark and a bright sky bright: Auto
        // nudges, it does not flatten — at a half the demo's sky went grey.
        let stops = 2.2 * log2(targetMedian / max(median, 0.02))
        let exposure = clamp(stops * 0.35, -0.8, 1.2)
        let gain = pow(2, exposure / 2.2)
        func shifted(_ value: Double) -> Double { min(1, value * gain) }

        // Highlights: pull back what the exposure pushed into the last 8%,
        // and recover some detail in a frame that was clipping to begin with
        // even when the exposure has already come down.
        let top = shifted(high)
        let pressure = max(top - 0.92, high > 0.98 ? 0.04 : 0)
        let highlights = clamp(-pressure * 6, -0.6, 0)

        // Whites: stretch a frame whose brightest tone stops short of white;
        // ease it back when the photo was clipping: those pixels are white
        // already, and stretching would only widen the blown patch.
        let whites = high > 0.98 ? -0.1 : clamp((0.95 - top) * 1.2, -0.3, 0.3)

        // Shadows: open the bottom quarter when it sits in the dark.
        let shadowQuarter = shifted(quarter)
        let shadows = shadowQuarter < 0.22 ? clamp((0.22 - shadowQuarter) * 2.5, 0, 0.5) : 0

        // Contrast: a flat frame (10–90% spread under half the range, or a
        // lifted black) gets some; a full-range one is left alone.
        let spread = shifted(p90) - shifted(p10)
        let lifted = shifted(low) > 0.08 ? 0.05 : 0
        let contrast = clamp((0.55 - spread) * 0.6 + lifted, 0, 0.3)

        return [
            .exposure: round2(exposure),
            .contrast: round2(contrast),
            .highlights: round2(highlights),
            .shadows: round2(shadows),
            .whites: round2(whites),
        ]
    }

    private static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(upper, max(lower, value))
    }

    /// Two decimals: the slider shows whole hundredths, and a value that
    /// prints as +0.65 should be +0.65.
    private static func round2(_ value: Double) -> Double {
        let rounded = (value * 100).rounded() / 100
        return rounded == 0 ? 0 : rounded
    }
}
