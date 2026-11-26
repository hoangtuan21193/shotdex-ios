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
        /// The display reports extended dynamic range: HDR photos are drawn
        /// in HDR on it (FS-26 §4).
        var supportsHighDynamicRange = false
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
        pendingPage?.cancel()
        pendingPage = nil
        pendingItem = nil
        projection.show(item)
    }

    /// The Viewer paged to `item` (FS-26 §4; 28d review): one swipe goes out
    /// at once, but while the photographer flicks through photos fast only
    /// the one paging stops on reaches the client's screen
    /// (`ExternalPagingPace`). `now` is seconds on a monotonic clock.
    func showPage(_ item: ExternalProjectionItem,
                  now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let delay = pagingPace.delay(forChangeAt: now)
        guard delay > 0 else { return show(item) }
        pendingPage?.cancel()
        pendingItem = item
        pendingPage = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let item = self.pendingItem else { return }
            self.show(item)
        }
    }

    /// The zoom region of the photo on screen changed (Match iPad Zoom):
    /// out at once, unless that photo is still waiting for paging to
    /// settle — then it goes out with it, at its latest region.
    func showRegion(_ item: ExternalProjectionItem) {
        if pendingPage != nil {
            // Only for the page waiting: a late report from the page being
            // left must not replace the one paging stopped on.
            guard item.assetIds == pendingItem?.assetIds else { return }
            pendingItem = item
        } else {
            // Nor over another photo already out: a region only moves the
            // photo on screen.
            if let shown = projection.lastShown, shown.assetIds != item.assetIds { return }
            show(item)
        }
    }

    /// The page waiting for paging to settle, and its latest report.
    @ObservationIgnored private var pendingPage: Task<Void, Never>?
    @ObservationIgnored private var pendingItem: ExternalProjectionItem?
    @ObservationIgnored private var pagingPace: ExternalPagingPace

    init(pagingPace: ExternalPagingPace = ExternalPagingPace()) {
        self.pagingPace = pagingPace
    }

    /// Tests: returns once the page waiting for paging to settle went out
    /// (or was dropped).
    func waitForPendingPage() async {
        await pendingPage?.value
    }

    func toggleBlank() {
        projection.toggleBlank()
    }

    /// Hidden or deleted photos: never left up on the external screen.
    func withdraw(_ assetIds: some Sequence<String>) {
        // A page still waiting to go out may be the photo just hidden or
        // deleted: it never goes out.
        let ids = Set(assetIds)
        if let pendingItem, !ids.isDisjoint(with: pendingItem.assetIds) {
            pendingPage?.cancel()
            pendingPage = nil
            self.pendingItem = nil
        }
        projection.withdraw(ids)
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
