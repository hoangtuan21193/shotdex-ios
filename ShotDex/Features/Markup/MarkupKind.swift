import ShotDexKit

/// What "Add a layer" offers (FS-05.01 §6).
enum MarkupKind: Hashable {
    case text, image, sign, pen, marker, magnifier
    case shape(OverlayShapeStyle)

    var title: String {
        switch self {
        case .text: "Text"
        case .image: "Image"
        case .sign: "Sign"
        case .pen: "Pen"
        case .marker: "Marker"
        case .magnifier: "Magnifier"
        case .shape(let style): style.displayName
        }
    }

    var systemImage: String {
        switch self {
        case .text: "textformat"
        case .image: "photo"
        case .sign: "signature"
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .magnifier: "plus.magnifyingglass"
        case .shape(let style): style.systemImage
        }
    }

    /// Every layer kind, in the grid's order (FS-03.13c §1): Text · Image ·
    /// Sign · Pen / Marker · the shapes / Magnifier.
    static let gridOrder: [MarkupKind] =
        [.text, .image, .sign, .pen, .marker] + OverlayShapeStyle.allCases.map(MarkupKind.shape) + [.magnifier]
}
