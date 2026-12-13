import Foundation
import CoreGraphics

/// The separately placeable pieces of a photo widget's face.
///
/// They used to be one block: a VStack that moved as a unit. A clock in one
/// corner and the weather in the other is the arrangement people actually
/// want, so each piece now carries its own position.
enum PhotoWidgetComponent: String, Codable, CaseIterable, Identifiable, Sendable {
    case time
    case date
    case weather
    /// Before the calendar, which takes whatever height is left: a list
    /// drawn first would push the Music line out of the widget.
    case music
    case calendar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .time: "Time"
        case .date: "Date"
        case .weather: "Weather"
        case .music: "Music"
        case .calendar: "Calendar"
        }
    }

    /// Whether a design has this piece switched on.
    func isOn(in settings: PhotoWidgetSettings) -> Bool {
        switch self {
        case .time: settings.showsTime
        case .date: settings.showsDate
        case .weather: settings.showsWeather
        case .music: settings.showsMusic
        case .calendar: settings.showsCalendar
        }
    }

    /// Which pieces this design draws at all, in the order they stack when
    /// they share a position.
    static func components(settings: PhotoWidgetSettings) -> [PhotoWidgetComponent] {
        allCases.filter { $0.isOn(in: settings) }
    }
}

/// Where each piece sits, and what to draw while one is being dragged.
///
/// All of it is arithmetic on fractions, which is why it lives here and is
/// unit-tested: "does the clock snap to the middle" should not be a question
/// answered by dragging it in a simulator.
enum PhotoWidgetLayout {
    /// Pieces at the same spot are drawn as one stack, which is what keeps a
    /// widget that has never been rearranged looking exactly as it did.
    /// Rounded first, because two drags can leave two anchors a ten-thousandth
    /// apart and they should still stack.
    static func groups(
        _ components: [PhotoWidgetComponent],
        anchors: [PhotoWidgetComponent: PhotoWidgetSettings.Anchor],
        blockAnchor: PhotoWidgetSettings.Anchor
    ) -> [(anchor: PhotoWidgetSettings.Anchor, components: [PhotoWidgetComponent])] {
        var order: [String] = []
        var byKey: [String: (anchor: PhotoWidgetSettings.Anchor, components: [PhotoWidgetComponent])] = [:]
        for component in components {
            let anchor = anchors[component] ?? blockAnchor
            let key = Self.key(for: anchor)
            if byKey[key] == nil {
                order.append(key)
                byKey[key] = (anchor, [])
            }
            byKey[key]?.components.append(component)
        }
        return order.compactMap { byKey[$0] }
    }

    static func key(for anchor: PhotoWidgetSettings.Anchor) -> String {
        String(format: "%.3f|%.3f", anchor.x, anchor.y)
    }

    /// Each block's rectangle from its anchor alone: the anchor says where in
    /// the room left over the block sits, so 0 is hard left or top and 1 hard
    /// right or bottom, whatever the block's size.
    static func anchoredRects(
        sizes: [CGSize],
        anchors: [PhotoWidgetSettings.Anchor],
        in bounds: CGSize
    ) -> [CGRect] {
        zip(sizes, anchors).map { size, anchor in
            CGRect(
                x: max(0, bounds.width - size.width) * anchor.x,
                y: max(0, bounds.height - size.height) * anchor.y,
                width: size.width,
                height: size.height
            )
        }
    }

    /// The part of the photo a block's Smart colour is judged on: a rectangle
    /// half the widget wide and two fifths tall, placed by the block's anchor
    /// the way the block itself is. Not the block's measured frame — WidgetKit
    /// draws once, so a size measured during drawing never reaches the Home
    /// Screen, and the preview must answer from what the widget can know.
    static func smartColorRect(anchor: PhotoWidgetSettings.Anchor, in bounds: CGSize) -> CGRect {
        anchoredRects(
            sizes: [CGSize(width: bounds.width * 0.5, height: bounds.height * 0.4)],
            anchors: [anchor],
            in: bounds
        )[0]
    }

    /// The vertical room a block may grow into: the gap between the blocks
    /// that share its column, around the point its anchor names (`anchorY`
    /// of the widget's height). A point that lands on a block takes the
    /// bigger gap beside it. This is what a calendar list is offered, so it
    /// shows as many rows as there really is room for and covers nothing.
    static func freeRoom(
        column: ClosedRange<CGFloat>,
        anchorY: Double,
        obstacles: [CGRect],
        in bounds: CGSize
    ) -> ClosedRange<CGFloat> {
        let blocking = obstacles
            .filter { $0.minX < column.upperBound && column.lowerBound < $0.maxX }
            .map { block -> ClosedRange<CGFloat> in
                let top = min(max(0, block.minY), bounds.height)
                return top...max(top, min(bounds.height, block.maxY))
            }
            .sorted { $0.lowerBound < $1.lowerBound }
        // The gaps between them, top to bottom.
        var gaps: [ClosedRange<CGFloat>] = []
        var top: CGFloat = 0
        for block in blocking {
            if block.lowerBound > top { gaps.append(top...block.lowerBound) }
            top = max(top, block.upperBound)
        }
        if bounds.height > top { gaps.append(top...bounds.height) }
        guard !gaps.isEmpty else { return 0...0 }

        let point = bounds.height * anchorY
        if let gap = gaps.first(where: { $0.contains(point) }) { return gap }
        // On a block: the bigger of the gaps on either side of it.
        let above = gaps.last { $0.upperBound <= point }
        let below = gaps.first { $0.lowerBound >= point }
        let candidates = [above, below].compactMap { $0 }
        return candidates.max { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }!
    }

