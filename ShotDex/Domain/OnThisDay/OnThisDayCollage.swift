import CoreGraphics
import Foundation

/// The On This Day hero as a collage (FS-06.07 §2b): which of the day's
/// photos it shows and where each one goes.
///
/// One photo in a full-width card on the Duo's inner display or an iPad is a
/// strip a few times wider than it is tall, cropped to a band of sky. The
/// collage fills that width with more photos instead: a lead tile on the
/// left that carries the caption, then columns of one or two tiles, as many
/// as the width holds and the day has photos for.
///
/// Both halves are pure and seeded, so a seed gives the same picture every
/// time it is drawn — a reload, a rotation or a cold start from the cache
/// does not shuffle what the user is looking at. A new seed is drawn when
/// the app goes to the background, so coming back shows another set.
enum OnThisDayCollage {
    /// Most photos the hero ever asks for. The widest hero (13" iPad, 260pt
    /// tall) fits about eleven tiles; past that a tile is too small to read.
    static let maximumPhotos = 12

    /// The lead tile is at most this many times the hero's height wide…
    static let leadAspect: CGFloat = 1.3
    /// …and at most this share of its width, so on a phone a column is left
    /// beside it.
    static let leadMaximumShare: CGFloat = 0.62
    /// A column aims for this many times the hero's height in width.
    static let columnAspect: CGFloat = 0.8
    /// No column narrower than this, whatever the height.
    static let minimumColumnWidth: CGFloat = 96

    // MARK: - Picking

    /// Indices into `years` (one entry per matching photo, its year), at most
    /// `limit`, in the order the tiles take them: the first is the lead.
    ///
    /// Spread over the years before doubling up on one: each round takes one
    /// photo from every year that has one left, years in a shuffled order and
    /// photos within a year shuffled. A day with 200 photos from one trip and
    /// three from other years still shows all four years.
    static func pick(years: [Int], limit: Int, seed: UInt64) -> [Int] {
        guard limit > 0, !years.isEmpty else { return [] }
        var generator = SeededGenerator(seed: seed)
        var byYear: [Int: [Int]] = [:]
        for (index, year) in years.enumerated() {
            byYear[year, default: []].append(index)
        }
        // Sorted before shuffling: dictionary order is not stable across
        // runs, and the seed has to mean the same set every time.
        var queues = byYear.keys.sorted().map { byYear[$0]!.shuffled(using: &generator) }
        queues.shuffle(using: &generator)

        var picked: [Int] = []
        picked.reserveCapacity(min(limit, years.count))
        var round = 0
        while picked.count < limit {
            var tookAny = false
            for queue in queues where round < queue.count {
                picked.append(queue[round])
                tookAny = true
                if picked.count == limit { break }
            }
            guard tookAny else { break }
            round += 1
        }
        return picked
    }

    // MARK: - Layout

    /// Frames for up to `photoCount` tiles in a hero of `size`, `gap` apart,
    /// in tile order: `[0]` is the lead, then each column top to bottom.
    /// Fewer frames than photos when the width holds fewer; never more.
    static func tiles(in size: CGSize, photoCount: Int, seed: UInt64, gap: CGFloat) -> [CGRect] {
        guard photoCount > 0, size.width > 0, size.height > 0 else { return [] }
        let full = CGRect(origin: .zero, size: size)
        guard photoCount > 1 else { return [full] }

        let height = size.height
        let leadWidth = min(height * leadAspect, size.width * leadMaximumShare).rounded()
        let remaining = size.width - leadWidth - gap
        let columnTarget = max(height * columnAspect, minimumColumnWidth)
        // Rounded down: rounding up could squeeze a column under the minimum.
        let fitting = Int(((remaining + gap) / (columnTarget + gap)).rounded(.down))
        let columns = min(max(fitting, 1), photoCount - 1)
        guard remaining >= minimumColumnWidth else { return [full] }

        var generator = SeededGenerator(seed: seed)

        // Which columns hold two tiles. At least half of them when the photos
        // allow — the point is to show more — and never more than the photos.
        let spare = photoCount - 1 - columns
        let leastStacked = min(spare, (columns + 1) / 2)
        let mostStacked = min(spare, columns)
        let stackedCount = leastStacked >= mostStacked
            ? mostStacked
            : Int.random(in: leastStacked...mostStacked, using: &generator)
        let stacked = Set(Array(0..<columns).shuffled(using: &generator).prefix(stackedCount))

        // Column widths vary a little so the grid does not read as a
        // spreadsheet; the weights are normalised to the width left over.
        // Even widths when the variation would take a column under the floor.
        let usable = remaining - gap * CGFloat(columns - 1)
        var weights = (0..<columns).map { _ in [0.85, 1.0, 1.15].randomElement(using: &generator)! }
        if let narrowest = weights.min(),
           usable * CGFloat(narrowest / weights.reduce(0, +)) < minimumColumnWidth {
            weights = Array(repeating: 1.0, count: columns)
        }
        let weightTotal = weights.reduce(0, +)

        var frames = [CGRect(x: 0, y: 0, width: leadWidth, height: height)]
        var x = leadWidth + gap
        for column in 0..<columns {
            let isLast = column == columns - 1
            // Rounded down, and the last column takes what is left: rounding
            // never leaves a sliver at the right edge or eats into the last.
            let width = isLast
                ? size.width - x
                : (usable * CGFloat(weights[column] / weightTotal)).rounded(.down)
            if stacked.contains(column) {
                let split = [0.42, 0.5, 0.58].randomElement(using: &generator)!
                let top = ((height - gap) * split).rounded()
                frames.append(CGRect(x: x, y: 0, width: width, height: top))
                frames.append(CGRect(x: x, y: top + gap, width: width, height: height - top - gap))
            } else {
                frames.append(CGRect(x: x, y: 0, width: width, height: height))
            }
            x += width + gap
        }
        return frames
    }
}

/// SplitMix64: small, fast, and the same sequence for the same seed on every
/// device — which `SystemRandomNumberGenerator` is not.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
