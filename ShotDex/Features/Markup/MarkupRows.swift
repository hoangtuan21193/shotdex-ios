import Foundation
import ShotDexKit
import SwiftUI

/// The rows under a layer (FS-05.01 §6), in the order the table lists them.
enum MarkupRow: Hashable {
    case font, color, content, style, size, outlineColor, shape, filled, chooseImage
    case value(MarkupValue)

    /// The rows the board draws first where it draws a few of them (iPad and
    /// the Duo's inner display); the rest follow in the table's order.
    static func rows(for layer: PhotoOverlay, first: [MarkupValue] = []) -> [MarkupRow] {
        let all = table(for: layer)
        let values = all.filter { if case .value = $0 { true } else { $0 == .outlineColor } }
        guard !first.isEmpty else { return all }
        let lifted = first.map(MarkupRow.value).filter(values.contains)
        return all.filter { !values.contains($0) } + lifted + values.filter { !lifted.contains($0) }
    }

    private static func table(for layer: PhotoOverlay) -> [MarkupRow] {
        var rows: [MarkupRow] = []
        switch layer.kind {
        case .text:
            rows = [.font, .color, .content, .style, .value(.opacity), .value(.outline)]
            if layer.hasOutline { rows.append(.outlineColor) }
            rows.append(.value(.shadow))
            if layer.hasShadow { rows += [.value(.blur), .value(.offset)] }
            rows += [.value(.width), .value(.leading), .value(.tracking)]
        case .shape:
            rows = [.shape, .color]
            // An arrow and a line are strokes: filled, they would be a triangle.
            if layer.shapeStyle.supportsFill { rows.append(.filled) }
            if !(layer.isFilled && layer.shapeStyle.supportsFill) { rows.append(.value(.thickness)) }
            rows += [.value(.height), .value(.opacity)]
        case .image:
            rows = [.chooseImage, .value(.opacity)]
        case .magnifier:
            rows = [.value(.zoom), .color, .value(.rimWidth), .value(.opacity)]
        case .drawing:
            return [.value(.rotate)]
        }
        return rows + [.value(.rotate), .value(.across), .value(.down)]
    }
}

/// One number of a layer: what it is called, its range on screen and how it
/// is stored.
enum MarkupValue: String, Hashable {
    case opacity, outline, shadow, blur, offset, width, leading, tracking
    case thickness, height, zoom, rimWidth, rotate, across, down

    var title: String {
        switch self {
        case .opacity: String(localized: "Opacity", comment: "Markup: a slider")
        case .outline: String(localized: "Outline", comment: "Markup: a slider, the line around text")
        case .shadow: String(localized: "Shadow", comment: "Markup: a slider")
        case .blur: String(localized: "Blur", comment: "Markup: a slider, how soft the shadow is")
        case .offset: String(localized: "Offset", comment: "Markup: a slider, how far the shadow falls")
        case .width: String(localized: "Width", comment: "Markup: a slider, how wide text runs before it wraps")
        case .leading: String(localized: "Leading", comment: "Markup: a slider, the space between lines of text")
        case .tracking: String(localized: "Tracking", comment: "Markup: a slider, the space between letters")
        case .thickness: String(localized: "Thickness", comment: "Markup: a slider, the line of a shape")
        case .height: String(localized: "Height", comment: "Markup: a slider, how tall a shape is")
        case .zoom: String(localized: "Zoom", comment: "Markup: a slider, how much a magnifier enlarges")
        case .rimWidth: String(localized: "Rim Width", comment: "Markup: a slider, the ring around a magnifier")
        case .rotate: String(localized: "Rotate", comment: "Markup: a slider")
        case .across: String(localized: "Across", comment: "Markup: a slider, where the layer is from left to right")
        case .down: String(localized: "Down", comment: "Markup: a slider, where the layer is from top to bottom")
        }
    }

    var keyPath: WritableKeyPath<PhotoOverlay, Double> {
        switch self {
        case .opacity: \.opacity
        case .outline: \.outlineWidth
        case .shadow: \.shadowOpacity
        case .blur: \.shadowRadius
        case .offset: \.shadowOffsetY
        case .width: \.maximumWidth
        case .leading: \.lineSpacing
        case .tracking: \.tracking
        case .thickness, .rimWidth: \.strokeWidth
        case .height: \.heightRatio
        case .zoom: \.magnification
        case .rotate: \.rotationDegrees
        case .across: \.center.x
        case .down: \.center.y
        }
    }

    /// In the units the row shows.
    var range: ClosedRange<Double> {
        switch self {
        case .opacity, .shadow, .leading, .across, .down: 0...100
        case .outline: 0...12
        case .blur: 0...50
        case .offset: -40...40
        case .width: 10...100
        case .tracking: -10...40
        case .thickness: 0.1...4
        case .height: 5...200
        case .zoom: 1...6
        case .rimWidth: 0...4
        case .rotate: -180...180
        }
    }

