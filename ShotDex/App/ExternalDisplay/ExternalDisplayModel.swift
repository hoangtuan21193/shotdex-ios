import CoreGraphics
import Foundation
import SwiftUI

/// The external screen of FS-26, app-wide: whether a display is connected
/// as a projection target, and what it shows. Built once in
/// `AppDependencies`; the Viewer, Hidden and (rows 28e–28i) the Editor,
/// Compare, Slideshow and Video Studio report into it, and the external
/// scene (`ExternalDisplaySceneDelegate`) draws `content`.
///
/// Lives as long as the app, not the scene: the system disconnects the
/// external scene when ShotDex goes to the background (it mirrors the
/// Home Screen) and reconnects it on return, and the screen must come back
/// with what it showed (AC-13) — and still black if it was blanked (AC-11).
/// Nothing here is persisted (AC-21).
@MainActor
@Observable
final class ExternalDisplayModel {
    /// A display ShotDex projects onto.
    struct Display: Equatable, Sendable {
        /// The display's size in points (the scene's bounds).
        var bounds: CGSize
        /// Native pixels, for decode sizes (3840×2160 on a 4K panel).
        var pixelSize: CGSize
    }

    private(set) var projection = ExternalProjection()
    /// Connected projection displays by scene session. Only a
    /// non-interactive external-display scene adds one — never a Stage
    /// Manager Extend window (AC-12), see `ExternalDisplaySceneRouting`.
    private var displays: [String: Display] = [:]
    /// Sessions in the order they connected; the last is the newest.
    private var sessions: [String] = []

    /// The newest display projected onto, or `nil`.
    var display: Display? {
        sessions.last.flatMap { displays[$0] }
    }

    /// The display of one projection scene.
    func display(for session: String) -> Display? {
        displays[session]
    }

    var content: ExternalProjectionContent { projection.content }
    var isProjecting: Bool { !displays.isEmpty }

    /// Blank Display (menu item, key `B`): session state, kept across an
    /// unplug (AC-11).
    var isBlank: Bool {
        get { projection.isBlank }
        set { projection.isBlank = newValue }
    }

    // MARK: Connection

    /// A projection scene connected, or its size changed (rotation, a new
    /// mode); `session` is the scene session's persistent identifier.
    func displayConnected(_ display: Display, session: String) {
        displays[session] = display
        if !sessions.contains(session) { sessions.append(session) }
    }

    /// Unplugged, or the app left the foreground. Projection state stays:
    /// Blank and the last shown item survive a re-plug (AC-11).
    func displayDisconnected(session: String) {
        displays[session] = nil
        sessions.removeAll { $0 == session }
    }

    // MARK: What the device shows

    func show(_ item: ExternalProjectionItem) {
        projection.show(item)
    }

    func toggleBlank() {
        projection.toggleBlank()
    }

    /// Hidden or deleted photos: never left up on the external screen.
    func withdraw(_ assetIds: some Sequence<String>) {
        projection.withdraw(Set(assetIds))
    }

    /// Opens a private context (Hidden) until the returned lease is ended
    /// or released. The lease ends itself when it goes away, so a screen
    /// that holds one in `@State` cannot leave the external screen black
    /// after it is gone.
    func privateContextLease() -> ExternalPrivacyLease {
        ExternalPrivacyLease(model: self)
    }

    fileprivate func enterPrivateContext(_ token: UUID) {
        projection.enterPrivateContext(token)
    }

    fileprivate func leavePrivateContext(_ token: UUID) {
        projection.leavePrivateContext(token)
    }
}

/// One open private context (FS-26 §4 Hidden row). A screen keeps it in
/// `@State`, calls `begin()` on appear and `end()` on disappear — so a
/// Hidden grid left behind in another tab's stack does not keep the
/// external screen black. The viewer it opens is marked private through
/// `\.isExternalProjectionPrivate` and holds a lease of its own, so the
/// screen stays black while the viewer covers the grid. If the screen goes
/// away without `onDisappear`, the lease ends itself on release.
@MainActor
final class ExternalPrivacyLease {
    private weak var model: ExternalDisplayModel?
    private let token = UUID()
    private var isActive = false

    fileprivate init(model: ExternalDisplayModel) {
        self.model = model
    }

    /// Opens the context; calling it again is a no-op.
    func begin() {
        guard !isActive else { return }
        isActive = true
        model?.enterPrivateContext(token)
    }

    func end() {
        guard isActive else { return }
        isActive = false
        model?.leavePrivateContext(token)
    }

    deinit {
        // `deinit` is not isolated (`isolated deinit` needs iOS 18.4); the
        // model lives on the main actor, so the release lands one main-actor
        // turn later — the screen stays black a frame longer, never shorter.
        // A lease that never began has nothing to undo. Owners are SwiftUI
        // `@State`, released on the main thread, so `isActive` is not raced.
        guard isActive, let model else { return }
        let token = token
        Task { @MainActor in model.leavePrivateContext(token) }
    }
}

extension EnvironmentValues {
    /// The content below shows private photos (Hidden): a viewer opened
    /// here reports nothing to the external screen and holds it black
    /// (FS-26 §4, AC-15).
    @Entry var isExternalProjectionPrivate = false
}
