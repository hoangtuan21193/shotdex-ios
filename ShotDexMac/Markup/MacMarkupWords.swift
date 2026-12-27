import AppKit
import ImageIO
import ShotDexKit
import SwiftUI
import UniformTypeIdentifiers

/// The board's serif "T" for a text layer.
struct MacMarkupTextGlyph: View {
    var body: some View { Text("T").font(.system(size: 15, weight: .regular, design: .serif)) }
}

/// A layer's mark: the serif T for text, the shape's or kind's symbol otherwise.
struct MacMarkupGlyph: View {
    let overlay: PhotoOverlay
    var body: some View {
        if overlay.kind == .text { MacMarkupTextGlyph() } else { Image(systemName: MacMarkupWords.symbol(overlay)) }
    }
}

/// The words, colours and fonts of a Markup layer on the Mac, for the Markup
/// page and the old editor's Markup tool.
enum MacMarkupWords {
    struct Swatch { let name: String; let color: OverlayColor }

    /// White, black, the board's orange and red.
    static let palette: [Swatch] = [
        Swatch(name: String(localized: "White", comment: "Mac editor markup colour"), color: .init(white: 1)),
        Swatch(name: String(localized: "Black", comment: "Mac editor markup colour"), color: .init(white: 0)),
        // The editor's accent orange and the system red (`MacTheme.Editor.accent`, `channelRed`).
        Swatch(name: String(localized: "Orange", comment: "Mac editor markup colour"), color: .init(red: 0xEB / 255, green: 0x95 / 255, blue: 0x26 / 255)),
        Swatch(name: String(localized: "Red", comment: "Mac editor markup colour"), color: .init(red: 1, green: 69 / 255, blue: 58 / 255)),
    ]

    static let systemFamily = String(localized: "System", comment: "Mac editor markup: the system font")

    /// The families offered: the system's, then the ones photographers reach for that ship with macOS.
    static let families: [String] = {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        let wanted = ["Helvetica Neue", "Avenir Next", "Futura", "Gill Sans", "Georgia", "Didot", "Baskerville",
                      "Optima", "Palatino", "Menlo", "American Typewriter", "Snell Roundhand"]
        // Not New York (the board's face): it is a hidden system face the renderer
        // cannot open by name, so the photo would quietly get another font.
        return [systemFamily] + wanted.filter(installed.contains)
    }()

    static let weights: [(name: String, value: Double)] = [
        (String(localized: "Light", comment: "Mac editor markup font weight"), -0.4),
        (String(localized: "Regular", comment: "Mac editor markup font weight"), 0),
        (String(localized: "Medium", comment: "Mac editor markup font weight"), 0.23),
        (String(localized: "Semibold", comment: "Mac editor markup font weight"), 0.3),
        (String(localized: "Bold", comment: "Mac editor markup font weight"), 0.4),
    ]