    /// Where a block of `height` sits inside its room: the anchor's fraction
    /// of the room left over, as `anchoredRects` does for the whole widget.
    static func placedY(height: CGFloat, in room: ClosedRange<CGFloat>, anchorY: Double) -> CGFloat {
        room.lowerBound + max(0, room.upperBound - room.lowerBound - height) * anchorY
    }

    /// Moves blocks apart so no two cover each other.
    ///
    /// Each block is placed from its own anchor and its own size, so a long
    /// calendar list and a clock anchored a little below it can land on top
    /// of one another. Top to bottom, a block that meets one above it in the
    /// same column is pushed down to just below it; then bottom to top, a
    /// block pushed past the bottom edge slides back up, pushing the ones
    /// above it. Blocks side by side are left alone. If everything together is
    /// taller than the widget, the top ones overlap — nothing can fit then.
    static func separated(_ rects: [CGRect], in bounds: CGSize) -> [CGRect] {
        var result = rects
        let order = rects.indices.sorted {
            (rects[$0].minY, $0) < (rects[$1].minY, $1)
        }
        func sharesColumn(_ a: CGRect, _ b: CGRect) -> Bool {
            a.minX < b.maxX && b.minX < a.maxX
        }

        var placed: [Int] = []
        for index in order {
            var rect = result[index]
            var moved = true
            while moved {
                moved = false
                for other in placed {
                    let above = result[other]
                    if sharesColumn(rect, above), rect.minY < above.maxY, above.minY < rect.maxY {
                        rect.origin.y = above.maxY
                        moved = true
                    }
                }
            }
            result[index] = rect
            placed.append(index)
        }

        placed = []
        for index in order.reversed() {
            var rect = result[index]
            var limit = bounds.height
            for other in placed where sharesColumn(rect, result[other]) {
                limit = min(limit, result[other].minY)
            }
            if rect.maxY > limit { rect.origin.y = max(0, limit - rect.height) }
            result[index] = rect
            placed.append(index)
        }
        return result
    }
}

/// Where a dragged piece should land, and which guide lines to show for it.
///
/// Two kinds of pull: the middle of the widget, and lining up with a piece
/// already placed. Both are what a person is trying to do by eye anyway, and
/// both are impossible to hit by eye on a 158pt preview.
enum PhotoWidgetSnapping {
    /// How close, as a fraction of the free space, counts as "meant it".
    static let threshold: Double = 0.06

    struct Result: Equatable {
        var anchor: PhotoWidgetSettings.Anchor
        /// Guides to draw, as fractions across the widget.
        var verticalGuides: [Double]
        var horizontalGuides: [Double]

        var isSnapped: Bool { !verticalGuides.isEmpty || !horizontalGuides.isEmpty }
    }

    /// `others` are the anchors of the pieces not being dragged.
    static func snap(
        _ anchor: PhotoWidgetSettings.Anchor,
        others: [PhotoWidgetSettings.Anchor],
        threshold: Double = threshold
    ) -> Result {
        // The middle first: a centred piece is the most common intent, and it
        // wins ties against lining up with a neighbour.
        var candidatesX: [Double] = [0.5]
        var candidatesY: [Double] = [0.5]
        // The edges, so "hard against the corner" is reachable without
        // fighting the last pixel.
        candidatesX.append(contentsOf: [0, 1])
        candidatesY.append(contentsOf: [0, 1])
        candidatesX.append(contentsOf: others.map(\.x))
        candidatesY.append(contentsOf: others.map(\.y))

        var result = Result(anchor: anchor, verticalGuides: [], horizontalGuides: [])
        if let target = nearest(anchor.x, in: candidatesX, threshold: threshold) {
            result.anchor = PhotoWidgetSettings.Anchor(x: target, y: result.anchor.y)
            // An edge is the widget's own boundary; a line there is noise.
            if target > 0, target < 1 { result.verticalGuides = [target] }
        }
        if let target = nearest(anchor.y, in: candidatesY, threshold: threshold) {
            result.anchor = PhotoWidgetSettings.Anchor(x: result.anchor.x, y: target)
            if target > 0, target < 1 { result.horizontalGuides = [target] }
        }
        return result
    }

    private static func nearest(_ value: Double, in candidates: [Double], threshold: Double) -> Double? {
        var best: Double?
        var bestDistance = threshold
        for candidate in candidates {
            let distance = abs(candidate - value)
            if distance < bestDistance || (distance == bestDistance && candidate == 0.5) {
                best = candidate
                bestDistance = distance
            }
        }
        return best
    }
}
