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

    func makeUIViewController(context: Context) -> UIViewController {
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
        // Only the iPad needs the picker's own size kept out of the sheet.
        // Anywhere else the sheet is the whole screen already, and on the
        // Duo cover the bare picker is what hands its ✕ and ✓ to the
        // system's vertical bar — contained, they land on the third column.
        // iOS 17 has no `presentationSizing`: there the container would
        // only drop the picker's request and leave the default form sheet.
        guard #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad else { return picker }
        return MediaPickerContainer(picker: picker)
    }

    func updateUIViewController(_: UIViewController, context: Context) {}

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
    /// third column and the ✕/✓. On iPad (iOS 18+) the sheet asks for the
    /// whole window and `MediaPickerContainer` keeps the picker's own
    /// ~713×632pt out of it, so a bracket can be found among hundreds of
    /// photos; iPhone and the Duo keep `.page`; iOS 17 the default sheet.
    func mediaPickerPresentation() -> some View {
        Group {
            if #available(iOS 18.0, *) {
                if UIDevice.current.userInterfaceIdiom == .pad {
                    ignoresSafeArea(edges: .bottom).presentationSizing(MediaPickerSizing())
                } else {
                    ignoresSafeArea(edges: .bottom).presentationSizing(.page)
                }
            } else {
                ignoresSafeArea(edges: .bottom)
            }
        }
    }
}

/// Holds the picker so its own preferred size stops at this controller.
/// `PHPickerViewController` asks for about 713×632pt; a sheet obeys the
/// child's preferred size over `presentationSizing`, which left a 13" iPad
/// with five columns of library in the middle of the screen.
final class MediaPickerContainer: UIViewController {
    private let picker: PHPickerViewController

    init(picker: PHPickerViewController) {
        self.picker = picker
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(picker)
        picker.view.frame = view.bounds
        picker.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(picker.view)
        picker.didMove(toParent: self)
    }

    override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {}
}

/// Asks for as much of the window as the system will give a sheet. `.page`
/// came out 713×632pt on a 13" iPad in landscape — five columns of a
/// library, half the screen — because the picker's own preferred size
/// wins; an unbounded proposal lets UIKit clamp to its sheet margins
/// instead.
@available(iOS 18.0, *)
private struct MediaPickerSizing: PresentationSizing {
    func proposedSize(
        for root: PresentationSizingRoot, context: PresentationSizingContext
    ) -> ProposedViewSize {
        ProposedViewSize(width: .infinity, height: .infinity)
    }
}