    /// The weights `family` really has (System: Regular and Bold — the renderer draws it by flag).
    static func weights(in family: String) -> [(name: String, value: Double)] {
        if family.isEmpty { return weights.filter { $0.value == 0 || $0.value == 0.4 } }
        let found = weights.filter { entry in
            let name = postScriptName(family: family, weight: entry.value)
            guard let font = NSFont(name: name, size: 12) else { return false }
            let traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any]
            let actual = traits?[.weight] as? Double ?? 0
            return abs(actual - entry.value) < 0.06
        }
        return found.isEmpty ? weights.filter { $0.value == 0 } : found
    }

    /// One size range a kind, shared by the corner handles, the field and the slider.
    static func sizeRange(_ kind: PhotoOverlayKind) -> ClosedRange<Double> {
        kind == .text ? 0.005...1 : 0.03...1.5
    }

    /// Picks the face of the layer's family at `weight`. The system font has no
    /// face the renderer can open by name, so there the weight rides on Bold.
    static func setWeight(_ weight: Double, of layer: inout PhotoOverlay) {
        if layer.fontFamilyName.isEmpty {
            layer.fontPostScriptName = ""
            layer.isBold = weight >= 0.4
        } else {
            layer.fontPostScriptName = postScriptName(family: layer.fontFamilyName, weight: weight)
            layer.isBold = false
        }
    }

    /// Width over height of an image layer's picture, read once from its file's header.
    @MainActor private static var aspects: [UUID: CGFloat] = [:]
    @MainActor static func imageAspect(_ id: UUID?) -> CGFloat {
        guard let id else { return 2 }
        if let known = aspects[id] { return known }
        let url = MacMarkupImages.store.url(for: id)
        var aspect: CGFloat = 2
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? CGFloat, let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
           height > 0 {
            aspect = width / height
        }
        aspects[id] = aspect
        return aspect
    }

    /// The weight the layer's face is, read back from its PostScript name (Regular when unknown).
    static func weight(of overlay: PhotoOverlay) -> Double {
        guard !overlay.fontPostScriptName.isEmpty, let font = NSFont(name: overlay.fontPostScriptName, size: 12) else {
            return overlay.isBold ? 0.4 : 0
        }
        let traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any]
        let value = traits?[.weight] as? Double ?? 0
        return weights.min { abs($0.value - value) < abs($1.value - value) }?.value ?? 0
    }

    /// The face of `family` nearest `weight` (empty family: the system font, by weight alone).
    static func postScriptName(family: String, weight: Double) -> String {
        if family.isEmpty {
            return NSFont.systemFont(ofSize: 12, weight: NSFont.Weight(CGFloat(weight))).fontName
        }
        let descriptor = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: weight]])
        // A face that will not resolve falls back to the family's plain one, never to "" (the system font).
        return NSFont(descriptor: descriptor, size: 12)?.fontName
            ?? NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12)?.fontName ?? ""
    }

    static func kindName(_ overlay: PhotoOverlay) -> String {
        overlay.kind == .shape ? overlay.shapeStyle.displayName : overlay.kind.displayName
    }

    static func symbol(_ overlay: PhotoOverlay) -> String {
        overlay.kind == .shape ? overlay.shapeStyle.systemImage : overlay.kind.systemImage
    }

    /// "X-T5 · Georgia 96 px", "Orange · 3 px". `text` is what a text layer
    /// reads on this photo, its tokens filled in.
    static func detail(_ overlay: PhotoOverlay, text: String? = nil, shortEdgePixels: Double) -> String {
        switch overlay.kind {
        case .text:
            let family = overlay.fontFamilyName.isEmpty ? systemFamily : overlay.fontFamilyName
            let words = (text ?? overlay.text).split(separator: "\n").first.map(String.init) ?? ""
            return (words.isEmpty ? "" : "\(words) · ") + "\(family) \(Int((overlay.size * shortEdgePixels).rounded())) px"
        case .shape:
            return "\(colorName(overlay.fill)) · \(Int((overlay.strokeWidth * shortEdgePixels).rounded())) px"
        case .magnifier:
            return String(localized: "\((overlay.magnification * 100).rounded().formatted())% zoom", comment: "Mac editor markup: magnifier detail")
        case .image:
            return String(localized: "Picture", comment: "Mac editor markup: an image layer")
        case .drawing:
            return String(localized: "Drawing", comment: "Mac editor markup: a drawing layer")
        }
    }

    static func colorName(_ color: OverlayColor) -> String {
        palette.first { $0.color == color }?.name ?? String(localized: "Custom", comment: "Mac editor markup: a picked colour")
    }

    /// "−8°", "0°".
    static func degrees(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded < 0 ? "\u{2212}\(-rounded)°" : "\(rounded)°"
    }
}

/// The pictures of image layers: kept in the overlay store, which the
/// renderer reads them from.
enum MacMarkupImages {
    static let store = OverlayImageStore()

    /// Puts the picture file in the store; nil when it does not read.
    /// At most 2048 px: the renderer keeps these pictures whole in its cache.
    static func add(from url: URL) async -> UUID? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 2048,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary) else { return nil }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
            return try? store.store(pngData: data as Data)
        }.value
    }
}
