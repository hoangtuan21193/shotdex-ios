import SwiftUI
import UIKit

/// Which scene sessions ShotDex projects onto (FS-26 §3).
///
/// Only the non-interactive external-display role: that is the scene the
/// system hands an app in front when a display is attached by cable or
/// AirPlay Screen Mirroring and Stage Manager is off or mirroring. With
/// Stage Manager **Extend**, the external display is a second workspace;
/// ShotDex windows dragged there arrive as ordinary application scenes and
/// get the FS-21 layout, never the projection (AC-12).
enum ExternalDisplaySceneRouting {
    static func projects(onto role: UISceneSession.Role) -> Bool {
        role == .windowExternalDisplayNonInteractive
    }
}

/// UIKit's entry for the external scene. SwiftUI keeps its own lifecycle
/// for the app window: for every other role this returns a configuration
/// with no delegate class, which SwiftUI fills with its own.
@MainActor
final class ShotDexAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = sceneDelegateClass(for: connectingSceneSession.role)
        return configuration
    }

    /// The scene delegate for `role`, or `nil` to let SwiftUI supply its own.
    func sceneDelegateClass(for role: UISceneSession.Role) -> AnyClass? {
        ExternalDisplaySceneRouting.projects(onto: role) ? ExternalDisplaySceneDelegate.self : nil
    }
}

/// The external screen's scene (FS-26): one window, hosting
/// `ExternalScreenView`, reporting connection to the app's
/// `ExternalDisplayModel`.
///
/// UIKit creates scene delegates by class, so the dependencies cannot be
/// handed to an initializer; `ShotDexApp` sets `host` once at launch,
/// before any scene connects.
@MainActor
final class ExternalDisplaySceneDelegate: NSObject, UIWindowSceneDelegate {
    static var host: (model: ExternalDisplayModel, photoLibrary: PhotoLibraryService, database: AppDatabase, theme: ThemeStore)?

    var window: UIWindow?
    /// Auto-lock would drop the projection back to mirroring while a
    /// photographer talks a client through one photo: the screen stays
    /// awake while this scene is connected (one hold per scene).
    private var holdsScreenAwake = false

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene,
              let host = Self.host else { return }
        if !holdsScreenAwake {
            holdsScreenAwake = true
            ScreenAwakeCoordinator.shared.beginHold()
        }
        let window = UIWindow(windowScene: windowScene)
        window.backgroundColor = .black
        window.rootViewController = UIHostingController(
            rootView: ExternalThemed(store: host.theme) {
                ExternalScreenView(session: session.persistentIdentifier, database: host.database)
                    .environment(host.model)
                    .environment(host.photoLibrary)
            }
        )
        #if DEBUG
        // Mirror iPad spike (FS-26 §9): a window that is never shown, to see
        // on a device whether the system mirrors the iPad again or keeps the
        // display black. REAL_DEVICE_CHECKS §C.
        if ProcessInfo.processInfo.arguments.contains("-ShotDexExternalMirrorSpike") {
            self.window = window
            report(windowScene, to: host.model)
            return
        }
        #endif
        window.isHidden = false
        self.window = window
        report(windowScene, to: host.model)
    }

    func windowScene(_ windowScene: UIWindowScene,
                     didUpdate previousCoordinateSpace: UICoordinateSpace,
                     interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
                     traitCollection previousTraitCollection: UITraitCollection) {
        guard let host = Self.host else { return }
        report(windowScene, to: host.model)
    }

    /// Unplugged, AirPlay stopped, or the app went to the background: the
    /// screen goes back to the system. What it showed stays in the model.
    func sceneDidDisconnect(_ scene: UIScene) {
        // Tearing the hierarchy down first runs `onDisappear`, which cancels
        // a 4K decode still in flight.
        window?.rootViewController = nil
        window = nil
        if holdsScreenAwake {
            holdsScreenAwake = false
            ScreenAwakeCoordinator.shared.endHold()
        }
        Self.host?.model.displayDisconnected(session: scene.session.persistentIdentifier)
    }

    private func report(_ windowScene: UIWindowScene, to model: ExternalDisplayModel) {
        let screen = windowScene.screen
        model.displayConnected(.init(bounds: windowScene.coordinateSpace.bounds.size,
                                     pixelSize: screen.nativeBounds.size,
                                     supportsHighDynamicRange: screen.potentialEDRHeadroom > 1),
                               session: windowScene.session.persistentIdentifier)
    }
}

/// The external screen is its own scene, outside the app root: it takes the
/// app's theme from the host and runs in the tools appearance (a photo on
/// black, like the viewer), following a theme change while it is connected.
private struct ExternalThemed<Content: View>: View {
    let store: ThemeStore
    @ViewBuilder let content: Content

    var body: some View {
        content
            .environment(\.theme, store.current)
            .preferredColorScheme(store.current.tools.colorScheme)
    }
}