    /// Shares are stored 0…1 and shown 0…100; degrees and times as they are.
    var scale: Double { self == .rotate || self == .zoom ? 1 : 100 }
    var isBipolar: Bool { self == .rotate || self == .offset }
    var detent: Double? {
        switch self {
        case .opacity: 100
        case .across, .down: 50
        case .rotate, .offset, .tracking: 0
        default: nil
        }
    }

    func text(_ layer: PhotoOverlay, shortEdge: Double) -> String {
        let stored = layer[keyPath: keyPath]
        switch self {
        case .rotate: return String(format: "%.0f°", stored)
        case .zoom: return String(format: "%.1f×", stored)
        case .thickness, .rimWidth: return Self.strokeText(stored, shortEdge: shortEdge)
        case .outline: return String(format: "%.1f", stored * 100)
        default: return String(format: "%.0f", stored * 100)
        }
    }

    /// A line's width in the photo's own pixels, as text sizes are.
    static func strokeText(_ width: Double, shortEdge: Double) -> String {
        shortEdge > 0 ? "\(max(width > 0 ? 1 : 0, Int((width * shortEdge).rounded()))) px" : String(format: "%.1f%%", width * 100)
    }

    /// Where a double tap puts the row.
    func rest(for layer: PhotoOverlay) -> Double {
        let plain = layer.kind == .shape ? PhotoOverlay.shape(layer.shapeStyle) : PhotoOverlay(kind: layer.kind)
        switch self {
        case .blur: return Self.shadowBlur
        case .offset: return Self.shadowOffset
        default: return plain[keyPath: keyPath]
        }
    }

    private static let shadowBlur = 0.12
    private static let shadowOffset = 0.06

    func set(_ shown: Double, in layer: inout PhotoOverlay) {
        layer[keyPath: keyPath] = shown / scale
        // A shadow with no blur and no offset is under the text, unseen.
        guard self == .shadow, layer.shadowOpacity > 0.001, layer.shadowRadius == 0, layer.shadowOffsetY == 0 else { return }
        layer.shadowRadius = Self.shadowBlur
        layer.shadowOffsetY = Self.shadowOffset
    }
}

/// The measures of a Markup panel on each device, read off its board.
struct MarkupMetrics {
    enum Layout { case panel, rail, split, inspector }

    let layout: Layout
    var row: EditorPanelRowMetrics
    /// Where the colour row's seven slots begin and end.
    var swatchLabel: CGFloat
    var swatchTrailing: CGFloat
    var chipHeight: CGFloat = 32
    var chipWidth: CGFloat = 34
    var alignWidth: CGFloat = 34
    var stepperWidth: CGFloat = 128
    var tileColumns = 4
    var tileHeight: CGFloat = 60
    /// The rows a board shows before the rest of the table.
    var first: [MarkupValue] = []

    static let panel = MarkupMetrics(
        layout: .panel,
        row: .init(inset: 16, labelWidth: 78, valueWidth: 36, labelFont: EditorTheme.font(.body), valueFont: EditorTheme.font(.body, weight: .semibold).monospacedDigit()),
        swatchLabel: 78, swatchTrailing: 15, stepperWidth: 112
    )
    static let rail = MarkupMetrics(
        layout: .rail,
        row: .init(inset: 14, labelWidth: 56, valueWidth: 36, height: 38, labelFont: EditorTheme.font(.body), valueFont: EditorTheme.font(.body, weight: .semibold).monospacedDigit()),
        swatchLabel: 52, swatchTrailing: 13, tileColumns: 3, tileHeight: 72, first: [.opacity, .rotate]
    )
    static let split = MarkupMetrics(
        layout: .split,
        row: .init(inset: 16, labelWidth: 56, valueWidth: 36, labelFont: EditorTheme.font(.body), valueFont: EditorTheme.font(.body, weight: .semibold).monospacedDigit()),
        swatchLabel: 44, swatchTrailing: 15, first: [.opacity, .rotate]
    )
    static let inspector = MarkupMetrics(
        layout: .inspector,
        row: .init(inset: 16, labelWidth: 78, valueWidth: 36, height: 42, labelFont: EditorTheme.font(.subhead), valueFont: EditorTheme.font(.subhead, weight: .semibold).monospacedDigit()),
        swatchLabel: 80, swatchTrailing: 15, chipHeight: 44, chipWidth: 44, alignWidth: 48, stepperWidth: 144,
        tileHeight: 62, first: [.opacity, .shadow, .rotate]
    )
}
