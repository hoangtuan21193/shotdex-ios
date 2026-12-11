import AVFoundation
import os
import Photos
import SwiftUI
import ShotDexKit

/// State holder for the Video Studio. Owns the recipe, the loaded sources,
/// the preview player, and the export flow.
///
/// Edits rebuild the preview in three tiers (cheapest that covers the change):
/// - volume/mute/fade → assign a new `audioMix` only (playback uninterrupted)
/// - filter/adjustments/overlays → assign a new `videoComposition` only
/// - structure (reorder, trim, durations, transition, music track, rotate) →
///   full composition rebuild, debounced 300 ms, playhead restored.
@MainActor @Observable
final class VideoStudioModel {
    enum Phase: Equatable {
        case loading, ready
        case failed(String)
    }

    enum ExportState: Equatable {
        case idle
        case exporting(Double)
        case saving
        case failed(String)
    }

    /// Which object the contextual bottom sheet reskins for. Purely derived
    /// from the selection.
    enum InspectorTarget: Equatable {
        /// `clips` is a multi-select group (FS-12.11) — even a group of one,
        /// which has the group's commands, not a clip's.
        case none, clip, clips, text, music
        /// The caption lane C1, with or without a cue selected (FS-12.14).
        case caption
    }

    /// The selected-text sheet's sub-panel: transform (content/size/opacity/
    /// timing), font (family + bold/italic), colour, alignment, style
    /// (outline/shadow), or animation. Reskins the sheet's param zone rather
    /// than stacking another sheet on top.
    enum TextTool: Equatable {
        /// The words: the text field at the top of the panel, focused, with
        /// the keyboard up — what Text opens a new block on (FS-12.04 §3).
        case edit
        case transform, font, color, align, style, animate
    }

    let mode: VideoStudioMode
    var onSaved: ((String) -> Void)?

    private let service: VideoStudioService
    let photoLibrary: PhotoLibraryService
    /// The music beds' beats (FS-12.12): found on demand, cached by file.
    let beats: VideoBeatsModel
    /// The clips' voices, for the beds that duck under them (FS-12.13).
    let ducking: VideoDuckingModel
    /// The export is waiting for the voices before it writes (D-14).
    var isListeningForExport = false
    /// Auto Captions while it runs (FS-12.14): permission, progress, the
    /// clips that could not be read.
    let captions: VideoCaptionSession
    /// The caption lane's panel is open (FS-12.14 §5) — the lane is the
    /// item; `selectedCaptionID` is the cue inside it.
    var isCaptionLaneOpen = false
    var selectedCaptionID: UUID?
    /// The undo step that made the lane, while it is the run's — taken back
    /// when the run hears nothing (AC-14).
    @ObservationIgnored var laneMadeAtStep: Int?
    private let overlayFontRecents: OverlayFontRecentsStore
    let overlayImages: OverlayImageStore

    var recipe: VideoProjectRecipe {
        didSet {
            // Every change of the project — undoable or not — makes the
            // draft write itself a second later (FS-12.18 §2). Not while the
            // sources load: that only fills in what the media turned out to
            // be, and an opened project is not an edited one.
            // Not from `init` either: with @Observable, `didSet` fires there
            // too, and opening a project is not editing it.
            guard !isInitializing, !isLoadingSources, recipe != oldValue else { return }
            drafts?.schedule { [weak self] in
                guard let self, self.canWriteDraft else { return nil }
                return try self.draftSnapshot()
            }
        }
    }
    /// Loaded media by clip id. A source outlives its clip's removal from
    /// the recipe — Replace, Delete — because ✕ and Undo can bring the clip
    /// back, and a clip whose source is gone is skipped by the builder: it
    /// would vanish from the preview with no word. Sources are asset
    /// references, not pixels, so keeping them costs next to nothing.
    var sources: [UUID: VideoClipSource] = [:]
    private(set) var phase: Phase = .loading
    private(set) var player: AVPlayer?
    private var playerItem: AVPlayerItem?
    private var layout: VideoCompositionBuilder.Layout?

    private(set) var selectedClipID: UUID?
    private(set) var selectedOverlayID: UUID?
    private(set) var selectedMusicID: UUID?
    /// Set when the user taps a transition chip; drives the transition picker.
    var editingTransitionIndex: Int?
    /// The tool panel open when nothing is selected — Look or Video
    /// Settings (FS-12.04 §4). Mutually exclusive with the selection.
    var activeToolPanel: VideoToolPanel?
    /// Which of Filter · Adjust · Color the Look panel shows.
    var lookTab: VideoLookTab = .filter
    /// The selected-text sheet's sub-panel.
    var inspectorTextTool: TextTool = .transform
    private(set) var hasEdits = false

    /// Decoded waveform buckets (0…1) per music track, for the audio bands.
    /// Keyed by `MusicTrack.id`; a track is absent until its decode lands.
    private(set) var musicWaveforms: [UUID: [Float]] = [:]
    /// Decodes are cached by source URL so several tracks over the same file
    /// only pay for one pass.
    private var waveformsByURL: [String: [Float]] = [:]
    private var waveformTasks: [UUID: Task<Void, Never>] = [:]

    /// Bumped to ask the timeline to scroll the whole project into view.
    private(set) var fitToWindowToken = 0

    /// True while the before/after button is held — the look (filter /
    /// adjustments / overlays) is stripped from the preview.
    private(set) var showsOriginal = false

    private(set) var currentTime: Double = 0
    private(set) var totalDuration: Double = 0
    private(set) var isPlaying = false
    var isScrubbing = false
    /// Scrub seek gate: at most one seek in flight; the newest requested time
    /// wins when the previous seek lands.
    private var isSeekInFlight = false
    private var pendingScrubTime: Double?
    private var pendingScrubIsExact = false


    var exportState: ExportState = .idle
    private(set) var savedAssetID: String?
    var errorMessage: String?
    /// Set for a project of server photos.
    let serverWorkDirectory: URL?
    /// The server photos' copies on this device, by clip id.
    private(set) var serverFiles: [String: URL]
    /// The exported video of a server run, waiting for the export sheet.
    var composedFile: URL?
    /// A folder the next export writes its file into instead of Photos
    /// (the Mac's Save To › Movies Folder, and the demo library, which
    /// never writes to the user's real library). The file lands in
    /// `composedFile`. nil: Photos, as on iOS.
    var exportFileDestination: URL?
    /// False where the next export must never reach Photos (the Mac's demo
    /// library): an export with no file destination then refuses.
    var allowsPhotosExport = true

    var isServerRun: Bool { serverWorkDirectory != nil }

    /// Files dropped from another app are imported into Photos first, so a
    /// project of server photos refuses them (FS-17.06 §5b).
    var acceptsFilesFromOtherApps: Bool { !isServerRun }

    /// The copy on disk behind a clip, for a server photo; nil for a
    /// library asset. Thumbnails read it instead of PhotoKit.
    func serverFileURL(for assetID: String) -> URL? { serverFiles[assetID] }

    /// Files for media added after the project opened — a folder photo the
    /// Mac's media browser appends (FS-18.04 §5c). Clips read from these
    /// files, not the library; an id already known keeps its file.
    func addFileSources(_ files: [String: URL]) {
        guard !files.isEmpty else { return }
        serverFiles.merge(files) { kept, _ in kept }
        service.setServerFiles(serverFiles)
    }

    var lastFont = OverlayFontChoice.system

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    /// The preview item's status. Without it an item that failed left a
    /// black stage with a live Play button and no word why (DUO_LOOP 38b).
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    /// Whether any preview item has become ready to play. Until then the
    /// stage shows the first clip's still instead of black; once true it
    /// stays true across rebuilds, so an edit never flashes the still.
    private(set) var hasPreviewFrame = false
    /// Whether the preview plays, and whether its failure was said: the
    /// alert comes once, not once per rebuild, and the stage then shows
    /// "Preview unavailable" in place (FS-12.01 §8).
    private(set) var previewHealth = VideoPreviewHealth()
    /// The phone's one-time "hold a clip edge" cue is up (FS-12.17 §3).
    var isFrameTrimTipShown = false
    var isPreviewUnavailable: Bool { previewHealth.isUnavailable }
    /// Reduce Motion, read the way each platform offers it.
    private static var reducesMotion: Bool {
        #if canImport(UIKit)
        UIAccessibility.isReduceMotionEnabled
        #else
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }

    private static let previewLog = Logger(subsystem: "com.hoangtuan.shotdex", category: "VideoPreview")
    /// Loop with an Out (FS-12.17b §5): the player turns back to In there.
    private var loopBoundaryObserver: Any?
    private var rebuildTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    /// Media dropped on the timeline from another app, being imported into
    /// the photo library. Held so leaving the studio stops it: a drop that
    /// lands after `close()` appends clips to a project the user believes
    /// they shut, on a model whose player and observers are already gone.
    var dropImportTask: Task<Void, Never>?
    private var isAudioSessionActive = false

    convenience init(
        assets: [PHAsset],
        mode: VideoStudioMode,
        service: VideoStudioService,
        photoLibrary: PhotoLibraryService,
        overlayFontRecents: OverlayFontRecentsStore,
        overlayImages: OverlayImageStore,
        creationStore: CreationStore? = nil,
        restoring: Creation? = nil
    ) {
        self.init(
            photos: assets.map(PhotoEditOrigin.asset), mode: mode, service: service, photoLibrary: photoLibrary,
            overlayFontRecents: overlayFontRecents, overlayImages: overlayImages,
            creationStore: creationStore, restoring: restoring
        )
    }

