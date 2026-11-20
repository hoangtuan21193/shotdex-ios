import Foundation

/// The three shelves of the phone's Presets panel — and of the Video
/// Studio's Look panel on every device, the Mac included.
enum EditorPresetSource: String, CaseIterable, Identifiable {
    case presets
    case myLooks
    case luts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .presets: "Presets"
        case .myLooks: "My Looks"
        case .luts: "LUTs"
        }
    }

    var systemImage: String {
        switch self {
        case .presets: "camera.filters"
        case .myLooks: "person.crop.square"
        case .luts: "cube"
        }
    }
}
