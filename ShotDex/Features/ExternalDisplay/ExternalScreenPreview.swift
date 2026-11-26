#if DEBUG
import Photos
import SwiftUI

/// `-ShotDexExternalScreenPreview [photo|blank]`: the app window hosts the
/// external screen instead of the app, so a simulator without an attached
/// display (`simctl` cannot attach one, FS-26 §9) can still be
/// screenshotted with what the external scene draws. `photo` (default)
/// projects the newest image in the library, as if the Viewer had shown
/// it; `blank` then turns Blank Display on.
enum ExternalScreenPreview {
    static let argument = "-ShotDexExternalScreenPreview"

    enum Mode: String { case photo, blank }

    static var mode: Mode? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument) else { return nil }
        let value = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
        return Mode(rawValue: value) ?? .photo
    }
}

struct ExternalScreenPreviewHost: View {
    let mode: ExternalScreenPreview.Mode
    @Environment(ExternalDisplayModel.self) private var model

    var body: some View {
        ExternalScreenView(session: "preview")
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .task {
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                options.fetchLimit = 1
                if let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject {
                    model.show(.photo(assetId: asset.localIdentifier, region: nil))
                }
                model.isBlank = mode == .blank
            }
    }
}
#endif
