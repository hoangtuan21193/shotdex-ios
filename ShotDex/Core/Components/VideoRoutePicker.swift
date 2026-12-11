import AVKit
import SwiftUI

#if canImport(UIKit)

/// The system route picker keeps AirPlay / external-screen behavior native
/// while allowing the rest of the transport to use a Photos-style layout.
struct VideoRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = .white
        picker.tintColor = .white
        picker.prioritizesVideoDevices = true
        picker.accessibilityLabel = "AirPlay"
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        picker.activeTintColor = .white
        picker.tintColor = .white
    }
}
#endif