    init(
        photos: [PhotoEditOrigin],
        mode: VideoStudioMode,
        service: VideoStudioService,
        photoLibrary: PhotoLibraryService,
        overlayFontRecents: OverlayFontRecentsStore,
        overlayImages: OverlayImageStore,
        creationStore: CreationStore? = nil,
        /// Reopening a saved video: the stored recipe stands in for the one
        /// built from `assets`. `load()` then resolves sources for *its*
        /// clips, so trims, speeds, captions and music all come back.
        restoring: Creation? = nil,
        /// A project of server photos (FS-17.06 §5b): Export stops at the
        /// file, which goes to the export sheet instead of Photos.
        serverWorkDirectory: URL? = nil,
        /// Auto Captions' recogniser — the system's unless a test or a UI
        /// route brings its own.
        captions: VideoCaptionSession? = nil,
        /// Where the app's going to the background is heard — the default
        /// center; a test's own, so its post reaches only its model.
        appNotifications: NotificationCenter = .default
    ) {
        self.serverWorkDirectory = serverWorkDirectory
        self.appNotifications = appNotifications
        // Every clip read from a file rather than the library: a server
        // original's download, or a folder photo's file on the Mac (FS-18.04 §5a).
        let files = Dictionary(
            photos.compactMap { photo in photo.localFileURL.map { (photo.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        self.serverFiles = files
        service.setServerFiles(files)
        self.mode = mode
        self.service = service
        self.beats = VideoBeatsModel(cache: service.audioAnalysis)
        self.ducking = VideoDuckingModel(cache: service.audioAnalysis)
        self.captions = captions ?? Self.launchCaptionSession()
        self.photoLibrary = photoLibrary
        self.overlayFontRecents = overlayFontRecents
        self.overlayImages = overlayImages
        self.creationStore = creationStore
        self.creationID = restoring?.id ?? UUID().uuidString
        self.drafts = creationStore.map { store in
            VideoDraftAutosave(write: { try store.saveDraft($0) })
        }
        #if DEBUG
        // `-ShotDexFailDraftWrites`: a UI route photographs the failed-save
        // banner and Back's alert (FS-12.18 §6), which a working disk never
        // shows.
        if creationStore != nil, ProcessInfo.processInfo.arguments.contains("-ShotDexFailDraftWrites") {
            self.drafts = VideoDraftAutosave(write: { _ in throw CocoaError(.fileWriteOutOfSpace) })
        }
        #endif
        if let stored = restoring?.videoRecipe {
            self.recipe = stored
        } else {
            self.recipe = VideoProjectRecipe(
                clips: photos.map { photo in
                    VideoClip(
                        assetID: photo.id,
                        kind: photo.asset?.mediaType == .video ? .video : .photo
                    )
                }
            )
            // A new project takes the shape nearest its first clip
            // (FS-12.10 §5): a vertical video starts a 9:16 project, not
            // a 16:9 frame that is two thirds black.
            if let first = photos.first, let size = Self.displaySize(of: first), size.height > 0 {
                recipe.aspect = .nearest(to: size.width / size.height)
            }
            // A new project of several clips opens already finished enough
            // to watch (FS-12.19 §5): crossfades and gentle motion.
            if mode == .multiClip {
                let landscape = Dictionary(
                    photos.map { ($0.id, (Self.displaySize(of: $0)).map { $0.width > $0.height } ?? false) },
                    uniquingKeysWith: { first, _ in first }
                )
                QuickVideoGenerator.applyStudioDefaults(
                    to: &recipe, reducesMotion: Self.reducesMotion
                ) { landscape[$0.assetID] ?? false }
            }
        }
        recipe.syncTransitionsWithClips()
        #if DEBUG
        // `-ShotDexMissingLUT`: a UI route photographs the missing-LUT line
        // over Video Settings and Export (FS-12.06c §6, board
        // ES_P_ExportSettings), which otherwise needs a LUT imported from
        // Files and then deleted.
        if restoring == nil, ProcessInfo.processInfo.arguments.contains("-ShotDexMissingLUT") {
            recipe.look = VideoLook(.lut(id: "missing-demo-lut", name: "Kodak 2383"))
        }
        #endif
        // The timeline's length is known from the clips before any preview
        // is built; the playhead can stand somewhere from the start.
        totalDuration = clipPlacements.last?.end ?? 0
        if restoring != nil {
            // Reopened (FS-12.18 §3): back where the playhead was, nothing
            // selected, no panel — even for a single video, which a fresh
            // edit opens with its clip selected.
            currentTime = min(max(0, recipe.playhead ?? 0), totalDuration)
            recipe.playhead = nil
        } else if mode == .singleVideo, let first = recipe.clips.first?.id {
            selectedClipID = first
            beginSession(.clip(first))
        }
        observeBackgrounding()
        isInitializing = false
    }

    /// A clip's shape as shown, before its media loads.
    private static func displaySize(of photo: PhotoEditOrigin) -> CGSize? {
        if let asset = photo.asset, asset.pixelWidth > 0, asset.pixelHeight > 0 {
            return CGSize(width: asset.pixelWidth, height: asset.pixelHeight)
        }
        if let file = photo.localFileURL, let size = PhotoEditOrigin.orientedPixelSize(of: file) {
            return CGSize(width: size.width, height: size.height)
        }
        return nil
    }

    /// Where a finished video is recorded so it can be reopened, and the id
    /// of this project's row. Exporting a reopened video updates that row
    /// rather than making a second one.
    private let creationStore: CreationStore?
    let creationID: String

    // MARK: - Draft (FS-12.18)

    /// Writes the project as a draft as it is edited. Nil for a project of
    /// server photos, which has no draft (FS-12.18 §2), and in previews.
    var drafts: VideoDraftAutosave?
    /// True while `load()` resolves the sources, when recipe changes are the
    /// media being measured rather than the user editing.
    private var isLoadingSources = false
    /// True until `init` returns: its own recipe writes are not edits.
    private var isInitializing = true
    /// Set by `close()`: work still in flight — a load, a rebuild, a music
    /// length — stops instead of reviving a player nobody is watching.
    private(set) var isClosed = false

    /// Whether a draft write may happen now: not while the sources load,
    /// not after they failed to.
    private var canWriteDraft: Bool { !isLoadingSources && !isFailedLoad }

    /// The row a draft write stores: this project's recipe, under its id.
    /// The store keeps what the row already knew (created, exported).
    ///
    /// Clips `load()` left out because their asset could not be found go
    /// back in, at their places: a source missing for one session — limited
    /// access, a library not ready — must not shrink the stored project.
    /// Throws when the recipe will not encode (a non-finite number), which
    /// is a failed save, not an empty one.
    func draftSnapshot() throws -> Creation {
        var stored = recipe
        for (index, clip) in clipsLeftOutAtLoad.sorted(by: { $0.index < $1.index }) {
            stored.clips.insert(clip, at: min(index, stored.clips.count))
        }
        if !clipsLeftOutAtLoad.isEmpty { stored.syncTransitionsWithClips() }
        stored.playhead = currentTime.isFinite ? currentTime : 0
        return try Creation.video(recipe: stored, assetId: nil, id: creationID)
    }

    /// Clips the last `load()` could not find, with where they were.
    var clipsLeftOutAtLoad: [(index: Int, clip: VideoClip)] = []

    /// Writes the draft now, edited or not: a project the user opened and
    /// left at once is still kept (FS-12.18 §2) — "nothing is lost" is a
    /// simpler promise than guessing whether they wanted it. Nothing is
    /// written while the sources load or after they failed to, so a project
    /// that never opened cannot overwrite the draft it came from. Returns
    /// whether the project is on disk.
    @discardableResult
    func saveDraftNow() async -> Bool {
        guard let drafts else { return true }
        guard canWriteDraft else {
            drafts.cancel()
            return true
        }
        return await drafts.saveNow { try self.draftSnapshot() }
    }

    /// The last draft write failed (FS-12.18 §6): the banner is up, the
    /// project in memory is untouched and editing goes on.
    var hasFailedDraftSave: Bool { drafts?.hasFailedSave == true }

    /// The banner's Try Again: the same write, now.
    func retryDraftSave() {
        Task { await saveDraftNow() }
    }

    private var isFailedLoad: Bool {
        if case .failed = phase { return true }
        return false
    }

    /// The app going to the background writes the draft at once
    /// (FS-12.18 §2): the system may end the process from there without
    /// another word, and a second of edits is all a crash should cost.
    private var backgroundObserver: NSObjectProtocol?
    @ObservationIgnored private let appNotifications: NotificationCenter

    private func observeBackgrounding() {
        guard drafts != nil else { return }
        backgroundObserver = appNotifications.addObserver(
            forName: VideoStudioPlatform.draftFlushNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            #if os(macOS)
            // The Mac posts this on quit, right before `exit`: an async
            // write would never run (FS-18.04 §5).
            Self.onMain { self?.saveDraftBeforeQuit() }
            #else
            Self.onMain { self?.saveDraftInBackground() }
            #endif
        }
    }

    /// Writes the draft before returning — the Mac app is quitting.
    func saveDraftBeforeQuit() {
        guard let drafts else { return }
        guard canWriteDraft else {
            drafts.cancel()
            return
        }
        drafts.saveSynchronously { try self.draftSnapshot() }
    }

    /// Runs `work` on the main actor from a notification block: at once when
    /// the post came on the main thread (UIKit's do), else on the next turn.
    ///
    /// The observers pass `queue: nil` rather than `.main`. With `.main`, a
    /// post from main-actor async code — not an `OperationQueue` operation,
    /// so `OperationQueue.current` is not the main queue — is enqueued on the
    /// main queue and waited for, on the main thread: a deadlock, which the
    /// parallel test run hit (FS-12.18 AC-3's test).
    nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            Task { @MainActor in work() }
        }
    }

    /// The scene changed under the studio — the Duo folded or opened, a
    /// Stage Manager window closed or left the foreground (FS-12.18 §2).
    /// Written at once: the layout that comes next is a different screen,
    /// and the window may not come back.
    func sceneDidChange() {
        saveDraftInBackground()
    }

    /// Writes the draft under a background-task assertion, so the write
    /// finishes even though the app is on its way out.
    func saveDraftInBackground() {
        let assertion = VideoDraftBackgroundAssertion()
        assertion.begin(name: "video-draft") { [weak self, weak assertion] in
            // Out of time: stop waiting and give the time back, rather than
            // be ended by the system with the assertion still held.
            self?.drafts?.cancel()
            assertion?.end()
        }
        Task {
            await saveDraftNow()
            assertion.end()
        }
    }

    /// What Back leads to.
    enum BackOutcome: Equatable {
        /// The project is on disk (or has nowhere to go): close the studio.
        case close
        /// A project of server photos with edits: those have no draft, so
        /// Back still asks before throwing the work away (FS-17.06 §5).
        case confirmDiscard
        /// The draft could not be written; the studio stays open.
        case saveFailed
    }

    /// Back (FS-12.18 §2, FS-12.04 §5): keeps what the open selection did —
    /// Back is ✓, never ✕ — writes the draft at once and lets the studio
    /// close. No "Discard this video?": nothing is discarded.
    func back() async -> BackOutcome {
        // A caption run stops here and the lane remembers where (FS-12.14 §8).
        stopCaptionsForLeaving()
        clearSelection()
        if isServerRun { return hasEdits ? .confirmDiscard : .close }
        return await saveDraftNow() ? .close : .saveFailed
    }

    var selectedClip: VideoClip? {
        guard let selectedClipID else { return nil }
        return recipe.clips.first { $0.id == selectedClipID }
    }

    var selectedTimedOverlay: TimedOverlay? {
        guard let selectedOverlayID else { return nil }
        return recipe.overlays.first { $0.id == selectedOverlayID }
    }

    var selectedOverlay: PhotoOverlay? {
        selectedTimedOverlay?.overlay
    }

    var selectedMusicTrack: MusicTrack? {
        guard let selectedMusicID else { return nil }
        return recipe.musicTracks.first { $0.id == selectedMusicID }
    }

    /// Which object the inspector reskins for: one item, or a group of
    /// clips.
    var inspectorTarget: InspectorTarget {
        if isCaptionLaneOpen { return .caption }
        if !selectedClipIDs.isEmpty { return .clips }
        if selectedOverlayID != nil { return .text }
        if selectedClipID != nil { return .clip }
        if selectedMusicID != nil { return .music }
        return .none
    }

    // MARK: - Selection and sessions (FS-12.04 §5)

    /// The open selection session: what is being edited, the project as it
    /// was when editing began, and where its undo steps start. Nil when
    /// nothing is selected and no tool panel is open.
    private(set) var session: VideoEditSession?

    /// The frame trim open inside the clip's selection (FS-12.17 §3), see
    /// `VideoStudioModel+FrameTrim`. Nil when no edge is being trimmed.
    var frameTrim: FrameTrimSession?
    /// A finger (or the Pencil) is holding the trimmed edge: the loupe is
    /// up while it is (§5).
    var isFrameTrimHolding = false
    /// The frames the loupe and the viewer draw while trimming.
    let frameTrimFrames = VideoFrameTrimFrames()
    /// The trim was opened by the Trim cell (Duo inner, iPad): ending it
    /// turns the cell off.
    var isFrameTrimFromCell = false
    /// Asks the timeline to go to Frame zoom around the playhead, or back
    /// to where it was — the Frame Zoom cell (FS-12.17 §4). The timeline
    /// keeps the zoom; the model only asks.
    private(set) var frameZoomToggleToken = 0
    /// Whether the timeline is at Frame zoom now — what lights the cell.
    var isTimelineAtFrameZoom = false
    /// What an Apple Pencil does on the lanes while the iPad's Trim cell is
    /// on (FS-12.17 §8): trims the edge it touches, or scrubs. A double-tap
    /// switches.
    var pencilMode: PencilFrameStepper.Mode = .trim

    func toggleFrameZoom() {
        frameZoomToggleToken += 1
    }

    /// Opens a session on `target`, remembering the project as it is now.
    private func beginSession(_ target: VideoEditSession.Target) {
        session = VideoEditSession(target: target, startRecipe: recipe, checkpoint: history.checkpoint)
        activeItemCommand = nil
    }

    /// The selected item's panel pulled down to its 78pt strip, or back up
    /// (FS-12.07b §4): the timeline shows again over it, with the item's
    /// edge handles, and the item stays selected.
    func setPanelCollapsed(_ collapsed: Bool) {
        guard var open = session, open.target.isItem, open.isCollapsed != collapsed else { return }
        open.isCollapsed = collapsed
        session = open
    }

    /// The caption lane's session, opened before the lane exists.
    func beginCaptionSession() {
        beginSession(.captions)
    }

    /// Changes what ✕ of the open session would restore — a recognised
    /// clip reaches that snapshot too (plan K4).
    func patchSessionStart(_ change: (inout VideoProjectRecipe) -> Void) {
        guard let open = session else { return }
        var start = open.startRecipe
        change(&start)
        guard start != open.startRecipe else { return }
        var patched = VideoEditSession(target: open.target, startRecipe: start, checkpoint: open.checkpoint)
        patched.isCollapsed = open.isCollapsed
        session = patched
    }

    /// Clips whose media cannot be read yet (FS-12.04 §7): screen state,
    /// never stored — the next open tries again.
    var unavailableClipIDs: Set<UUID> {
        // Sources outlive their clips (for ✕ and Undo); only clips still on
        // the track are waiting for anything.
        let present = Set(recipe.clips.map(\.id))
        return Set(sources.compactMap { id, source in
            if case .unavailable = source, present.contains(id) { return id }
            return nil
        })
    }

    func isClipUnavailable(_ id: UUID) -> Bool { unavailableClipIDs.contains(id) }

    /// Whether a command in the selected item's row can act now. Freeze and
    /// Split need a video's frames, which an unavailable clip does not have;
    /// a project keeps at least one clip.
    func isItemCommandEnabled(_ command: VideoItemCommand) -> Bool {
        if isCaptionLaneOpen {
            switch command {
            case .split: return captionSplit != nil
            case .merge: return captionMergePartner != nil
            case .style, .language, .delete: return hasCaptionLane
            default: return true
            }
        }
        if isSelectingClips {
            // A project keeps at least one clip: Delete on every clip is
            // drawn dimmed, not hidden — it applies, it is only blocked
            // (FS-12.11 §5).
            return command != .delete || selectedClipIDs.count < recipe.clips.count
        }
        if let clip = selectedClip {
            switch command {
            case .minusFrame: return frameTrim?.canStep(by: -1) ?? false
            case .plusFrame: return frameTrim?.canStep(by: 1) ?? false
            case .delete: return recipe.clips.count > 1
            case .freeze, .split:
                return !(clip.kind == .video && isClipUnavailable(clip.id))
            default: return true
            }
        }
        return true
    }

    /// The line under the command row saying why a command is dimmed.
    var itemCommandNote: String? {
        guard let clip = selectedClip, clip.kind == .video, isClipUnavailable(clip.id) else { return nil }
        return VideoStudioCopy.waitingForICloud
    }

    /// The lit *section* command of a clip's or a bed's row — Trim, Speed,
    /// Volume (FS-12.04b §4). Session state: a new selection starts with
    /// none. Captions and stickers use `inspectorTextTool`.
    var activeItemCommand: VideoItemCommand?

    /// What is selected, for its command row. A group has no kind of its
    /// own: its row is `VideoItemCommand.groupCommands`.
    var selectedItemKind: VideoItemKind? {
        if isCaptionLaneOpen { return .caption }
        if isSelectingClips { return nil }
        if let clip = selectedClip { return VideoItemKind(clip) }
        if let overlay = selectedOverlay { return overlay.kind == .image ? .sticker : .text }
        if selectedMusicTrack != nil { return .music }
        return nil
    }

    /// The command row of the selected item.
    var selectedItemCommands: [VideoItemCommand] {
        if isSelectingClips { return VideoItemCommand.groupCommands(hasVideo: groupSummary.hasVideo) }
        guard let kind = selectedItemKind else { return [] }
        return VideoItemCommand.commands(for: kind, singleVideo: mode == .singleVideo)
    }

    /// Whether a section command's cell is lit.
    func isItemCommandOn(_ command: VideoItemCommand) -> Bool {
        if command == .move { return isPlacingGroup }
        if command == .frameZoom { return isTimelineAtFrameZoom }
        guard command.isSection else { return false }
        switch selectedItemKind {
        case .text, .sticker: return textTool(for: command) == inspectorTextTool
        default: return activeItemCommand == command
        }
    }

    /// A section command tapped: lights it, or turns it off if it was lit.
    func toggleItemSection(_ command: VideoItemCommand) {
        guard command.isSection else { return }
        // A section opened from the pulled-down strip brings the panel back
        // up to show it (FS-12.07b §4).
        setPanelCollapsed(false)
        switch selectedItemKind {
        case .text, .sticker:
            guard let tool = textTool(for: command) else { return }
            inspectorTextTool = inspectorTextTool == tool ? .transform : tool
        default:
            isPlacingGroup = false
            // Another command leaves the Cut to Beat preview (AC-13).
            isPreviewingCutToBeat = false
            activeItemCommand = activeItemCommand == command ? nil : command
            // Beats opened on a bed: its beats are found now, once (§4).
            if activeItemCommand == .beats, let music = selectedMusicTrack, let url = musicURL(for: music.source) {
                beats.findBeats(of: url)
            }
            // Ducking opened: the clips are listened to now (FS-12.13 §4).
            if activeItemCommand == .ducking { refreshDucking(force: true) }
            // A clip's Look block writes that clip unless told otherwise; a
            // group's writes every clip in it — 06c's Selected (FS-12.11 §5).
            if activeItemCommand == .look { lookTarget = isSelectingClips && selectedClipIDs.count >= 2 ? .selected : .thisClip }
        }
    }

    private func textTool(for command: VideoItemCommand) -> TextTool? {
        switch command {
        case .edit: .edit
        case .font: .font
        case .color: .color
        case .style: .style
        case .align: .align
        case .animate: .animate
        default: nil
        }
    }

    /// Points the open session at an item that took the selected one's
    /// place (Replace), keeping its start and its steps.
    private func retargetSession(_ target: VideoEditSession.Target) {
        guard let current = session else {
            beginSession(target)
            return
        }
        var moved = VideoEditSession(target: target, startRecipe: current.startRecipe, checkpoint: current.checkpoint)
        moved.isCollapsed = current.isCollapsed
        session = moved
    }

    /// Ends the session keeping every step it made — the ✓ half of the
    /// rule. Each step stays its own undo step.
    private func endSession() {
        // Leaving the clip any way that keeps (= ✓) keeps its frame trim
        // too — Back included (FS-12.17 §3).
        commitFrameTrim()
        let ended = session
        session = nil
        endCompareWithLookPanel(ended)
    }

    private func deselectAll() {
        // A look tapped with nothing selected is the whole video's (§4).
        lookTarget = .allClips
        // The lit command was the item's: nothing selected, nothing lit.
        activeItemCommand = nil
        mediaSelection = nil
        mediaPickPurpose = nil
        mediaShowsInVideo = false
        selectedClipID = nil
        selectedClipIDs = []
        isPlacingGroup = false
        isPreviewingCutToBeat = false
        selectedOverlayID = nil
        selectedMusicID = nil
        isCaptionLaneOpen = false
        selectedCaptionID = nil
        activeToolPanel = nil
    }

    /// The name the footer shows for the selected item (FS-12.04 §5) —
    /// for a group, "3 Clips" over "14.2s · 2 videos + 1 photo".
    var selectionTitle: VideoItemTitle.Lines? {
        if isCaptionLaneOpen { return captionFooterTitle }
        if isSelectingClips {
            let summary = groupSummary
            return VideoItemTitle.Lines(name: VideoStudioCopy.clipCount(summary.count), detail: VideoStudioCopy.groupDetail(summary))
        }
        if let id = selectedClipID, let index = recipe.clips.firstIndex(where: { $0.id == id }) {
            let lines = VideoItemTitle.clip(recipe.clips[index], index: index)
            // An edge on a beat mid-drag: "5.75s · on beat 14" (F2_IL).
            if let preview = edgeTrimPreview, preview.clipID == id, let beat = preview.beat {
                return VideoItemTitle.Lines(
                    name: lines.name,
                    detail: String(format: "%.2fs", preview.result.duration) + " · " + VideoStudioCopy.onBeat(beat.number)
                )
            }
            // "3.30s · on beat 28" while a still ends on a beat (F2_P).
            if recipe.clips[index].kind != .video, let grid = snapGrid,
               index < clipPlacements.count, let tick = grid.tick(at: clipPlacements[index].end) {
                return VideoItemTitle.Lines(
                    name: lines.name,
                    detail: String(format: "%.2fs", recipe.clips[index].effectiveDuration) + " · " + VideoStudioCopy.onBeat(tick.number)
                )
            }
            return lines
        }
        if let timed = selectedTimedOverlay {
            return VideoItemTitle.overlay(timed, totalDuration: totalDuration)
        }
        if let music = selectedMusicTrack {
            let end = VideoTimelineMath.musicPlacement(
                start: music.start, trimStart: music.trimStart, trimEnd: music.trimEnd,
                sourceDuration: music.sourceDuration, totalDuration: totalDuration
            ).map(\.end) ?? music.end
            return VideoItemTitle.music(music, end: end)
        }
        return nil
    }

    /// What the ✕ · name · ✓ row names: the selected item, or the Media
    /// panel — a session of its own on every layout but the iPad's pool
    /// (FS-12.09 §5). Nil when there is no row to show.
    var sessionFooterTitle: VideoItemTitle.Lines? {
        // The frame trim is a session inside the clip's: its footer names
        // it, and its ✕ / ✓ end it first (FS-12.17 §3–4).
        if let trim = frameTrimTitle() { return trim }
        if let selectionTitle { return selectionTitle }
        guard inspectorTarget == .none, activeToolPanel == .media else { return nil }
        let time = VideoStudioMetrics.compactTimecode(currentTime)
        let detail: String = if mediaDrag != nil {
            VideoStudioCopy.mediaDragHint
        } else if let picks = mediaSelection {
            VideoStudioCopy.mediaSelectedHint(count: picks.count, at: time)
        } else if mediaShowsInVideo {
            VideoStudioCopy.itemsInThisVideo(MediaUsage.useCount(in: recipe))
        } else if photoLibrary.authorizationState == .limited {
            VideoStudioCopy.limitedPhotosAccess
        } else {
            VideoStudioCopy.mediaTapHint(at: time)
        }
        return VideoItemTitle.Lines(name: VideoStudioCopy.media, detail: detail)
    }

    /// ✓: keep, deselect, and the bottom row is the tools again. With
    /// items picked in Media's Select and not yet added, ✓ adds them first:
    /// losing three picks to the button that means "keep" would be a silent
    /// loss (FS-12.09 §5).
    func commitSession() {
        if frameTrim != nil {
            commitFrameTrim()
            return
        }
        if activeToolPanel == .media, let picks = mediaSelection, !picks.isEmpty {
            insertMedia(picks)
        }
        clearSelection()
    }

    // MARK: - Video Settings (FS-12.10)

    /// Each clip's source short edge as far as the loaded media knows it:
    /// a video's displayed size, a photo's pixels, a freeze frame's video.
    var clipSourceShortEdges: [CGFloat?] {
        recipe.clips.map { clip in
            switch sources[clip.id] {
            case let .video(_, _, _, _, naturalSize, transform):
                let size = VideoGeometry.displaySize(naturalSize: naturalSize, preferredTransform: transform)
                return min(size.width, size.height)
            case let .photo(_, pixelSize):
                return pixelSize.width > 0 ? min(pixelSize.width, pixelSize.height) : nil
            case let .freeze(_, _, _, _, videoSize):
                return videoSize == .zero ? nil : min(videoSize.width, videoSize.height)
            case .unavailable, nil:
                return nil
            }
        }
    }

    /// "1080×1920 · 30 fps · H.264": what an export at the project's own
    /// settings writes — the Custom row of Export Video.
    var exportSpecSummary: String {
        let size = recipe.canvasSize()
        return "\(Int(size.width))×\(Int(size.height)) · \(VideoStudioCopy.framesPerSecond(recipe.frameRate.rawValue)) · \(recipe.codec.displayName)"
    }

    /// The export is running or saving: Back, Undo, Redo, the timeline and
    /// the frame take no touches, and ✕ gives way to Cancel Export
    /// (FS-12.10b §4).
    var isExportBusy: Bool {
        switch exportState {
        case .exporting, .saving: true
        case .idle, .failed: false
        }
    }

    /// Export's Custom row: Export Video closes and Video Settings opens —
    /// the one way from Export to the settings (FS-12.10b AC-2).
    func openVideoSettingsFromExport() {
        guard !isExportBusy else { return }
        if exportState != .idle { exportState = .idle }
        showToolPanel(.videoSettings)
    }

    /// What a fitted clip sits on: one undo step, the video tier.
    func setBackgroundKind(_ kind: VideoBackground.Kind) {
        guard recipe.background.kind != kind else { return }
        pushUndo()
        recipe.background.kind = kind
        markEdited()
        applyVideoTier()
    }

    /// The Blur slider: the caller brackets a drag with
    /// `beginUndoGroup`/`endUndoGroup`, so one drag is one step.
    func setBlurAmount(_ amount: Double) {
        recipe.background.blurAmount = min(max(amount, VideoBackground.blurRange.lowerBound), VideoBackground.blurRange.upperBound)
        markEdited()
        applyVideoTier()
    }

    /// The library photo behind an Image background.
    func setBackgroundImage(_ assetID: String) {
        pushUndo()
        recipe.background.kind = .image
        recipe.background.imageAssetID = assetID
        markEdited()
        applyVideoTier()
    }

    /// A colour from the system colour picker, which reports every move:
    /// the moves of one pick share a step, closed 0.8 s after the last.
    func pickBackgroundColour(_ colour: OverlayColor) {
        if colourPickTask == nil { beginUndoGroup() }
        recipe.background.kind = .colour
        recipe.background.colour = colour
        markEdited()
        applyVideoTier()
        colourPickTask?.cancel()
        colourPickTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.endUndoGroup()
            self?.colourPickTask = nil
        }
    }
    @ObservationIgnored private var colourPickTask: Task<Void, Never>?

    /// Resolution, frame rate and codec change only what the export
    /// writes: one step each, the preview untouched (FS-12.01 §8).
    func setResolution(_ resolution: VideoResolution) {
        guard recipe.resolution != resolution else { return }
        guard resolution != .uhd4K || fourKVerdict == .allowed else { return }
        pushUndo()
        recipe.resolution = resolution
        markEdited()
    }

    func setFrameRate(_ rate: VideoFrameRate) {
        guard recipe.frameRate != rate else { return }
        pushUndo()
        recipe.frameRate = rate
        markEdited()
    }

    func setCodec(_ codec: VideoCodec) {
        guard recipe.codec != codec else { return }
        pushUndo()
        recipe.codec = codec
        markEdited()
    }

    /// "1080×1920 · 0:24 · ~30 MB" — the Output line and the panel's
    /// second line (FS-12.10 §4); the Duo drops the length.
    func outputSummary(includesLength: Bool = true) -> String {
        let size = recipe.canvasSize()
        let frame = "\(Int(size.width))×\(Int(size.height))"
        // The project's own settings — Video Settings' Output line — not
        // the chosen preset's.
        let estimate = VideoExportEstimate.label(VideoExportEstimate.bytes(for: recipe, duration: totalDuration))
        return includesLength
            ? "\(frame) · \(VideoStudioMetrics.shortDuration(totalDuration)) · \(estimate)"
            : "\(frame) · \(estimate)"
    }

    /// Whether 4K is open now, and why not.
    var fourKVerdict: VideoResolutionGate.Verdict {
        VideoResolutionGate.verdict(shortEdges: clipSourceShortEdges)
    }

    // MARK: - Media drag (FS-12.09 §5)

    /// The hold-drag from Media in progress.
    private(set) var mediaDrag: VideoMediaDrag?
    /// The timeline's lanes and the overview strip as drop targets, kept up
    /// to date by those views. Not observed: they change on every scroll.
    @ObservationIgnored var timelineDropGeometry: VideoDropGeometry?
    /// The zoom the user left the timeline at, kept across the timeline
    /// views a layout swap builds — so a zoom a layout imposes for a while
    /// (the Duo cover's 18pt a second in multi-select) gives it back.
    @ObservationIgnored var timelineZoom: CGFloat?
    /// Lets a clip's tap know a held press already owns the finger
    /// (FS-12.11 §4). Screen plumbing, not state anyone observes.
    @ObservationIgnored let clipPressGate = TimelinePressGate()
    @ObservationIgnored var overviewDropGeometry: VideoDropGeometry?
    /// The lifted cell's thumbnail, for the ghost under the finger.
    @ObservationIgnored var mediaDragImage: VideoStudioImage?
    @ObservationIgnored private var mediaDragScroll: Task<Void, Never>?

    /// A cell held 0.3 s: it lifts. A picked cell while selecting carries
    /// every pick, in pick order.
    func beginMediaDrag(_ pick: VideoMediaPick, at location: CGPoint, from origin: CGRect, image: VideoStudioImage?) {
        let picks: [VideoMediaPick] = if let selection = mediaSelection, selection.contains(where: { $0.assetID == pick.assetID }) {
            selection
        } else {
            [pick]
        }
        mediaDragImage = image
        mediaDrag = VideoMediaDrag(picks: picks, location: location, origin: origin)
        _ = moveMediaDrag(to: location)
        startMediaDragScroll()
    }

    /// The finger moved. Returns true when the seam under it changed — the
    /// moment for a selection tick.
    @discardableResult
    func moveMediaDrag(to location: CGPoint) -> Bool {
        guard var drag = mediaDrag, !drag.isReturning else { return false }
        let old = drag.target?.boundary
        drag.location = location
        drag.target = dropTarget(at: location)
        mediaDrag = drag
        return drag.target?.boundary != old && drag.target != nil
    }

    /// Where a drop at `location` lands: the seam nearest the finger on the
    /// timeline's lanes, or — where no timeline is drawn — on the overview
    /// strip (FS-12.09 §5).
    private func dropTarget(at location: CGPoint) -> VideoMediaDrag.Target? {
        guard let geometry = [timelineDropGeometry, overviewDropGeometry].compactMap({ $0 })
            .first(where: { $0.frame.contains(location) })
        else { return nil }
        let time = geometry.time(atX: location.x, currentTime: currentTime)
        let boundary = MediaInsertMath.nearestBoundary(to: time, placements: clipPlacements)
        let x = geometry.x(atTime: boundary.time, currentTime: currentTime)
        let band = geometry.lineBand
        return VideoMediaDrag.Target(boundary: boundary, line: CGRect(x: x - 2, y: band.minY, width: 4, height: band.height))
    }

    /// The finger lifted: on a seam, the media goes in there — no cut, one
    /// undo step; anywhere else the ghost flies home and nothing changes.
    /// Returns whether it dropped.
    /// Media dropped at a seam between clips (the Mac's drop from its media
    /// browser, FS-18.04 §5f): in at boundary `index`, nothing cut, one undo
    /// step — the same insert the iPad's drag ends with.
    func insertMedia(_ picks: [VideoMediaPick], atBoundary index: Int) {
        guard !picks.isEmpty, !isLaneLocked(.video) else { return }
        if session?.target.isItem == true { clearSelection() }
        let newClips = picks.map(Self.clip(for:))
        let step = (sequence: history.checkpoint, playhead: currentTime)
        pushUndo()
        recipe = MediaInsertMath.insert(newClips, into: recipe, atIndex: min(max(0, index), recipe.clips.count)).recipe
        totalDuration = clipPlacements.last?.end ?? totalDuration
        resumeTimeAfterRebuild = currentTime
        markEdited()
        Task { await loadAndMerge(newClips, step: step) }
    }

    @discardableResult
    func endMediaDrag() -> Bool {
        mediaDragScroll?.cancel()
        mediaDragScroll = nil
        guard let drag = mediaDrag else { return false }
        guard let target = drag.target else {
            cancelMediaDrag()
            return false
        }
        mediaDrag = nil
        mediaDragImage = nil
        if session?.target.isItem == true { clearSelection() }
        let newClips = drag.picks.map(Self.clip(for:))
        let step = (sequence: history.checkpoint, playhead: currentTime)
        pushUndo()
        recipe = MediaInsertMath.insert(newClips, into: recipe, atIndex: target.boundary.index).recipe
        totalDuration = clipPlacements.last?.end ?? totalDuration
        resumeTimeAfterRebuild = currentTime
        if drag.picks.count > 1 { mediaSelection = nil }
        markEdited()
        Task { await loadAndMerge(newClips, step: step) }
        return true
    }

    /// Back to the cell it came from in 0.25 s; the project is untouched.
    func cancelMediaDrag() {
        mediaDragScroll?.cancel()
        mediaDragScroll = nil
        guard var drag = mediaDrag else { return }
        drag.isReturning = true
        drag.target = nil
        drag.location = CGPoint(x: drag.origin.midX, y: drag.origin.midY)
        withAnimation(.easeOut(duration: 0.25)) { mediaDrag = drag }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard let self, self.mediaDrag?.isReturning == true else { return }
            self.mediaDrag = nil
            self.mediaDragImage = nil
        }
    }

