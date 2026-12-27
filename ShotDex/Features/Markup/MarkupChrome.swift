import ShotDexKit
import SwiftUI

/// What the Markup screen shows around the photo: the open panel, the zoom
/// and the colour being picked. None of it is saved.
@MainActor
@Observable
final class MarkupChrome: EditorColorPicking {
    enum Panel: Hashable { case add, layers, settings }
    enum Section: Hashable { case layers, settings, add }

    /// The panel asked for. Nil closes it on the Duo's rail; the other
    /// layouts always have one.
    var panel: Panel? = .settings
    /// The iPad inspector's folded sections.
    var collapsed: Set<Section> = []
    /// The pen's Size (and Opacity) sliders, under the button that names them.
    var showsPenSize = false

    var colorPalette: EditorColorPaletteRequest?
    var markupColorSampler: ((OverlayColor) -> Void)?
    /// A finger is on a slider: the panel does not scroll.
    var activePlainSliderID: String?
    /// The last six colours made in the palette, while Markup is open.
    private(set) var recentColors: [OverlayColor] = []

    var zoomScale: CGFloat = 1
    var zoomOffset = CGSize.zero

    /// The pen. It outlives the layer being drawn, so the next one starts
    /// with the same ink.
    let pen: EditorDrawSession = {
        let pen = EditorDrawSession()
        pen.width = MarkupChrome.penWidth
        pen.color = MarkupPalette.yellow
        return pen
    }()

    static let penWidth: CGFloat = 6

    /// The panel on screen: with no layers there is only Add a layer.
    static func shown(_ panel: Panel?, hasLayers: Bool) -> Panel? {
        guard let panel else { return nil }
        return hasLayers ? panel : .add
    }

    func rememberRecentColor(_ color: OverlayColor) {
        recentColors.removeAll { MarkupPalette.isClose($0, color) }
        recentColors = Array(([color] + recentColors).prefix(6))
    }

    func closePalette() {
        colorPalette = nil
        markupColorSampler = nil
    }

    func resetZoom() {
        zoomScale = 1
        zoomOffset = .zero
    }

    func resetPen() {
        pen.width = Self.penWidth
        pen.opacity = 1
        pen.color = MarkupPalette.yellow
    }
}

/// The colours in a row, and what a colour is called.
enum MarkupPalette {
    static let yellow = OverlayColor(red: 1, green: 0.84, blue: 0.04)
    static let orange = OverlayColor(red: 0.92, green: 0.58, blue: 0.15)
    /// Text, shapes and rims.
    static let layer = EditorOverlayColorControl.swatches
    /// The pen starts yellow: white strokes are lost on a sky.
    static let pen = [yellow] + EditorOverlayColorControl.swatches.dropFirst()

    static func isClose(_ a: OverlayColor, _ b: OverlayColor) -> Bool {
        abs(a.red - b.red) < 0.02 && abs(a.green - b.green) < 0.02 && abs(a.blue - b.blue) < 0.02
    }

    static func name(_ color: OverlayColor) -> String {
        if isClose(color, .white) { return String(localized: "White", comment: "Name of a color") }
        if isClose(color, .black) { return String(localized: "Black", comment: "Name of a color") }
        if isClose(color, yellow) { return String(localized: "Yellow", comment: "Name of a color") }
        if isClose(color, layer[4]) { return String(localized: "Cream", comment: "Name of a color") }
        if isClose(color, layer[5]) { return String(localized: "Red", comment: "Name of a color") }
        if abs(color.red - color.green) < 0.02, abs(color.green - color.blue) < 0.02 {
            return String(localized: "Grey \(Int((color.red * 100).rounded())) percent", comment: "Name of a color, how light the grey is")
        }
        if isClose(color, orange) { return String(localized: "Orange", comment: "Name of a color") }
        return String(localized: "Custom color", comment: "Name of a color that has none")
    }

    static func color(_ color: OverlayColor) -> Color {
        Color(red: color.red, green: color.green, blue: color.blue)
    }
}

extension MarkupModel: OverlayLayerEditing {
    var overlayLayers: [PhotoOverlay] { recipe.overlays }
    /// Its frame hidden by a tap beside it, a layer is picked again by touching it.
    var pickedLayerID: UUID? { isSelectionBoxHidden ? nil : selectedLayerID }
    func pickLayer(_ id: UUID) { select(id) }
    func beginLayerGesture(_ gesture: OverlayLayerGesture) { beginGesture(Gesture(gesture)) }
    func endLayerGesture(_ gesture: OverlayLayerGesture) { endGesture(Gesture(gesture)) }
    func changePickedLayer(_ edit: (inout PhotoOverlay) -> Void) { updateSelectedLayer(edit) }
    func resolvedText(for overlay: PhotoOverlay) -> String { resolved(overlay.text) }
}

private extension MarkupModel.Gesture {
    init(_ gesture: OverlayLayerGesture) {
        self = switch gesture {
        case .move: .move
        case .resize: .resize
        case .rotate: .rotate
        }
    }
}
