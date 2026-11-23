import Foundation

/// The text row's Size stepper (FS-03.17 §5 D13): the size reads in pixels of
/// the photo being edited, is stored as a fraction of the cropped short edge
/// (`PhotoOverlay.size`), and steps by 1% of that edge.
enum TextOverlaySizeStep {
    /// One step of − / +: 1% of the short edge.
    static let step = 0.01
    /// The range the old Size slider had: 1…30% of the short edge.
    static let range: ClosedRange<Double> = 0.01...0.30

    /// The cropped photo's short edge in pixels — what a text layer's size is a
    /// fraction of. Zero when the photo's size is unknown.
    static func shortEdge(pixelWidth: Int, pixelHeight: Int, cropWidth: Double, cropHeight: Double) -> Double {
        guard pixelWidth > 0, pixelHeight > 0 else { return 0 }
        let width = Double(pixelWidth) * min(1, max(0, cropWidth))
        let height = Double(pixelHeight) * min(1, max(0, cropHeight))
        return min(width, height)
    }

    /// The size as whole photo pixels.
    static func pixels(for size: Double, shortEdge: Double) -> Int {
        Int((size * shortEdge).rounded())
    }

    /// What the stepper shows: "200 px", or a percentage when the photo's
    /// pixel size is unknown.
    static func label(for size: Double, shortEdge: Double) -> String {
        guard shortEdge > 0 else { return "\(Int((size * 100).rounded()))%" }
        return "\(pixels(for: size, shortEdge: shortEdge)) px"
    }

    /// One step smaller (`direction` −1) or larger (+1), landing on the 1% grid
    /// so a size typed in pixels rejoins whole steps on the next tap.
    static func stepped(_ size: Double, direction: Int) -> Double {
        let current = (size / step).rounded() * step
        let landed: Double
        if direction > 0 {
            landed = current > size + 1e-9 ? current : current + step
        } else {
            landed = current < size - 1e-9 ? current : current - step
        }
        return clamped((landed / step).rounded() * step)
    }

    /// The size for a number of pixels the user typed; nil for nothing usable.
    static func size(forPixels pixels: Int, shortEdge: Double) -> Double? {
        guard pixels > 0, shortEdge > 0 else { return nil }
        return clamped(Double(pixels) / shortEdge)
    }

    static func canStep(_ size: Double, direction: Int) -> Bool {
        direction > 0 ? size < range.upperBound - 1e-9 : size > range.lowerBound + 1e-9
    }

    private static func clamped(_ size: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, size))
    }
}