    /// While the ghost is held within 40pt of the timeline's left or right
    /// edge, the timeline runs under it — faster the deeper (FS-12.09 §5).
    private func startMediaDragScroll() {
        mediaDragScroll?.cancel()
        mediaDragScroll = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard let self, let drag = self.mediaDrag, !drag.isReturning,
                      let geometry = self.timelineDropGeometry, geometry.frame.contains(drag.location),
                      case let .timeline(_, pps) = geometry.mapping, pps > 0
                else { last = .now; continue }
                let now = ContinuousClock.now
                let elapsed = Double((now - last).components.attoseconds) / 1e18 + Double((now - last).components.seconds)
                last = now
                let left = Double(geometry.frame.minX + 40 - drag.location.x)
                let right = Double(drag.location.x - (geometry.frame.maxX - 40))
                let speed = MediaInsertMath.autoscrollSpeed(depth: max(left, right))
                guard speed > 0 else { continue }
                let delta = speed / Double(pps) * elapsed * (left > right ? -1 : 1)
                self.seek(to: self.currentTime + delta)
                self.moveMediaDrag(to: drag.location)
            }
        }
    }

    // MARK: - In Video (FS-12.09 §5)

    /// What of the library is in the video, in timeline order.
    var inVideoRows: [MediaUsage.Row] {
        MediaUsage.rows(in: recipe, totalDuration: totalDuration)
    }

    /// A row of In Video tapped: the playhead goes to the item's start and
    /// the item is selected. Where Media is a session, that is ✓ for Media
    /// first — the panel turns into the item's (FS-12.09 §5).
    func goToInVideoRow(_ row: MediaUsage.Row) {
        if activeToolPanel == .media { commitSession() }
        seek(to: row.start)
        switch row.kind {
        case .clip: selectClip(row.id)
        case .sticker: selectOverlay(row.id)
        }
    }

    // MARK: - Media single pick (FS-12.09 §5)

    /// What a single-pick Media panel is choosing for: a clip's
    /// replacement, or the photo behind fitted clips.
    enum MediaPickPurpose: Equatable {
        case replaceClip
        case backgroundImage
    }

    /// Media open in single-pick mode — the same grid, tabs and marks; one
    /// tap picks and closes. Nil otherwise. Never a session of its own:
    /// Replace stays inside the clip's ✕ / ✓, the background inside Video
    /// Settings.
    private(set) var mediaPickPurpose: MediaPickPurpose?

    /// Replace on a selected clip: pick its new media from Media.
    func beginReplacePick() {
        guard selectedClipID != nil else { return }
        mediaPickPurpose = .replaceClip
    }

    /// Video Settings' Image → Choose…: pick the background photo.
    func beginBackgroundImagePick() {
        mediaPickPurpose = .backgroundImage
    }

    /// Back without picking: nothing changes.
    func cancelMediaPick() {
        mediaPickPurpose = nil
    }

    /// The one tap of single-pick mode: the pick is used and Media closes.
    func pickSingleMedia(_ pick: VideoMediaPick) {
        guard let purpose = mediaPickPurpose else { return }
        mediaPickPurpose = nil
        switch purpose {
        case .replaceClip:
            replaceSelectedClip(with: pick)
        case .backgroundImage:
            guard pick.kind == .photo else { return }
            setBackgroundImage(pick.assetID)
        }
    }

    // MARK: - Media Select (FS-12.09 §5)

    /// The items picked in Media's Select, in the order they were picked;
    /// nil when Select is off. Session state: closing Media forgets it.
    private(set) var mediaSelection: [VideoMediaPick]?

    var isSelectingMedia: Bool { mediaSelection != nil }

    /// The Media panel is on its In Video tab — the footer then counts the
    /// uses instead of saying where a tap lands.
    var mediaShowsInVideo = false

    /// Select: on with nothing picked, or off dropping every pick.
    func toggleMediaSelecting() {
        mediaSelection = mediaSelection == nil ? [] : nil
    }

    /// A cell tapped while selecting: picked at the end, or unpicked — the
    /// rest renumber.
    func toggleMediaPick(_ pick: VideoMediaPick) {
        guard var picks = mediaSelection else { return }
        if let index = picks.firstIndex(where: { $0.assetID == pick.assetID }) {
            picks.remove(at: index)
        } else {
            picks.append(pick)
        }
        mediaSelection = picks
    }

    /// The 1-based number a picked item shows, nil if it is not picked.
    func mediaPickNumber(_ assetID: String) -> Int? {
        mediaSelection?.firstIndex { $0.assetID == assetID }.map { $0 + 1 }
    }

    /// Add (N): every pick in at the playhead in the order picked, as one
    /// step, and Select ends.
    func addSelectedMedia() {
        guard let picks = mediaSelection, !picks.isEmpty else { return }
        insertMedia(picks)
        mediaSelection = nil
    }

    /// Esc (FS-12.03b §5): ✓, never ✕ — an editor's Esc deselects, it
    /// does not undo. The keyboard shortcut calls this and nothing else.
    func pressEscape() {
        // FS-12.17b §3: in order — out of the frame trim as ✕ does, then
        // the shortcut list closes, then ✓ and deselect.
        if frameTrim != nil {
            cancelFrameTrim()
        } else if isShortcutListShown {
            closeShortcutList()
        } else {
            commitSession()
        }
    }

    /// Return (FS-12.17b §3): ✓ — the frame trim's, or the open session's.
    func pressReturn() {
        commitSession()
    }

    /// ✕: the project goes back to exactly what it was when the session
    /// began, every undo step the session made is forgotten — Redo cannot
    /// bring them back — and nothing is selected. With nothing changed it is
    /// only a deselect.
    func cancelSession() {
        // The frame trim is a session inside the clip's: ✕ ends it first,
        // the clip stays selected (FS-12.17 §3).
        if frameTrim != nil {
            cancelFrameTrim()
            return
        }
        guard let session else {
            deselectAll()
            return
        }
        self.session = nil
        endCompareWithLookPanel(session)
        // ✕ on the caption lane stops a run that is going (AC-11).
        if session.target == .captions { stopCaptionsForCancel() }
        history.rollback(to: session.checkpoint)
        deselectAll()
        if recipe != session.startRecipe {
            restore(session.startRecipe)
        }
    }

    func selectClip(_ id: UUID?) {
        guard let id else { clearSelection(); return }
        guard session?.target != .clip(id) else { return }
        endSession()
        deselectAll()
        selectedClipID = id
        beginSession(.clip(id))
    }

    func toggleClip(_ id: UUID) {
        if isSelectingClips {
            toggleGroupClip(id)
            return
        }
        guard !isLaneLocked(.video) else { return }
        // A tap on the clip whose edge is being trimmed is a finger near
        // its handle, not a deselect (FS-12.17 §3).
        guard frameTrim?.clipID != id else { return }
        selectClip(selectedClipID == id ? nil : id)
    }

    // MARK: - Multi-select (FS-12.11)

    /// The multi-select group, in timeline order. Screen state: never in
    /// the recipe, never saved. Empty when no group is open.
    private(set) var selectedClipIDs: [UUID] = []

    var isSelectingClips: Bool { !selectedClipIDs.isEmpty }

    /// What the group is: how many clips, how long, of which kinds.
    var groupSummary: VideoClipGroupEditing.Summary {
        VideoClipGroupEditing.summary(of: selectedClipIDs, in: recipe)
    }

    /// The footer's lines where it is narrow — the Duo's — "3 Clips" over
    /// "14.2s", no kinds; any other selection's lines as they are.
    var compactSessionFooterTitle: VideoItemTitle.Lines? {
        // "0:09.07 · −4 f" where the row is narrow (FS-12.17 §4).
        if let trim = frameTrimTitle(compact: true) { return trim }
        guard isSelectingClips else { return sessionFooterTitle }
        let summary = groupSummary
        return VideoItemTitle.Lines(
            name: VideoStudioCopy.clipCount(summary.count),
            detail: VideoStudioCopy.groupDetail(summary, includesKinds: false)
        )
    }

    /// A clip held for half a second and let go (FS-12.11 §4): whatever was
    /// open is kept, as ✓ keeps it, and a group of that one clip begins —
    /// its own session, so ✕ puts back the project as it is now.
    func enterClipSelection(_ id: UUID) {
        guard mode == .multiClip, recipe.clips.contains(where: { $0.id == id }) else { return }
        endSession()
        deselectAll()
        selectedClipIDs = [id]
        groupAnchor = id
        // The group's Look tiles write every clip in it (06c's Selected).
        lookTarget = .selected
        beginSession(.clipGroup)
    }

    /// The clip Shift-click ranges from: the last one clicked into the group.
    private var groupAnchor: UUID?

    /// ⌘A (FS-12.11 §4, FS-12.17b §3): every clip on the video lane into
    /// the multi-select group.
    func selectAllClips() {
        guard let first = recipe.clips.first, mode == .multiClip, !isLaneLocked(.video) else { return }
        enterClipSelection(first.id)
        selectedClipIDs = recipe.clips.map(\.id)
        groupAnchor = recipe.clips.last?.id
    }

    // MARK: Group commands (FS-12.11 §5) — each one undo step; a slider
    // drag is grouped by its caller, as for one clip.

    /// The speed the group's videos share; nil reads "Mixed".
    var groupSpeed: Double? { VideoClipGroupEditing.commonSpeed(of: selectedClipIDs, in: recipe) }

    /// Every video in the group to `speed`; the stills keep their length.
    func setGroupSpeed(_ speed: Double) {
        guard isSelectingClips else { return }
        VideoClipGroupEditing.setSpeed(speed, for: selectedClipIDs, in: &recipe)
        markEdited()
        schedulePreviewRebuild()
    }

    /// A Speed chip: one step for the whole group.
    func chooseGroupSpeed(_ speed: Double) {
        guard isSelectingClips, groupSpeed != speed else { return }
        pushUndo()
        setGroupSpeed(speed)
    }

    /// The group's speaker: muted only when every video in it is.
    var isGroupMuted: Bool { VideoClipGroupEditing.isMuted(selectedClipIDs, in: recipe) }
    var groupVolume: Double { VideoClipGroupEditing.volume(selectedClipIDs, in: recipe) }

    /// The speaker tapped: the whole group muted — or, when every video in
    /// it already is, unmuted. One step; the levels underneath are kept.
    func toggleGroupMuted() {
        guard isSelectingClips, groupSummary.hasVideo else { return }
        pushUndo()
        VideoClipGroupEditing.setMuted(!isGroupMuted, for: selectedClipIDs, in: &recipe)
        markEdited()
        applyAudioTier()
    }

    func setGroupVolume(_ volume: Double) {
        guard isSelectingClips else { return }
        VideoClipGroupEditing.setVolume(volume, for: selectedClipIDs, in: &recipe)
        markEdited()
        applyAudioTier()
    }

    /// One fade for the group, each clip held to half its length.
    func setGroupFade(_ seconds: Double, at end: ClipEnd) {
        guard isSelectingClips else { return }
        VideoClipGroupEditing.setFade(seconds, atStart: end == .start, for: selectedClipIDs, in: &recipe)
        markEdited()
        applyVideoTier()
    }

    func groupFade(at end: ClipEnd) -> Double? {
        VideoClipGroupEditing.commonFade(selectedClipIDs, atStart: end == .start, in: recipe)
    }

    /// Duplicate (FS-12.11 §5): copies of the group right after its last
    /// clip, in order, and the copies become the group. One step; the copies
    /// share their originals' loaded media, so nothing is decoded again.
    func duplicateGroup() {
        guard isSelectingClips else { return }
        var edited = recipe
        let pairs = VideoClipGroupEditing.duplicate(selectedClipIDs, in: &edited)
        guard !pairs.isEmpty else { return }
        for pair in pairs {
            if let source = sources[pair.original] { sources[pair.copy] = source }
            if let duration = measuredSourceDurations[pair.original] { measuredSourceDurations[pair.copy] = duration }
        }
        pushUndo()
        let clipsBefore = recipe.clips
        recipe = edited
        selectedClipIDs = pairs.map(\.copy)
        groupAnchor = pairs.last?.copy
        reconcileCaptions(from: clipsBefore)
        markEdited()
        schedulePreviewRebuild()
    }

    /// Move without a drag (FS-12.11 §6): a line at the boundary nearest
    /// the playhead; scrolling the timeline moves it, and its pill drops the
    /// group there. For VoiceOver and one-handed use. Screen state.
    private(set) var isPlacingGroup = false

    /// Where the group would land now: the boundary nearest the playhead.
    var placingBoundary: Int {
        VideoClipGroupEditing.nearestBoundary(to: currentTime, placements: clipPlacements)
    }

    /// The Move command: shows the line, or takes it away again.
    func toggleGroupPlacing() {
        guard isSelectingClips else { return }
        isPlacingGroup.toggle()
    }

    /// The pill tapped: the group goes to the line, one step, and the line
    /// goes away.
    func placeGroupAtLine() {
        guard isSelectingClips, isPlacingGroup else { return }
        isPlacingGroup = false
        moveClips(selectedClipIDs, toBoundary: placingBoundary)
    }

    /// Delete (FS-12.11 §5): the group goes, the rest close up, and the
    /// group ends as ✓ ends it — the delete is a step only Undo takes back.
    /// Every clip in the group is refused: a project keeps one.
    func deleteGroup() {
        guard isSelectingClips else { return }
        var edited = recipe
        guard VideoClipGroupEditing.delete(selectedClipIDs, in: &edited) else { return }
        pushUndo()
        let clipsBefore = recipe.clips
        recipe = edited
        clearSelection()
        if let boundary = editingTransitionIndex, !recipe.transitions.indices.contains(boundary) {
            editingTransitionIndex = nil
        }
        reconcileCaptions(from: clipsBefore)
        markEdited()
        schedulePreviewRebuild()
    }

    /// The motion the group shares; nil when the clips differ.
    var groupEffect: VideoClipEffect? { VideoClipGroupEditing.commonEffect(selectedClipIDs, in: recipe) }

    /// A Motion chip: every clip of the group, one step.
    func setGroupEffect(_ effect: VideoClipEffect) {
        guard isSelectingClips, groupEffect != effect else { return }
        pushUndo()
        VideoClipGroupEditing.setEffect(effect, for: selectedClipIDs, in: &recipe)
        markEdited()
        applyVideoTier()
    }

    /// What the group's Look row says: the shared look's name, "Whole
    /// video" when every clip follows the video's look, else "Mixed".
    var groupLookName: String {
        guard VideoClipGroupEditing.sharesLook(selectedClipIDs, in: recipe) else { return VideoStudioCopy.mixed }
        guard let clip = recipe.clips.first(where: { $0.id == selectedClipIDs.first }),
              let name = lookPillText(for: clip)
        else { return VideoStudioCopy.wholeVideo }
        return name
    }

    /// ⌘-click on a clip (FS-12.11 §4): in or out of the group, which
    /// begins with it if none is open.
    func commandClickClip(_ id: UUID) {
        guard isSelectingClips else {
            enterClipSelection(id)
            return
        }
        toggleGroupClip(id)
    }

    /// Shift-click: every clip from the last one clicked to this one joins
    /// the group — from the selected clip when one is selected alone.
    func shiftClickClip(_ id: UUID) {
        let anchor = isSelectingClips ? groupAnchor : selectedClipID
        guard let anchor, recipe.clips.contains(where: { $0.id == anchor }) else {
            commandClickClip(id)
            return
        }
        let range = VideoClipGroupEditing.range(from: anchor, to: id, in: recipe)
        if !isSelectingClips { enterClipSelection(anchor) }
        selectedClipIDs = VideoClipGroupEditing.ordered(selectedClipIDs + range, in: recipe)
        groupAnchor = id
    }

    /// A tap on a clip while a group is open adds it or takes it out. The
    /// last one out ends the group as ✓ does.
    func toggleGroupClip(_ id: UUID) {
        guard isSelectingClips, recipe.clips.contains(where: { $0.id == id }) else { return }
        if selectedClipIDs.contains(id) {
            selectedClipIDs.removeAll { $0 == id }
            if selectedClipIDs.isEmpty { commitSession() }
        } else {
            selectedClipIDs = VideoClipGroupEditing.ordered(selectedClipIDs + [id], in: recipe)
        }
        groupAnchor = id
    }

    func selectOverlay(_ id: UUID?) {
        guard let id else { clearSelection(); return }
        guard session?.target != .overlay(id) else { return }
        endSession()
        deselectAll()
        selectedOverlayID = id
        inspectorTextTool = .transform
        beginSession(.overlay(id))
    }

    func toggleOverlay(_ id: UUID) {
        guard !isLaneLocked(.overlay(overlayLaneAssignment[id] ?? 0)) else { return }
        selectOverlay(selectedOverlayID == id ? nil : id)
    }

    func selectMusic(_ id: UUID?) {
        guard let id else { clearSelection(); return }
        guard recipe.musicTracks.contains(where: { $0.id == id }) else { return }
        guard session?.target != .music(id) else { return }
        endSession()
        deselectAll()
        selectedMusicID = id
        beginSession(.music(id))
    }

    func toggleMusic(_ id: UUID) {
        guard !isLaneLocked(.music(musicLaneAssignment[id] ?? 0)) else { return }
        selectMusic(selectedMusicID == id ? nil : id)
    }

    // MARK: - Track headers

    /// Lanes the user has locked from the timeline's track headers.
    ///
    /// Session state, not recipe state: a lock is a guard against the wrong
    /// drag while cutting, the way it is in every NLE — it says nothing about
    /// how the project renders, so it has no business in a saved recipe or in
    /// the undo stack. A locked lane refuses selection and refuses every edit
    /// a timeline drag can start.
    private(set) var lockedLanes: Set<VideoTimelineLane> = []

    func isLaneLocked(_ lane: VideoTimelineLane) -> Bool { lockedLanes.contains(lane) }

    func toggleLaneLock(_ lane: VideoTimelineLane) {
        if lockedLanes.contains(lane) {
            lockedLanes.remove(lane)
        } else {
            lockedLanes.insert(lane)
            // A locked lane cannot stay selected, or the inspector goes on
            // offering edits the lane will refuse.
            switch lane {
            case .captions:
                if isCaptionLaneOpen { clearSelection() }
            case .video:
                if selectedClipID != nil { selectClip(nil) }
            case .overlay(let index):
                if let id = selectedOverlayID, overlayLaneAssignment[id] == index { selectOverlay(nil) }
            case .music(let index):
                if let id = selectedMusicID, musicLaneAssignment[id] == index { selectMusic(nil) }
            }
        }
    }

    /// Whether a clip is locked against edits, by the lane it sits in.
    private func isClipLocked(_: UUID) -> Bool { isLaneLocked(.video) }

    /// The volume the Video track's mute button restores. Zero is a setting a
    /// user can dial, so muting cannot be read off the volume alone.
    private var videoVolumeBeforeMute: Double = 1

    var isVideoTrackMuted: Bool { recipe.videoVolume <= 0 }

    func toggleVideoTrackMuted() {
        if isVideoTrackMuted {
            setVideoVolume(videoVolumeBeforeMute > 0 ? videoVolumeBeforeMute : 1)
        } else {
            videoVolumeBeforeMute = recipe.videoVolume
            setVideoVolume(0)
        }
    }

    /// Music volumes a lane's mute button restores, by track.
    private var musicVolumesBeforeMute: [UUID: Double] = [:]

    func musicTracks(inLane lane: Int) -> [MusicTrack] {
        let assignment = musicLaneAssignment
        return recipe.musicTracks.filter { assignment[$0.id] == lane }
    }

    func isMusicLaneMuted(_ lane: Int) -> Bool {
        let tracks = musicTracks(inLane: lane)
        return !tracks.isEmpty && tracks.allSatisfy { $0.volume <= 0 }
    }

    func toggleMusicLaneMuted(_ lane: Int) {
        let tracks = musicTracks(inLane: lane)
        guard !tracks.isEmpty else { return }
        let muting = !isMusicLaneMuted(lane)
        beginUndoGroup()
        for track in tracks {
            if muting {
                musicVolumesBeforeMute[track.id] = track.volume
                setMusicVolume(0, for: track.id)
            } else {
                let restored = musicVolumesBeforeMute[track.id] ?? 1
                setMusicVolume(restored > 0 ? restored : 1, for: track.id)
            }
        }
        endUndoGroup()
    }

    /// Restarts at the end instead of stopping — at In and Out when the
    /// In–Out range is set (FS-12.17b §5). Session state: it is how the
    /// user is watching the project, not part of the project.
    var loopsPlayback = false {
        didSet { syncLoopBoundary() }
    }

    /// The library video the pointer is skimming (FS-12.17b §6), and the
    /// frame under it.
    var skim: VideoSkim?
    var skimImage: CGImage?
    @ObservationIgnored var skimThumbnail: CGImage?
    @ObservationIgnored var skimThrottle = VideoSkimMath.Throttle()
    @ObservationIgnored var skimTask: Task<Void, Never>?
    @ObservationIgnored var skimFlushTask: Task<Void, Never>?
    @ObservationIgnored lazy var skimSource = VideoSkimFrameSource()

    /// The keyboard's shortcut list is open on the phone or the Duo
    /// (FS-12.17b §4). Esc closes it before it deselects.
    var isShortcutListShown = false
    /// The Duo's inner display shows the list as a card over the studio,
    /// not in the panel's place (board F6_DI_Keyboard). Set by the screen
    /// from its window class.
    var shortcutListIsOverlay = false
    /// The list is up because ⌘ is held: letting go closes the inner
    /// display's card (§4).
    var isShortcutListFromHold = false

    /// The list stands in the panel's place — phone, Duo cover.
    var isShortcutListInPanel: Bool { isShortcutListShown && !shortcutListIsOverlay }

    /// Something in the studio is being typed in (FS-12.17b §3): only ⌘
    /// keys answer, so "jim k" goes into the field and not to the
    /// transport. Set by `VideoTextInputMonitor`.
    var isTypingText = false
    /// Sheets and alerts a panel opens over the studio (Save Look, the
    /// look import report, a server export): every key is silent under
    /// them (§3). The screen's own sheets it knows itself.
    var nestedModalCount = 0

    /// Puts the player's turn-back point at Out while Loop is on and an
    /// Out is set; none otherwise (the end of the item does it).
    func syncLoopBoundary() {
        if let loopBoundaryObserver { player?.removeTimeObserver(loopBoundaryObserver) }
        loopBoundaryObserver = nil
        guard loopsPlayback, let player, let out = recipe.outPoint, out < totalDuration - 0.05 else { return }
        let time = NSValue(time: VideoCompositionBuilder.time(out))
        loopBoundaryObserver = player.addBoundaryTimeObserver(forTimes: [time], queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.loopsPlayback, self.isPlaying, !self.isScrubbing else { return }
                self.seek(to: self.recipe.inOutRange.loopStart)
            }
        }
    }

    /// Ends whatever is open keeping it (= ✓) and deselects: an empty
    /// stretch of timeline, the frame while paused, the grabber, Esc,
    /// Return, Back (FS-12.04 §5).
    func clearSelection() {
        endSession()
        deselectAll()
    }

    /// Deselects everything (keeping what it changed) and opens a tool
    /// panel as a session of its own, or closes the open one with `nil`.
    /// Closing keeps what the panel changed (FS-12.04 §4).
    func showToolPanel(_ panel: VideoToolPanel?) {
        endSession()
        deselectAll()
        guard let panel else { return }
        activeToolPanel = panel
        beginSession(.tool(panel.rawValue))
    }

    /// A tool cell tapped: opens its panel, or closes it if it is the one
    /// open — "tap the open cell again" is close and keep.
    func toggleToolPanel(_ panel: VideoToolPanel) {
        showToolPanel(activeToolPanel == panel ? nil : panel)
    }

    /// True whenever the contextual bottom sheet should be up: something is
    /// selected, or a project-wide tool is open.
    var presentsSheet: Bool {
        inspectorTarget != .none || activeToolPanel != nil || isShortcutListInPanel
    }

    /// The clip currently under the playhead — the target for playhead-relative
    /// commands (Split, Freeze) issued from the inspector command band.
    var clipIndexUnderPlayhead: Int? {
        VideoTimelineMath.clipIndex(at: currentTime, placements: clipPlacements)
    }

    func fitToWindow() {
        fitToWindowToken &+= 1
    }

    /// A ⌘+ or ⌘− the timeline has yet to apply (FS-12.17b §3). The zoom
    /// stays the timeline's own state — a pinch writes it sixty times a
    /// second — so the key only asks, as Fit does.
    struct ZoomStepRequest: Equatable {
        var serial = 0
        var zoomsIn = true
    }

    private(set) var zoomStepRequest = ZoomStepRequest()

    func stepZoom(zoomsIn: Bool) {
        zoomStepRequest = ZoomStepRequest(serial: zoomStepRequest.serial &+ 1, zoomsIn: zoomsIn)
    }

    /// Where each clip sits on the timeline, honoring the per-boundary
    /// transition overlaps — the single source of truth the track rows and
    /// the builder share.
    var clipPlacements: [VideoTimelineMath.Placement] {
        let durations = recipe.clips.map(\.effectiveDuration)
        let overlaps = VideoTimelineMath.effectiveOverlaps(
            requested: recipe.transitions.map(\.requestedOverlap),
            durations: durations
        )
        return VideoTimelineMath.placements(durations: durations, overlaps: overlaps)
    }

    // MARK: - Timeline lanes

    /// Which lane each overlay (text and sticker alike) draws in, above the
    /// video track. Overlays with no explicit end run to the end of the video.
    var overlayLaneAssignment: [UUID: Int] {
        let total = totalDuration
        return TimelineLaneLayout.assignLanes(recipe.overlays.map { overlay in
            TimelineLaneLayout.Item(
                id: overlay.id,
                start: overlay.start,
                end: overlay.start + (overlay.duration ?? max(0.1, total - overlay.start))
            )
        })
    }

    var overlayLaneCount: Int {
        max(1, TimelineLaneLayout.laneCount(for: overlayLaneAssignment))
    }

    /// Which lane each music track draws in, below the video track.
    var musicLaneAssignment: [UUID: Int] {
        TimelineLaneLayout.assignLanes(recipe.musicTracks.map { music in
            TimelineLaneLayout.Item(id: music.id, start: music.start, end: music.end)
        })
    }

    var musicLaneCount: Int {
        max(1, TimelineLaneLayout.laneCount(for: musicLaneAssignment))
    }

    // MARK: - Load

    func load() async {
        phase = .loading
        isLoadingSources = true
        defer { isLoadingSources = false }
        let loaded = await service.loadSources(for: recipe.clips, maximumStillSize: recipe.canvasSize())
        guard !isClosed, !Task.isCancelled else { return }
        guard !loaded.sources.isEmpty else {
            phase = .failed(String(localized: "Couldn't load the selected items."))
            return
        }
        sources = loaded.sources
        // Seed video trim windows with the resolved source durations.
        for index in recipe.clips.indices {
            let clip = recipe.clips[index]
            if clip.kind == .video, let duration = loaded.durations[clip.id] {
                measuredSourceDurations[clip.id] = duration
                recipe.clips[index].sourceDuration = duration
                if recipe.clips[index].trimEnd == nil {
                    recipe.clips[index].trimEnd = duration
                }
            }
        }
        // A clip whose media has not come down (an iCloud original with no
        // network) stays, as an unavailable clip that keeps its place and its
        // length (FS-12.04 §7); the banner says so. Only a clip whose asset
        // is gone from the library is left out — and said.
        let droppedCount = recipe.clips.count(where: { sources[$0.id] == nil })
        clipsLeftOutAtLoad = recipe.clips.enumerated()
            .filter { sources[$0.element.id] == nil }
            .map { (index: $0.offset, clip: $0.element) }
        recipe.clips.removeAll { sources[$0.id] == nil }
        if droppedCount > 0 {
            errorMessage = droppedCount == 1
                ? String(localized: "One clip couldn't be loaded and was left out. It may still be in iCloud — check your connection and add it again.")
                : String(localized: "\(droppedCount) clips couldn't be loaded and were left out. They may still be in iCloud — check your connection and add them again.")
        }
        recipe.syncTransitionsWithClips()
        reloadWaveforms()
        // A session opened before the media was measured (a single video
        // opens with its clip selected) starts from the measured project, so
        // ✕ with nothing changed changes nothing.
        if let open = session {
            var refreshed = VideoEditSession(target: open.target, startRecipe: recipe, checkpoint: open.checkpoint)
            refreshed.isCollapsed = open.isCollapsed
            session = refreshed
        }
        await rebuildPreview()
        phase = .ready
    }

    /// Loads the media of `clips` again — Retry for clips Auto Captions
    /// could not read (FS-12.14 AC-13) — and answers the ones now readable.
    func reloadSources(for clips: [VideoClip]) async -> [UUID] {
        guard !clips.isEmpty else { return [] }
        let loaded = await service.loadSources(for: clips, maximumStillSize: recipe.canvasSize())
        guard !isClosed else { return [] }
        var readable: [UUID] = []
        for (id, source) in loaded.sources {
            sources[id] = source
            if case .unavailable = source { continue }
            readable.append(id)
        }
        return recipe.clips.map(\.id).filter { readable.contains($0) }
    }

    func close() {
        isClosed = true
        itemStatusObservation = nil
        trackingTask?.cancel()
        // A studio closed some other way than Back (its presenter went
        // away) still writes the change it was waiting to write. The task
        // keeps the model alive until it has.
        if drafts?.isSavePending == true {
            Task { await self.saveDraftNow() }
        }
        if let backgroundObserver {
            appNotifications.removeObserver(backgroundObserver)
            self.backgroundObserver = nil
        }
        rebuildTask?.cancel()
        // The Photos write is not stopped half way: the video lands, and
        // Video Projects records it (a cancel there would hide a save).
        if exportState != .saving { exportTask?.cancel() }
        dropImportTask?.cancel()
        for task in waveformTasks.values { task.cancel() }
        waveformTasks.removeAll()
        beats.cancelAll()
        ducking.cancelAll()
        captions.cancel()
        detachObservers()
        player?.pause()
        player = nil
        playerItem = nil
        if isAudioSessionActive {
            VideoAudioSession.deactivate()
            isAudioSessionActive = false
        }
        service.setServerFiles([:])
        service.cleanupSession()
        // A closed studio may stay alive a while for the external screen's
        // last frame (FS-26 §4, row 28i): what only the open studio draws goes.
        waveformsByURL = [:]
        skimThumbnail = nil
        skimImage = nil
    }

    // MARK: - Transport

    func togglePlayback() {
        guard let player else { return }
        endShuttle(player)
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if !isAudioSessionActive {
                VideoAudioSession.activate()
                isAudioSessionActive = true
            }
            // Playing, the frame is the project's again (FS-12.17b §6).
            endSkim()
            if loopsPlayback, !recipe.inOutRange.isEmpty {
                // Loop inside In–Out: outside it, Play starts at In (§5).
                let start = recipe.inOutRange.loopPlayStart(from: currentTime, totalDuration: totalDuration)
                if abs(start - currentTime) > 0.001 { seek(to: start) }
            } else if currentTime >= totalDuration - 0.05 {
                player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.play()
            isPlaying = true
        }
    }

    // MARK: Shuttle — J / K / L (FS-12.17b §3)

    /// The rate the keys set: 0 when they have not (Space plays at 1×),
    /// 2 or 4 forward, negative backward.
    private(set) var shuttleRate: Float = 0
    @ObservationIgnored private var reverseStepTask: Task<Void, Never>?

    func shuttle(_ key: VideoShuttle.Key) {
        let current: Float = isPlaying ? (shuttleRate == 0 ? 1 : shuttleRate) : 0
        let rate = VideoShuttle.rate(after: key, from: current)
        guard let player else {
            shuttleRate = rate == 1 ? 0 : rate
            return
        }
        reverseStepTask?.cancel()
        reverseStepTask = nil
        guard rate != 0 else {
            endShuttle(player)
            player.pause()
            isPlaying = false
            return
        }
        if !isAudioSessionActive {
            VideoAudioSession.activate()
            isAudioSessionActive = true
        }
        shuttleRate = rate == 1 ? 0 : rate
        // 2× keeps its pitch; 4× and backwards play silent.
        playerItem?.audioTimePitchAlgorithm = .timeDomain
        player.isMuted = VideoShuttle.isMuted(rate)
        if rate < 0, playerItem?.canPlayReverse != true {
            // The item cannot play backwards: the playhead steps back 15
            // times a second instead, silent (§7).
            player.pause()
            isPlaying = true
            let step = Double(-rate) / VideoShuttle.reverseStepsPerSecond
            reverseStepTask = Task { @MainActor [weak self] in
                while !Task.isCancelled, let self, self.currentTime > 0 {
                    self.seek(to: max(0, self.currentTime - step))
                    try? await Task.sleep(for: .milliseconds(Int(1000 / VideoShuttle.reverseStepsPerSecond)))
                }
                guard !Task.isCancelled, let self else { return }
                self.isPlaying = false
                self.shuttleRate = 0
            }
            return
        }
        if rate > 0, currentTime >= totalDuration - 0.05 {
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.rate = rate
        isPlaying = true
    }

    /// Back to plain playback: sound on, no shuttle.
    private func endShuttle(_ player: AVPlayer) {
        reverseStepTask?.cancel()
        reverseStepTask = nil
        shuttleRate = 0
        player.isMuted = false
    }

    /// The project's frame grid — Video Settings' frame rate (FS-12.17b §3).
    var frameGrid: VideoFrameGrid { VideoFrameGrid(recipe.frameRate) }

    /// Back / Forward a Frame, ⇧← / ⇧→: `count` frames of the project,
    /// landing on its grid.
    func stepFrames(_ count: Int) {
        seek(to: frameGrid.step(from: currentTime, by: count))
    }

    func seek(to seconds: Double) {
        currentTime = min(max(seconds, 0), totalDuration)
        player?.seek(
            to: VideoCompositionBuilder.time(currentTime),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    // MARK: - Timeline scrubbing

    func beginScrub() {
        if isPlaying {
            player?.pause()
            isPlaying = false
        }
        isScrubbing = true
    }

    /// Continuous scrub updates: `currentTime` follows the finger instantly;
    /// the actual player seeks self-pace behind an in-flight gate so the
    /// composition decodes as fast as it can without a seek pile-up.
    /// `exact` — at Frame zoom — seeks with no tolerance: ±0.05 s is wider
    /// than a frame, and the viewer would show the wrong one (FS-12.17 §6).
    func scrub(to seconds: Double, exact: Bool = false) {
        let clamped = min(max(seconds, 0), totalDuration)
        currentTime = clamped
        guard let player else { return }
        if isSeekInFlight {
            pendingScrubTime = clamped
            pendingScrubIsExact = exact
            return
        }
        isSeekInFlight = true
        let tolerance = exact ? CMTime.zero : CMTime(value: 30, timescale: 600)
        player.seek(
            to: VideoCompositionBuilder.time(clamped),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSeekInFlight = false
                if let pending = self.pendingScrubTime {
                    self.pendingScrubTime = nil
                    self.scrub(to: pending, exact: self.pendingScrubIsExact)
                }
            }
        }
    }

    /// Puts the playhead back after a drag that moved it for a preview,
    /// holding off the time observer until the seek has landed — otherwise
    /// a frame reported from the preview's last position overwrites it.
    private func settlePlayhead(at seconds: Double, rebuildFollows: Bool) {
        pendingScrubTime = nil
        currentTime = min(max(seconds, 0), totalDuration)
        // When the edit that ends the drag rebuilds the preview, the new item
        // must start here — not wherever the preview's last frame left the
        // old one (measured: 0.5 s after a 0.46 s edge drag from 0). With no
        // rebuild coming the request is cleared, so a later unrelated
        // rebuild does not jump back here.
        resumeTimeAfterRebuild = rebuildFollows ? currentTime : nil
        guard let player else {
            isScrubbing = false
            return
        }
        isScrubbing = true
        settleToken += 1
        let token = settleToken
        player.seek(
            to: VideoCompositionBuilder.time(currentTime),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] finished in
            // Only the newest settle, and only once it has landed: a seek
            // superseded by a newer one must not release the observer early.
            Task { @MainActor [weak self] in
                guard let self, finished, token == self.settleToken else { return }
                self.isScrubbing = false
            }
        }
    }

    private var settleToken = 0

    func endScrub(at seconds: Double) {
        pendingScrubTime = nil
        isScrubbing = false
        seek(to: seconds)
    }

    // MARK: - Undo / redo

    /// Whole-recipe snapshots with numbered steps (`VideoEditHistory`).
    private(set) var history = VideoEditHistory()

    /// Snapshot the recipe before a discrete mutation. Slider drags snapshot
    /// once per gesture via `beginUndoGroup`/`endUndoGroup`.
    func pushUndo() {
        history.push(recipe)
    }

    func beginUndoGroup() {
        history.beginGroup(recipe)
    }

    /// A VoiceOver swipe on an adjustable control is about to change the
    /// project: a burst of swipes on one control is one undo step, as one
    /// drag is (FS-12.04 §5). `key` names the control.
    func noteAccessibilityAdjust(_ key: String, at now: Date = .now) {
        // The open item or tool is part of the control's name: Volume on
        // clip 1 and Volume on clip 2 are two controls, two steps.
        let scope = session.map { String(describing: $0.target) } ?? "none"
        history.pushAdjustment(recipe, key: "\(scope)|\(key)", at: now)
    }

    func endUndoGroup() {
        history.endGroup()
    }

    /// Takes the newest step back out of the history, when it is still
    /// `sequence` — a lane the run heard nothing for (FS-12.14 AC-14).
    func takeBackStep(_ sequence: Int) -> VideoProjectRecipe? {
        history.takeBack(sequence)
    }

    /// Changes every undo and redo snapshot without adding a step (plan K4).
    func patchHistory(_ change: (inout VideoProjectRecipe) -> Void) {
        history.patchSnapshots(change)
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    /// One step back. Stepping past the start of the open session ends it
    /// — kept, as ✓ keeps — and deselects (FS-12.04 §5).
    func undo() {
        if let session, let newest = history.newestSequence, newest < session.checkpoint {
            endSession()
            deselectAll()
        }
        dropFrameTrim()
        guard let previous = history.undo(from: recipe) else { return }
        restore(previous)
    }

    func redo() {
        dropFrameTrim()
        guard let next = history.redo(from: recipe) else { return }
        restore(next)
    }

    /// Undo or Redo while trimming: the trim was measured from a clip the
    /// step is about to replace, so it goes, unwritten.
    private func dropFrameTrim() {
        guard frameTrim != nil else { return }
        frameTrim = nil
        isFrameTrimHolding = false
        frameTrimFrames.clear()
    }

    /// Source lengths the media turned out to have, by clip or track id.
    /// They are measured once, at load, and written into the recipe; a
    /// snapshot taken before that write lacks them, so every restore puts
    /// them back rather than leaving a clip that cannot be trimmed.
    private var measuredSourceDurations: [UUID: Double] = [:]

    private func restore(_ snapshot: VideoProjectRecipe) {
        history.endGroup()
        var restored = snapshot
        // Where it exports to is not an edit (FS-12.16 §6, plan K5): Undo of
        // a colour change must not quietly change the preset.
        restored.exportTarget = recipe.exportTarget
        restored.exportFraming = recipe.exportFraming
        // Nor is the In–Out range (FS-12.17b §5): Undo of a cut must not
        // take away the In the user just set.
        restored.inOutRange = recipe.inOutRange
        for index in restored.clips.indices where restored.clips[index].sourceDuration == nil {
            guard let duration = measuredSourceDurations[restored.clips[index].id] else { continue }
            restored.clips[index].sourceDuration = duration
            if restored.clips[index].trimEnd == nil { restored.clips[index].trimEnd = duration }
        }
        for index in restored.musicTracks.indices where restored.musicTracks[index].sourceDuration == nil {
            guard let duration = measuredSourceDurations[restored.musicTracks[index].id] else { continue }
            restored.musicTracks[index].sourceDuration = duration
            if restored.musicTracks[index].trimEnd == nil { restored.musicTracks[index].trimEnd = duration }
        }
        let changed = restored != recipe
        recipe = restored
        if let selectedClipID, !recipe.clips.contains(where: { $0.id == selectedClipID }) {
            self.selectedClipID = nil
        }
        // A clip the step took away leaves the group (FS-12.11 §8).
        if isSelectingClips {
            selectedClipIDs = VideoClipGroupEditing.ordered(selectedClipIDs, in: recipe)
        }
        if let selectedOverlayID, !recipe.overlays.contains(where: { $0.id == selectedOverlayID }) {
            self.selectedOverlayID = nil
        }
        if let selectedMusicID, !recipe.musicTracks.contains(where: { $0.id == selectedMusicID }) {
            self.selectedMusicID = nil
        }
        // Undone past the lane's making: the lane is gone and so is the run
        // that was filling it (plan K4); its panel closes with it.
        if recipe.captions == nil {
            captions.cancel()
            if isCaptionLaneOpen, captions.status == .idle {
                endSession()
                deselectAll()
            }
        } else if let id = selectedCaptionID, recipe.captions?.cues.contains(where: { $0.id == id }) != true {
            selectedCaptionID = nil
        }
        if inspectorTarget == .none, activeToolPanel == nil, session?.target.isItem == true {
            endSession()
        }
        if let index = editingTransitionIndex, !recipe.transitions.indices.contains(index) {
            editingTransitionIndex = nil
        }
        guard changed else { return }
        markEdited()
        reloadWaveforms()
        // Always the structural tier: a snapshot can differ in any dimension,
        // and the 300 ms debounce keeps repeated undos cheap.
        schedulePreviewRebuild()
    }

    // MARK: - Structural edits (full rebuild)

    /// Moves clips to a boundary (FS-12.11 §6) — a group, or one clip on
    /// its own — as one undo step. The boundaries left follow their two
    /// clips: a pair that stays together keeps its transition, every new
    /// one is a cut. A drop that changes nothing adds no step.
    @discardableResult
    func moveClips(_ ids: [UUID], toBoundary index: Int) -> Bool {
        guard !isLaneLocked(.video) else { return false }
        var edited = recipe
        guard VideoClipGroupEditing.move(ids, toBoundary: index, in: &edited) else { return false }
        pushUndo()
        recipe = edited
        if isSelectingClips { selectedClipIDs = VideoClipGroupEditing.ordered(selectedClipIDs, in: recipe) }
        markEdited()
        schedulePreviewRebuild()
        return true
    }

    func setPhotoDuration(_ duration: Double, for clipID: UUID) {
        guard !isClipLocked(clipID) else { return }
        guard let index = recipe.clips.firstIndex(where: { $0.id == clipID }) else { return }
        recipe.clips[index].photoDuration = min(
            max(duration, VideoClip.photoDurationRange.lowerBound),
            VideoClip.photoDurationRange.upperBound
        )
        markEdited()
        schedulePreviewRebuild()
    }

    func setTrim(start: Double, end: Double, for clipID: UUID) {
        guard !isClipLocked(clipID) else { return }
        guard let index = recipe.clips.firstIndex(where: { $0.id == clipID }),
              let sourceDuration = recipe.clips[index].sourceDuration
        else { return }
        let clamped = VideoTimelineMath.clampedTrim(
            start: start,
            end: end,
            sourceDuration: sourceDuration
        )
        recipe.clips[index].trimStart = clamped.start
        recipe.clips[index].trimEnd = clamped.end
        markEdited()
        schedulePreviewRebuild()
    }

    func setTransition(_ transition: VideoBoundaryTransition, at boundaryIndex: Int) {
        guard recipe.transitions.indices.contains(boundaryIndex) else { return }
        var clamped = transition
        clamped.duration = min(
            max(clamped.duration, VideoBoundaryTransition.durationRange.lowerBound),
            VideoBoundaryTransition.durationRange.upperBound
        )
        recipe.transitions[boundaryIndex] = clamped
        markEdited()
        schedulePreviewRebuild()
    }

    /// Convenience for an "apply to all boundaries" control.
    func setAllTransitions(_ transition: VideoBoundaryTransition) {
        for index in recipe.transitions.indices {
            recipe.transitions[index] = transition
        }
        markEdited()
        schedulePreviewRebuild()
    }

    /// Deletes a clip as one undo step, whoever asks — the panel's Delete,
    /// the transport's ⋯ menu, a key. The clips after it close up (the track
    /// holds no gaps), and deleting the selected clip ends its session the
    /// way ✓ does (FS-12.04 §5): the delete is a step Undo can take back.
    func deleteClip(_ clipID: UUID) {
        // The boundaries left follow their two clips (FS-12.11 §6): the one
        // the delete makes is a straight cut, not the next transition slid
        // along — the same rule as a group's Delete and every Move.
        var edited = recipe
        guard VideoClipGroupEditing.delete([clipID], in: &edited) else { return }
        pushUndo()
        let clipsBefore = recipe.clips
        recipe = edited
        if selectedClipID == clipID { clearSelection() }
        if isSelectingClips {
            selectedClipIDs = VideoClipGroupEditing.ordered(selectedClipIDs, in: recipe)
            if selectedClipIDs.isEmpty { clearSelection() }
        }
        if let boundary = editingTransitionIndex,
           !recipe.transitions.indices.contains(boundary) {
            editingTransitionIndex = nil
        }
        reconcileCaptions(from: clipsBefore)
        markEdited()
        schedulePreviewRebuild()
    }

    /// Adds a bed starting at the playhead and selects it. The source's length
    /// resolves asynchronously and seeds the trim window.
    func addMusicTrack(source: MusicSource) {
        var music = MusicTrack(source: source)
        music.start = max(0, min(currentTime, max(0, totalDuration - MusicTrack.minimumDuration)))
        beginAddSession(.music(music.id))
        pushUndo()
        recipe.musicTracks.append(music)
        selectedMusicID = music.id
        markEdited()
        resolveMusicDuration(for: music.id)
        loadWaveform(for: music.id)
        schedulePreviewRebuild()
    }

    func removeMusicTrack(_ id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        let removed = recipe.musicTracks.remove(at: index)
        if selectedMusicID == id { clearSelection() }
        // A bed deleted mid-analysis stops it — unless another bed plays the
        // same file (FS-12.12 §4).
        if let url = musicURL(for: removed.source),
           !recipe.musicTracks.contains(where: { musicURL(for: $0.source) == url }) {
            beats.cancel(url)
        }
        waveformTasks[id]?.cancel()
        waveformTasks[id] = nil
        musicWaveforms[id] = nil
        markEdited()
        schedulePreviewRebuild()
    }

    /// Swaps the audio behind a bed, keeping where it sits but resetting the
    /// trim window to the new source.
    func replaceMusicTrack(_ id: UUID, source: MusicSource) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        recipe.musicTracks[index].source = source
        recipe.musicTracks[index].trimStart = 0
        recipe.musicTracks[index].trimEnd = nil
        recipe.musicTracks[index].sourceDuration = nil
        musicWaveforms[id] = nil
        markEdited()
        resolveMusicDuration(for: id)
        loadWaveform(for: id)
        schedulePreviewRebuild()
    }

    func setMusicStart(_ start: Double, for id: UUID) {
        guard !isLaneLocked(.music(musicLaneAssignment[id] ?? 0)) else { return }
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        recipe.musicTracks[index].start = max(
            0,
            min(start, max(0, totalDuration - MusicTrack.minimumDuration))
        )
        markEdited()
        schedulePreviewRebuild()
    }

    func setMusicTrim(start: Double, end: Double, for id: UUID) {
        guard !isLaneLocked(.music(musicLaneAssignment[id] ?? 0)) else { return }
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }),
              let sourceDuration = recipe.musicTracks[index].sourceDuration
        else { return }
        let trimmed = VideoTimelineMath.clampedTrim(
            start: start,
            end: end,
            sourceDuration: sourceDuration
        )
        recipe.musicTracks[index].trimStart = trimmed.start
        recipe.musicTracks[index].trimEnd = trimmed.end
        markEdited()
        schedulePreviewRebuild()
    }

    /// Head trim: the window slides in the source and on the timeline together,
    /// so the audio under the untouched tail never shifts. One undo step.
    func trimMusicHead(by delta: Double, for id: UUID) {
        guard let music = recipe.musicTracks.first(where: { $0.id == id }),
              let sourceDuration = music.sourceDuration
        else { return }
        let end = music.trimEnd ?? sourceDuration
        let lowerBound = max(-music.trimStart, -music.start)
        let upperBound = end - music.trimStart - MusicTrack.minimumDuration
        guard upperBound >= lowerBound else { return }
        let applied = min(max(delta, lowerBound), upperBound)
        guard abs(applied) > 0.0005 else { return }
        beginUndoGroup()
        setMusicTrim(start: music.trimStart + applied, end: end, for: id)
        setMusicStart(music.start + applied, for: id)
        endUndoGroup()
    }

    func importMusic(from pickedURL: URL) {
        do {
            let copied = try service.copyImportedMusic(from: pickedURL)
            addMusicTrack(source: .imported(
                url: copied,
                displayName: pickedURL.deletingPathExtension().lastPathComponent
            ))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resolveMusicDuration(for id: UUID) {
        guard let music = recipe.musicTracks.first(where: { $0.id == id }) else { return }
        let source = music.source
        Task { [weak self] in
            guard let self else { return }
            guard let duration = await service.loadAudioDuration(for: source) else { return }
            // A newer Replace may have changed the song since this started.
            guard !isClosed, recipe.musicTracks.first(where: { $0.id == id })?.source == source else { return }
            measuredSourceDurations[id] = duration
            guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
            recipe.musicTracks[index].sourceDuration = duration
            if recipe.musicTracks[index].trimEnd == nil {
                recipe.musicTracks[index].trimEnd = duration
            }
            schedulePreviewRebuild()
        }
    }

    func rotateClockwise() {
        recipe.quarterTurns = (recipe.quarterTurns + 1) % 4
        markEdited()
        schedulePreviewRebuild()
    }

    // MARK: - Structural edits (Turn 2)

    /// Output canvas shape — changes `renderSize`, so a full rebuild.
    /// The frame's ratio (FS-12.10): a video-composition edit — the frame
    /// changes on the next frame, no rebuild (FS-12.01 §8, plan T-2).
    func setAspect(_ aspect: VideoAspect) {
        guard recipe.aspect != aspect else { return }
        pushUndo()
        recipe.aspect = aspect
        markEdited()
        applyVideoTier()
    }

    /// Fit on the background, or Fill (Crop): one undo step, the video tier.
    func setFraming(_ framing: VideoFraming) {
        guard recipe.framing != framing else { return }
        pushUndo()
        recipe.framing = framing
        markEdited()
        applyVideoTier()
    }

    func setSpeed(_ speed: Double, for clipID: UUID) {
        guard let index = recipe.clips.firstIndex(where: { $0.id == clipID }),
              recipe.clips[index].kind == .video
        else { return }
        recipe.clips[index].speed = min(
            max(speed, VideoClip.speedRange.lowerBound),
            VideoClip.speedRange.upperBound
        )
        markEdited()
        schedulePreviewRebuild()
    }

    /// Split the clip under the playhead in two at the current time. Children
    /// share the parent's already-loaded source.
    func splitClipUnderPlayhead() {
        let placements = clipPlacements
        guard let index = VideoTimelineMath.clipIndex(at: currentTime, placements: placements),
              index < placements.count
        else { return }
        let localTime = currentTime - placements[index].start
        guard let (first, second) = VideoSplitMath.split(
            recipe.clips[index], atLocalTime: localTime
        ) else { return }
        // Split is a structural edit, like Delete: ✓ for the selected clip
        // first, then the cut, then a new session on the right half — whose
        // ✕ cannot take the cut back (FS-12.04b §4).
        if session?.target.isItem == true { endSession() }
        pushUndo()
        let clipsBefore = recipe.clips
        if let source = sources[recipe.clips[index].id] {
            sources[first.id] = source
            sources[second.id] = source
        }
        recipe.clips.replaceSubrange(index...index, with: [first, second])
        recipe.syncTransitionsWithClips()
        selectClip(second.id)
        reconcileCaptions(from: clipsBefore)
        markEdited()
        schedulePreviewRebuild()
    }

    /// Whether the transport's Delete can act: a clip is under the playhead,
    /// it is not the project's last, and the video lane is not locked.
    var canDeleteClipUnderPlayhead: Bool {
        recipe.clips.count > 1 && clipIndexUnderPlayhead != nil && !isLaneLocked(.video)
    }

    /// The transport's Delete (FS-12.03b §2): the clip **under the playhead**,
    /// whatever is selected — the selected item has its own Delete in its
    /// command row. A selection still open is kept first (✓), as Split does.
    func deleteClipUnderPlayhead() {
        guard canDeleteClipUnderPlayhead, let index = clipIndexUnderPlayhead, index < recipe.clips.count else { return }
        let id = recipe.clips[index].id
        if session?.target.isItem == true, selectedClipID != id { endSession() }
        deleteClip(id)
    }

    /// Throw away everything in the clip under the playhead **before** the
    /// playhead, or everything **after** it.
    ///
    /// Resolve's Cut page puts exactly this pair on the left of its transport
    /// row — Trim Start to Playhead and Trim End to Playhead — because the
    /// commonest trim is not "set both ends", it is "lose the run-up" or
    /// "lose the tail", and it wants one tap. ShotDex had only the two-ended
    /// Duration/Trim sliders in the panel.
    ///
    /// On a still it moves `photoDuration`; on a video it moves the trim
    /// window. Either way the clip keeps its place on the track and the rest
    /// of the project shifts to follow, which is what `clipPlacements`
    /// already does for every other length change.
    func trimToPlayhead(_ end: ClipEnd) {
        guard let index = VideoTimelineMath.clipIndex(at: currentTime, placements: clipPlacements) else { return }
        applyTrimToPlayhead(end, clipAt: index)
    }

    /// Applies `VideoClipTrimMath` to the clip at `index` as one undo step.
    /// Returns why nothing happened, when nothing did.
    @discardableResult
    private func applyTrimToPlayhead(_ end: ClipEnd, clipAt index: Int) -> VideoClipTrimMath.Unavailable? {
        let placements = clipPlacements
        guard index < placements.count, index < recipe.clips.count, !isLaneLocked(.video) else {
            return .playheadOutsideClip
        }
        let outcome = VideoClipTrimMath.trimToPlayhead(
            recipe.clips[index],
            end: end == .start ? .start : .end,
            localTime: currentTime - placements[index].start
        )
        switch outcome {
        case .unavailable(let reason):
            return reason
        case .duration(let kept):
            pushUndo()
            recipe.clips[index].photoDuration = kept
        case .trim(let start, let finish):
            pushUndo()
            recipe.clips[index].trimStart = start
            recipe.clips[index].trimEnd = finish
        }
        markEdited()
        schedulePreviewRebuild()
        return nil
    }

    /// Which end of a clip a command acts on.
    enum ClipEnd { case start, end }

    /// Why the Trim chips cannot act on the selected clip right now — the
    /// playhead is outside it or on its edge (FS-12.05 AC-7) — or nil.
    var trimChipsUnavailable: VideoClipTrimMath.Unavailable? {
        guard let id = selectedClipID,
              let index = recipe.clips.firstIndex(where: { $0.id == id }),
              index < clipPlacements.count
        else { return .playheadOutsideClip }
        let placement = clipPlacements[index]
        return VideoClipTrimMath.availability(
            clipStart: placement.start, clipDuration: placement.duration, playhead: currentTime
        )
    }

    /// Trim → Start/End to Playhead on the **selected** clip (FS-12.05 §3).
    /// The transport's ⋯ keeps acting on the clip under the playhead.
    @discardableResult
    func trimSelectedClipToPlayhead(_ end: ClipEnd) -> VideoClipTrimMath.Unavailable? {
        guard let id = selectedClipID, let index = recipe.clips.firstIndex(where: { $0.id == id }) else {
            return .playheadOutsideClip
        }
        return applyTrimToPlayhead(end, clipAt: index)
    }

    // MARK: - Markers

    /// A note at the playhead. Tapping the same spot twice does not stack two
    /// dots on one pixel: a marker within half a second of an existing one is
    /// treated as meaning that one.
    @discardableResult
    func addMarker() -> TimedMarker? {
        let time = max(0, min(currentTime, totalDuration))
        if let existing = marker(near: time) { return existing }
        var marker = TimedMarker(time: time)
        marker.colorIndex = recipe.markers.count % TimedMarker.palette.count
        pushUndo()
        recipe.markers.append(marker)
        recipe.markers.sort { $0.time < $1.time }
        markEdited()
        return marker
    }

    func marker(near time: Double, tolerance: Double = 0.5) -> TimedMarker? {
        recipe.markers.min { abs($0.time - time) < abs($1.time - time) }
            .flatMap { abs($0.time - time) <= tolerance ? $0 : nil }
    }

    func removeMarker(_ id: UUID) {
        guard recipe.markers.contains(where: { $0.id == id }) else { return }
        pushUndo()
        recipe.markers.removeAll { $0.id == id }
        markEdited()
    }

    func setMarkerNote(_ note: String, for id: UUID) {
        guard let index = recipe.markers.firstIndex(where: { $0.id == id }) else { return }
        recipe.markers[index].note = note
        markEdited()
    }

    func cycleMarkerColor(_ id: UUID) {
        guard let index = recipe.markers.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        recipe.markers[index].colorIndex =
            (recipe.markers[index].clampedColorIndex + 1) % TimedMarker.palette.count
        markEdited()
    }

    /// The next marker after (or before) the playhead — what a "jump to
    /// marker" command needs, and what makes markers worth placing at all.
    func seekToMarker(after: Bool) {
        let candidates = after
            ? recipe.markers.filter { $0.time > currentTime + 0.05 }
            : recipe.markers.filter { $0.time < currentTime - 0.05 }.reversed().map { $0 }
        guard let target = candidates.first else { return }
        seek(to: target.time)
    }

    // MARK: - Snapping

    /// Whether dragging a music bed or a caption sticks to the edits.
    ///
    /// Resolve calls its version the magnetic timeline. The **video** lane
    /// here cannot hold a gap at all — `clipPlacements` lays clips end to end
    /// from their durations, so deleting one closes the space by
    /// construction, and there is nothing to make magnetic. What *can* sit
    /// anywhere is a music bed's start and a caption's window, and those are
    /// exactly what a user wants landing on a cut rather than 40ms past it.
    var snapsToEdits = true

    /// The nearest edit point to `time`, or `time` when nothing is close
    /// enough. Candidates are every clip boundary, every marker, the
    /// playhead — and the snapping bed's beats (FS-12.12 §5).
    func snappedTime(_ time: Double, within tolerance: Double, excluding excluded: Double? = nil, includesBeats: Bool = true) -> Double {
        snapTarget(time, within: tolerance, excluding: excluded, includesBeats: includesBeats)?.time ?? time
    }

    /// What `time` sticks to, and what that is — an edit or a beat.
    func snapTarget(_ time: Double, within tolerance: Double, excluding excluded: Double? = nil, includesBeats: Bool = true) -> TimelineSnapping.Target? {
        var edits: [Double] = [0, totalDuration]
        for placement in clipPlacements {
            edits.append(placement.start)
            edits.append(placement.end)
        }
        return TimelineSnapping.target(
            for: time,
            tolerance: tolerance,
            edits: snapsToEdits ? edits : [],
            markers: snapsToEdits ? recipe.markers.map(\.time) : [],
            // The playhead the drag started from, not the one the preview
            // is scrubbing along with the finger.
            playhead: snapsToEdits ? (playheadBeforeEdgeTrim ?? currentTime) : nil,
            beats: includesBeats ? snapGrid : nil,
            division: snapDivision,
            excluding: excluded
        )
    }

    // MARK: - Edge trim (FS-12.05 §3)

    /// A drag of a clip's edge in flight: the clip as it would be, for the
    /// live length label and the dragged tab.
    struct EdgeTrimPreview: Equatable {
        let clipID: UUID
        let edge: VideoEdgeTrimMath.Edge
        let result: VideoEdgeTrimMath.Result
        /// Timeline seconds the edge has moved, after clamping and snapping.
        let appliedDelta: Double
        /// The beat the edge sticks to (FS-12.12 §5), for the pill
        /// "Beat 14 · 0:08.75 · −0.45s".
        var beat: BeatGrid.Tick?
    }

    enum EdgeTrimPhase: Equatable {
        case changed(Double)
        case ended(Double)
        case cancelled
    }

    /// What the drag ran into this time — the view turns each into a tick.
    struct EdgeTrimFeedback: Equatable {
        var hitLimit = false
        var snapped = false
        var beat: BeatGrid.Tick?
    }

    private(set) var edgeTrimPreview: EdgeTrimPreview?
    /// Where the playhead was when the drag began; it goes back there.
    private var playheadBeforeEdgeTrim: Double?

    /// One phase of an edge drag, `delta` in timeline seconds. While the
    /// finger moves the preview shows the frame at the dragged edge and the
    /// clip's new length; on release the cut is one undo step inside the
    /// clip's session and the playhead goes back; a cancelled drag — a call,
    /// the system taking the touch — changes nothing (FS-12.05 AC-10).
    /// The edge sticks within `snapTolerance` seconds to the playhead, a
    /// marker or another clip's edge — never to where it started.
    @discardableResult
    func edgeTrim(
        _ clipID: UUID,
        edge: VideoEdgeTrimMath.Edge,
        phase: EdgeTrimPhase,
        snapTolerance: Double = 0
    ) -> EdgeTrimFeedback {
        guard !isLaneLocked(.video),
              let index = recipe.clips.firstIndex(where: { $0.id == clipID }),
              index < clipPlacements.count
        else { return EdgeTrimFeedback() }
        let placement = clipPlacements[index]
        let clip = recipe.clips[index]

        switch phase {
        case .cancelled:
            edgeTrimPreview = nil
            if let playhead = playheadBeforeEdgeTrim { settlePlayhead(at: playhead, rebuildFollows: false) }
            playheadBeforeEdgeTrim = nil
            return EdgeTrimFeedback()
        case .changed(let raw), .ended(let raw):
            var feedback = EdgeTrimFeedback()
            let origin = edge == .leading ? placement.start : placement.end
            var delta = raw
            if snapTolerance > 0 {
                let wanted = origin + raw
                if let target = snapTarget(wanted, within: snapTolerance, excluding: origin), target.time != wanted {
                    delta = target.time - origin
                    feedback.snapped = true
                    feedback.beat = target.beat
                }
            }
            let result = VideoEdgeTrimMath.drag(clip, edge: edge, by: delta)
            feedback.hitLimit = result.hitLimit
            // How far the edge really moved, after the clamp.
            let applied = edge == .leading
                ? placement.duration - result.duration
                : result.duration - placement.duration

            if case .changed = phase {
                if playheadBeforeEdgeTrim == nil {
                    playheadBeforeEdgeTrim = currentTime
                    beginScrub()
                }
                // A clamped edge is not on the beat it reached for.
                let onBeat = feedback.beat.flatMap { abs(applied - delta) < 0.000_1 ? $0 : nil }
                edgeTrimPreview = EdgeTrimPreview(clipID: clipID, edge: edge, result: result, appliedDelta: applied, beat: onBeat)
                // The frame that will sit at the edge after the cut.
                scrub(to: edge == .leading ? placement.start + applied : placement.end - 0.001 + applied)
                return feedback
            }

            edgeTrimPreview = nil
            let playhead = playheadBeforeEdgeTrim
            playheadBeforeEdgeTrim = nil
            let changed = clip.kind == .video
                ? (result.trimStart != clip.trimStart || result.trimEnd != clip.trimEnd)
                : result.photoDuration != clip.photoDuration
            if changed {
                pushUndo()
                recipe.clips[index].trimStart = result.trimStart
                recipe.clips[index].trimEnd = result.trimEnd
                recipe.clips[index].photoDuration = result.photoDuration
                markEdited()
                schedulePreviewRebuild()
            }
            if let playhead { settlePlayhead(at: playhead, rebuildFollows: changed) }
            return feedback
        }
    }

    /// Freeze the frame under the playhead: insert a held still right after the
    /// clip it lands in.
    func freezeUnderPlayhead() {
        let placements = clipPlacements
        guard let index = VideoTimelineMath.clipIndex(at: currentTime, placements: placements),
              index < placements.count
        else { return }
        let clip = recipe.clips[index]
        let localTime = currentTime - placements[index].start
        let sourceTime: Double
        switch clip.kind {
        case .video:
            sourceTime = clip.trimStart + localTime * max(clip.speed, VideoClip.speedRange.lowerBound)
        case .freeze:
            sourceTime = clip.freezeSourceTime ?? 0
        case .photo:
            return  // already a still
        }
        pushUndo()
        var freeze = VideoClip(assetID: clip.assetID, kind: .freeze)
        // A frame of the clip keeps the clip's look (FS-12.06c).
        freeze.look = clip.look
        freeze.freezeSourceTime = sourceTime
        freeze.photoDuration = 2
        recipe.clips.insert(freeze, at: index + 1)
        recipe.syncTransitionsWithClips()
        markEdited()
        Task { await loadAndMerge([freeze]) }
    }

    /// Media dropped on the timeline from another app (or from inside
    /// ShotDex): it goes after the last clip, where a drop with no position
    /// has always gone.
    func appendMedia(_ picks: [VideoMediaPick]) {
        guard !picks.isEmpty else { return }
        // Inserting is ✓ for whatever item is selected (FS-12.04 §5).
        if session?.target.isItem == true { clearSelection() }
        let newClips = picks.map(Self.clip(for:))
        pushUndo()
        recipe.clips.append(contentsOf: newClips)
        recipe.syncTransitionsWithClips()
        markEdited()
        Task { await loadAndMerge(newClips) }
    }

    /// The Media panel's tap and Add (FS-12.09 §5): in at the playhead — the
    /// clip under it is cut and the media goes into the cut; on an edge
    /// nothing is cut — in the order given, one undo step, and the playhead
    /// moves to the end of the last new clip, so the next tap lands after it.
    func insertMedia(_ picks: [VideoMediaPick]) {
        guard !picks.isEmpty else { return }
        if session?.target.isItem == true { clearSelection() }
        let newClips = picks.map(Self.clip(for:))
        let step = (sequence: history.checkpoint, playhead: currentTime)
        pushUndo()
        let result = MediaInsertMath.insert(newClips, into: recipe, at: currentTime)
        if let split = result.split, let source = sources[split.original] {
            sources[split.first] = source
            sources[split.second] = source
        }
        recipe = result.recipe
        movePlayheadAfterInsert(to: result.playhead)
        markEdited()
        Task { await loadAndMerge(newClips, step: step) }
    }

    /// A clip for a library pick. A video's length is known from the
    /// library before its media loads, so the timeline, the playhead and
    /// the next insert see its real length at once.
    private static func clip(for pick: VideoMediaPick) -> VideoClip {
        var clip = VideoClip(assetID: pick.assetID, kind: pick.kind)
        if pick.kind == .video, let duration = pick.duration, duration > 0 {
            clip.sourceDuration = duration
            clip.trimEnd = duration
        }
        return clip
    }

    /// The timeline's new length is known from the recipe; the preview
    /// catches up on its rebuild and starts at the same place.
    private func movePlayheadAfterInsert(to time: Double) {
        totalDuration = clipPlacements.last?.end ?? totalDuration
        currentTime = min(max(0, time), totalDuration)
        resumeTimeAfterRebuild = currentTime
    }

    func replaceSelectedClip(with pick: VideoMediaPick) {
        guard let selectedClipID,
              let index = recipe.clips.firstIndex(where: { $0.id == selectedClipID })
        else { return }
        pushUndo()
        let clipsBefore = recipe.clips
        let new = Self.clip(for: pick)
        // The old clip's source stays: ✕ or Undo puts the old clip back.
        recipe.clips[index] = new
        recipe.syncTransitionsWithClips()
        // Replace is a step inside the clip's session, not the end of it:
        // the session follows the clip into its new id, so ✕ takes the
        // replacement back with the rest.
        self.selectedClipID = new.id
        retargetSession(.clip(new.id))
        reconcileCaptions(from: clipsBefore)
        markEdited()
        Task { await loadAndMerge([new]) }
    }

    /// Loads sources for freshly-added clips and merges them in, then rebuilds.
    /// `step` is the undo step that added them, when an add made one: if
    /// none of them arrives and nothing was done since, the add is taken
    /// back whole — the cut it made included — and leaves no step.
    private func loadAndMerge(_ clips: [VideoClip], step: (sequence: Int, playhead: Double)? = nil) async {
        let loaded = await service.loadSources(for: clips, maximumStillSize: recipe.canvasSize())
        for (id, source) in loaded.sources { sources[id] = source }
        guard !isClosed else { return }
        for clip in clips where clip.kind == .video {
            guard let duration = loaded.durations[clip.id] else { continue }
            // Recorded even when the clip has been undone away meanwhile:
            // Redo brings it back, and it must still be trimmable.
            measuredSourceDurations[clip.id] = duration
            guard let index = recipe.clips.firstIndex(where: { $0.id == clip.id }) else { continue }
            recipe.clips[index].sourceDuration = duration
            // The library's length came in with the pick; the file's own
            // can differ by a frame, and the trim must stay inside it.
            if recipe.clips[index].trimEnd.map({ $0 > duration }) ?? true {
                recipe.clips[index].trimEnd = duration
            }
        }
        // Only clips still in the project: one ✕ or Undo took away is not a
        // failure to report. A clip just added whose media will not come
        // down — an iCloud original with no network — is a failure too: it
        // leaves rather than sit as a gap (FS-12.09 §5; a gap is for a
        // project reopened offline, FS-12.04 §7).
        let present = Set(recipe.clips.map(\.id))
        let failed = clips.filter { clip in
            guard present.contains(clip.id) else { return false }
            switch sources[clip.id] {
            case nil, .unavailable: return true
            default: return false
            }
        }.map(\.id)
        if !failed.isEmpty {
            if let step, failed.count == clips.count, let before = history.takeBack(step.sequence) {
                recipe = before
                totalDuration = clipPlacements.last?.end ?? 0
                currentTime = min(step.playhead, totalDuration)
                resumeTimeAfterRebuild = currentTime
            } else {
                recipe.clips.removeAll { failed.contains($0.id) }
                recipe.syncTransitionsWithClips()
            }
            // Same as the initial load: adding a clip that quietly does not
            // arrive is indistinguishable from the app ignoring the tap.
            errorMessage = failed.count == 1
                ? String(localized: "One clip couldn't be loaded and was left out. It may still be in iCloud — check your connection and add it again.")
                : String(localized: "\(failed.count) clips couldn't be loaded and were left out. They may still be in iCloud — check your connection and add them again.")
        }
        // A clip under 4K added to a 4K project brings it down to 1080p, in
        // the same undo step as the add (FS-12.10 §5): Undo takes the clip
        // back and 4K with it. The panel says why.
        if recipe.resolution == .uhd4K, fourKVerdict != .allowed {
            recipe.resolution = .p1080
        }
        markEdited()
        await rebuildPreview()
    }

    // MARK: - Audio-only edits (audioMix tier)

    func setVideoVolume(_ volume: Double) {
        recipe.videoVolume = min(max(volume, 0), 1)
        markEdited()
        applyAudioTier()
    }

    /// One clip's own level, under Video sound (FS-12.08 §2).
    func setClipVolume(_ volume: Double, for clipID: UUID) {
        guard let index = recipe.clips.firstIndex(where: { $0.id == clipID }) else { return }
        recipe.clips[index].volume = min(max(volume, 0), 1)
        markEdited()
        applyAudioTier()
    }

    func setMuted(_ muted: Bool, for clipID: UUID) {
        guard let index = recipe.clips.firstIndex(where: { $0.id == clipID }) else { return }
        recipe.clips[index].isMuted = muted
        markEdited()
        applyAudioTier()
    }

    /// The speaker at the head of a clip's Volume row (FS-12.04b §5): one
    /// undo step per tap; the level underneath is kept.
    func toggleClipMuted(_ clipID: UUID) {
        guard let clip = recipe.clips.first(where: { $0.id == clipID }) else { return }
        pushUndo()
        setMuted(!clip.isMuted, for: clipID)
    }

    /// The same speaker on a music bed's Volume row.
    func toggleMusicMuted(_ id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        recipe.musicTracks[index].isMuted.toggle()
        markEdited()
        applyAudioTier()
    }

    func setMusicVolume(_ volume: Double, for id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        recipe.musicTracks[index].volume = min(max(volume, 0), 1)
        markEdited()
        applyAudioTier()
    }

    func setMusicFadeIn(_ seconds: Double, for id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        recipe.musicTracks[index].fadeIn = min(max(seconds, 0), MusicTrack.fadeRange.upperBound)
        markEdited()
        applyAudioTier()
    }

    func setMusicFadeOut(_ seconds: Double, for id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        recipe.musicTracks[index].fadeOut = min(max(seconds, 0), MusicTrack.fadeRange.upperBound)
        markEdited()
        applyAudioTier()
    }

    /// Hold-for-original: while true the look (filter, the whole grading
    /// chain, the imported LUT and the overlays) is stripped from the preview
    /// via the cheap video-composition tier. Never touches the recipe, so
    /// releasing restores the edit exactly.
    func setShowsOriginal(_ value: Bool) {
        showsOriginal = value
        guard let playerItem, let layout else { return }
        // The whole chain, not one stage: "show me the original" means the
        // picture before the grade — every node and every look, the clips'
        // own included, de-log too (FS-12.15 §3: the same Before as Before
        // and After's). While a pair is up both sides show it (AC-12).
        let preview = value ? VideoBeforeAfter.beforeRecipe(recipe) : recipe
        service.applyVideoComposition(recipe: preview, layout: layout, stage: previewStage, to: playerItem)
    }

    // MARK: - Before and After (FS-12.15) — screen state, never the recipe

    /// Nil when off. Not undoable, not saved, never in an export (§5, §7).
    private(set) var compare: VideoBeforeAfter?
    /// Opened from the Look panel's title (iPhone, Duo cover): closing the
    /// panel turns it off (AC-5).
    @ObservationIgnored private var compareEndsWithLookPanel = false

    /// What the preview composes per frame.
    var previewStage: VideoOutputStage { compare?.drawsPair == true ? .pair : .single }

    /// Nothing for Before and After to tell apart (AC-10).
    var hasNothingToCompare: Bool { VideoBeforeAfter.hasNothingToCompare(recipe) }

    /// The button: on in the window's first mode, or off. `sideBySide` —
    /// the iPad and the Duo's inner display — opens Side by Side, the
    /// others Split. The `\` key calls this too (FS-12.17b).
    func toggleBeforeAfter(sideBySide: Bool, fromLookPanel: Bool = false) {
        if compare == nil {
            compare = .opening(sideBySide: sideBySide)
            compareEndsWithLookPanel = fromLookPanel
        } else {
            compare = nil
            compareEndsWithLookPanel = false
        }
        applyCompareStage()
    }

    func setCompareMode(_ mode: VideoBeforeAfter.Mode) {
        guard var value = compare, value.mode != mode else { return }
        value.mode = mode
        compare = value
        applyCompareStage()
    }

    /// The Split line, 0…1 — a mask over the pair, no new composition.
    func setCompareFraction(_ fraction: Double) {
        guard compare != nil else { return }
        compare?.fraction = min(max(fraction, 0), 1)
    }

    func adjustCompareFraction(by steps: Int) {
        guard let value = compare else { return }
        compare = value.adjusted(by: steps)
    }

    /// Swap sides (iPad portrait, AC-9): drawn the other way round; the
    /// frame the compositor makes does not change.
    func swapCompareSides() {
        compare?.isSwapped.toggle()
    }

    func endCompare() {
        guard compare != nil else { return }
        compare = nil
        compareEndsWithLookPanel = false
        applyCompareStage()
    }

    /// Hold to Compare's finger on the frame (AC-4): Before while down.
    func holdCompare(_ isDown: Bool) {
        guard compare?.mode == .hold else { return }
        setShowsOriginal(isDown)
    }

    private func applyCompareStage() {
        if showsOriginal { showsOriginal = false }
        applyVideoTier()
    }

    /// The Look panel closed (✓ or ✕) on a window where it owns compare.
    private func endCompareWithLookPanel(_ ended: VideoEditSession?) {
        guard compareEndsWithLookPanel, ended?.target == .tool(VideoToolPanel.look.rawValue) else { return }
        endCompare()
    }

    // MARK: - Look (FS-12.06c, videoComposition tier)

    /// The whole video's look. A tap, not a drag: one snapshot, so picking a
    /// look and disliking it is undoable like every other edit.
    func setVideoLook(_ look: VideoLook?) {
        guard recipe.look != look else { return }
        pushUndo()
        recipe.look = look
        markEdited()
        applyLookTier()
    }

    /// Which of Presets · My Looks · LUTs the Look panel shows.
    var lookShelf: EditorPresetSource = .presets
    /// Where a tile tap lands (FS-12.06c §4).
    var lookTarget: VideoLookTarget = .allClips

    /// A tile tapped in the Look panel: the look goes where Apply To says.
    /// A new look starts at Amount 100; Original is no look.
    func chooseLook(_ source: VideoLook.Source) {
        let changed = VideoLookEditing.applying(source, target: lookTarget, clipIDs: lookTargetClipIDs, to: recipe)
        guard changed != recipe else { return }
        // One tap, one step — All Clips clearing every clip's own look
        // included, so one Undo brings them all back (§7).
        pushUndo()
        recipe = changed
        markEdited()
        applyLookTier()
    }

    /// Use Video Look (§3): the target clips drop their own look and follow
    /// the whole video's again — one undo step, and the pill goes.
    func useVideoLook() {
        let ids = Set(lookTarget == .allClips ? [] : lookTargetClipIDs)
        guard recipe.clips.contains(where: { ids.contains($0.id) && $0.look != nil }) else { return }
        pushUndo()
        for index in recipe.clips.indices where ids.contains(recipe.clips[index].id) {
            recipe.clips[index].look = nil
        }
        markEdited()
        applyLookTier()
    }

    /// Whether Selected can be the target: it needs at least two selected
    /// clips (§4) — always shown, dimmed below that.
    var canTargetSelectedClips: Bool {
        lookSelectedClipIDs.count >= 2
    }

    /// The clips a Look target of Selected means: the group's, or the one
    /// selected clip.
    private var lookSelectedClipIDs: [UUID] {
        isSelectingClips ? selectedClipIDs : (selectedClipID.map { [$0] } ?? [])
    }

    /// What Import Look… brought in (FS-12.06c §7): the first new look —
    /// a preset into My Looks, else a `.cube` into LUTs — is chosen for the
    /// slot the panel is editing, and its shelf comes up.
    func lookImported(_ report: PresetImportReport, looks: LookPresetStore, luts: ImportedLUTStore) {
        if let id = report.addedLookIDs.first, let preset = looks.presets.first(where: { $0.id == id }) {
            lookShelf = .myLooks
            chooseLook(.myLook(
                sourceID: preset.id, name: preset.name, isImported: preset.source == .imported,
                recipe: preset.applied(onto: .identity)
            ))
        } else if let id = report.addedLUTIDs.first, let lut = luts.luts.first(where: { $0.id == id }) {
            lookShelf = .luts
            chooseLook(.lut(id: lut.id, name: lut.displayName))
        }
    }

    /// The clips a clip target writes (FS-12.06c §4).
    var lookTargetClipIDs: [UUID] {
        let underPlayhead = clipIndexUnderPlayhead.flatMap { recipe.clips.indices.contains($0) ? recipe.clips[$0].id : nil }
        return VideoLookEditing.targetClipIDs(
            lookTarget,
            selectedClipIDs: lookSelectedClipIDs,
            clipUnderPlayhead: underPlayhead
        )
    }

    /// The slot the panel shows and Amount changes: the whole video's, or
    /// the target clip's own (nil when it follows the video).
    var lookSlot: VideoLook? {
        guard lookTarget != .allClips else { return recipe.look }
        guard let id = lookTargetClipIDs.first else { return nil }
        return recipe.clips.first { $0.id == id }?.look
    }

    /// The Look title's second line (§4): "Whole video", or the target
    /// clip's name as the viewer header gives it — "Clip 2", "Photo 2".
    var lookSubtitle: String {
        if lookTarget == .selected, lookTargetClipIDs.count >= 2 {
            return VideoStudioCopy.clipCount(lookTargetClipIDs.count)
        }
        guard lookTarget != .allClips, let id = lookTargetClipIDs.first,
              let index = recipe.clips.firstIndex(where: { $0.id == id })
        else { return VideoStudioCopy.wholeVideo }
        return VideoItemTitle.clipName(recipe.clips[index].kind, index: index)
    }

    /// Amount of the slot the panel shows — the whole video's or the
    /// target clips'. No undo push per tick (the slider groups it).
    func setLookAmount(_ amount: Double) {
        guard lookTarget != .allClips else {
            setVideoLookAmount(amount)
            return
        }
        let ids = lookTargetClipIDs
        for index in recipe.clips.indices where ids.contains(recipe.clips[index].id) {
            recipe.clips[index].look?.amount = min(max(amount, 0), 1)
        }
        markEdited()
        applyLookTier()
    }

    /// What a built-in film look is called: the photo editor's store knows
    /// the names the user gave them. Set by the screen.
    var presetName: @MainActor (PhotoFilter) -> String = { $0.displayName }

    /// Whether an imported LUT's file is on disk. A seam for tests.
    var lutExists: (String) -> Bool = VideoLookPlan.lutFileExists

    /// The pill on a clip's band, when the clip has a look of its own.
    func lookPillText(for clip: VideoClip) -> String? {
        VideoLookEditing.pillText(for: clip, presetName: presetName, lutExists: lutExists)
    }

    /// Looks whose LUT file is gone, for the line over Export (§6).
    var missingLUTLookCount: Int {
        VideoLookEditing.missingLUTLookCount(in: recipe, lutExists: lutExists)
    }

    /// The missing-LUT line in Video Settings, tapped (§6): the Look that
    /// lost its LUT opens on its LUTs shelf, where it is picked again —
    /// the whole video's panel, or the clip's own Look block.
    func showMissingLUTLook() {
        guard let place = VideoLookEditing.firstMissingLUTPlace(in: recipe, lutExists: lutExists) else { return }
        switch place {
        case .wholeVideo:
            showToolPanel(.look)
            lookTarget = .allClips
        case .clip(let id):
            selectClip(id)
            if activeItemCommand != .look { toggleItemSection(.look) }
        }
        lookTab = .filter
        lookShelf = .luts
    }

    /// Amount of the whole video's look. No undo push per tick — the slider
    /// is one gesture and one step (`InspectorSlider` groups it).
    func setVideoLookAmount(_ amount: Double) {
        guard recipe.look != nil else { return }
        recipe.look?.amount = min(max(amount, 0), 1)
        markEdited()
        applyLookTier()
    }

    /// The look tables a composition needs, baked off the main actor
    /// before it goes live (§5: bake when chosen); a newer edit cancels the
    /// wait, not the bake.
    private var lookWarmTask: Task<Void, Never>?

    private func applyLookTier() {
        let looks = ([recipe.look] + recipe.clips.map(\.look))
            .compactMap { $0.flatMap { VideoLookPlan($0, lutExists: VideoLookPlan.lutFileExists) } }
        lookWarmTask?.cancel()
        guard !looks.isEmpty else {
            applyVideoTier()
            return
        }
        lookWarmTask = Task { [weak self] in
            await VideoLookTableCache.shared.prepare(looks)
            guard let self, !Task.isCancelled else { return }
            applyVideoTier()
        }
    }

    // MARK: - Colour (look tier)

    // MARK: The grading chain

    /// Which node the Color and Adjust panels are editing. Selection is
    /// where the user is looking, not part of the grade, so it lives on the
    /// model and never goes into undo.
    var selectedNodeID: UUID?

    /// The node being edited — the selected one, or the first if nothing is
    /// selected or the selection has been deleted. Writing through this
    /// writes into the recipe, so every existing grade mutator keeps its
    /// one-line shape.
    var activeNode: ColorNode {
        get { recipe.node(selectedNodeID) }
        set {
            let id = newValue.id
            guard let index = recipe.nodes.firstIndex(where: { $0.id == id }) else { return }
            recipe.nodes[index] = newValue
        }
    }

    var activeNodeIndex: Int { recipe.nodeIndex(selectedNodeID ?? recipe.nodes.first?.id) }

    /// Adds an empty node after the selected one and selects it — the way a
    /// grade grows: balance, then look, then the window.
    func addNode() {
        pushUndo()
        let node = ColorNode()
        let after = recipe.nodeIndex(selectedNodeID)
        recipe.nodes.insert(node, at: min(after + 1, recipe.nodes.count))
        selectedNodeID = node.id
        markEdited()
        applyVideoTier()
    }

    /// A copy of the node, right after it. Resolve's commonest node action
    /// after adding one: take what works and push it further.
    func duplicateNode(_ id: UUID) {
        guard let index = recipe.nodes.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        var copy = recipe.nodes[index]
        copy.id = UUID()
        copy.masks = copy.masks.map { mask in
            var duplicate = mask
            duplicate.id = UUID()
            return duplicate
        }
        recipe.nodes.insert(copy, at: index + 1)
        selectedNodeID = copy.id
        markEdited()
        applyVideoTier()
    }

    /// Deleting the last node leaves a fresh empty one: a grade with no node
    /// is a panel with nothing to edit.
    func deleteNode(_ id: UUID) {
        guard recipe.nodes.contains(where: { $0.id == id }) else { return }
        pushUndo()
        recipe.nodes.removeAll { $0.id == id }
        if recipe.nodes.isEmpty { recipe.nodes = [ColorNode()] }
        if selectedNodeID == id { selectedNodeID = recipe.nodes.first?.id }
        markEdited()
        applyVideoTier()
    }

    /// Bypass. The node stays in the chain and stops doing anything, which is
    /// how a colourist checks what a node is actually contributing.
    func toggleNodeEnabled(_ id: UUID) {
        guard let index = recipe.nodes.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        recipe.nodes[index].isEnabled.toggle()
        markEdited()
        applyVideoTier()
    }

    func renameNode(_ id: UUID, to name: String) {
        guard let index = recipe.nodes.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard recipe.nodes[index].name != trimmed else { return }
        pushUndo()
        recipe.nodes[index].name = trimmed
        markEdited()
    }

    /// Moves a node one place along the chain. Order **is** the grade — a
    /// window before a contrast pass and after it are different pictures —
    /// so this is a real edit, not a reshuffle of a list.
    func moveNode(_ id: UUID, by offset: Int) {
        guard let index = recipe.nodes.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard target >= 0, target < recipe.nodes.count else { return }
        pushUndo()
        let node = recipe.nodes.remove(at: index)
        recipe.nodes.insert(node, at: target)
        markEdited()
        applyVideoTier()
    }

    /// Clears the node's grade without removing it from the chain.
    func resetNode(_ id: UUID) {
        guard let index = recipe.nodes.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        let kept = recipe.nodes[index]
        recipe.nodes[index] = ColorNode(id: kept.id, name: kept.name, isEnabled: kept.isEnabled)
        markEdited()
        applyVideoTier()
    }

    /// Undoing the camera's encoding. Structural for the look but not for the
    /// composition, so it rides the same `videoComposition` rebuild tier as
    /// filters and adjustments — no full rebuild, playback uninterrupted.
    func setInputTransform(_ transform: VideoInputTransform) {
        guard recipe.inputTransform != transform else { return }
        pushUndo()
        recipe.inputTransform = transform
        markEdited()
        applyVideoTier()
    }

    func setGradingWheel(_ region: ColorGradingRegion, hue: Double, saturation: Double) {
        activeNode.color.grading[region].hue = hue
        activeNode.color.grading[region].saturation = saturation
        markEdited()
        applyVideoTier()
    }

    func setGradingLuminance(_ region: ColorGradingRegion, _ value: Double) {
        activeNode.color.grading[region].luminance = value
        markEdited()
        applyVideoTier()
    }

    func resetGrading(_ region: ColorGradingRegion) {
        pushUndo()
        activeNode.color.grading[region] = ColorGradingAdjustments.Wheel()
        markEdited()
        applyVideoTier()
    }

    func setMixer(_ band: ColorMixerBand, _ property: ColorMixerProperty, _ value: Double) {
        activeNode.color.mixer[band][property] = value
        markEdited()
        applyVideoTier()
    }

    func resetMixerBand(_ band: ColorMixerBand) {
        pushUndo()
        activeNode.color.mixer[band] = .identity
        markEdited()
        applyVideoTier()
    }

    /// Replaces one channel's curve wholesale — the plot hands back the whole
    /// point list after every drag, which is also what makes one undo step
    /// per gesture the right granularity.
    func setCurve(_ channel: ToneCurveChannel, points: [CurvePoint]) {
        activeNode.curve[channel] = points
        markEdited()
        applyVideoTier()
    }

    func resetCurve(_ channel: ToneCurveChannel) {
        pushUndo()
        activeNode.curve[channel] = ToneCurveAdjustments.linear
        markEdited()
        applyVideoTier()
    }

    // MARK: Power windows and qualifiers

    /// Which window the Color panel is editing.
    var selectedMaskID: UUID?

    /// Windows belong to the node they limit, so this is the active node's.
    var selectedMask: PhotoMask? {
        activeNode.masks.first { $0.id == selectedMaskID }
    }

    func addMask(_ kind: PhotoMaskComponentKind) {
        guard VideoMaskRenderer.supportedKinds.contains(kind) else { return }
        pushUndo()
        let mask = PhotoMask(
            name: kind.displayName,
            component: PhotoMaskComponent(kind: kind)
        )
        activeNode.masks.append(mask)
        selectedMaskID = mask.id
        markEdited()
        applyVideoTier()
    }

    func removeMask(_ id: UUID) {
        guard activeNode.masks.contains(where: { $0.id == id }) else { return }
        pushUndo()
        activeNode.masks.removeAll { $0.id == id }
        if selectedMaskID == id { selectedMaskID = activeNode.masks.last?.id }
        markEdited()
        applyVideoTier()
    }

    func toggleMaskVisible(_ id: UUID) {
        guard let index = activeNode.masks.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        activeNode.masks[index].isVisible.toggle()
        markEdited()
        applyVideoTier()
    }

    func toggleMaskInverted(_ id: UUID) {
        guard let index = activeNode.masks.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        activeNode.masks[index].isInverted.toggle()
        markEdited()
        applyVideoTier()
    }

    /// Edits the window's first component — the panel offers one shape per
    /// window, which keeps "what am I dragging" answerable.
    func updateSelectedMaskComponent(_ mutate: (inout PhotoMaskComponent) -> Void) {
        guard let id = selectedMaskID,
              let index = activeNode.masks.firstIndex(where: { $0.id == id }),
              !activeNode.masks[index].components.isEmpty
        else { return }
        var node = activeNode
        mutate(&node.masks[index].components[0])
        activeNode = node
        markEdited()
        applyVideoTier()
    }

    func updateSelectedMaskAdjustment(_ kind: PhotoAdjustmentKind, value: Double) {
        guard let id = selectedMaskID,
              let index = activeNode.masks.firstIndex(where: { $0.id == id })
        else { return }
        activeNode.masks[index].adjustments[kind] = value
        markEdited()
        applyVideoTier()
    }

    // MARK: Tracking a window

    /// Which window is being tracked and how far it has got, 0…1. Nil when
    /// nothing is tracking — the panel shows a button, then a bar.
    private(set) var trackingMaskID: UUID?
    private(set) var trackingProgress: Double = 0

    private let tracker = VideoMaskTracker()
    private var trackingTask: Task<Void, Never>?

    /// Whether this window can be followed at all. Qualifiers select by
    /// value, not by place, so there is nothing to follow.
    func canTrack(_ mask: PhotoMask) -> Bool {
        guard let component = mask.components.first else { return false }
        guard MaskTrackMath.isTrackable(component.kind) else { return false }
        // And there has to be moving footage under the playhead. Tracking a
        // photo would run, succeed, and produce a flat track.
        guard let index = clipIndexUnderPlayhead, index < recipe.clips.count else { return false }
        return recipe.clips[index].kind == .video
    }

    /// Follows the window forward from the playhead through the clip it is
    /// over. One track per window; running it again replaces the old one.
    func trackWindow(_ maskID: UUID) {
        guard trackingMaskID == nil,
              let mask = activeNode.masks.first(where: { $0.id == maskID }),
              canTrack(mask),
              let index = clipIndexUnderPlayhead,
              index < recipe.clips.count
        else { return }

        let clip = recipe.clips[index]
        let clipStart = clipPlacements[index].start
        // From the playhead, not from the clip's head: a colourist parks on
        // the frame where the window is right and tracks forward from there.
        let intoClip = max(0, currentTime - clipStart)
        let remaining = max(0, clip.effectiveDuration - intoClip)
        guard remaining > 0.1 else { return }

        let nodeID = activeNode.id
        let canvas = recipe.canvasSize()
        trackingMaskID = maskID
        trackingProgress = 0
        trackingTask?.cancel()
        trackingTask = Task { [weak self] in
            guard let self else { return }
            do {
                let track = try await tracker.track(
                    mask: mask,
                    assetID: clip.assetID,
                    clipStart: currentTime,
                    trimStart: clip.trimStart + intoClip,
                    duration: remaining,
                    renderSize: canvas,
                    onProgress: { [weak self] value in
                        Task { @MainActor [weak self] in self?.trackingProgress = value }
                    }
                )
                await MainActor.run { [weak self] in
                    self?.finishTracking(track, nodeID: nodeID)
                }
            } catch is CancellationError {
                await MainActor.run { [weak self] in self?.endTracking() }
            } catch {
                await MainActor.run { [weak self] in
                    self?.errorMessage = String(
                        localized: "Couldn't follow that window. Move the playhead to a frame where the subject is clear and try again.",
                        comment: "Video Studio colour: the window tracker did not get a usable track"
                    )
                    self?.endTracking()
                }
            }
        }
    }

    func cancelTracking() {
        trackingTask?.cancel()
        trackingTask = nil
        endTracking()
    }

    /// Throws away a window's track, putting it back where it was drawn.
    func clearTrack(_ maskID: UUID) {
        guard activeNode.tracks.contains(where: { $0.maskID == maskID }) else { return }
        pushUndo()
        activeNode.tracks.removeAll { $0.maskID == maskID }
        markEdited()
        applyVideoTier()
    }

    private func finishTracking(_ track: MaskTrack, nodeID: UUID) {
        defer { endTracking() }
        guard track.keyframes.count > 1,
              let index = recipe.nodes.firstIndex(where: { $0.id == nodeID })
        else { return }
        pushUndo()
        recipe.nodes[index].tracks.removeAll { $0.maskID == track.maskID }
        recipe.nodes[index].tracks.append(track)
        markEdited()
        applyVideoTier()
    }

    private func endTracking() {
        trackingMaskID = nil
        trackingProgress = 0
        trackingTask = nil
    }

    /// Clears the whole chain back to one empty node — "reset the grade",
    /// not "reset this node", which is `resetNode(_:)`.
    func resetColor() {
        guard recipe.hasGrade else { return }
        pushUndo()
        recipe.nodes = [ColorNode()]
        selectedNodeID = recipe.nodes.first?.id
        selectedMaskID = nil
        markEdited()
        applyVideoTier()
    }

    func setAdjustment(_ kind: PhotoAdjustmentKind, value: Double) {
        activeNode.adjustments[kind] = value
        markEdited()
        applyVideoTier()
    }

    /// Per-clip effect: the instructions carry the effect from the fresh
    /// recipe, so this swaps only the video composition — timing unchanged.
    /// A clip's own fade from and to the project background. Clamped to half
    /// the clip each end so the two can never cross and leave a shot that is
    /// never fully visible.
    func setFade(_ seconds: Double, at end: ClipEnd, for clipID: UUID) {
        guard !isClipLocked(clipID),
              let index = recipe.clips.firstIndex(where: { $0.id == clipID })
        else { return }
        let limit = recipe.clips[index].maximumFade()
        let value = min(max(0, seconds), limit)
        switch end {
        case .start: recipe.clips[index].fadeIn = value
        case .end: recipe.clips[index].fadeOut = value
        }
        markEdited()
        applyVideoTier()
    }

    func setEffect(_ effect: VideoClipEffect, for clipID: UUID) {
        guard let index = recipe.clips.firstIndex(where: { $0.id == clipID }) else { return }
        pushUndo()
        recipe.clips[index].effect = effect
        markEdited()
        applyVideoTier()
    }

    /// Opens a session for an item about to be added, *before* adding it,
    /// so ✕ takes the add back with everything else (FS-12.04 §5).
    private func beginAddSession(_ target: VideoEditSession.Target) {
        endSession()
        deselectAll()
        beginSession(target)
    }

    /// Text (FS-12.04 §3): a block reading "Text" from the playhead to the
    /// end of the video, selected, with Edit open on its words. The session
    /// starts before the block exists, so ✕ leaves no block and no step.
    @discardableResult
    func addTextBlock(font: OverlayFontChoice? = nil) -> UUID {
        var overlay = PhotoOverlay.text()
        overlay.text = String(localized: "Text", table: VideoItemTitle.table, comment: "Video Studio: a caption laid over the video")
        let choice = font ?? lastFont
        overlay.fontPostScriptName = choice.postScriptName
        overlay.fontFamilyName = choice.familyName
        beginAddSession(.overlay(overlay.id))
        pushUndo()
        recipe.overlays.append(TimedOverlay(overlay: overlay, start: max(0, min(currentTime, totalDuration))))
        selectedOverlayID = overlay.id
        inspectorTextTool = .edit
        markEdited()
        return overlay.id
    }

    /// Returns the new overlay so the caller can open the text editor on it
    /// straight away — an empty caption is never what the user wanted.
    @discardableResult
    func addTextOverlay(_ text: String, at start: Double = 0) -> PhotoOverlay {
        var overlay = PhotoOverlay.text()
        overlay.text = text
        overlay.fontPostScriptName = lastFont.postScriptName
        overlay.fontFamilyName = lastFont.familyName
        recipe.overlays.append(TimedOverlay(overlay: overlay, start: max(0, start)))
        selectOverlay(overlay.id)
        markEdited()
        return overlay
    }

    /// Overlays render through the live preview proxy, not the baked composition
    /// (see `VideoRenderRecipe.bakesOverlays`), so an overlay edit only mutates the
    /// recipe — the `@Observable` proxy repaints, no video-composition rebuild.
    func updateSelectedOverlay(_ mutate: (inout PhotoOverlay) -> Void) {
        guard let selectedOverlayID,
              let index = recipe.overlays.firstIndex(where: { $0.id == selectedOverlayID })
        else { return }
        mutate(&recipe.overlays[index].overlay)
        markEdited()
    }

    /// Mutate the selected overlay's timing wrapper (start / duration / in-out
    /// animation). Proxy-only, like every overlay edit.
    func updateSelectedTimedOverlay(_ mutate: (inout TimedOverlay) -> Void) {
        guard let selectedOverlayID,
              let index = recipe.overlays.firstIndex(where: { $0.id == selectedOverlayID })
        else { return }
        mutate(&recipe.overlays[index])
        markEdited()
    }

    /// Overlay visibility window. Proxy-only, like every overlay edit.
    func setOverlayTiming(start: Double, duration: Double?, forOverlay id: UUID) {
        guard !isLaneLocked(.overlay(overlayLaneAssignment[id] ?? 0)) else { return }
        guard let index = recipe.overlays.firstIndex(where: { $0.id == id }) else { return }
        recipe.overlays[index].start = min(max(0, start), totalDuration)
        recipe.overlays[index].duration = duration.map { max(0.1, $0) }
        markEdited()
    }

    // MARK: - Overlay geometry (on-canvas gestures)

    /// True while a drag / pinch / rotate on the preview canvas is in flight — one
    /// undo step spans the whole gesture rather than one per frame.
    private(set) var isOverlayGestureActive = false

    func beginOverlayGesture() {
        guard selectedOverlayID != nil, !isOverlayGestureActive else { return }
        beginUndoGroup()
        isOverlayGestureActive = true
    }

    func endOverlayGesture() {
        guard isOverlayGestureActive else { return }
        isOverlayGestureActive = false
        endUndoGroup()
    }

    func moveSelectedOverlay(toCenter center: NormalizedPoint) {
        updateSelectedOverlay { $0.center = center }
    }

    func setSelectedOverlaySize(_ size: Double) {
        updateSelectedOverlay { $0.size = size }
    }

    func setSelectedOverlayRotation(_ degrees: Double) {
        updateSelectedOverlay { $0.rotationDegrees = degrees }
    }

    /// Whether a clip, a group, a caption or sticker, or a music bed is
    /// selected — what ⌫ would delete.
    var hasSelection: Bool {
        isSelectingClips || selectedClipID != nil || selectedOverlayID != nil || selectedMusicID != nil
    }

    /// ⌫ (FS-12.17b §3): deletes what is selected — the group, the clip,
    /// the caption or sticker, the music bed — as the panel's Delete does,
    /// one undo step. Nothing selected, a locked lane or an open frame trim:
    /// nothing happens. A key that deletes whatever is under the playhead
    /// would take a clip the user never pointed at.
    func deleteSelection() {
        guard !isFrameTrimming else { return }
        if isSelectingClips {
            guard !isLaneLocked(.video) else { return }
            deleteGroup()
        } else if let id = selectedClipID {
            guard !isLaneLocked(.video) else { return }
            deleteClip(id)
        } else if let id = selectedOverlayID {
            guard !isLaneLocked(.overlay(overlayLaneAssignment[id] ?? 0)) else { return }
            deleteSelectedOverlay()
        } else if let id = selectedMusicID {
            guard !isLaneLocked(.music(musicLaneAssignment[id] ?? 0)) else { return }
            removeMusicTrack(id)
        }
    }

    /// Deletes the selected caption or sticker as one undo step and ends
    /// its session as ✓ does.
    func deleteSelectedOverlay() {
        guard let selectedOverlayID else { return }
        pushUndo()
        recipe.overlays.removeAll { $0.id == selectedOverlayID }
        clearSelection()
        markEdited()
    }

    /// Letterbox / pillarbox fill colour behind aspect-fitted frames. Rides the
    /// video-composition tier (only the instructions' render recipe changes).
    func setBackground(_ color: OverlayColor) {
        pushUndo()
        recipe.background.kind = .colour
        recipe.background.colour = color
        markEdited()
        applyVideoTier()
    }

    /// Duplicate the selected overlay (text or sticker), nudged so the copy is
    /// visible, and select the copy.
    ///
    /// Duplicate is ✓ for the original and a new session for the copy that
    /// starts *before* the copy exists, so ✕ takes the copy away and leaves
    /// the original as it was (FS-12.04b §4).
    func duplicateSelectedOverlay() {
        guard let selectedOverlayID,
              let timed = recipe.overlays.first(where: { $0.id == selectedOverlayID })
        else { return }
        var overlay = timed.overlay
        overlay.id = UUID()
        overlay.center = NormalizedPoint(
            x: min(1, overlay.center.x + 0.04),
            y: min(1, overlay.center.y + 0.04)
        )
        var copy = timed
        copy.overlay = overlay
        let kind = inspectorTextTool
        beginAddSession(.overlay(overlay.id))
        pushUndo()
        recipe.overlays.append(copy)
        self.selectedOverlayID = overlay.id
        inspectorTextTool = kind == .edit ? .transform : kind
        markEdited()
    }

    /// Duplicate for a clip: a copy right after it, sharing its source,
    /// selected in a session that began before it was inserted.
    func duplicateSelectedClip() {
        guard let id = selectedClipID,
              let index = recipe.clips.firstIndex(where: { $0.id == id })
        else { return }
        let original = recipe.clips[index]
        var copy = VideoClip(assetID: original.assetID, kind: original.kind)
        copy.photoDuration = original.photoDuration
        copy.trimStart = original.trimStart
        copy.trimEnd = original.trimEnd
        copy.volume = original.volume
        copy.isMuted = original.isMuted
        copy.fadeIn = original.fadeIn
        copy.fadeOut = original.fadeOut
        copy.effect = original.effect
        copy.speed = original.speed
        copy.freezeSourceTime = original.freezeSourceTime
        copy.sourceDuration = original.sourceDuration
        copy.look = original.look
        if let source = sources[original.id] { sources[copy.id] = source }
        if let duration = measuredSourceDurations[original.id] { measuredSourceDurations[copy.id] = duration }
        beginAddSession(.clip(copy.id))
        pushUndo()
        let clipsBefore = recipe.clips
        recipe.clips.insert(copy, at: index + 1)
        recipe.syncTransitionsWithClips()
        selectedClipID = copy.id
        reconcileCaptions(from: clipsBefore)
        markEdited()
        schedulePreviewRebuild()
    }

    /// Duplicate for a music bed: the same song, starting where the original
    /// ends, selected in a session that began before it was added.
    func duplicateSelectedMusic() {
        guard let original = selectedMusicTrack else { return }
        var copy = MusicTrack(source: original.source)
        copy.trimStart = original.trimStart
        copy.trimEnd = original.trimEnd
        copy.sourceDuration = original.sourceDuration
        copy.volume = original.volume
        copy.fadeIn = original.fadeIn
        copy.fadeOut = original.fadeOut
        copy.start = min(original.end, max(0, totalDuration - MusicTrack.minimumDuration))
        if let duration = measuredSourceDurations[original.id] { measuredSourceDurations[copy.id] = duration }
        beginAddSession(.music(copy.id))
        pushUndo()
        recipe.musicTracks.append(copy)
        selectedMusicID = copy.id
        markEdited()
        loadWaveform(for: copy.id)
        schedulePreviewRebuild()
    }

    /// Add an image sticker: the PNG is copied into the overlay-image cache and
    /// referenced by id, exactly like a signature layer.
    func addImageOverlay(pngData: Data, assetIdentifier: String?) {
        guard let id = try? overlayImages.store(pngData: pngData) else {
            errorMessage = String(localized: "Couldn't add the sticker.")
            return
        }
        let overlay = PhotoOverlay.image(id: id, assetIdentifier: assetIdentifier)
        beginAddSession(.overlay(overlay.id))
        pushUndo()
        recipe.overlays.append(TimedOverlay(overlay: overlay, start: max(0, currentTime)))
        selectedOverlayID = overlay.id
        inspectorTextTool = .transform
        markEdited()
    }

    func rememberFont(_ font: OverlayFontChoice) {
        lastFont = font
        overlayFontRecents.remember(font)
    }

    var fontRecents: [OverlayFontChoice] { overlayFontRecents.recents }

    // MARK: - Export

    /// Free space for user work, read before an export starts; tests set it.
    @ObservationIgnored var availableBytes: () -> Int64? = { DiskSpace.availableBytes() }

    func export() {
        guard exportState == .idle || isFailedExport else { return }
        // A Save To folder is for this export only (take and clear).
        let fileDestination = exportFileDestination
        exportFileDestination = nil
        if fileDestination == nil, !allowsPhotosExport {
            exportState = .failed(VideoStudioCopy.cantSaveToPhotos)
            return
        }
        // 4K from clips that are not 4K would be an upscale (FS-12.10 §5).
        if exportSpec.size.height.rounded() >= 2160 || exportSpec.size.width.rounded() >= 3840, fourKVerdict != .allowed,
           let reason = VideoStudioCopy.fourKReason(fourKVerdict) {
            exportState = .failed(reason)
            return
        }
        // Not enough room for the file and its copy in Photos: say so and do
        // not start (FS-12.10b §5).
        let spec = exportSpec
        if let needed = ExportSpaceCheck.shortfall(estimate: estimatedExportBytes, available: availableBytes()) {
            exportState = .failed(VideoStudioCopy.notEnoughSpace(VideoExportEstimate.label(needed).replacingOccurrences(of: "~", with: "")))
            return
        }
        player?.pause()
        isPlaying = false
        exportState = .exporting(0)
        // Leaving the app stops the export as Cancel would (FS-12.10b §5):
        // the GPU may not draw in the background, and an honest stop beats
        // a broken file. No background task is held.
        exportStoppedByLeaving = false
        if let interruption = VideoStudioPlatform.exportInterruptionNotification {
            exportBackgroundObserver = exportNotifications.addObserver(
                forName: interruption, object: nil, queue: nil
            ) { [weak self] _ in
                Self.onMain { self?.stopExportForLeaving() }
            }
        }
        exportTask = Task { [self] in
            defer {
                if let observer = exportBackgroundObserver { exportNotifications.removeObserver(observer) }
                exportBackgroundObserver = nil
            }
            do {
                // A bed that ducks waits for the voices: no file goes out
                // without its dips (FS-12.13 §6).
                if recipe.musicTracks.contains(where: \.ducking.isOn) {
                    refreshDucking()
                    if ducking.isListening {
                        isListeningForExport = true
                        await ducking.waitUntilDone()
                        isListeningForExport = false
                        try Task.checkCancellation()
                    }
                }
                let url = try await service.export(
                    recipe: recipe,
                    sources: sources,
                    activity: ducking.activity,
                    spec: spec
                ) { [weak self] progress in
                    if case .exporting = self?.exportState {
                        self?.exportState = .exporting(progress)
                    }
                }
                if let serverWorkDirectory {
                    // A server run: the file goes to the export sheet;
                    // nothing reaches Photos or Creations here.
                    let folder = serverWorkDirectory.appendingPathComponent("Compose-\(UUID().uuidString)", isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let destination = folder.appendingPathComponent("video.\(url.pathExtension)")
                    try FileManager.default.moveItem(at: url, to: destination)
                    exportState = .idle
                    composedFile = destination
                    return
                }
                if let folder = fileDestination {
                    do {
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        let destination = Self.freeFileURL(in: folder, name: Self.exportFileName(exportFileTitle), ext: url.pathExtension)
                        try FileManager.default.moveItem(at: url, to: destination)
                        exportState = .idle
                        composedFile = destination
                    } catch {
                        try? FileManager.default.removeItem(at: url)
                        throw error
                    }
                    return
                }
                exportState = .saving
                let assetID = try await service.saveToPhotos(url: url)
                recordExport(assetID: assetID)
                savedAssetID = assetID
                exportState = .idle
                onSaved?(assetID)
            } catch is CancellationError {
                exportState = exportStoppedByLeaving ? .failed(VideoStudioCopy.exportStoppedWhenLeft) : .idle
            } catch VideoSaveError.photosAccessDenied {
                exportState = .failed(VideoStudioCopy.cantSaveToPhotos)
            } catch {
                exportState = .failed(error.localizedDescription)
            }
        }
    }

    /// The file's name for a Save To folder export.
    @ObservationIgnored var exportFileTitle = ""

    /// A file name from a project title: no path characters, not hidden,
    /// not blank, at most 120 characters.
    static func exportFileName(_ title: String) -> String {
        var name = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        name = String(name.prefix(120)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "ShotDex Video" : name
    }

    /// `name.ext` in `folder`, or `name 2.ext`, `name 3.ext`… — never over a file.
    static func freeFileURL(in folder: URL, name: String, ext: String) -> URL {
        var candidate = folder.appendingPathComponent(name).appendingPathExtension(ext)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(name) \(number)").appendingPathExtension(ext)
            number += 1
        }
        return candidate
    }

    func cancelExport() {
        exportTask?.cancel()
    }

    @ObservationIgnored private var exportBackgroundObserver: NSObjectProtocol?
    /// Where the app's lifecycle is heard during an export; tests give it
    /// a center of their own.
    @ObservationIgnored var exportNotifications = NotificationCenter.default
    /// The running export was stopped because the app went to the
    /// background, not by Cancel: Export Video says so on return.
    @ObservationIgnored private var exportStoppedByLeaving = false

    /// The failure is Photos refusing the video: Export Video offers Open
    /// Settings under it (FS-12.10b §5).
    var exportFailureOffersSettings: Bool {
        exportState == .failed(VideoStudioCopy.cantSaveToPhotos)
    }

    /// When Export Video was last opened from the Duo's Export button.
    @ObservationIgnored private var exportOpenedAt: Date?

    /// The Duo's Export button (FS-12.10b §2, AC-10): there is no second
    /// export button — the first tap opens Export Video, a second tap on
    /// the same button exports, but only once half a second has passed, so
    /// a double tap cannot start minutes of encoding by accident.
    func duoExportTapped(now: Date = .now) {
        guard !isExportBusy else { return }
        if activeToolPanel != .export {
            showToolPanel(.export)
            exportOpenedAt = now
            return
        }
        guard let opened = exportOpenedAt, now.timeIntervalSince(opened) >= Self.duoSecondTapDelay else { return }
        export()
    }

    static let duoSecondTapDelay: TimeInterval = 0.5

    /// The app left the foreground mid-export.
    func stopExportForLeaving() {
        guard isExportBusy, case .exporting = exportState else { return }
        exportStoppedByLeaving = true
        cancelExport()
    }

    /// Marks this project's row exported, as the video just saved
    /// (FS-12.18 §2): the draft and the export are one row, so exporting —
    /// the first time or again after more edits — updates it, never adds a
    /// second. Never fails the export — the video is already in the library.
    func recordExport(assetID: String, now: Int = Int(Date.now.timeIntervalSince1970)) {
        guard let creationStore, var row = try? draftSnapshot() else { return }
        drafts?.cancel()
        row.assetId = assetID
        row.exportedAt = now
        row.updatedAt = now
        do {
            try creationStore.upsert(row)
        } catch {
            // Non-fatal: the video saved; only the record of how failed.
        }
    }

    /// The export's size before it is written (FS-12.10 §5): the same
    /// numbers the writer encodes at.
    var estimatedExportBytes: Int64 {
        exportSpec.estimatedBytes(duration: totalDuration)
    }

    // MARK: - Waveform

    // MARK: - Beats (FS-12.12)

    /// Where a bed's audio file is.
    func musicFileURL(_ track: MusicTrack) -> URL? { musicURL(for: track.source) }

    /// What finding a bed's beats has come to, if it has started.
    func beatState(for track: MusicTrack) -> VideoBeatsModel.State? {
        musicFileURL(track).flatMap { beats.state(for: $0) }
    }

    /// The bed's beats on the timeline, once found.
    func beatGrid(for track: MusicTrack) -> BeatGrid? {
        guard let url = musicFileURL(track), let analysis = beats.analysis(for: url) else { return nil }
        let sourceDuration = track.sourceDuration ?? track.effectiveDuration
        return BeatGrid(
            analysis: analysis,
            start: track.start,
            trimStart: track.trimStart,
            trimEnd: track.trimEnd ?? sourceDuration,
            offset: track.beatSnap.offsetSeconds,
            timelineEnd: totalDuration
        )
    }

    /// Whether a bed draws its beat ticks: while it snaps, or while its
    /// Beats tab is open (§3).
    func showsBeatTicks(for track: MusicTrack) -> Bool {
        track.beatSnap.isOn || (selectedMusicID == track.id && activeItemCommand == .beats)
    }

    /// The one bed the project snaps to (§5), if any.
    var snapSource: MusicTrack? { recipe.musicTracks.first { $0.beatSnap.isOn } }

    /// The beats edits snap to — the snapping bed's grid — once found.
    var snapGrid: BeatGrid? { snapSource.flatMap { beatGrid(for: $0) } }

    /// What snaps on the snapping bed: every beat, or the bar's first.
    var snapDivision: BeatGrid.Division { snapSource?.beatSnap.division ?? .beat }

    /// Snap clips to beats, on one bed (§5): one undo step; turning it on
    /// turns every other bed's off — two grids of two tempos make every
    /// snap a guess — and starts finding the beats if they are not known.
    func setBeatSnap(_ isOn: Bool, for id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }),
              recipe.musicTracks[index].beatSnap.isOn != isOn
        else { return }
        pushUndo()
        for other in recipe.musicTracks.indices where isOn {
            recipe.musicTracks[other].beatSnap.isOn = false
        }
        recipe.musicTracks[index].beatSnap.isOn = isOn
        if isOn, let url = musicURL(for: recipe.musicTracks[index].source) { beats.findBeats(of: url) }
        markEdited()
    }

    // MARK: Cut to Beat (FS-12.12 §6)

    /// The preview is up: arrows on the lanes, the summary, Apply. Leaving
    /// it — another command, ✕, ✓, a new selection — changes nothing.
    private(set) var isPreviewingCutToBeat = false
    /// Every Bar · 2 Bars · 4 Bars.
    var cutToBeatSpacing: CutToBeatMath.Spacing = .everyBar

    /// The grid cuts go to: the open bed's, else the snapping bed's.
    var cutToBeatGrid: BeatGrid? {
        selectedMusicTrack.flatMap { beatGrid(for: $0) } ?? snapGrid
    }

    /// What Apply would do, computed afresh from the project as it is.
    var cutToBeatPreview: CutToBeatMath.Preview? {
        guard isPreviewingCutToBeat, let grid = cutToBeatGrid else { return nil }
        return CutToBeatMath.preview(recipe, grid: grid, spacing: cutToBeatSpacing)
    }

    func beginCutToBeatPreview() {
        guard cutToBeatGrid != nil else { return }
        isPreviewingCutToBeat = true
    }

    func endCutToBeatPreview() {
        isPreviewingCutToBeat = false
    }

    /// Apply to N Clips: every reachable cut to its bar, one undo step for
    /// all the lengths; the preview closes.
    func applyCutToBeat() {
        guard let preview = cutToBeatPreview, preview.movingCount > 0 else { return }
        pushUndo()
        recipe = preview.applied
        isPreviewingCutToBeat = false
        markEdited()
        schedulePreviewRebuild()
    }

    /// SNAP TO (§5): every beat, or only the bar's first. One undo step.
    func setBeatDivision(_ division: BeatGrid.Division, for id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }),
              recipe.musicTracks[index].beatSnap.division != division
        else { return }
        pushUndo()
        recipe.musicTracks[index].beatSnap.division = division
        markEdited()
    }

    /// Offset (§5): the bed's whole grid shifted −250…+250 ms in steps of
    /// 5 — ticks, snap points and Cut to Beat with it. No undo push per
    /// tick: a drag is one step (the slider groups it).
    func setBeatOffset(_ milliseconds: Int, for id: UUID) {
        guard let index = recipe.musicTracks.firstIndex(where: { $0.id == id }) else { return }
        let step = MusicBeatSnap.offsetStep
        let rounded = Int((Double(milliseconds) / Double(step)).rounded()) * step
        let clamped = min(max(rounded, MusicBeatSnap.offsetRange.lowerBound), MusicBeatSnap.offsetRange.upperBound)
        guard recipe.musicTracks[index].beatSnap.offsetMs != clamped else { return }
        recipe.musicTracks[index].beatSnap.offsetMs = clamped
        markEdited()
    }

    /// Whether a bed's beats are something to snap to: found, and steady.
    func canSnap(to track: MusicTrack) -> Bool {
        if case .found = beatState(for: track) { return true }
        return false
    }

    /// "A1": the bed's lane, as the gutter names it.
    func laneName(for track: MusicTrack) -> String {
        "A\((musicLaneAssignment[track.id] ?? 0) + 1)"
    }

    private func musicURL(for source: MusicSource) -> URL? {
        switch source {
        case .bundled(let id): MusicTrackCatalog.track(id: id)?.url
        case .imported(let url, _): url
        }
    }

    /// Decodes one track's waveform, reusing an earlier decode of the same file.
    private func loadWaveform(for id: UUID) {
        guard let music = recipe.musicTracks.first(where: { $0.id == id }),
              let url = musicURL(for: music.source)
        else { return }
        if let cached = waveformsByURL[url.absoluteString] {
            musicWaveforms[id] = cached
            return
        }
        guard waveformTasks[id] == nil else { return }
        waveformTasks[id] = Task { [weak self] in
            let samples = await VideoWaveform.samples(from: url, buckets: 400)
            guard let self, !Task.isCancelled else { return }
            waveformsByURL[url.absoluteString] = samples
            musicWaveforms[id] = samples
            waveformTasks[id] = nil
        }
    }

    /// Re-syncs the waveform cache with the recipe — after an undo, say, where
    /// tracks can come back or disappear wholesale.
    private func reloadWaveforms() {
        let liveIDs = Set(recipe.musicTracks.map(\.id))
        for id in musicWaveforms.keys where !liveIDs.contains(id) {
            musicWaveforms[id] = nil
        }
        for id in waveformTasks.keys where !liveIDs.contains(id) {
            waveformTasks[id]?.cancel()
            waveformTasks[id] = nil
        }
        for music in recipe.musicTracks where musicWaveforms[music.id] == nil {
            loadWaveform(for: music.id)
        }
    }

    private var isFailedExport: Bool {
        if case .failed = exportState { return true }
        return false
    }

    // MARK: - Preview pipeline

    func markEdited() { hasEdits = true }

    /// How often each tier was asked for — the proof that a setting is the
    /// audio tier and nothing more (FS-12.13 AC-10).
    private(set) var audioTierRequests = 0
    private(set) var structuralRebuildRequests = 0

    func applyAudioTier() {
        audioTierRequests += 1
        guard let playerItem, let layout else { return }
        service.applyAudioMix(recipe: recipe, layout: layout, activity: ducking.activity, to: playerItem)
    }

    private func applyVideoTier() {
        guard let playerItem, let layout else { return }
        service.applyVideoComposition(recipe: recipe, layout: layout, stage: previewStage, to: playerItem)
    }

    /// Debounced full rebuild for structural edits: a drag over the timeline
    /// fires many changes, one composition build at the end is enough.
    func schedulePreviewRebuild() {
        structuralRebuildRequests += 1
        rebuildTask?.cancel()
        rebuildTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await rebuildPreview()
        }
    }

    /// Where the next rebuilt preview starts, when an edit asked for a
    /// place rather than "wherever the playhead is".
    private var resumeTimeAfterRebuild: Double?

    /// Bumped by every rebuild; a build that finishes after a newer one
    /// started is thrown away rather than laid over it.
    private var rebuildGeneration = 0

    private func rebuildPreview() async {
        guard !sources.isEmpty, !isClosed else { return }
        rebuildGeneration += 1
        let mine = rebuildGeneration
        let requested = resumeTimeAfterRebuild
        resumeTimeAfterRebuild = nil
        do {
            refreshDucking()
            let build = try await service.makePreviewItem(recipe: recipe, sources: sources, activity: ducking.activity, stage: previewStage)
            guard !isClosed, mine == rebuildGeneration else {
                if mine != rebuildGeneration, resumeTimeAfterRebuild == nil { resumeTimeAfterRebuild = requested }
                return
            }
            // Read after the build: the old item kept playing meanwhile.
            let resumeTime = requested ?? currentTime
            let wasPlaying = isPlaying
            layout = build.layout
            totalDuration = build.layout.totalDuration
            playerItem = build.playerItem
            observeStatus(of: build.playerItem)
            if let player {
                player.replaceCurrentItem(with: build.playerItem)
            } else {
                let player = AVPlayer(playerItem: build.playerItem)
                player.actionAtItemEnd = .pause
                self.player = player
                attachObservers(to: player)
            }
            let target = min(resumeTime, max(0, totalDuration - 0.05))
            if requested != nil { currentTime = target }
            if target > 0 || requested != nil {
                // Explicit completion-handler variant: in an async context the
                // await-ing overload would otherwise win and serialize the seek.
                player?.seek(
                    to: VideoCompositionBuilder.time(target),
                    toleranceBefore: .zero,
                    toleranceAfter: .zero,
                    completionHandler: { _ in }
                )
            }
            if wasPlaying { player?.play() }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func observeStatus(of item: AVPlayerItem) {
        if item.status == .readyToPlay {
            if Self.forcesPreviewFailure {
                previewItemFailed(summary: "forced by -ShotDexFailPreview")
            } else {
                hasPreviewFrame = true
                previewHealth.itemReady()
            }
        }
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let error = item.error as NSError?
            Task { @MainActor [weak self] in
                guard let self, item === self.playerItem else { return }
                switch status {
                case .readyToPlay:
                    // `-ShotDexFailPreview` (DEBUG): a UI route photographs
                    // the failed preview (FS-12.01 §8) on a simulator whose
                    // player plays — every item reports failed instead.
                    if Self.forcesPreviewFailure {
                        self.previewItemFailed(summary: "forced by -ShotDexFailPreview")
                        return
                    }
                    self.hasPreviewFrame = true
                    self.previewHealth.itemReady()
                case .failed:
                    let underlying = error?.userInfo[NSUnderlyingErrorKey] as? NSError
                    let summary = "\(error?.domain ?? "-") \(error?.code ?? 0) \(error?.localizedDescription ?? "-") underlying \(underlying?.domain ?? "-") \(underlying?.code ?? 0)"
                    self.previewItemFailed(summary: summary)
                default:
                    break
                }
            }
        }
    }

    private static var forcesPreviewFailure: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-ShotDexFailPreview")
        #else
        false
        #endif
    }

    private func previewItemFailed(summary: String) {
        Self.previewLog.error("Preview item failed: \(summary, privacy: .public)")
        // Every edit rebuilds the item; one that fails the same way each
        // time must not bring the alert back after every trim. Said once,
        // until a preview plays again; the stage keeps saying it quietly
        // meanwhile.
        guard previewHealth.itemFailed() else { return }
        // AVFoundation's own text here is "The operation could not be
        // completed"; the codes go to the log instead.
        errorMessage = String(
            localized: "The preview can't play this project. Your clips and edits are kept.",
            comment: "Video Studio: the preview player failed to load the project"
        )
    }

    private func attachObservers(to player: AVPlayer) {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 3, timescale: 100),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                self.currentTime = time.seconds
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                // Every player item in the process posts this; only ours counts.
                guard let self, (note.object as? AVPlayerItem) === self.playerItem else { return }
                guard self.loopsPlayback else {
                    self.isPlaying = false
                    return
                }
                self.seek(to: self.recipe.inOutRange.loopStart)
                self.player?.play()
                self.isPlaying = true
            }
        }
        syncLoopBoundary()
    }

    private func detachObservers() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let loopBoundaryObserver { player?.removeTimeObserver(loopBoundaryObserver) }
        loopBoundaryObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
    }
}
