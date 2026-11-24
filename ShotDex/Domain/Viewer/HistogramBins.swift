import CoreGraphics
import Foundation

/// The viewer inspector's histogram, shared by the Mac (`MAC_Viewer`) and the
/// iPad frame (`IP_Viewer`, row 22f2): 64 bins per channel, smoothed a little; the tallest bin of any channel
/// scales them all, so a channel's share stays visible.
struct HistogramBins: Sendable, Equatable {
    var red: [Float]
    var green: [Float]
    var blue: [Float]
    var peak: Float

    init?(_ image: CGImage) {
        let width = 128, height = max(1, image.height * 128 / max(image.width, 1))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        // The context draws through the buffer only inside this closure.
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var red = [Float](repeating: 0, count: 64), green = red, blue = red
        for index in stride(from: 0, to: pixels.count, by: 4) {
            red[Int(pixels[index]) >> 2] += 1
            green[Int(pixels[index + 1]) >> 2] += 1
            blue[Int(pixels[index + 2]) >> 2] += 1
        }
        func smooth(_ values: [Float]) -> [Float] {
            values.indices.map { index in
                let range = max(0, index - 1)...min(values.count - 1, index + 1)
                return range.reduce(0) { $0 + values[$1] } / Float(range.count)
            }
        }
        self.red = smooth(red)
        self.green = smooth(green)
        self.blue = smooth(blue)
        // The extremes (pure black, clipped white) would flatten everything else.
        peak = (self.red + self.green + self.blue).enumerated()
            .filter { $0.offset % 64 != 0 && $0.offset % 64 != 63 }.map(\.element).max() ?? 1
    }

    /// "Mostly dark", "Mostly bright" or "Even" — what a glance at it says.
    static func spoken(_ bins: HistogramBins) -> String {
        let luma = zip(zip(bins.red, bins.green), bins.blue).map { ($0.0 + $0.1 + $1) / 3 }
        let total = luma.reduce(0, +)
        guard total > 0 else { return "" }
        let dark = luma.prefix(21).reduce(0, +) / total, bright = luma.suffix(21).reduce(0, +) / total
        if dark > 0.5 { return String(localized: "Mostly dark", comment: "VoiceOver: the histogram's shape") }
        if bright > 0.5 { return String(localized: "Mostly bright", comment: "VoiceOver: the histogram's shape") }
        return String(localized: "Even", comment: "VoiceOver: the histogram's shape")
    }
}
