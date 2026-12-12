import Photos
import PhotosUI
import SwiftUI

/// Picks the photos and/or videos a new video or collage starts from
/// (Creations). Inside Video Studio, adding, replacing and choosing a
/// background go through the Media panel instead. `PHPickerViewController` with
/// `photoLibrary: .shared()` so each result carries an `assetIdentifier` — the
/// same identity the rest of the studio keys on.
struct VideoMediaPicker: UIViewControllerRepresentable {
    /// 0 = unlimited (a new video); the collage's slot count for a new collage.
    var selectionLimit = 0
    /// What may be picked. Photos and videos by default; the collage side of
    /// Creations narrows it to images. Kept as one picker rather than a
    /// second wrapper around `PHPickerViewController` — the identity
    /// handling (`assetIdentifier` from a `.shared()` library) is the part
    /// that is easy to get wrong, and it should exist once.
    var filter: PHPickerFilter = .any(of: [.images, .videos])
    /// Photos already ticked when the picker opens — a Combine tool sent
    /// back for a second photo keeps the first one it was given.
    var preselected: [String] = []
    /// Numbers the picks, so a tool that runs in pick order shows it.
    var isOrdered = false
    let onPick: ([VideoMediaPick]) -> Void

    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, dismiss: { dismiss() })
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.selectionLimit = selectionLimit
        configuration.filter = filter
        configuration.preselectedAssetIdentifiers = preselected
        if isOrdered { configuration.selection = .ordered }
        let picker = PHPickerViewController(configuration: configuration)
        // The ticks and Done take the app's accent; left alone, iOS 26 drew
        // them system blue inside an orange app.
        picker.view.tintColor = AppAccent.uiColor
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: ([VideoMediaPick]) -> Void
        let dismiss: () -> Void

        init(onPick: @escaping ([VideoMediaPick]) -> Void, dismiss: @escaping () -> Void) {
            self.onPick = onPick
            self.dismiss = dismiss
        }

        func picker(
            _ picker: PHPickerViewController,
            didFinishPicking results: [PHPickerResult]
        ) {
            let identifiers = results.compactMap(\.assetIdentifier)
            let picks: [VideoMediaPick] = identifiers.compactMap { id in
                guard let asset = PHAsset.fetchAssets(
                    withLocalIdentifiers: [id], options: nil
                ).firstObject else { return nil }
                return VideoMediaPick(
                    assetID: id,
                    kind: asset.mediaType == .video ? .video : .photo
                )
            }
            onPick(picks)
            dismiss()
        }
    }
}

extension View {
    /// How every `VideoMediaPicker` sheet sits. Only the bottom edge is
    /// given up (the picker's own toolbar handles the home indicator): with
    /// every edge ignored, the Duo cover's 84pt system rail sat over the
    /// third column and the ✕/✓. On iPad the page size, not the form
    /// sheet's ~540pt, so a bracket can be found among hundreds of photos.
    func mediaPickerPresentation() -> some View {
        Group {
            if #available(iOS 18.0, *) {
                ignoresSafeArea(edges: .bottom).presentationSizing(.page)
            } else {
                ignoresSafeArea(edges: .bottom)
            }
        }
    }
}
