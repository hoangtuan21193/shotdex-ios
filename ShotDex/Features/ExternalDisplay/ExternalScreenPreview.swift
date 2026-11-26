#if DEBUG
import Photos
import SwiftUI

/// `-ShotDexExternalScreenPreview [photo|blank|zoomed|info]`: the app window
/// hosts the external screen instead of the app, so a simulator without an
/// attached display (`simctl` cannot attach one, FS-26 §9) can still be
/// screenshotted with what the external scene draws. The screen is drawn
/// 16:9 (as a TV) in the middle of the window. `photo` (default) projects
/// the newest image in the library, as if the Viewer had shown it; `blank`
/// then turns Blank Display on; `zoomed` shows it at the board's 2.2× region
/// (`IP_ExternalScreen` content `zoomed`); `info` turns Show Info on.
///
/// `-ShotDexFakeExternalDisplay [pip]`: the app runs as usual with a 4K
/// display reported connected, so the Viewer's External Display button,
/// status pill and menu appear (board `IP_ExternalDisplay`); `pip` also
/// draws the external screen small in the window's bottom-trailing corner,
/// to see Match iPad Zoom follow the Viewer in one screenshot.
///
/// `-ShotDexFakeExternalUnplugAfter <seconds>`: the fake display is unplugged
/// that long after launch (FS-26 §6, AC-10: the editor keeps its unsaved
/// edits and Undo), so a ui-drive route can pull the cable mid-edit.
enum ExternalScreenPreview {
    static let argument = "-ShotDexExternalScreenPreview"
    static let fakeDisplayArgument = "-ShotDexFakeExternalDisplay"
    static let fakeSession = "debug-fake-display"
    static let unplugArgument = "-ShotDexFakeExternalUnplugAfter"

    enum Mode: String { case photo, blank, zoomed, info }

    static var mode: Mode? {
        value(after: argument).map { Mode(rawValue: $0) ?? .photo }
    }

    static var fakesDisplay: Bool { value(after: fakeDisplayArgument) != nil }
    static var showsPictureInPicture: Bool { value(after: fakeDisplayArgument) == "pip" }

    /// The board's 2.2× around the mountain top (transform-origin 47.5 % 34 %).
    static let boardZoomRegion: CGRect = {
        let scale: CGFloat = 2.2
        return CGRect(x: 0.475 * (1 - 1 / scale), y: 0.34 * (1 - 1 / scale), width: 1 / scale, height: 1 / scale)
    }()

    /// Reports a display as a cable would: 4K on iPad (AC-1's 3840×2160),
    /// 1920×1080 on iPhone and the Duo (AC-16, boards `PH_ExternalDisplay`
    /// and `DI_ExternalDisplay`).
    @MainActor
    static func connectFakeDisplayIfAsked(_ model: ExternalDisplayModel) {
        guard fakesDisplay || mode != nil else { return }
        let pixels = ExternalDisplayHandset.current == .iPad
            ? CGSize(width: 3840, height: 2160) : CGSize(width: 1920, height: 1080)
        model.displayConnected(.init(bounds: CGSize(width: 1920, height: 1080), pixelSize: pixels),
                               session: fakeSession)
        if let seconds = value(after: unplugArgument).flatMap(Double.init) {
            Task { [weak model] in
                try? await Task.sleep(for: .seconds(seconds))
                model?.displayDisconnected(session: fakeSession)
            }
        }
    }

    private static func value(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        return arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
    }
}

struct ExternalScreenPreviewHost: View {
    let mode: ExternalScreenPreview.Mode
    @Environment(ExternalDisplayModel.self) private var model
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ExternalScreenView(session: ExternalScreenPreview.fakeSession, database: dependencies.database)
                .frame(width: width, height: width * 9 / 16)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .background(Color(white: 0.2).ignoresSafeArea())
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            UserDefaults.standard.set(mode == .info, forKey: SettingsKeys.externalDisplayShowsInfo)
            UserDefaults.standard.set(true, forKey: SettingsKeys.externalDisplayMatchesZoom)
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.fetchLimit = 1
            if let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject {
                model.show(.photo(assetId: asset.localIdentifier,
                                  region: mode == .zoomed ? ExternalScreenPreview.boardZoomRegion : nil))
            }
            model.isBlank = mode == .blank
        }
    }
}

/// `-ShotDexFakeExternalDisplay pip`: the external screen, 320×180 (iPad)
/// or 160×90 (iPhone, Duo), over the app's bottom-trailing corner — while
/// the fake display is plugged in. `-ShotDexFakeExternalUnplugAfter` takes
/// it away, as pulling the cable takes the real screen away. 320 on the
/// iPad keeps it right of the presenter's keyboard line (ends ≈ x 930 on the
/// 13", the PiP starts at 1032) and under its side column, so a screenshot
/// shows both whole.
struct ExternalScreenPictureInPicture: View {
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        if dependencies.externalDisplay.display(for: ExternalScreenPreview.fakeSession) != nil {
            let width: CGFloat = ExternalDisplayHandset.current == .iPad ? 320 : 160
            ExternalScreenView(session: ExternalScreenPreview.fakeSession, database: dependencies.database)
                .frame(width: width, height: width * 9 / 16)
                .border(Color.gray, width: 1)
                .padding(24)
                .allowsHitTesting(false)
        }
    }
}
#endif
