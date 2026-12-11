import ShotDexKit

/// The Transform list's groups, in order (FS-03.13b §3). A group that has
/// nothing to show yet is left out rather than drawn dim; today all four do.
enum EditorTransformSection: String, CaseIterable, Hashable, Sendable {
    case crop, straighten, upright, geometry

    var title: String {
        switch self {
        case .crop: "Crop"
        case .straighten: "Straighten"
        case .upright: "Upright"
        case .geometry: "Geometry"
        }
    }

    var isAvailable: Bool { true }

    static var shown: [EditorTransformSection] { allCases.filter(\.isAvailable) }

    /// The phone's Crop list: Straighten's tool and Auto sit in Crop's action
    /// row there (editor-look D4), so it has no section of its own.
    static var phoneShown: [EditorTransformSection] { shown.filter { $0 != .straighten } }
}

/// CROP's ratio row: four chips and More…, which holds every other ratio —
/// built from the ratio list, so a ratio added to it lands in More… without
/// anyone listing it twice.
enum EditorCropRatioRow {
    /// The iPhone / iPad / Duo ratio list (FS-03.01b §6): eight ratios. Not
    /// `CropAspect.allCases` — the kit also holds 2:3, 3:4 and 5:4, the other
    /// sides the Mac's ⇅ swap turns a frame into (FS-18.03 §1b); the touch
    /// editor has no swap, and listing them would put each ratio in twice.
    static let all: [CropAspect] = [
        .free, .original, .square, .fourThree, .threeTwo, .sixteenNine, .fourFive, .nineSixteen,
    ]

    static let chips: [CropAspect] = [.original, .free, .square, .fourFive]

    /// The phone's one scrolling row: the four everyday ratios first, then
    /// the rest in list order.
    static var ordered: [CropAspect] { chips + more }

    static var more: [CropAspect] {
        all.filter { !chips.contains($0) }
    }
}
