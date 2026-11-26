import AVFoundation
import CoreGraphics
import Foundation
import SwiftUI
import UIKit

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
        set {
            projection.isBlank = newValue
            if newValue { dropEditFramesBehindBlack() }
        }
    }

    /// Black is black: no display-sized edit frame is kept behind it (the
    /// open editor renders one again when Blank goes off).
    private func dropEditFramesBehindBlack() {
        editFrame = nil
        heldEdit = nil
    }

    // MARK: Connection

    /// A projection scene connected, or its size changed (rotation, a new
    /// mode); `session` is the scene session's persistent identifier.
    func displayConnected(_ display: Display, session: String) {
        displays[session] = display
        // Plugged back in: the unplug toast has nothing more to say.
        disconnectCheck?.cancel()
        if isDisconnectToastShown {
            toastTask?.cancel()
            isDisconnectToastShown = false
        }
        if !sessions.contains(session) { sessions.append(session) }
    }

    /// Unplugged, or the app left the foreground. Projection state stays:
    /// Blank and the last shown item survive a re-plug (AC-11).
    func displayDisconnected(session: String) {
        // A session this model never had is not an unplug.
        guard displays[session] != nil else { return }
        displays[session] = nil
        sessions.removeAll { $0 == session }
        // Nothing to draw the clip on: its player is not held for a screen
        // that is gone (the Viewer hands it over again on re-plug, and the
        // still of the video stands in until then).
        if displays.isEmpty {
            noticeDisconnectIfUnplugged()
            video = nil
            // A closed studio's held player and model are not kept for a
            // screen that is gone; an open studio reports again on re-plug.
            // The edit frame is display-sized: not held for a screen that is
            // gone. The editor renders it again on re-plug (it watches
            // `isProjecting`); the photo itself stands in until then.
            editFrame = nil
            heldEdit = nil
        }
    }

    /// Bumped once each time the last display goes while ShotDex stays in
    /// front — the cable pulled, AirPlay stopped (FS-26 §6): the device shows
    /// `External Display Disconnected` and a running slideshow pauses. Going
    /// to the background also disconnects the scene; that is not an unplug,
    /// so the notice waits `disconnectConfirmation` and only goes out if the
    /// app is still active and no display came back.
    private(set) var disconnectNotice = 0

    @ObservationIgnored private var disconnectCheck: Task<Void, Never>?
    @ObservationIgnored private let disconnectConfirmation: Duration
    @ObservationIgnored private let toastDuration: Duration
    @ObservationIgnored private let appIsActive: @MainActor () -> Bool

    private func noticeDisconnectIfUnplugged() {
        disconnectCheck?.cancel()
        let delay = disconnectConfirmation
        disconnectCheck = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.displays.isEmpty, self.appIsActive() else { return }
            self.disconnectNotice += 1
            self.showDisconnectToast()
            // Really unplugged (not the app going to the background, which
            // disconnects the scene too and must come back with the same
            // frame, AC-13): a closed studio's player and model go.
            self.dropClosedStudio()
        }
    }

    // MARK: Disconnected toast (FS-26 §6)

    /// `External Display Disconnected` is up (4 s, read by VoiceOver once).
    private(set) var isDisconnectToastShown = false
    /// Surfaces that can draw the toast, oldest first: only the one on top
    /// (the newest) draws it — a cover keeps the hosts under it alive.
    private(set) var toastHosts: [UUID] = []
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    nonisolated static let disconnectToastDuration: Duration = .seconds(4)

    static var disconnectedText: String {
        String(localized: "External Display Disconnected",
               comment: "Toast when the external screen is unplugged or AirPlay stops; the device keeps its screen")
    }

    func appearToastHost(_ id: UUID) { toastHosts.removeAll { $0 == id }; toastHosts.append(id) }
    func disappearToastHost(_ id: UUID) { toastHosts.removeAll { $0 == id } }
    func isTopToastHost(_ id: UUID) -> Bool { toastHosts.last == id }

    /// Tests: returns once the toast's time is up.
    func waitForToast() async {
        await toastTask?.value
    }

    private func showDisconnectToast() {
        isDisconnectToastShown = true
        UIAccessibility.post(notification: .announcement, argument: Self.disconnectedText)
        toastTask?.cancel()
        let duration = toastDuration
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.isDisconnectToastShown = false
        }
    }

    /// Tests: returns once the pending unplug check has run.
    func waitForDisconnectCheck() async {
        await disconnectCheck?.value
    }

    // MARK: Slideshow (FS-26 §5, row 28h)

    /// The slideshow's next photo while its current one is on the external
    /// screen: the screen decodes it ahead so Next and the timer change the
    /// picture at once (`ExternalSlideshowPrefetch`, two images at most).
    /// Kept with the slide it belongs to: a slide change can wait for
    /// paging to settle, and the photo up meanwhile has a next of its own.
    private(set) var slideshowAhead: (slide: String, next: String)?

    var slideshowNext: String? { slideshowAhead?.next }

    /// The slideshow on the device moved to `assetId`; `next` is the photo
    /// after it. Paced like the Viewer's paging (`showPage`): one press goes
    /// out at once, but pressing Next fast sends only the photo it stops on —
    /// the client never sees the photos skipped, and no two crossfades
    /// overlap on the external screen (three display-sized images, AC-17).
    func showSlideshow(_ assetId: String, next: String?,
                       now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard !projection.isInPrivateContext else { return }
        showPage(.slideshow(assetId: assetId), now: now)
        if let next, next != assetId {
            slideshowAhead = (assetId, next)
        } else {
            slideshowAhead = nil
        }
    }

    /// The slideshow ended: nothing is decoded ahead any more. What it showed
    /// last stays up (Q2) until the Viewer reports its photo.
    func endSlideshow() {
        slideshowAhead = nil
    }

    /// The photo to decode ahead for `assetId` on screen, if it is the
    /// slideshow's current photo.
    func slideshowNext(after assetId: String) -> String? {
        guard case .item(.slideshow(let id)) = content, id == assetId,
              let ahead = slideshowAhead, ahead.slide == assetId else { return nil }
        return ahead.next
    }

    // MARK: Editor frame (FS-26 §4 Editor row, row 28g)

    /// The edit in progress, rendered for the external screen by the open
    /// editor (`ExternalEditProjector`): the edit without tool overlays, the
    /// original while Before/After is held, the committed crop while Crop is
    /// open. One display-sized image at most (FS-26 §7); kept after the
    /// editor closes, so the screen stays on the edit (Q2) until something
    /// else is shown.
    struct EditFrame {
        let assetId: String
        let image: UIImage
        let kind: ExternalEditFrameKind
        /// The full frame (released finger), not a draft.
        let isFinal: Bool
    }

    private(set) var editFrame: EditFrame?

    /// A saved edit kept up after the screen went back to that same photo
    /// (the Viewer under the editor reports it again), until the photo is
    /// decoded again with the edit in it — never an edit thrown away
    /// (`discardEdit`), never a draft or the original held.
    private(set) var heldEdit: EditFrame?

    /// The editor closed without saving: the edit leaves the screen at once
    /// and the photo as it is goes back up (an edit thrown away is not left
    /// up for the room).
    func discardEdit(assetId: String) {
        // Whatever reported first — the Viewer under the editor may have put
        // the photo back already — the thrown-away edit is not held up.
        if heldEdit?.assetId == assetId { heldEdit = nil }
        guard projection.lastShown == .edit(assetId: assetId) else { return }
        editFrame = nil
        heldEdit = nil
        show(.photo(assetId: assetId, region: nil))
    }

    /// The photo is drawn again from its own pixels: the held edit can go.
    func releaseHeldEdit(assetId: String) {
        if heldEdit?.assetId == assetId { heldEdit = nil }
    }

    /// The saved edit to draw over `assetId` while it decodes again.
    func heldEdit(for assetId: String) -> EditFrame? {
        guard case .item(.photo(let id, _)) = content, id == assetId, heldEdit?.assetId == assetId else { return nil }
        return heldEdit
    }

    /// The editor of `assetId` has a frame for the external screen. Taken
    /// only while a display shows ShotDex, no private album is open, and
    /// the edit of that photo is what the screen shows.
    func showEditFrame(_ image: UIImage, assetId: String, kind: ExternalEditFrameKind, isFinal: Bool) {
        guard isProjecting, !projection.isInPrivateContext,
              projection.lastShown == .edit(assetId: assetId) else { return }
        editFrame = EditFrame(assetId: assetId, image: image, kind: kind, isFinal: isFinal)
    }

    /// The frame the external screen draws for `assetId`, when its edit is
    /// on screen (not black, not blank).
    func editFrame(for assetId: String) -> EditFrame? {
        guard case .item(.edit(let id)) = content, id == assetId, editFrame?.assetId == assetId else { return nil }
        return editFrame
    }

    // MARK: Viewer video (FS-26 §4 Viewer video row, row 28f)

    /// The Viewer's player of a video, handed over so the external scene
    /// plays it on a layer of its own — the same `AVPlayer`, decoded once.
    /// Kept after the Viewer lets go of it (the page closes and pauses it),
    /// so the external screen stays on the clip's last frame (Q2) until
    /// something else is shown.
    struct Video {
        let assetId: String
        let player: AVPlayer
    }

    private(set) var video: Video?

    /// The Viewer's page of `assetId` has `player` ready. Taken only while a
    /// display shows ShotDex and no private album is open (a Hidden clip is
    /// never handed over, AC-15); drawn only while that clip is what the
    /// screen shows (`player(for:)`).
    func attachVideo(_ player: AVPlayer, assetId: String) {
        guard isProjecting, !projection.isInPrivateContext else { return }
        if video?.assetId == assetId, video?.player === player { return }
        video = Video(assetId: assetId, player: player)
    }

    /// The player the external screen draws for `assetId`, if the Viewer
    /// handed one over and that clip is on screen (not black, not blank).
    func player(for assetId: String) -> AVPlayer? {
        guard case .item(.video(let id)) = content, id == assetId, video?.assetId == assetId else { return nil }
        return video?.player
    }

    /// The clip plays on the external screen now: the device shows its
    /// still frame and keeps the controls (FS-26 §4). Blank → the device
    /// plays it itself again, nobody else is watching.
    func playsVideoExternally(_ assetId: String) -> Bool {
        isProjecting && player(for: assetId) != nil
    }

    /// Anything shown that is not this clip lets its player go.
    private func releaseVideo(unlessShowing item: ExternalProjectionItem) {
        guard let video else { return }
        if case .video(let id) = item, id == video.assetId { return }
        self.video = nil
    }

    // MARK: Video Studio (FS-26 §4 Video Studio row, row 28i)

    /// The open (or last) Video Studio project: the external scene adds a
    /// layer of its own on the studio's `AVPlayer` — one decode — and draws
    /// the project's text, stickers and captions over it from the studio's
    /// model. Kept after the studio closes while a display shows it, so the
    /// screen stays on the project's last frame (Q2) until something else is
    /// shown; the studio's model is held with it (its overlays and playhead).
    struct Studio {
        let projectId: String
        let source: any ExternalStudioSource
        /// The studio's player, taken as it closed (the studio lets go of
        /// its own): the paused player keeps the last frame up.
        var heldPlayer: AVPlayer?
        /// The studio is on the device; `false` once it closed.
        var isOpen = true
        /// Decoded sticker images, by `imageID` (loaded by the studio screen).
        var images: [UUID: CGImage] = [:]
    }

    private(set) var studio: Studio?

    /// The studio opened `projectId`, or something it projects changed (a
    /// display came, Blank went off). Reports the project while a display
    /// shows ShotDex (`ExternalStudioProjection.reportsProject`).
    func openStudio(_ source: any ExternalStudioSource, projectId: String) {
        // A studio already closed never comes back as open: the reporter of
        // a screen that is going away may still fire.
        guard !source.isClosed else { return }
        if studio?.projectId != projectId || studio?.source !== source {
            studio = Studio(projectId: projectId, source: source)
        } else {
            studio?.isOpen = true
            studio?.heldPlayer = nil
        }
        guard ExternalStudioProjection.reportsProject(isProjecting: isProjecting,
                                                      isInPrivateContext: projection.isInPrivateContext),
              projection.lastShown != .videoStudio(projectId: projectId) else { return }
        show(.videoStudio(projectId: projectId))
    }

    /// The studio's sticker images changed (one added, the project loaded).
    func updateStudioImages(_ images: [UUID: CGImage], projectId: String) {
        guard studio?.projectId == projectId else { return }
        studio?.images = images
    }

    /// The studio is closing — call before it lets go of its player. While
    /// the project is on a display, its paused player and model stay for the
    /// last frame; otherwise nothing is held. Only the studio that opened the
    /// session closes it: a late close from a screen already replaced by a
    /// new one of the same project changes nothing.
    func closeStudio(_ source: any ExternalStudioSource, projectId: String) {
        guard var closing = studio, closing.projectId == projectId, closing.source === source else { return }
        guard isProjecting, !projection.isInPrivateContext,
              projection.lastShown == .videoStudio(projectId: projectId) else {
            // Nothing held to draw it: not promised for a re-plug or after
            // Hidden either.
            projection.forget(.videoStudio(projectId: projectId))
            studio = nil
            return
        }
        closing.heldPlayer = closing.source.player
        closing.isOpen = false
        studio = closing
    }

    /// The studio session the external screen draws for `projectId`, when
    /// its frame is on screen (not black, not blank).
    func studio(for projectId: String) -> Studio? {
        guard case .item(.videoStudio(let id)) = content, id == projectId,
              studio?.projectId == projectId else { return nil }
        return studio
    }

    /// The player drawn for the project on screen: the open studio's own
    /// (it rebuilds items on it), or the one held after it closed.
    func studioPlayer(for projectId: String) -> AVPlayer? {
        guard let studio = studio(for: projectId) else { return nil }
        return studio.isOpen ? studio.source.player : studio.heldPlayer
    }

    /// A closed studio's player cannot be drawn again once its display or
    /// the screen's privacy let go of it (the studio deleted its session
    /// files as it closed): the session goes, and with it the project as the
    /// "last shown" — black, rather than a frame promised back that never
    /// comes (FS-26 §4 Video Studio row).
    private func dropClosedStudio() {
        guard let studio, !studio.isOpen else { return }
        projection.forget(.videoStudio(projectId: studio.projectId))
        self.studio = nil
    }

    /// A closed studio is released by anything else shown; an open one is
    /// the screen's owner's (it reports again).
    private func releaseStudio(unlessShowing item: ExternalProjectionItem) {
        guard let studio, !studio.isOpen else { return }
        if case .videoStudio(let id) = item, id == studio.projectId { return }
        self.studio = nil
    }

    // MARK: What the device shows

    func show(_ item: ExternalProjectionItem) {
        pendingPage?.cancel()
        pendingPage = nil
        pendingItem = nil
        // A private context drops the item (`ExternalProjection.show`), and
        // with it nothing changes on screen: the held clip stays held.
        guard !projection.isInPrivateContext else { return }
        releaseVideo(unlessShowing: item)
        releaseStudio(unlessShowing: item)
        if case .slideshow = item {} else { slideshowAhead = nil }
        if let frame = editFrame, item != .edit(assetId: frame.assetId) {
            // Back to the same photo after the edit (saved): its last full
            // frame stays up until the photo is decoded again.
            if case .photo(let id, _) = item, id == frame.assetId, frame.isFinal, frame.kind == .edit {
                heldEdit = frame
            } else {
                heldEdit = nil
            }
            editFrame = nil
        } else if let held = heldEdit, item.assetIds != [held.assetId] {
            heldEdit = nil
        }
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

    /// - Parameters:
    ///   - disconnectConfirmation: how long after the last display goes the
    ///     app must still be active for it to count as an unplug.
    ///   - appIsActive: whether ShotDex is in front (tests stub it).
    init(pagingPace: ExternalPagingPace = ExternalPagingPace(),
         disconnectConfirmation: Duration = .milliseconds(500),
         toastDuration: Duration = ExternalDisplayModel.disconnectToastDuration,
         appIsActive: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .active }) {
        self.pagingPace = pagingPace
        self.disconnectConfirmation = disconnectConfirmation
        self.toastDuration = toastDuration
        self.appIsActive = appIsActive
    }

    /// Tests: returns once the page waiting for paging to settle went out
    /// (or was dropped).
    func waitForPendingPage() async {
        await pendingPage?.value
    }

    func toggleBlank() {
        projection.toggleBlank()
        if projection.isBlank { dropEditFramesBehindBlack() }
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
        if let video, ids.contains(video.assetId) { self.video = nil }
        if let editFrame, ids.contains(editFrame.assetId) { self.editFrame = nil }
        if let heldEdit, ids.contains(heldEdit.assetId) { self.heldEdit = nil }
        if let ahead = slideshowAhead, ids.contains(ahead.next) || ids.contains(ahead.slide) {
            slideshowAhead = nil
        }
        // A project with a clip just hidden or deleted leaves the screen too
        // (the frame shows that clip); a closed one is released with it.
        if let studio, !ids.isDisjoint(with: studio.source.projectedAssetIds) {
            projection.forget(.videoStudio(projectId: studio.projectId))
            if !studio.isOpen { self.studio = nil }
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
        // Black while Hidden is open: the held clip's player goes (its
        // still stands in when Hidden closes; the Viewer hands a player
        // over again when it plays). The edit frame goes too: a Hidden
        // photo's edit is never kept.
        video = nil
        editFrame = nil
        heldEdit = nil
        slideshowAhead = nil
        dropClosedStudio()
    }

    fileprivate func leavePrivateContext(_ token: UUID) {
        projection.leavePrivateContext(token)
    }
}

/// The Video Studio as the external screen sees it (row 28i): its preview
/// player. `VideoStudioModel` conforms; the external scene casts back to it
/// for the project's overlays, tests hand in a stand-in.
@MainActor
protocol ExternalStudioSource: AnyObject {
    var player: AVPlayer? { get }
    /// The studio closed: it never reports again.
    var isClosed: Bool { get }
    /// The library items the project's clips come from: hiding or deleting
    /// one withdraws the project's frame (FS-26 §4 Hidden row).
    var projectedAssetIds: Set<String> { get }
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
    /// The external display a Viewer page hands its video player to (FS-26
    /// §4), or `nil` in a private viewer (Hidden) — a page is hosted by
    /// UIKit, so the pager passes it in explicitly.
    @Entry var externalVideoDisplay: ExternalDisplayModel? = nil

    /// The content below shows private photos (Hidden): a viewer opened
    /// here reports nothing to the external screen and holds it black
    /// (FS-26 §4, AC-15).
    @Entry var isExternalProjectionPrivate = false
}
