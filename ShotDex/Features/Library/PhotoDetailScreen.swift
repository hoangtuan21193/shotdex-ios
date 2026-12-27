import AVKit
import CoreLocation
import ImageIO
import MapKit
import Photos
import ShotDexKit
import SwiftUI
import UIKit

/// Presentation target for the fullscreen viewer, captured at tap time. Holds
/// the stable id (for `fullScreenCover(item:)` identity) plus the starting
/// index — resolved once, so an in-viewer deletion that prunes the source can't
/// blank the cover by re-resolving a now-missing id every parent render.
struct PhotoViewerTarget: Identifiable, Hashable {
    let id: String
    let startIndex: Int
}

/// A pending slideshow — the run to play and where in it to start.
struct SlideshowPresentation: Identifiable {
    let id = UUID()
    let assetIds: [String]
    let startIndex: Int
}

private struct PhotoDetailActionTarget: Identifiable {
    let id: String
    let asset: PHAsset
    let sourceAlbum: PHAssetCollection?
    /// For the editor: the file *Edit which version?* chose.
    var editSource: PhotoEditSource? = nil
}

/// Fullscreen photo viewer: horizontal paging between photos, pinch/double-tap
/// zoom, swipe-down to dismiss, share, favorite, and the metadata panel.
struct PhotoDetailScreen: View {
    @Environment(\.theme) private var theme
    /// The environment's dismiss, read by a zero-size child instead of
    /// this body: with accessibility on (VoiceOver, Voice Control, a UI
    /// test) the frame's navigation stack hands down a new `DismissAction`
    /// on every update, and a body that reads it re-rendered forever — the
    /// main thread pinned at 100% the moment a viewer was pushed in the
    /// iPad frame (row 23b, measured with `_printChanges`: "_dismiss changed").
    @State private var dismiss = DismissActionBox()
    /// The grid this viewer came from: it follows the photo on screen so the
    /// close zoom lands on the right tile (FS-02 §8 D5).
    @Environment(\.photoViewerLink) private var viewerLink
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppDependencies.self) private var dependencies
    /// FS-27 §3.2 (row 29f): rotate is an edit written to the photo — the
    /// Unlock sheet after the free week, then the turn by itself.
    @State private var unlockRequest: UnlockRequest?

    private func rotate(_ ids: [String], _ direction: PhotoRotationDirection) {
        let access = dependencies.access, rotator = dependencies.photoRotator
        Task { await access.runPaid(.viewerRotate, present: { unlockRequest = $0 }) { rotator.rotate(ids, direction) } }
    }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppNavigation.self) private var navigation
    /// Pushed in the iPad frame's content column (FS-21.02 §3, K4): Back is
    /// the navigation bar's, the actions are the toolbar's, the menu bar stays.
    @Environment(\.isViewerInFrame) private var isInFrame
    @Environment(\.shellViewer) private var shellViewer
    /// The frame's shape: the inspector is a column when pinned, the 576pt
    /// sheet between 700 and 1099pt (FS-21.02 §3, row 22f2).
    @Environment(\.viewerFrameLayout) private var frameLayout
    /// Opened from Hidden: nothing goes to the external screen, and it
    /// stays black while this viewer is up (FS-26 §4, AC-15).
    @Environment(\.isExternalProjectionPrivate) private var isExternalProjectionPrivate
    @State private var externalPrivacy: ExternalPrivacyLease?
    /// The inspector's column, remembered per window (FS-21.01 §4); the
    /// board draws it open.
    @SceneStorage("viewer.isInspectorPresented") private var isInspectorColumnRemembered = true
    @State private var inspector = ViewerInspectorState(isColumnOpen: true)
    /// The remembered column has been read: until then no column is laid
    /// out, so a closed one does not appear and vanish during the push (R1).
    @State private var hasRestoredInspector = false
    /// The layout the inspector was last fitted to; a live resize settles
    /// before the column turns into the sheet (`settleInspectorLayout`).
    @State private var inspectorLayout: ShellLayout?
    /// ⌘I or the File section's Get Info: the inspector scrolls there.
    @State private var scrollsToGetInfo = false
    /// A frame toolbar glyph's width: the bar adds 7pt a side, so each
    /// button is the board's 44pt (FS-21 AC-59; measured 58 with a 44pt
    /// label, 40.5 with none).
    private static let toolbarGlyphWidth: CGFloat = AppTheme.Size.minTouch - 14
    /// Hide Inspector's pressed disc: inside the 44pt capsule, 4pt clear of it.
    private static let pressedDiscSide: CGFloat = AppTheme.Size.minTouch - 8
    /// The External Display pill's drop below the chrome row's top (board
    /// `IP_ExternalDisplay`: y 108 in the window).
    private static let externalPillTop: CGFloat = 6
    /// …and its inset from the chrome row's leading edge (board x 24).
    private static let externalPillLeading: CGFloat = 6
    /// On a cover, the pill's gap under Close (boards `PH_ExternalDisplay`:
    /// Close 70–122, pill 134; `DI_ExternalDisplay`: Close 32–84, pill 96).
    private static let externalPillGap: CGFloat = 12

    /// The page's width: under the frame's pinned width (1100) the toolbar
    /// drops Zoom and Rotate, which stay in ⋯ and the menu bar (FS-21.02 §3).
    @State private var pageWidth: CGFloat = 0

    let model: any PhotoBrowsingSource
    @State var currentIndex: Int

    /// Bumped after an in-viewer deletion prunes the source; forces the pager
    /// to rebuild the current page even when the (clamped) index is unchanged.
    @State private var reseatToken = 0
    @State private var isMetadataPresented = false
    /// Live Text: off by default so the analysis only runs when asked for, and
    /// so text selection never steals the pinch and swipe gestures.
    @State private var isLiveTextActive = false
    @State private var slideshow: SlideshowPresentation?
    /// The burst frame picker for the photo on screen (FS-02.05).
    @State private var burstFrames: BurstFramesRequest?
    @State private var trimTarget: VideoTrimPresentation?
    @State private var panoramaTarget: PanoramaPresentation?
    /// The Handoff offer for the photo on screen, and the lookup that builds
    /// it — asking PhotoKit for a cloud identifier is a round trip.
    @State private var handoffActivity: NSUserActivity?
    @State private var handoffTask: Task<Void, Never>?
    @State private var isSavingLiveVideo = false
    @State private var liveVideoErrorMessage: String?
    /// Set while the Hide confirmation is up, holding the photo it is about.
    ///
    /// Hiding is one-way from inside this app: iOS 16 took the hidden album
    /// away from every app but Photos, so ShotDex can write the flag and then
    /// never see the photo again to undo it. That is exactly the case Apple's
    /// own guidance reserves an alert for.
    @State private var pendingHide: PendingHide?
    /// The Hide rows for the photo on screen (FS-19.04 §3), read on each
    /// page change rather than on every redraw.
    @State private var hideCommands: [HideCommand] = [.hide]
    /// Where the edits of the photo on screen are; nil until read. Revert to
    /// Original… shows only for an edited one (FS-02.04 §9b).
    @State private var currentEdits: (id: String, edits: PhotoReverter.Edits)?
    @State private var editsProbeTask: Task<Void, Never>?
    @State private var pendingRevert: PendingRevert?
    @State private var revertFailure: RevertFailure?
    @State private var editorTarget: PhotoDetailActionTarget?
    /// A file photo's copy open in the editor (FS-19.02 §3).
    @State private var fileEditorTarget: FileCopyPhoto?
    /// A photo that goes by a folder's id is in Photos too.
    @State private var hasPhotosCopy = false
    /// The folder or drive file Edit opens for a photo with no asset; nil
    /// when its only copies are on a server, whose originals come down
    /// through the server editor (FS-17.06) instead.
    @State private var fileEditURL: URL?
    /// Edit on a RAW this iOS build can't read says so instead of opening
    /// the editor (FS-03.04b §3).
    @State private var unsupportedRAWMessage: UnsupportedRAWMessage?
    @State private var isUnsupportedRAWCardPresented = false
    /// The offline-source glyph's note.
    @State private var isOfflineNotePresented = false
    @Environment(UnsupportedRAWIndex.self) private var unsupportedRAWIndex: UnsupportedRAWIndex?
    /// Stars and flags (FS-01.12): written by ⋯ and the keys, confirmed by a
    /// toast, read by Info.
    @Environment(PhotoMarks.self) private var photoMarks: PhotoMarks?
    /// Cull From Here (FS-01.12b §5): the viewer's list, from this photo.
    @State private var cullRequest: CullRequest?
    @State private var keepRequest: KeepRequest?
    /// Export… of the photo on screen (FS-03.07b §3).
    @State private var fileExportRequest: FileExportRequest?
    @State private var markupRequest: MarkupRequest?
    @State private var compressionTarget: PhotoDetailActionTarget?
    @State private var videoStudioTarget: PhotoDetailActionTarget?
    /// Asset saved by the editor, waiting for its cover to finish dismissing —
    /// then the viewer pages to it (Save Changes: this page rebuilt with the
    /// edit; Save Copy: the new copy, once the library change lands).
    @State private var pendingSavedAssetID: String?
    @State private var revealSavedTask: Task<Void, Never>?
    /// True while the current image is pinch/double-tap zoomed in — hides all
    /// chrome (top bar, action buttons, status cluster) so nothing overlaps the photo.
    @State private var isZoomed = false
    /// Portrait immersive playback: hides viewer chrome without requesting an
    /// interface rotation.
    @State private var isVideoFullscreen = false
    /// Shared visibility for every video overlay: transport, top info and bottom
    /// actions disappear together after idle playback.
    @State private var isVideoChromeVisible = true
    @State private var isCurrentVideoPlaying = false
    @State private var videoChromeHideTask: Task<Void, Never>?
    /// Measured height of the bottom action bar. Fed to the pager so a video's
    /// custom transport renders above the bar.
    @State private var bottomChromeHeight: CGFloat = 0
    /// Bottom safe-area inset (home indicator). The panel lives inside the safe
    /// area, so the video inset must clear this gap too, not just the panel.
    @State private var safeAreaBottom: CGFloat = 0
    @State private var safeAreaTop: CGFloat = 0
    /// The Duo's inner display, whose top corners the chrome has to clear —
    /// see `CompareLayout.duoInnerTopInset`.
    @State private var isDuoInner = false
    /// Swipe-down to close, in flight (FS-02 §8 D2): drives the photo's
    /// offset and scale and the background and chrome fade.
    @State private var dismissDrag = ViewerDismissDrag()
    @State private var currentFilename: String?
    /// Fetched lazily per page — reading a resource's file size loads the
    /// asset's original-metadata property set (an on-demand iCloud/main-queue
    /// fetch), too costly for the index pass, fine for one visible photo.
    @State private var currentFileSize: Int?
    /// Full row of the current page, fetched on index change — a computed
    /// lookup would hit the source (Library: a DB read) on every body
    /// evaluation, and the dismiss drag evaluates the body per frame.
    @State private var currentMetadata: PhotoMetadata?
    /// Resolved PHAsset of the current page — feeds the raw-metadata sheet.
    @State private var currentAsset: PHAsset?
    /// A photo with no asset — only in a folder, on a drive or on a server:
    /// whether its original can be opened now (FS-19.01b §1, FS-19.03 §6).
    @State private var fileReachability: CopyReachability?
    /// The ShotDex confirmation of a deletion that reaches a file or a
    /// server copy — those have no system dialog of their own (FS-19.04 §2).
    @State private var sourceDeletion: DeletionTargetQueries.Request?

    /// True for a photo that has no Photos asset: the Photos-only rows
    /// (Copy, Duplicate, Adjust Date and Location, Live Text) are not offered.
    private var isFilePhoto: Bool { currentAsset == nil && currentMetadata != nil }

    /// Share, Export and Delete need the original; an offline source dims them.
    private var filePhotoIsOffline: Bool { isFilePhoto && fileReachability?.canOpenOriginal == false }
    /// iCloud download state of the *current* page, bubbled up from the pages so
    /// the ring can live in the status cluster (pages report their own index; only
    /// the visible page's updates are kept).
    /// The person hid the chrome with a tap (FS-02 §8 D1): one flag for the
    /// whole viewer, so it survives paging (D3) and only a tap brings the
    /// chrome back. Zoom and video idle hide it on their own, without it.
    @State private var isChromeHidden = false
    @State private var downloadProgress: Double = 0
    @State private var isDownloading = false
    /// True once a download has shown zero progress for a full stall window —
    /// iCloud isn't serving (device-level issue); the ring flips to a warning
    /// badge so the user doesn't stare at an endless spinner.
    @State private var isDownloadStalled = false
    @State private var stallWatchTask: Task<Void, Never>?
    /// Latest explicit full-original download state per page index. Local-only
    /// paging reports false to clear stale state; zoom downloads are isolated
    /// by index so their ring never leaks onto the next page.
    @State private var pageDownload: [Int: (progress: Double, downloading: Bool)] = [:]
    /// What the one offline check found for the page on screen (FS-02.06
    /// §4): only that page is asked, once per visit, and again when a
    /// download on it ends. Never stored — the system can offload an
    /// original again without saying so.
    @State private var originalAvailability: (id: String, value: OriginalAvailability)?
    @State private var originalProbeTask: Task<Void, Never>?

    /// No-progress window before a download is declared stalled.
    private static let stallWindow: Duration = .seconds(15)
    /// Glass buttons can render beyond their 52 pt layout bounds. Keep the
    /// transport one spacing tier above that visual bloom.
    private static let videoActionBarClearance: CGFloat = 40
    private static let estimatedActionBarHeight: CGFloat = 64
    private static let videoChromeIdleDelay: Duration = .seconds(3)

    var body: some View {
        ZStack {
            // Chrome on: the Darkroom page (DESIGN.md §2a); chrome off:
            // only the photo, on black (FS-02 §8 D2). A clip plays on black
            // either way — its transport is drawn for it.
            (showsViewerChrome && !isCurrentVideo ? theme.page : Color.black)
                .ignoresSafeArea()
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: showsViewerChrome)
                // Swipe-down: the grid shows through as the finger travels
                // (the cover's own background is clear, `photoViewerCover`).
                // Pushed in the frame nothing is under the page, so it stays
                // opaque and the zoom back to the tile ends it (22f R1).
                .opacity(isInFrame ? 1 : dismissDrag.backgroundOpacity)

            // UIKit UIPageViewController — pages are created lazily via its
            // data source, so a library of any size stays cheap and paging is
            // native (a windowed SwiftUI `TabView(.page)` remounted pages on
            // every index change and stuttered/stuck mid-swipe).
            PhotoPager(
                source: model,
                photoLibrary: photoLibrary,
                // A private viewer (Hidden) hands no clip to the external
                // screen (FS-26 §4, AC-15).
                externalVideoDisplay: isExternalProjectionPrivate ? nil : dependencies.externalDisplay,
                originalFetcher: dependencies.originalFetcher,
                currentIndex: $currentIndex,
                reseatToken: reseatToken,
                videoBottomInset:
                    max(bottomChromeHeight, isInFrame ? 0 : Self.estimatedActionBarHeight)
                    + safeAreaBottom
                    + Self.videoActionBarClearance,
                videoFullscreenEdgeInset: max(24, max(safeAreaTop, safeAreaBottom)),
                isVideoFullscreen: isVideoFullscreen,
                // A tap-hidden chrome hides the clip's transport too (FS-02 §8).
                isVideoChromeVisible: isVideoChromeVisible && !isChromeHidden,
                isLiveTextActive: isLiveTextActive,
                onVideoFullscreenChange: { fullscreen in
                    if reduceMotion {
                        isVideoFullscreen = fullscreen
                    } else {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isVideoFullscreen = fullscreen
                        }
                    }
                },
                onVideoPlaybackChange: { index, playing in
                    guard index == currentIndex else { return }
                    handleVideoPlaybackChange(playing)
                },
                onVideoInteraction: showVideoChrome,
                onVideoTap: handleContentTap,
                onDragProgress: { translation, height in
                    dismissDrag = ViewerDismissDrag(translation: translation, containerHeight: height)
                },
                onDragEnded: { shouldDismiss in
                    if shouldDismiss {
                        // The photo stays where the finger left it; the zoom
                        // transition takes it from there back into its tile.
                        dismiss()
                    } else if dismissDrag.isActive {
                        // A paging touch fails the pan with nothing moved:
                        // no spring to run then.
                        withAnimation(reduceMotion ? AppTheme.Motion.standard : AppTheme.Motion.panelSpring) {
                            dismissDrag = ViewerDismissDrag()
                        }
                    }
                },
                onZoomChange: { scale in
                    withAnimation(.easeInOut(duration: 0.2)) { isZoomed = scale > 1.01 }
                },
                onVisibleRegionChange: { index, region in
                    guard index == currentIndex else { return }
                    projectRegion(region)
                },
                onSwipeUp: {
                    if isInFrame {
                        if !inspector.isOpen(layout: frameLayout) || isChromeHidden { runInspector(.toggle) }
                    } else {
                        isMetadataPresented = true
                    }
                },
                onDownloadStateChange: { index, progress, downloading in
                    // Only an explicit zoom/original stream needs to extend the
                    // indexing pause. Local paging reports false merely to
                    // clear stale state for that page.
                    if downloading {
                        dependencies.indexInteractionGate.touch()
                    }
                    recordDownloadState(index: index, progress: progress, downloading: downloading)
                },
                onMetadataRefresh: { index in
                    guard index == currentIndex else { return }
                    refreshRowMetadata(index: index)
                }
            )
            // Under the bars, never under the inspector column: the column
            // is a trailing safe area, and the photo fits beside it (R1,
            // measured: a square photo ran 360pt under the column).
            .ignoresSafeArea(edges: isInFrame ? [.top, .bottom, .leading] : .all)
            .modifier(DismissDragPhotoEffect(drag: dismissDrag, reduceMotion: reduceMotion))

            if showsViewerChrome {
                VStack(spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        // In the frame the navigation bar's Back closes it.
                        if !isInFrame {
                            // FS-26 §5 on a cover (boards `PH_ExternalDisplay`,
                            // `DI_ExternalDisplay`): the status pill under Close,
                            // 12pt below it; it goes with the chrome.
                            VStack(alignment: .leading, spacing: Self.externalPillGap) {
                                GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") {
                                    dismiss()
                                }
                                if showsExternalDisplayControls {
                                    ExternalDisplayStatusPill(playsVideo: currentVideoPlaysExternally)
                                }
                            }
                        } else if showsExternalDisplayControls {
                            // FS-26 §5: on the stage under the toolbar; it
                            // goes with the chrome.
                            ExternalDisplayStatusPill(playsVideo: currentVideoPlaysExternally)
                                .padding(.top, Self.externalPillTop)
                                .padding(.leading, Self.externalPillLeading)
                        }
                        // No summary of the photo up here (user 2026-11-20):
                        // date, camera and exposure are in Info, and the row
                        // is left to the photo. Only what needs saying now —
                        // a download, a RAW iOS can't edit, an offline
                        // source — sits in the trailing corner.
                        Spacer(minLength: 0)
                        statusCluster
                    }
                    .frame(minHeight: AppTheme.Size.rowMinHeight)
                    .padding(.horizontal)
                    .padding(.top, chromeTopInset)
                    Spacer()
                    // In the frame the toolbar carries them (`frameToolbar`);
                    // the filmstrip takes the foot of the column (row 22f3).
                    if isInFrame {
                        ViewerFilmstrip(
                            source: model,
                            currentIndex: currentIndex,
                            trailingInset: frameLayout?.inspectorIsColumn == true && inspectorShown ? ShellLayout.inspectorWidth : 0,
                            // The page's colour: a clip's page is black (R1: a white strip under it).
                            background: isCurrentVideo ? .black : theme.page
                        ) { index in
                            jump(to: index)
                        }
                        .ignoresSafeArea(edges: .bottom)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(key: ChromeHeightKey.self, value: proxy.size.height)
                            }
                        )
                    }
                    if !isInFrame, let metadata = currentMetadata {
                        actionBar(metadata)
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: ChromeHeightKey.self,
                                        value: proxy.size.height
                                    )
                                }
                            )
                    }
                }
                .transition(.opacity)
                .opacity(dismissDrag.chromeOpacity)
                // Faded out mid-drag, it must not take a stray touch.
                .allowsHitTesting(!dismissDrag.isActive)
            }
        }
        // Zoomed in, the chrome is gone but the zoom is what downloads the
        // original: the ring alone, top-right, until it arrives (FS-02.06
        // AC-2). No number; VoiceOver reads the percent.
        .overlay(alignment: .topTrailing) { zoomedDownloadCorner }
        #if DEBUG
        // `-ShotDexFakeExternalDisplay pip` on a cover: the app-level corner
        // is under the cover, so the viewer draws the small external screen
        // itself, top-trailing, clear of Close and the pill.
        .overlay(alignment: .topTrailing) {
            if !isInFrame, ExternalScreenPreview.showsPictureInPicture {
                ExternalScreenPictureInPicture()
                    .padding(.top, 40)
            }
        }
        #endif
        .onGeometryChange(for: Bool.self) { proxy in
            let insets = proxy.safeAreaInsets
            let window = VideoStudioWindowClass.windowSize(
                content: proxy.size,
                top: insets.top,
                bottom: insets.bottom,
                leading: insets.leading,
                trailing: insets.trailing
            )
            return VideoStudioWindowClass.resolve(window: window, trailingInset: insets.trailing) == .duoInner
        } action: { isDuoInner = $0 }
        .background(
            // A GeometryReader that ignores the safe area reports the inset it
            // covers — how we read the home-indicator gap without disturbing the
            // safe-area-respecting chrome above.
            GeometryReader { proxy in
                Color.clear
                    .preference(key: SafeAreaBottomKey.self, value: proxy.safeAreaInsets.bottom)
                    .preference(key: SafeAreaTopKey.self, value: proxy.safeAreaInsets.top)
            }
            .ignoresSafeArea()
        )
        .onPreferenceChange(SafeAreaBottomKey.self) { safeAreaBottom = $0 }
        .onPreferenceChange(SafeAreaTopKey.self) { safeAreaTop = $0 }
        .onPreferenceChange(ChromeHeightKey.self) { bottomChromeHeight = $0 }
        // Not under any cover of its own: a presented view's key commands
        // reach the presenter's too, so the slideshow's ← → B would lose to
        // these, and the editor's B (Compare) would also blank the external
        // screen through the Viewer's B (row 28j).
        .background { if !hasCover { arrowKeys } }
        // The inspector before the toolbar: attached after it, `.inspector`
        // took the column's toolbar items with it (as on the Library).
        .shellInspector(
            isInFrame ? frameLayout : nil,
            isPresented: inspectorBinding,
            title: String(localized: "Info", comment: "iPad viewer: title of the inspector sheet in a narrow window")
        ) {
            ViewerInspector(
                asset: currentAsset,
                metadata: currentMetadata,
                marks: currentMetadata.flatMap(currentMarks),
                isOriginalInCloud: isOriginalInCloud,
                scrollsToGetInfo: $scrollsToGetInfo
            )
            .environment(dependencies)
            .environment(photoLibrary)
        }
        .modifier(FrameViewerChrome(isInFrame: isInFrame, showsChrome: showsViewerChrome, reduceMotion: reduceMotion) {
            frameToolbar
        })
        .background {
            // The marks' bare keys (0–5, P, X, U) ride the bottom bar on a
            // cover; in the frame there is none.
            if isInFrame {
                PhotoMarkKeyButtons(ids: { currentMetadata.map { [$0.assetId] } ?? [] })
                frameKeys
            }
        }
        .statusBarHidden(shouldHideStatusBar)
        .background { DismissActionReader(box: dismiss) }
        // The iPad frame's menu bar steps aside while this covers it
        // (FS-21.01 §7); pushed in the frame it stays, and answers for this
        // photo (`answerMenuBar`).
        .focusedSceneValue(\.shellIsCovered, !isInFrame || hasOwnPresentation ? true : nil)
        .onChange(of: menuBarRows, initial: true) { _, rows in answerMenuBar(rows) }
        // Chrome hidden in the frame: the window's status bar goes too.
        .onChange(of: showsViewerChrome, initial: true) { _, shows in
            guard isInFrame, let shellViewer, shellViewer.hidesStatusBar == shows else { return }
            shellViewer.hidesStatusBar = !shows
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .persistentSystemOverlays(showsViewerChrome ? .automatic : .hidden)
        // Info opened by a swipe or a key brings the chrome back with it.
        .onChange(of: currentIndex, initial: true) { _, index in
            if let id = model.photoId(at: index) { viewerLink?.focus(on: id) }
        }
        .onChange(of: isMetadataPresented) { _, presented in
            if presented { isChromeHidden = false }
        }
        // The inspector's remembered column, and its shape across 1100pt (AC-26).
        .onAppear {
            if !hasRestoredInspector {
                inspector.isColumnOpen = isInspectorColumnRemembered
                inspectorLayout = frameLayout
                hasRestoredInspector = true
            }
        }
        .onChange(of: inspector.isColumnOpen) { _, open in isInspectorColumnRemembered = open }
        // A Stage Manager drag crosses 1100pt many times: the column turns
        // into the sheet (or back) once the width has settled (R1).
        .task(id: frameLayout) { await settleInspectorLayout() }
        .onChange(of: inspector.getInfoRequest) { _, _ in scrollsToGetInfo = true }
        // Blank Display from the menu or key B: said out loud (FS-26 §7), the
        // pill only changes in place.
        .onChange(of: dependencies.externalDisplay.isBlank) { _, blank in
            guard showsExternalDisplayControls else { return }
            // The editor (its ⇧B) and the Video Studio (its B) over the
            // Viewer say it themselves; the slideshow leaves it to this line.
            guard editorTarget == nil, fileEditorTarget == nil, videoStudioTarget == nil else { return }
            // Blank off with a clip held: the clip's own line below says it.
            guard blank || !currentVideoPlaysExternally else { return }
            AccessibilityNotification.Announcement(ExternalDisplayStatusPill.statusText(isBlank: blank)).post()
        }
        // The clip moves to the external screen (the phone keeps its still):
        // said once, as the pill changes.
        .onChange(of: currentVideoPlaysExternally) { _, plays in
            guard plays else { return }
            AccessibilityNotification.Announcement(ExternalDisplayStatusPill.statusText(isBlank: false, playsVideo: true)).post()
        }
        .onChange(of: inspectorShown, initial: true) { _, shown in
            guard isInFrame, let shellViewer, shellViewer.isInspectorShown != shown else { return }
            shellViewer.isInspectorShown = shown
        }
        // Esc closes, as the hardware keyboard rules say (FS-02.01b §2, §8 A6).
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        // VoiceOver's two-finger scrub closes too: the swipe-down is a pan
        // VoiceOver does not deliver, and Close may be tap-hidden.
        .accessibilityAction(.escape) { dismiss() }
        // A close that did not finish (interrupted transition) must not
        // leave the chrome faded and the photo shrunk.
        .onAppear { dismissDrag = ViewerDismissDrag() }
        // The viewer is a fullScreenCover, so a sheet presented from the root
        // cannot reach over it — it hosts the shared action sheets itself.
        // Its own coordinator, not the root's: see `viewerAssetActions`.
        .assetActionHost(dependencies.viewerAssetActions)
        .appBannerHost(dependencies.banner, bottomInset: 120)
        // FS-26 §6: `External Display Disconnected` where the status pill was
        // — under Close on a cover, under the toolbar in the frame.
        .externalDisplayDisconnectToast(top: chromeTopInset + (isInFrame ? Self.externalPillTop : 52 + Self.externalPillGap))
        // A key or a ⋯ row changed this photo's marks: nothing on the chrome
        // shows them, so a toast says what they are now (FS-01.12 §7).
        .onChange(of: currentMarkState) { old, new in
            guard let old, let new, old.id == new.id, old.marks != new.marks else { return }
            dependencies.banner.show(MarkCopy.viewerToast(new.marks))
        }
        .cullPresenter($cullRequest)
        .keepOnIPhonePresenter($keepRequest)
        .fileExportPresenter($fileExportRequest)
        .unlockSheet(item: $unlockRequest)
        .fullScreenCover(item: $burstFrames) { request in
            BurstFramesScreen(request: request, onDeleted: { kept in
                // Stand on the first frame kept once the source has it.
                if let first = kept.first { pendingSavedAssetID = first; revealSavedAssetIfNeeded() }
            })
            .environment(dependencies)
            .environment(photoLibrary)
        }
        .fullScreenCover(item: $slideshow, onDismiss: {
            // End Slideshow: the external screen goes back to the Viewer's
            // photo (FS-26 §4) — the iPad is back on it.
            if let id = model.photoId(at: currentIndex) { projectCurrentPhoto(assetId: id) }
        }) { presentation in
            SlideshowScreen(
                assetIds: presentation.assetIds,
                startIndex: presentation.startIndex,
                title: model.sourceAlbum?.localizedTitle,
                metadata: { [model] id in model.metadata(for: id) },
                isPrivate: isExternalProjectionPrivate
            )
            .environment(photoLibrary)
            .environment(dependencies.externalDisplay)
        }
        .alert(
            "Couldn't Save Video",
            isPresented: Binding(
                get: { liveVideoErrorMessage != nil },
                set: { if !$0 { liveVideoErrorMessage = nil } }
            ),
            presenting: liveVideoErrorMessage
        ) { _ in
            Button("OK", role: .cancel) { liveVideoErrorMessage = nil }
        } message: { message in
            Text(message)
        }
        .sourceDeletion($sourceDeletion) { removed, _ in afterSourceDeletion(removed) }
        .onChange(of: currentIndex) { _, _ in
            isLiveTextActive = false
            recordCurrentAsViewed()
        }
        .onAppear {
            recordCurrentAsViewed()
            // The share sheet's "Edit in ShotDex" lands here and means the
            // editor, not the viewer. Consumed once, so paging to the next photo
            // is a plain view again.
            if navigation.consumePendingEditorRequest(), let currentAsset {
                openEditor(for: currentAsset)
            }
        }
        // In the frame the inspector holds Info (`frameInspector`).
        .formSheet(isPresented: isInFrame ? .constant(false) : $isMetadataPresented) {
            MetadataPanel(
                asset: currentAsset,
                indexedMetadata: currentMetadata,
                marks: currentMetadata.flatMap(currentMarks),
                isOriginalInCloud: isOriginalInCloud
            )
                // On the Duo's inner display this covers the screen in three
                // columns (`formSheet`); elsewhere a sheet that opens at the
                // medium detent.
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .unsupportedRAWAlert($unsupportedRAWMessage, shareOriginal: shareCurrentOriginal)
        .fullScreenCover(item: $editorTarget) { target in
            PhotoEditorScreen(
                asset: target.asset,
                sourceAlbum: target.sourceAlbum,
                // Only so a text overlay can say "Shot on …" — the row is already
                // in hand for the viewer.
                metadata: currentMetadata,
                editSource: target.editSource,
                onSaved: { pendingSavedAssetID = $0 }
            )
        }
        .fullScreenCover(item: $fileEditorTarget) { file in
            PhotoEditorScreen(fileCopy: file, metadata: currentMetadata)
        }
        .markupPresenter($markupRequest)
        // Reveal only once the cover is gone — paging the viewer underneath a
        // dismissing full-screen cover just flashes.
        .onChange(of: editorTarget?.id) { _, targetID in
            if targetID == nil { revealSavedAssetIfNeeded() }
        }
        .fullScreenCover(item: $compressionTarget) { target in
            CompressionScreen(
                assets: [target.asset],
                sourceAlbum: target.sourceAlbum
            )
        }
        .fullScreenCover(item: $videoStudioTarget) { target in
            VideoStudioScreen(
                assets: [target.asset],
                mode: .singleVideo,
                onSaved: { pendingSavedAssetID = $0 }
            )
        }
        .onChange(of: videoStudioTarget?.id) { _, targetID in
            if targetID == nil { revealSavedAssetIfNeeded() }
        }
        .fullScreenCover(item: $panoramaTarget) { target in
            PanoramaScreen(asset: target.asset)
        }
        .fullScreenCover(item: $trimTarget) { target in
            VideoTrimScreen(asset: target.asset) {
                // The clip's own bytes changed, so the page has to be rebuilt:
                // its `AVPlayerItem` still points at the untrimmed version.
                reseatToken += 1
                refreshCurrentPhoto()
            }
        }
        .viewerAlerts(
            pendingHide: $pendingHide,
            onHide: { pending in
                dependencies.viewerAssetActions.hide(pending.command, ids: [pending.id])
                // Hidden photos leave every grid, this pager included.
                afterSourceDeletion([pending.id])
            }
        )
        .revertAlerts(pending: $pendingRevert, failure: $revertFailure, onRevert: revert)
        // An edit made while the viewer is up: a turn, a file photo's
        // editor, a change from Photos.
        .onChange(of: photoLibrary.libraryChangeToken) { _, _ in probeEdits() }
        .onChange(of: dependencies.photoRotator.isBusy) { _, busy in if !busy { probeEdits() } }
        .onChange(of: fileEditorTarget?.id) { _, target in if target == nil { probeEdits() } }
        // Same photo, new picture (Rotate, Revert to Original): draw its page again.
        .onReceive(NotificationCenter.default.publisher(for: .photoPictureChanged)) { note in
            guard let id = model.photoId(at: currentIndex), note.object as? String == id else { return }
            reseatToken += 1
            refreshCurrentPhoto()
        }
        .onChange(of: currentIndex) { _, newIndex in
            dependencies.indexInteractionGate.touch()
            model.loadNextPageIfNeeded(currentIndex: newIndex)
            refreshCurrentPhoto()
        }
        .onAppear {
            // Viewer open = interactive demand: the index pipeline stops
            // spawning iCloud reads so this photo's download comes through
            // in seconds instead of queueing behind the EXIF pass.
            dependencies.indexInteractionGate.beginInteraction()
            if isExternalProjectionPrivate {
                if externalPrivacy == nil {
                    externalPrivacy = dependencies.externalDisplay.privateContextLease()
                }
                externalPrivacy?.begin()
            }
            refreshCurrentPhoto()
        }
        .onDisappear {
            dependencies.indexInteractionGate.endInteraction()
            externalPrivacy?.end()
            stallWatchTask?.cancel()
            stallWatchTask = nil
            videoChromeHideTask?.cancel()
            videoChromeHideTask = nil
            revealSavedTask?.cancel()
            revealSavedTask = nil
            editsProbeTask?.cancel()
            editsProbeTask = nil
            // Closing the viewer withdraws the offer: nothing is on screen to
            // hand over any more.
            handoffTask?.cancel()
            handoffTask = nil
            handoffActivity?.invalidate()
            handoffActivity = nil
        }
        // The viewer measures the Duo's inner display itself (it is a full-
        // screen cover); Photo Info's `formSheet` and its Done read it here.
        .environment(\.isDuoInner, isDuoInner)
    }

    /// Pages the viewer to the asset the editor just saved. Save Changes finds
    /// its index on the first try (same asset) — the reseat still matters, it
    /// rebuilds the page so the edited render replaces the cached one. Save
    /// Copy has to wait for the library change and the index's fast pass to put
    /// the new asset into the source, so this polls briefly instead of giving
    /// up on the first miss.
    private func revealSavedAssetIfNeeded() {
        guard let assetID = pendingSavedAssetID else { return }
        pendingSavedAssetID = nil
        revealSavedTask?.cancel()
        revealSavedTask = Task {
            for _ in 0..<20 {
                guard !Task.isCancelled else { return }
                if let index = model.index(of: assetID) {
                    currentIndex = index
                    reseatToken += 1
                    refreshCurrentPhoto()
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// Arms a one-shot watch while a download reports zero progress; a full
    /// `stallWindow` without a byte flips `isDownloadStalled`. Any progress,
    /// completion, or page change disarms it.
    private func updateStallWatch(progress: Double, downloading: Bool) {
        if downloading && progress == 0 {
            guard stallWatchTask == nil else { return }
            stallWatchTask = Task {
                try? await Task.sleep(for: Self.stallWindow)
                guard !Task.isCancelled else { return }
                if isDownloading && downloadProgress == 0 {
                    withAnimation(.easeInOut(duration: 0.2)) { isDownloadStalled = true }
                }
            }
        } else {
            stallWatchTask?.cancel()
            stallWatchTask = nil
            if isDownloadStalled {
                withAnimation(.easeInOut(duration: 0.2)) { isDownloadStalled = false }
            }
        }
    }

    /// Re-resolves the current page's full metadata + filename.
    private func refreshCurrentPhoto() {
        // Reset the displayed ring, then re-apply the now-current page's state
        // — a swiped-to page reported its download BEFORE it became current
        // (off-screen preload), so its progress/stall lives in `pageDownload`.
        isDownloadStalled = false
        // The pager resets its own zoom on a page change but doesn't report it;
        // clear the chrome-hiding flag so a new page always shows the chrome.
        isZoomed = false
        isVideoFullscreen = false
        isVideoChromeVisible = true
        isCurrentVideoPlaying = false
        videoChromeHideTask?.cancel()
        videoChromeHideTask = nil
        stallWatchTask?.cancel()
        stallWatchTask = nil
        applyCurrentDownloadState()
        guard let assetId = model.photoId(at: currentIndex) else {
            currentMetadata = nil
            currentFilename = nil
            return
        }
        currentMetadata = model.metadata(for: assetId)
        currentAsset = model.asset(for: assetId).map(photoLibrary.current)
        fileReachability = currentAsset == nil
            ? try? CopyReachabilityQueries(database: dependencies.database).reachability(photoId: assetId)
            : nil
        fileEditURL = currentAsset == nil ? photoLibrary.filePhotoURL(assetId) : nil
        hasPhotosCopy = currentAsset == nil && photoLibrary.libraryAssetId(assetId) != nil
        hideCommands = dependencies.viewerAssetActions.hideCommands(ids: [assetId])
        updateFilename(assetId: assetId)
        probeEdits()
        probeOriginal()
        publishHandoffActivity()
        projectCurrentPhoto(assetId: assetId)
    }

    /// The photo on screen goes to the external screen (FS-26 §4); it stays
    /// there after the viewer closes. A private viewer (Hidden) reports
    /// nothing. A page change is paced (`showPage`): flicking fast through
    /// photos shows only the one paging stops on. A photo with no asset (a
    /// folder or drive file, a photo kept on This iPad) goes out when its
    /// file is here to read; a server-only photo does not (its preview is
    /// the Viewer's alone).
    private func projectCurrentPhoto(assetId: String) {
        guard !isExternalProjectionPrivate else { return }
        if let currentAsset {
            dependencies.externalDisplay.showPage(currentAsset.mediaType == .video
                ? .video(assetId: assetId)
                : .photo(assetId: assetId, region: nil))
        } else if photoLibrary.keptFileURL(assetId) != nil || fileEditURL != nil {
            dependencies.externalDisplay.showPage(.photo(assetId: assetId, region: nil))
        }
    }

    /// Match iPad Zoom (FS-26 §4, AC-3): the part of the photo on screen,
    /// as the page reports it on every zoom and pan. The external screen
    /// decides whether to follow it (the setting), so turning Match iPad
    /// Zoom back on finds the region still there.
    private func projectRegion(_ region: CGRect?) {
        // The page's own photo, resolved here: right after a page change
        // `currentAsset` and `fileEditURL` may still be the previous page's.
        guard !isExternalProjectionPrivate,
              let assetId = model.photoId(at: currentIndex)
        else { return }
        if let asset = model.asset(for: assetId) {
            guard asset.mediaType == .image else { return }
        } else if photoLibrary.keptFileURL(assetId) == nil, photoLibrary.filePhotoURL(assetId) == nil {
            return
        }
        dependencies.externalDisplay.showRegion(.photo(assetId: assetId, region: region))
    }

    /// Offers the photo on screen to the user's other devices.
    ///
    /// Re-published on every page change and cancelled when the viewer closes,
    /// so the Handoff banner always names the photo actually in front of the
    /// user. A photo with no cloud identity publishes nothing and clears what
    /// was there — handing over a photo the other device cannot find is worse
    /// than offering nothing.
    private func publishHandoffActivity() {
        handoffTask?.cancel()
        guard let asset = currentAsset else {
            handoffActivity?.invalidate()
            handoffActivity = nil
            return
        }
        let title = currentFilename
        handoffTask = Task {
            let activity = await HandoffActivity.activity(for: asset, title: title)
            guard !Task.isCancelled else { return }
            handoffActivity?.invalidate()
            handoffActivity = activity
            activity?.becomeCurrent()
        }
    }

    /// Asks, with the network off, whether the page's original is on the
    /// device (FS-02.06 AC-1). Reads a header, never downloads: the screen
    /// sized image is the pages' own business, the original comes only on
    /// zoom.
    private func probeOriginal() {
        originalProbeTask?.cancel()
        guard let asset = currentAsset, asset.mediaType == .image else {
            originalAvailability = nil
            return
        }
        let id = asset.localIdentifier
        if originalAvailability?.id != id { originalAvailability = nil }
        let item = OriginalItem(
            id: id,
            filename: currentFilename ?? "",
            photo: PixelSize(width: asset.pixelWidth, height: asset.pixelHeight)
        )
        let fetcher = dependencies.originalFetcher
        originalProbeTask = Task { @MainActor in
            let value = await fetcher.probe(item)
            guard !Task.isCancelled, currentAsset?.localIdentifier == id else { return }
            withAnimation(.easeInOut(duration: 0.2)) { originalAvailability = (id, value) }
        }
    }

    /// Whether the page on screen has its original only in iCloud.
    private var isOriginalInCloud: Bool {
        guard let originalAvailability, originalAvailability.id == currentAsset?.localIdentifier else { return false }
        return originalAvailability.value == .inCloud
    }

    /// Stores a page's download report and, when it is the visible page,
    /// reflects it in the ring. Keeps only a small window around the current
    /// index so the map can't grow across a large library.
    private func recordDownloadState(index: Int, progress: Double, downloading: Bool) {
        let wasDownloading = pageDownload[index]?.downloading == true
        pageDownload[index] = (progress, downloading)
        // A download on the page on screen just ended: ask again, so the
        // glyph goes once the original is here (AC-2).
        if index == currentIndex, wasDownloading, !downloading { probeOriginal() }
        pageDownload = pageDownload.filter { abs($0.key - currentIndex) <= 2 }
        if index == currentIndex {
            applyCurrentDownloadState()
        }
    }

    /// Drives the ring/stall watch from the current page's recorded state.
    private func applyCurrentDownloadState() {
        let state = pageDownload[currentIndex] ?? (progress: 0, downloading: false)
        downloadProgress = state.progress
        withAnimation(.easeInOut(duration: 0.2)) { isDownloading = state.downloading }
        updateStallWatch(progress: state.progress, downloading: state.downloading)
    }

    /// Streams + persists the row's EXIF so an incomplete row fills in (and
    /// never re-streams). Fired when the page appears — decoupled from the
    /// deferred full-resolution image download. Skips rows already fully
    /// indexed, and applies the refreshed row only if the user hasn't paged away.
    private func refreshRowMetadata(index: Int) {
        // A cloud file just downloaded and read (FS-19.01b §4): it has a row
        // now, so the page gets its info, actions and file like any other.
        if currentMetadata == nil, currentAsset == nil, let id = model.photoId(at: index), model.metadata(for: id) != nil {
            refreshCurrentPhoto()
            return
        }
        guard currentMetadata?.resolvedExifStatus != .indexed,
              let assetId = model.photoId(at: index)
        else { return }
        Task {
            guard let updated = await model.refreshMetadataAfterDownload(assetId: assetId) else { return }
            guard model.photoId(at: currentIndex) == assetId else { return }
            currentMetadata = updated
        }
    }

    // MARK: Chrome

    private var isCurrentVideo: Bool {
        currentAsset?.mediaType == .video
    }

    private var zoomedDownloadIndicator: ViewerDownloadIndicator {
        .placement(
            isChromeVisible: showsViewerChrome,
            // Chrome tapped away: the ring stays, alone in the corner (§8 D1).
            isZoomed: isZoomed || isChromeHidden,
            isDownloading: isDownloading || serverDownload != nil,
            isStalled: isDownloadStalled && serverDownload == nil
        )
    }

    /// The current photo's server original coming down (FS-19.03 §5), 0…1;
    /// nil unless the file is big enough to show it.
    private var serverDownload: Double? {
        model.photoId(at: currentIndex).flatMap { photoLibrary.serverOriginals.progress[$0] }
    }

    private static func serverDownloadText(_ fraction: Double) -> String {
        let percent = Int((min(1, max(0, fraction)) * 100).rounded(.down))
        return String(localized: "Downloading the original from the server, \(percent) percent",
                      comment: "VoiceOver: the viewer's ring while a server photo's original downloads")
    }

    /// The ring with the server glyph; tapping it stops the download and
    /// leaves the preview (FS-19.03 §5: progress and Cancel over 25 MB).
    private func serverDownloadRing(_ fraction: Double) -> some View {
        Button {
            if let id = model.photoId(at: currentIndex) { photoLibrary.serverOriginals.cancel(id) }
        } label: {
            ICloudDownloadRing(progress: fraction, symbol: "server.rack", accessibilityText: Self.serverDownloadText(fraction))
                .frame(width: Self.statusDiameter, height: Self.statusDiameter)
                .glassBackground(Circle())
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.serverDownloadText(fraction))
        .accessibilityHint(String(localized: "Stops the download. The preview stays.",
                                  comment: "VoiceOver hint: tapping the server download ring cancels it"))
    }

    /// The top-right corner of the photo area, inside the safe area and the
    /// chrome's 20 pt margin, so the display's rounded corner never cuts it.
    @ViewBuilder private var zoomedDownloadCorner: some View {
        Group {
            switch zoomedDownloadIndicator {
            case .cornerRing:
                if let serverDownload {
                    ICloudDownloadRing(progress: serverDownload, symbol: "server.rack",
                                       accessibilityText: Self.serverDownloadText(serverDownload))
                } else {
                    ICloudDownloadRing(progress: downloadProgress)
                }
            case .cornerStall:
                Image(systemName: "exclamationmark.icloud")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.warning)
                    .frame(width: 22, height: 22)
                    .accessibilityLabel(String(localized: "iCloud download stalled"))
            default:
                EmptyView()
            }
        }
        .padding(.top, chromeTopInset)
        .padding(.trailing, 20)
        .allowsHitTesting(false)
    }

    private var chromeTopInset: CGFloat { isDuoInner ? CompareLayout.duoInnerTopInset : 8 }

    private var showsViewerChrome: Bool {
        !isChromeHidden
            && !isZoomed
            && !isVideoFullscreen
            && (!isCurrentVideo || isVideoChromeVisible)
    }

    /// The status bar goes with the chrome (FS-02 README *Chrome*, §8 D1).
    private var shouldHideStatusBar: Bool {
        !showsViewerChrome
    }

    /// One tap on the photo or the clip (FS-02 §8 D1, D4): hide every control
    /// and leave the picture, or bring them back. A clip keeps playing; its
    /// own idle timer still hides the transport while it runs.
    private func handleContentTap() {
        let hide = showsViewerChrome
        let change = {
            isChromeHidden = hide
            if isCurrentVideo { isVideoChromeVisible = !hide }
        }
        if reduceMotion { change() } else { withAnimation(.easeInOut(duration: 0.2)) { change() } }
        if !hide, isCurrentVideo { showVideoChrome() }
    }

    // MARK: In the iPad frame (FS-21.02 §3)

    /// The frame's toolbar on the pushed viewer (board `IP_Viewer`): Back
    /// (the system's), the file name and its format over the date and
    /// "12 of 112"; then Zoom · [Favorite · Rotate · Share · Delete · ⋯] ·
    /// Info · **Edit**. It goes with the rest of the chrome on a tap.
    @ToolbarContentBuilder
    private var frameToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            ShellToolbarTitle(title: frameTitle, subtitle: frameSubtitle, badge: frameBadge)
                .padding(.horizontal, AppTheme.Spacing.sm)
        }
        // One capsule, as the board draws it: [Zoom | ♡ ↺ ⇪ 🗑 ⋯ | Info].
        // Under 1100pt, FS-21.02 §3's portrait order: Favorite · Info ·
        // Share · ⋯ · Delete (Zoom and Rotate stay in ⋯ and the menu bar).
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isNarrowFrame {
                frameToolbarButton(.favorite)
                frameInfoButton
                frameToolbarButton(.markup)
                frameToolbarButton(.share)
                frameMoreMenu
                frameExternalDisplayButton
                frameToolbarButton(.delete)
            } else {
                if !isCurrentVideo {
                    zoomMenu
                }
                ForEach(CommandCatalog.viewerToolbar) { command in
                    frameToolbarButton(command)
                }
                frameMoreMenu
                // FS-26 §5: between More and Hide Inspector, only while a
                // display shows ShotDex.
                frameExternalDisplayButton
                frameInspectorButton
            }
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            frameEditButton
        }
    }

    /// The External Display button and menu (FS-26 §5), only while a
    /// display shows ShotDex; never in a private viewer (Hidden), whose
    /// screen is black whatever the menu says.
    @ViewBuilder
    private var frameExternalDisplayButton: some View {
        if externalDisplayPlacement == .toolbarButton {
            ExternalDisplayMenuButton(
                glyphWidth: Self.toolbarGlyphWidth,
                pressedDiscSide: Self.pressedDiscSide,
                canStartSlideshow: model.photoCount > 1,
                onStartSlideshow: startSlideshow
            )
        }
    }

    /// A full-screen cover is up over the Viewer (editor, slideshow, Video
    /// Studio, Cull…): the Viewer's hidden keys go quiet under it.
    private var hasCover: Bool {
        slideshow != nil || editorTarget != nil || fileEditorTarget != nil || burstFrames != nil
            || compressionTarget != nil || videoStudioTarget != nil || panoramaTarget != nil || trimTarget != nil
            || cullRequest != nil || markupRequest != nil
    }

    /// The status pill, the announcement and key B: while a display shows
    /// ShotDex, outside a private viewer — in the frame and on a cover alike.
    private var showsExternalDisplayControls: Bool {
        externalDisplayPlacement != .none
    }

    /// The clip on screen plays on the external screen (FS-26 §4 video row).
    private var currentVideoPlaysExternally: Bool {
        guard showsExternalDisplayControls, isCurrentVideo, let id = currentAsset?.localIdentifier else { return false }
        return dependencies.externalDisplay.playsVideoExternally(id)
    }

    /// Toolbar button in the frame, ⋯ › External Display on a cover (FS-26 §5).
    private var externalDisplayPlacement: ExternalDisplayMenuPlacement {
        .resolve(isProjecting: dependencies.externalDisplay.isProjecting,
                 isPrivate: isExternalProjectionPrivate, isInFrame: isInFrame)
    }

    @ViewBuilder
    private var frameMoreMenu: some View {
        if let metadata = currentMetadata {
            overflowMenu(metadata, isOnToolbar: true)
                .tint(.primary)
        }
    }

    /// Portrait (700–1099pt): Info opens the inspector as the 576pt sheet
    /// (FS-21.02 §3, board `IPP16_InfoKeywords`). Bare I is `frameKeys`'.
    private var frameInfoButton: some View {
        Button {
            runInspector(.toggle)
        } label: {
            Image(systemName: "info.circle")
                .frame(minWidth: Self.toolbarGlyphWidth)
        }
        .tint(.primary)
        .accessibilityLabel(Text("Info", comment: "iPad viewer toolbar: open the photo's details"))
        .help(Text("Info", comment: "iPad viewer toolbar: open the photo's details"))
    }

    /// Landscape: Show / Hide Inspector at the capsule's end (board
    /// `IP_Viewer`), pressed while the column is open.
    private var frameInspectorButton: some View {
        let shown = inspectorShown
        return Button {
            runInspector(.toggle)
        } label: {
            Image(systemName: "sidebar.trailing")
                .frame(minWidth: Self.toolbarGlyphWidth)
                // Pressed while the column is open (board): a grey disc,
                // not the accent — tier B chrome.
                .toolbarPressedDisc(shown, side: Self.pressedDiscSide)
        }
        .tint(.primary)
        // The words say the state ("Hide Inspector"); no selected trait on top (R1).
        .accessibilityLabel(AppCommand.toggleInspector.title(shown: shown))
        .help(AppCommand.toggleInspector.title(shown: shown))
    }

    /// The inspector is on screen now (column with the chrome up, or the sheet).
    private var inspectorShown: Bool {
        guard isInFrame, hasRestoredInspector else { return false }
        return frameLayout?.inspectorIsColumn == true
            ? inspector.showsColumn(layout: frameLayout, isChromeHidden: hidesInspectorWithChrome)
            : inspector.isSheetOpen
    }

    /// A tap that hid the chrome, or a clip gone full screen, takes the
    /// column with it (FS-02 §8 in the frame, AC-62). Zooming in does not:
    /// the page would change width under the zoom.
    private var hidesInspectorWithChrome: Bool {
        // A tap while zoomed in waits for the zoom to end (R2): the column
        // going would resize the page under the zoom.
        (isChromeHidden && !isZoomed) || isVideoFullscreen
    }

    private func settleInspectorLayout() async {
        guard frameLayout != inspectorLayout else { return }
        // Only the shrink waits (column → sheet, where a drag flaps); a
        // window that grows gets its column at once (R2).
        if frameLayout?.inspectorIsColumn != true {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
        }
        inspector.layoutChanged(from: inspectorLayout, to: frameLayout, isChromeHidden: hidesInspectorWithChrome)
        inspectorLayout = frameLayout
    }

    /// `shellInspector`'s binding: the column follows the chrome without
    /// forgetting it was open; a close the system makes is kept.
    private var inspectorBinding: Binding<Bool> {
        Binding {
            inspectorShown
        } set: { open in
            if frameLayout?.inspectorIsColumn == true {
                // Hidden with the chrome is not closed.
                if open || !hidesInspectorWithChrome { inspector.isColumnOpen = open }
            } else {
                inspector.isSheetOpen = open
            }
        }
    }

    /// I, ⌥⌘I, ⌘I and the toolbar's buttons (FS-21.01 §7): a key that opens
    /// the inspector over a bare photo brings the chrome back with it.
    private func runInspector(_ request: ViewerInspectorState.Request) {
        let bringsChrome = inspector.handle(request, layout: frameLayout, isChromeHidden: hidesInspectorWithChrome)
        if bringsChrome {
            if isVideoFullscreen { isVideoFullscreen = false }
            let change = { isChromeHidden = false }
            if reduceMotion { change() } else { withAnimation(.easeInOut(duration: 0.2)) { change() } }
        }
    }

    /// One of `CommandCatalog.viewerToolbar`'s buttons.
    @ViewBuilder
    private func frameToolbarButton(_ command: AppCommand) -> some View {
        let metadata = currentMetadata
        switch command {
        case .favorite:
            let isFavorite = metadata?.isFavorite == true
            Button {
                if let current = currentMetadata { toggleFavorite(current) }
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .frame(minWidth: Self.toolbarGlyphWidth)
            }
            .tint(.primary)
            .disabled(metadata == nil || currentAsset == nil)
            .accessibilityLabel(isFavorite ? Text("Unfavorite") : Text("Favorite"))
            .accessibilityAddTraits(isFavorite ? .isSelected : [])
            .help(isFavorite ? Text("Unfavorite") : Text("Favorite"))
        case .rotateCounterclockwise:
            Button {
                performMenuBar(.rotateCounterclockwise)
            } label: {
                Image(systemName: "rotate.left")
                    .frame(minWidth: Self.toolbarGlyphWidth)
            }
            .tint(.primary)
            .disabled(!menuBarRows.contains(.rotateCounterclockwise) || dependencies.photoRotator.isBusy)
            .accessibilityLabel(command.title)
            .help(command.title)
        case .markup:
            Button {
                performMenuBar(.markup)
            } label: {
                Image(systemName: PhotoCommand.markup.systemImage)
                    .frame(minWidth: Self.toolbarGlyphWidth)
            }
            .tint(.primary)
            .disabled(!menuBarRows.contains(.markup))
            .accessibilityLabel(command.title)
            .help(command.title)
        case .share:
            Button {
                if let current = currentMetadata { share(current) }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .frame(minWidth: Self.toolbarGlyphWidth)
            }
            .tint(.primary)
            .keyboardShortcut("s", modifiers: .command)
            .disabled(metadata == nil || filePhotoIsOffline)
            .accessibilityLabel(command.title)
            .help(command.title)
        case .delete:
            Button {
                deleteCurrentPhoto()
            } label: {
                Image(systemName: "trash")
                    .frame(minWidth: Self.toolbarGlyphWidth)
            }
            .tint(.primary)
            .keyboardShortcut(.delete, modifiers: [])
            .disabled(metadata == nil || filePhotoIsOffline)
            .accessibilityLabel(Text("Delete"))
            .help(Text("Delete"))
        default:
            EmptyView()
        }
    }

    /// Board `IP_Viewer`: "Fit ⌃⌄". The chrome steps away while the photo
    /// is zoomed in, so on screen it always reads Fit; Zoom In does what a
    /// double tap does.
    private var zoomMenu: some View {
        Menu {
            // The level it is at, checked and read as on by VoiceOver.
            Toggle(isOn: .constant(true)) {
                Text("Fit", comment: "iPad viewer toolbar: the zoom popup's level — the whole photo")
            }
            .disabled(true)
            Button(AppCommand.zoomIn.title) {
                // Named by photo: another window's viewer stays as it is.
                NotificationCenter.default.post(name: .viewerZoomIn, object: model.photoId(at: currentIndex))
            }
            .disabled(isCurrentVideo)
        } label: {
            HStack(spacing: AppTheme.Spacing.xs) {
                Text("Fit", comment: "iPad viewer toolbar: the zoom popup's level — the whole photo")
                MenuChevron()
            }
        }
        .tint(.primary)
        .accessibilityLabel(Text("Zoom"))
        .accessibilityValue(Text("Fit", comment: "iPad viewer toolbar: the zoom popup's level — the whole photo"))
    }

    /// The one accent button on the screen (DESIGN.md "one screen, one
    /// accent button"), as the board draws it.
    @ViewBuilder
    private var frameEditButton: some View {
        // An HStack, not a Label: the toolbar draws a Label icon-only.
        let button = Button {
            performMenuBar(.edit)
        } label: {
            HStack(spacing: AppTheme.Spacing.sm) {
                Image(systemName: "slider.horizontal.3")
                Text("Edit")
            }
            .fontWeight(.semibold)
            .foregroundStyle(theme.onAccentFill)
        }
        // DESIGN.md §10: a filled control with words is `accentFill` under
        // `onAccentFill`, readable in both modes (R1: white on the stroke
        // accent was ~3:1).
        .tint(theme.accentFill)
        .disabled(!menuBarRows.contains(.edit))
        .accessibilityLabel(Text("Edit"))
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    /// The file's name over the toolbar's second line.
    private var frameTitle: String {
        currentFilename ?? currentMetadata?.originalFilename ?? ""
    }

    /// RAW, HEIC, JPG… beside the name, as on the grid's tiles.
    private var frameBadge: String? {
        guard let name = currentFilename ?? currentMetadata?.originalFilename,
              let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
        return FileTypeBadge.text(forExtension: String(name[name.index(after: dot)...]))
    }

    /// "Monday, September 14, 2026 at 5:42 PM · 12 of 112" (FS-21.02 §3).
    private var frameSubtitle: String {
        let position = String(localized: "\(currentIndex + 1) of \(model.photoCount)", comment: "iPad viewer toolbar: which photo of the grid is open, e.g. 12 of 112")
        guard let date = currentMetadata?.creationDateValue else { return position }
        // Abbreviated, so "12 of 112" at the end still fits the 320pt
        // title at larger text and in longer languages (R1).
        let when = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year().hour().minute())
        return String(localized: "\(when) · \(position)", comment: "iPad viewer toolbar subtitle: the photo's date, then its place in the grid")
    }

    /// The frame is narrower than its pinned width: the portrait toolbar.
    private var isNarrowFrame: Bool {
        // The window's shape, not the page's: an open inspector takes 360
        // from the page and would flip the toolbar to the portrait set.
        if let frameLayout { return !frameLayout.inspectorIsColumn }
        return pageWidth > 0 && pageWidth < ShellLayout.pinnedMinimumWidth
    }

    /// A sheet or cover of the viewer's own is up: the menu bar steps aside
    /// as it does for a cover, or ⌘[ and ⌘⌫ would act behind it (R1).
    private var hasOwnPresentation: Bool {
        isMetadataPresented || (inspector.isSheetOpen && frameLayout?.inspectorIsColumn == false) || slideshow != nil || burstFrames != nil || trimTarget != nil
            || panoramaTarget != nil || editorTarget != nil || fileEditorTarget != nil
            || compressionTarget != nil || videoStudioTarget != nil || cullRequest != nil
            || keepRequest != nil || fileExportRequest != nil || markupRequest != nil || sourceDeletion != nil
            || pendingHide != nil || pendingRevert != nil || revertFailure != nil || liveVideoErrorMessage != nil || unsupportedRAWMessage != nil
            || hasAssetActionPresentation
    }

    /// The viewer's own asset-action host (Adjust Date / Location, Add to
    /// Collection, its error) is up. The share sheet and the status
    /// popovers are UIKit/transient and left out.
    private var hasAssetActionPresentation: Bool {
        let actions = dependencies.viewerAssetActions
        return actions.dateRequest != nil || actions.locationRequest != nil
            || actions.addToCollectionRequest != nil || actions.errorMessage != nil
    }

    /// The bare keys that must work while the chrome is hidden too (the
    /// toolbar goes with it): Esc and "." always; F favorites; I brings the
    /// chrome back with Info (FS-21.02 §3). The cover keeps them on its
    /// bottom bar.
    private var frameKeys: some View {
        ZStack {
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
            // "." and F, one button each: the menu bar binds only ⌘/⌃ keys
            // (`AppCommand.menuKey`), so neither reaches it. One title, so
            // the ⌘ key list shows Favorite once per key.
            Button("Favorite") { viewerKey(.period, metadata: currentMetadata) }
                .keyboardShortcut(".", modifiers: [])
            Button("Favorite") { viewerKey(.period, metadata: currentMetadata) }
                .keyboardShortcut("f", modifiers: [])
            // Bare I toggles the inspector (FS-21.01 §7); hidden with the
            // chrome, it comes back with it.
            Button("Info") { runInspector(.toggle) }
                .keyboardShortcut("i", modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// The menu-bar rows this photo answers (`CommandCatalog.viewerMenuBar`).
    private var menuBarRows: Set<AppCommand> {
        guard isInFrame, currentMetadata != nil else { return [] }
        var rows: Set<AppCommand> = [.back, .toggleInspector, .getInfo, .favorite, .rating, .pick, .reject, .clearFlag]
        if canEditCurrent { rows.insert(.edit) }
        if canMarkUpCurrent { rows.insert(.markup) }
        if !filePhotoIsOffline { rows.insert(.delete) }
        if !isCurrentVideo, !dependencies.photoRotator.isBusy, !dependencies.photoReverter.isBusy {
            rows.formUnion([.rotateCounterclockwise, .rotateClockwise])
        }
        if isCurrentEdited, !dependencies.photoReverter.isBusy { rows.insert(.revertToOriginal) }
        if !isFilePhoto {
            rows.formUnion([.adjustDate, .adjustLocation, .duplicate])
            if !isCurrentVideo { rows.insert(.print) }
        }
        if currentAsset == nil { rows.remove(.favorite) }
        return rows
    }

    /// Hands the frame's menu bar this photo's rows (FS-21.01 §7). The
    /// closures read the viewer's state when they run, so they are given
    /// once per change of rows, not per render.
    private func answerMenuBar(_ rows: Set<AppCommand>) {
        guard isInFrame, let presence = shellViewer else { return }
        presence.answer(enabled: rows, perform: { command in
            performMenuBar(command)
        }, rate: { stars in
            guard let id = currentMetadata?.assetId else { return }
            Task { await dependencies.photoMarks.apply(.rate(stars), to: [id]) }
        })
    }

    /// A menu-bar row or a toolbar button, on the photo on screen.
    private func performMenuBar(_ command: AppCommand) {
        guard let metadata = currentMetadata, menuBarRows.contains(command) else { return }
        let id = metadata.assetId
        let actions = dependencies.viewerAssetActions
        let marks = dependencies.photoMarks
        switch command {
        case .back: dismiss()
        // ⌥⌘I toggles the inspector, ⌘I opens it at Get Info (FS-21.01 §7).
        case .toggleInspector: runInspector(.toggle)
        case .getInfo: runInspector(.getInfo)
        case .edit: editCurrent()
        case .markup: openMarkup()
        case .favorite: toggleFavorite(metadata)
        case .pick: Task { await marks.apply(.flag(.pick), to: [id]) }
        case .reject: Task { await marks.apply(.flag(.reject), to: [id]) }
        case .clearFlag: Task { await marks.apply(.flag(nil), to: [id]) }
        case .rotateCounterclockwise: rotate([id], .counterclockwise)
        case .rotateClockwise: rotate([id], .clockwise)
        case .revertToOriginal: askToRevert(id)
        case .print: PhotoPrinter.print([id], photoLibrary: dependencies.photoLibrary, banner: dependencies.banner)
        case .duplicate: actions.duplicate(ids: [id])
        case .adjustDate: actions.presentAdjustDate(ids: [id])
        case .adjustLocation: actions.presentAdjustLocation(ids: [id])
        case .delete: deleteCurrentPhoto()
        default: break
        }
    }

    /// Edit opens what the bottom bar's Edit opens: the editor, a file
    /// copy's editor, or Video Studio for a clip.
    private var canEditCurrent: Bool {
        if isCurrentVideo { return currentAsset != nil }
        return currentAsset != nil || (isFilePhoto && fileEditURL != nil && !filePhotoIsOffline)
    }

    /// The photo has a picture Markup can open: in Photos, or a file.
    private var offersMarkup: Bool { !isCurrentVideo && (currentAsset != nil || hasPhotosCopy || fileEditURL != nil) }

    /// A photo only: a turn or a revert still being written would be lost
    /// under the layers.
    private var canMarkUpCurrent: Bool {
        offersMarkup && (hasPhotosCopy || !filePhotoIsOffline) && !dependencies.photoRotator.isBusy && !dependencies.photoReverter.isBusy
    }

    private func openMarkup() {
        guard let id = currentMetadata?.assetId else { return }
        let album = model.sourceAlbum
        Task { @MainActor in
            markupRequest = await .make(photoId: id, album: album, dependencies: dependencies) { saved in
                guard case .copy(let assetID) = saved else { return }
                pendingSavedAssetID = assetID
                revealSavedAssetIfNeeded()
            }
        }
    }

    private func editCurrent() {
        if isCurrentVideo, let currentAsset {
            showVideoChrome()
            videoStudioTarget = PhotoDetailActionTarget(id: currentAsset.localIdentifier, asset: currentAsset, sourceAlbum: model.sourceAlbum)
        } else if let currentAsset {
            openEditor(for: currentAsset)
        } else if isFilePhoto, fileEditURL != nil {
            openFileEditor()
        }
    }

    /// Photos-style three-zone action row: Share is isolated at the leading
    /// edge, Delete at the trailing edge, and non-destructive actions share one
    /// centered glass capsule.
    ///
    /// One `HStack`, not a centred overlay: the capsule grows with the number of
    /// actions the photo offers, and layered over the row it simply ran on top
    /// of Share and Delete — seven controls want 288pt of a 234pt gap on a
    /// 402pt phone. Laid out in line it cannot overlap, and the capsule still
    /// lands dead centre because the two round buttons are the same width.
    private func actionBar(_ metadata: PhotoMetadata) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            GlassIconButton(
                systemImage: "square.and.arrow.up",
                accessibilityLabel: "Share"
            ) {
                showVideoChrome()
                share(metadata)
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(filePhotoIsOffline)
            .opacity(filePhotoIsOffline ? 0.4 : 1)

            Spacer(minLength: AppTheme.Spacing.sm)

            GlassPanel(cornerRadius: AppTheme.Radius.xl) {
                HStack(spacing: AppTheme.Spacing.xs) {
                    actionBarCenterButton(
                        systemImage: metadata.isFavorite ? "heart.fill" : "heart",
                        accessibilityLabel: metadata.isFavorite ? "Unfavorite" : "Favorite"
                    ) {
                        showVideoChrome()
                        toggleFavorite(metadata)
                    }
                    // Hardware-keyboard shortcuts, for iPad and a Mac running
                    // the app. They hang off the buttons so the shortcut and the
                    // tap always run the same code.
                    .keyboardShortcut("f", modifiers: [])
                    .background {
                        // "." is Favorite too, on every device (FS-02.01b §2).
                        Button("Favorite") { viewerKey(.period, metadata: metadata) }
                            .keyboardShortcut(".", modifiers: [])
                            .opacity(0)
                            .accessibilityHidden(true)
                    }
                    actionBarCenterButton(
                        systemImage: "info.circle",
                        accessibilityLabel: "Info"
                    ) {
                        showVideoChrome()
                        isMetadataPresented = true
                    }
                    .keyboardShortcut("i", modifiers: [])
                    if !isCurrentVideo, let currentAsset {
                        actionBarCenterButton(
                            systemImage: "slider.horizontal.3",
                            accessibilityLabel: "Edit"
                        ) {
                            openEditor(for: currentAsset)
                        }
                    } else if !isCurrentVideo, isFilePhoto, fileEditURL != nil {
                        actionBarCenterButton(
                            systemImage: "slider.horizontal.3",
                            accessibilityLabel: "Edit"
                        ) {
                            openFileEditor()
                        }
                        .disabled(filePhotoIsOffline)
                    }
                    if offersMarkup {
                        actionBarCenterButton(
                            systemImage: PhotoCommand.markup.systemImage,
                            accessibilityLabel: "Markup",
                            action: openMarkup
                        )
                        .disabled(!canMarkUpCurrent)
                    }
                    if isCurrentVideo, let currentAsset {
                        actionBarCenterButton(
                            systemImage: "slider.horizontal.3",
                            accessibilityLabel: "Edit"
                        ) {
                            showVideoChrome()
                            videoStudioTarget = PhotoDetailActionTarget(
                                id: currentAsset.localIdentifier,
                                asset: currentAsset,
                                sourceAlbum: model.sourceAlbum
                            )
                        }
                    }
                    overflowMenu(metadata)
                }
                .padding(.horizontal, AppTheme.Spacing.xs)
                .frame(height: AppTheme.Size.darkActionIcon + 2 * AppTheme.Spacing.xs)
            }

            Spacer(minLength: AppTheme.Spacing.sm)

            GlassIconButton(systemImage: "trash", accessibilityLabel: "Delete") {
                showVideoChrome()
                deleteCurrentPhoto()
            }
            .keyboardShortcut(.delete, modifiers: [])
            // A file photo on a source that is away cannot be moved to its
            // Trash now.
            .disabled(filePhotoIsOffline)
            .opacity(filePhotoIsOffline ? 0.4 : 1)
        }
        .background { PhotoMarkKeyButtons(ids: { currentMetadata.map { [$0.assetId] } ?? [] }) }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, AppTheme.Size.floatingChromeMargin)
        .padding(.bottom, AppTheme.Spacing.md)
        // The Duo's inner display reserves a trailing 84pt for iOS's vertical
        // status bar, which only fills the top of that strip. Down here the
        // strip is empty, so the row takes it back and Delete sits as far
        // from the right edge as Share does from the left.
        .ignoresSafeArea(.container, edges: isDuoInner ? .trailing : [])
    }

    /// Everything that does not earn a button of its own, in the order Photos
    /// keeps it: organise first, then the corrections, then the destructive row.
    /// Same action set as the grid's tile menu, plus the two that only make
    /// sense with a photo open — jumping to it on the map, and lifting its text.
    @ViewBuilder
    private func overflowMenu(_ metadata: PhotoMetadata, isOnToolbar: Bool = false) -> some View {
        let actions = dependencies.viewerAssetActions
        let id = metadata.assetId
        // Rows and groups from the one catalog (FS-21 K5, AC-38): the iPad
        // frame and the phone draw the same ⋯.
        Menu {
            ForEach(Array(CommandCatalog.sections(of: .viewerMenu).enumerated()), id: \.offset) { _, section in
                Section {
                    ForEach(section) { command in
                        overflowRow(command, metadata: metadata, id: id, actions: actions)
                    }
                }
            }
        } label: {
            if isOnToolbar {
                // 44pt like the capsule's other buttons (FS-21 AC-59).
                Image(systemName: "ellipsis")
                    .frame(minWidth: Self.toolbarGlyphWidth)
            } else {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
        }
        .accessibilityLabel("More actions")
    }

    /// The catalog rows `overflowRow` draws (held to the catalog by
    /// `CommandCatalogTests`).
    static let overflowCommands: Set<AppCommand> = [
        .marks, .cullFromHere, .addToCollection, .captionKeywords, .duplicate, .copy, .liveText, .saveAsVideo,
        .rotateCounterclockwise, .rotateClockwise, .revertToOriginal,
        .trim, .resize, .exportPhotos, .adjustDate, .adjustLocation, .keepOnDevice, .showOnMap, .print,
        .showInAllPhotos, .viewPanorama, .chooseFrames, .slideshow, .hide,
    ]

    /// One row of the viewer's ⋯ (`CommandCatalog.Surface.viewerMenu`); empty
    /// where this photo has no use for it (a video's Copy, a file's Duplicate).
    @ViewBuilder
    private func overflowRow(_ command: AppCommand, metadata: PhotoMetadata, id: String, actions: AssetActionsCoordinator) -> some View {
        switch command {
        // Marks first: the viewer's chrome stays as it is, so the menu
        // is where they are set by touch (FS-01.12 §7).
        case .marks:
            PhotoMarkMenus(ids: [id])
        case .cullFromHere:
            Button {
                cullRequest = CullRequest(assetIds: model.allPhotoIds(), startId: id)
            } label: {
                Label(MarkCopy.cullFromHere, systemImage: PhotoCommand.cull.systemImage)
            }
        case .addToCollection:
            Button {
                actions.presentAddToCollection(ids: [id])
            } label: {
                Label("Add to Collection", systemImage: "rectangle.stack.badge.plus")
            }
        case .captionKeywords:
            // Caption and keywords sit at the top of Info (FS-02.07); the
            // menu row opens it there, iOS 27 only (FS-02 §8 A6).
            if !isFilePhoto, ExtendedMetadataSupport.isAvailable {
                Button {
                    // In the frame the inspector holds them (row 22f2 R1: the
                    // cover's sheet is off there and the flag stuck).
                    if isInFrame {
                        if !inspectorShown { runInspector(.toggle) }
                    } else {
                        isMetadataPresented = true
                    }
                } label: {
                    PhotoCommand.captionKeywords.label
                }
            }
        case .duplicate:
            if !isFilePhoto {
                Button {
                    actions.duplicate(ids: [id])
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
            }
        case .copy:
            if !isCurrentVideo, !isFilePhoto {
                Button {
                    actions.copyToPasteboard(id: id)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
            }
        case .liveText:
            if !isCurrentVideo, !isFilePhoto {
                Button {
                    isLiveTextActive.toggle()
                } label: {
                    Label(
                        isLiveTextActive
                            ? "Stop Selecting in Photo"
                            : "Select Text or Subject",
                        systemImage: "text.viewfinder"
                    )
                }
            }
        case .saveAsVideo:
            if !isCurrentVideo, !isFilePhoto, currentAsset?.mediaSubtypes.contains(.photoLive) == true {
                Button {
                    saveLivePhotoAsVideo()
                } label: {
                    Label("Save as Video", systemImage: "film")
                }
                .disabled(isSavingLiveVideo)
            }
        // A quarter turn of the edit (FS-21.01b §5, row 22e): a photo in
        // Photos gets a Photos edit, a file photo a recipe.
        case .rotateCounterclockwise, .rotateClockwise:
            if !isCurrentVideo {
                Button {
                    rotate([id], command == .rotateClockwise ? .clockwise : .counterclockwise)
                } label: {
                    Label(command.title, systemImage: command == .rotateClockwise ? "rotate.right" : "rotate.left")
                }
                .disabled(dependencies.photoRotator.isBusy || dependencies.photoReverter.isBusy)
            }
        case .revertToOriginal:
            if isCurrentEdited {
                Button(role: .destructive) {
                    askToRevert(id)
                } label: {
                    Label(command.title, systemImage: "arrow.uturn.backward")
                }
                .disabled(dependencies.photoReverter.isBusy)
            }
        case .print:
            if !isCurrentVideo, !isFilePhoto {
                Button {
                    PhotoPrinter.print([id], photoLibrary: dependencies.photoLibrary, banner: dependencies.banner)
                } label: {
                    Label(command.title, systemImage: "printer")
                }
            }
        case .trim:
            if isCurrentVideo, let currentAsset {
                Button {
                    trimTarget = VideoTrimPresentation(asset: currentAsset)
                } label: {
                    Label("Trim", systemImage: "scissors")
                }
            }
        case .resize:
            if !isCurrentVideo, let currentAsset {
                // "Resize", not "Compress": the Library's selection menu
                // and the tile menu both call it that, and the same action
                // must read the same everywhere.
                Button {
                    compressionTarget = PhotoDetailActionTarget(
                        id: currentAsset.localIdentifier,
                        asset: currentAsset,
                        sourceAlbum: model.sourceAlbum
                    )
                } label: {
                    Label("Resize", systemImage: "arrow.down.right.and.arrow.up.left")
                }
            }
        // Right under Resize, for photos and videos alike
        // (FS-03.07c §1 item 1).
        case .exportPhotos:
            if !isFilePhoto {
                Button {
                    fileExportRequest = FileExportRequest(model: .make(assetIds: [id], dependencies: dependencies))
                } label: {
                    PhotoCommand.export.label
                }
            }
        case .adjustDate:
            if !isFilePhoto {
                Button {
                    actions.presentAdjustDate(ids: [id])
                } label: {
                    PhotoCommand.adjustDate.label
                }
            }
        case .adjustLocation:
            if !isFilePhoto {
                Button {
                    actions.presentAdjustLocation(ids: [id])
                } label: {
                    PhotoCommand.adjustLocation.label
                }
            }
        case .keepOnDevice:
            // Keep on This iPhone: from every source, so outside the
            // Photos-only rows above.
            if (try? dependencies.kept.item(id: id)) != nil {
                Button(role: .destructive) {
                    dependencies.keepRunner.remove(ids: [id])
                } label: {
                    Label(String(localized: "Remove from \(KeepDevice.name)", comment: "Viewer menu: delete this photo's kept copy"), systemImage: "minus.circle")
                }
            } else {
                Button {
                    keepRequest = KeepRequest(ids: [id])
                } label: {
                    Label(KeepRequest.menuTitle, systemImage: "arrow.down.circle")
                }
            }
        case .showOnMap:
            if metadata.latitude != nil, metadata.longitude != nil {
                Button {
                    openInMaps(metadata)
                } label: {
                    Label("Show on Map", systemImage: "map")
                }
            }
        case .showInAllPhotos:
            // Only where it means something. Opened from the Library the
            // photo is already in All Photos, so the row would do nothing;
            // from an album, a memory or a search result it is the
            // way back to where the photo sits among everything else.
            if !(model is LibraryModel), let assetId = currentAsset?.localIdentifier {
                Button {
                    dismiss()
                    navigation.openPhoto(assetId: assetId)
                } label: {
                    Label("Show in All Photos", systemImage: "photo.on.rectangle.angled")
                }
            }
        case .viewPanorama:
            if let currentAsset,
               PanoramaRecognition.isPanorama(asset: currentAsset, metadata: currentMetadata) {
                Button {
                    panoramaTarget = PanoramaPresentation(asset: currentAsset)
                } label: {
                    Label("View Panorama", systemImage: "pano")
                }
            }
        case .chooseFrames:
            if let frameId = currentMetadata?.assetId, let burstId = dependencies.bursts.burstId(of: frameId) {
                // Replaces Show All Frames: the picker shows every frame
                // too, and can keep some and delete the rest (FS-02.05 §3).
                Button {
                    burstFrames = BurstFramesRequest(burstId: burstId, startFrameId: frameId)
                } label: {
                    Label(String(localized: "Choose Frames…", comment: "Viewer menu: open the frame picker on this burst"),
                          systemImage: "square.stack.3d.down.right")
                }
            }
        case .slideshow:
            Button {
                startSlideshow()
            } label: {
                Label("Slideshow", systemImage: "play.rectangle")
            }
            .disabled(model.photoCount < 2)
            // FS-26 §5 on a cover: right under Slideshow, the External
            // Display rows the iPad has on its toolbar, as a submenu
            // (boards `PH_ExternalDisplay`, `DI_ExternalDisplay`).
            if externalDisplayPlacement == .moreSubmenu {
                ExternalDisplaySubmenu(canStartSlideshow: model.photoCount > 1, onStartSlideshow: startSlideshow)
            }
        case .hide:
            ForEach(hideCommands, id: \.title) { command in
                Button(role: .destructive) {
                    pendingHide = PendingHide(
                        id: id,
                        command: command,
                        staysInPhotos: command == .hideInShotDexOnly || (command == .hide && currentAsset == nil)
                    )
                } label: {
                    Label(command.title, systemImage: "eye.slash")
                }
            }
        default:
            EmptyView()
        }
    }

    /// Notes the photo on screen as recently viewed. Called on appear and on
    /// every page change, so paging through a hundred photos records all of
    /// them in the order they were seen.
    private func recordCurrentAsViewed() {
        guard let id = model.photoId(at: currentIndex) else { return }
        dependencies.recentActivity.recordViewed(id)
    }

    /// Plays the whole run the viewer is browsing, starting from the photo on
    /// screen. Videos are skipped — a slideshow that stops to play a clip is a
    /// different feature, and Video Studio already covers it.
    private func startSlideshow() {
        var ids: [String] = []
        ids.reserveCapacity(model.photoCount)
        for offset in 0..<model.photoCount {
            guard let id = model.photoId(at: offset) else { continue }
            guard model.asset(for: id)?.mediaType != .video else { continue }
            ids.append(id)
        }
        guard ids.count > 1 else { return }
        let currentId = model.photoId(at: currentIndex)
        slideshow = SlideshowPresentation(
            assetIds: ids,
            startIndex: currentId.flatMap { ids.firstIndex(of: $0) } ?? 0
        )
    }

    /// Copies the motion half of a Live Photo out as a standalone clip, the
    /// way Photos' "Save as Video" does. The still is left untouched.
    private func saveLivePhotoAsVideo() {
        guard let asset = currentAsset, !isSavingLiveVideo else { return }
        isSavingLiveVideo = true
        Task {
            defer { isSavingLiveVideo = false }
            guard let url = await LivePhotoLoader.exportVideo(asset: asset) else {
                liveVideoErrorMessage = String(
                    localized: "This Live Photo has no motion to save."
                )
                return
            }
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                _ = try await photoLibrary.importFile(at: url, isVideo: true)
                photoLibrary.publishAppCreatedAsset()
            } catch {
                liveVideoErrorMessage = error.localizedDescription
            }
        }
    }

    /// Hands the photo's coordinate to Maps, which is the one place the app
    /// cannot show: driving directions and the surrounding area.
    private func openInMaps(_ metadata: PhotoMetadata) {
        guard let latitude = metadata.latitude, let longitude = metadata.longitude else { return }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let item: MKMapItem
        if #available(iOS 26.0, *) {
            item = MKMapItem(location: CLLocation(latitude: latitude, longitude: longitude), address: nil)
        } else {
            item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        }
        item.name = currentFilename ?? String(localized: "Photo Location")
        item.openInMaps(launchOptions: [
            MKLaunchOptionsMapCenterKey: NSValue(mkCoordinate: coordinate),
        ])
    }

    private func actionBarCenterButton(
        systemImage: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.primary)
                // 40pt is the dark action-bar icon size (DESIGN.md §6). The
                // minimum lets the row give way on a narrow phone rather than
                // pushing the capsule into Share and Delete.
                .frame(
                    minWidth: 32,
                    maxWidth: AppTheme.Size.darkActionIcon,
                    minHeight: AppTheme.Size.darkActionIcon
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    /// The filmstrip's tap: straight to that photo, as an arrow key pages.
    private func jump(to index: Int) {
        guard index != currentIndex, model.photoId(at: index) != nil else { return }
        currentIndex = index
        reseatToken += 1
        refreshCurrentPhoto()
    }

    /// ← → and "." through the one rule every device shares (`ViewerKeyMap`).
    private func viewerKey(_ key: ViewerKeyMap.Key, metadata: PhotoMetadata? = nil) {
        switch ViewerKeyMap.action(for: key, isVideo: isCurrentVideo, isPlaying: isCurrentVideoPlaying) {
        case .toggleFavorite:
            guard let metadata else { return }
            showVideoChrome()
            toggleFavorite(metadata)
        case .stepFrame(let delta):
            showVideoChrome()
            NotificationCenter.default.post(name: .viewerStepFrame, object: nil, userInfo: ["delta": delta])
        case .page(let delta):
            // At the first or last item an arrow does nothing.
            let index = currentIndex + delta
            guard index >= 0, model.photoId(at: index) != nil else { return }
            currentIndex = index
            reseatToken += 1
            refreshCurrentPhoto()
        }
    }

    /// Hidden buttons for ← →: keys still run while the chrome is hidden
    /// (zoomed in, a video playing past three seconds).
    private var arrowKeys: some View {
        ZStack {
            Button("Previous") { viewerKey(.left) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { viewerKey(.right) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            // B blanks the external screen, and shows it again (FS-26 §5,
            // AC-5) — in the frame and on a cover, one binding.
            if showsExternalDisplayControls {
                Button(ExternalDisplayMenuItem.blankDisplay.title) {
                    dependencies.externalDisplay.toggleBlank()
                }
                .keyboardShortcut("b", modifiers: [])
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func handleVideoPlaybackChange(_ playing: Bool) {
        guard isCurrentVideo else { return }
        isCurrentVideoPlaying = playing
        if playing {
            showVideoChrome()
        } else {
            videoChromeHideTask?.cancel()
            videoChromeHideTask = nil
            setVideoChromeVisible(true)
        }
    }

    private func showVideoChrome() {
        guard isCurrentVideo else { return }
        videoChromeHideTask?.cancel()
        videoChromeHideTask = nil
        setVideoChromeVisible(true)
        guard isCurrentVideoPlaying else { return }
        videoChromeHideTask = Task { @MainActor in
            try? await Task.sleep(for: Self.videoChromeIdleDelay)
            guard !Task.isCancelled, isCurrentVideo, isCurrentVideoPlaying else { return }
            setVideoChromeVisible(false)
            videoChromeHideTask = nil
        }
    }

    private func toggleVideoChrome() {
        guard isCurrentVideo else { return }
        if isVideoChromeVisible {
            guard isCurrentVideoPlaying else { return }
            videoChromeHideTask?.cancel()
            videoChromeHideTask = nil
            setVideoChromeVisible(false)
        } else {
            showVideoChrome()
        }
    }

    private func setVideoChromeVisible(_ visible: Bool) {
        if reduceMotion {
            isVideoChromeVisible = visible
        } else {
            withAnimation(.easeInOut(duration: visible ? 0.2 : 0.15)) {
                isVideoChromeVisible = visible
            }
        }
    }

    /// The top row's trailing corner (user 2026-11-20): one 28pt glass
    /// circle per thing that needs saying now, nothing otherwise. The
    /// download ring sits last, in the spot it keeps when the chrome is
    /// tapped away. The photo's date, camera and marks are in Info.
    @ViewBuilder private var statusCluster: some View {
        let raw = currentAsset.flatMap { unsupportedRAWIndex?.message(for: $0.localIdentifier) }
        HStack(spacing: 8) {
            if filePhotoIsOffline, let note = fileReachability?.viewerNote {
                offlineGlyph(note)
            }
            if let raw {
                unsupportedRAWGlyph(raw)
            }
            if serverDownload == nil, showsViewerChrome, let id = model.photoId(at: currentIndex),
               photoLibrary.serverOriginals.cancelled.contains(id) {
                Button {
                    photoLibrary.serverOriginals.resume(id)
                } label: {
                    statusGlyph("server.rack")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Download Original", comment: "Viewer: start a cancelled server original download again"))
            }
            if zoomedDownloadIndicator == .panel, let serverDownload {
                serverDownloadRing(serverDownload)
                    .transition(.scale.combined(with: .opacity))
            } else if zoomedDownloadIndicator == .panel {
                Group {
                    if isDownloadStalled {
                        Image(systemName: "exclamationmark.icloud")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.warning)
                            .accessibilityLabel(String(localized: "iCloud download stalled"))
                    } else {
                        ICloudDownloadRing(progress: downloadProgress)
                    }
                }
                .frame(width: Self.statusDiameter, height: Self.statusDiameter)
                .glassBackground(Circle())
                .transition(.scale.combined(with: .opacity))
            }
        }
    }

    /// One status glyph's circle.
    private static let statusDiameter: CGFloat = 28

    /// A glyph in a 28pt glass circle, 44pt to touch.
    private func statusGlyph(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: Self.statusDiameter, height: Self.statusDiameter)
            .glassBackground(Circle())
            .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
            .contentShape(Rectangle())
    }

    /// The file's source is offline: Share, Export and Delete are dimmed,
    /// and this says why (FS-19).
    private func offlineGlyph(_ note: String) -> some View {
        Button {
            isOfflineNotePresented = true
        } label: {
            statusGlyph("externaldrive.badge.xmark")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(note)
        .popover(isPresented: $isOfflineNotePresented) {
            Text(note)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .padding()
                .frame(width: 300, alignment: .leading)
                .presentationCompactAdaptation(.popover)
        }
    }

    /// The warning glyph and its card: the camera, the iOS version, and that
    /// the preview stays viewable while the RAW can't be edited.
    private func unsupportedRAWGlyph(_ raw: UnsupportedRAWMessage) -> some View {
        Button {
            isUnsupportedRAWCardPresented = true
        } label: {
            statusGlyph("exclamationmark.triangle.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "RAW not supported by iOS"))
        .accessibilityHint(String(localized: "Shows why this RAW can't be edited", comment: "VoiceOver hint: the viewer's unsupported-RAW glyph"))
        .popover(isPresented: $isUnsupportedRAWCardPresented) {
            Text(raw.viewerCard)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .padding()
                .frame(width: 300, alignment: .leading)
                .presentationCompactAdaptation(.popover)
        }
    }

    // MARK: Stars and flags (FS-01.12)

    /// The current photo's marks. Reads `version` so a change from a key, the
    /// menu or another surface is seen at once.
    private func currentMarks(_ metadata: PhotoMetadata) -> PhotoMarkSummary? {
        guard let photoMarks else { return nil }
        _ = photoMarks.version
        return photoMarks.summary(for: metadata.assetId, photosRating: currentAsset?.photosStarRating)
    }

    /// The page's photo and its marks: a change with the same photo is a
    /// key or a menu row, and gets a toast; paging is not.
    private struct MarkState: Equatable {
        let id: String
        let marks: PhotoMarkSummary
    }

    private var currentMarkState: MarkState? {
        guard let metadata = currentMetadata, let marks = currentMarks(metadata) else { return nil }
        return MarkState(id: metadata.assetId, marks: marks)
    }
    /// Edit: the editor, unless the photo is a RAW the index already knows
    /// this iOS build can't read — then the message, at once, with nothing
    /// loaded or downloaded (FS-03.04b AC-3, AC-4).
    private func openEditor(for asset: PHAsset) {
        if let message = unsupportedRAWIndex?.message(for: asset.localIdentifier) {
            unsupportedRAWMessage = message
            return
        }
        let album = model.sourceAlbum
        let choice = EditSourceChoice(
            resources: EditSourcePrompt.resources(of: asset),
            rawIsReadable: !(unsupportedRAWIndex?.isCameraUnreadable(assetId: asset.localIdentifier) ?? false)
        )
        guard choice.isPair else {
            editorTarget = PhotoDetailActionTarget(id: asset.localIdentifier, asset: asset, sourceAlbum: album)
            return
        }
        // Every pair asks, every time (AC-5, AC-16).
        Task { @MainActor in
            guard let source = await EditSourcePrompt.ask(choice) else { return }
            editorTarget = PhotoDetailActionTarget(
                id: asset.localIdentifier, asset: asset, sourceAlbum: album, editSource: source
            )
        }
    }

    /// Edit on a photo with no asset: its first reachable file copy, by the
    /// copy order of FS-19.02 §3. The recipe saves as it changes (D16).
    private func openFileEditor() {
        guard let id = currentMetadata?.assetId, let url = fileEditURL else { return }
        fileEditorTarget = FileCopyPhoto(photoId: id, url: url)
    }

    /// Share Original from the unreadable-DNG alert (FS-03.04b AC-7): the
    /// viewer's own share, which hands an untouched RAW over byte for byte
    /// and asks the RAW question below All Metadata (AC-8).
    private func shareCurrentOriginal() {
        guard let asset = currentAsset else { return }
        let downloads = dependencies.originalDownloads
        // The alert is the decoder's word for this file, index or not.
        let unreadable: Set<String> = [asset.localIdentifier]
        Task { await PhotoShareSheet.share(assets: [asset], downloads: downloads, unreadableRAW: unreadable) }
    }

    // MARK: Dismiss gesture

    /// The photo's half of the swipe-down (FS-02 §8 D2): it follows the
    /// finger and shrinks; with Reduce Motion it stays put and fades.
    private struct DismissDragPhotoEffect: ViewModifier {
        let drag: ViewerDismissDrag
        let reduceMotion: Bool

        func body(content: Content) -> some View {
            if reduceMotion {
                content.opacity(drag.reducedMotionPhotoOpacity)
            } else {
                content
                    .scaleEffect(drag.photoScale)
                    .offset(drag.photoOffset)
            }
        }
    }

    // MARK: Actions

    private func toggleFavorite(_ metadata: PhotoMetadata) {
        guard let asset = model.asset(for: metadata.assetId) else { return }
        let newValue = !metadata.isFavorite
        Task {
            do {
                try await photoLibrary.setFavorite(newValue, for: asset)
                model.syncFavorite(assetId: metadata.assetId, isFavorite: newValue)
                currentMetadata?.isFavorite = newValue
            } catch {
                // PhotoKit change failed (e.g. user denied) — leave state as is.
            }
        }
    }

    // MARK: Revert to Original (FS-02.04 §9b)

    private var isCurrentEdited: Bool {
        guard let currentEdits, currentEdits.id == currentMetadata?.assetId else { return false }
        return currentEdits.edits.isEdited
    }

    private func probeEdits() {
        editsProbeTask?.cancel()
        guard let id = model.photoId(at: currentIndex) else { return }
        let reverter = dependencies.photoReverter
        editsProbeTask = Task {
            let edits = await reverter.edits(of: id)
            guard !Task.isCancelled else { return }
            currentEdits = (id, edits)
        }
    }

    private func askToRevert(_ id: String) {
        guard let currentEdits, currentEdits.id == id else { return }
        pendingRevert = PendingRevert(id: id, isVideo: isCurrentVideo, isInPhotos: currentEdits.edits.inPhotos)
    }

    private func revert(_ request: PendingRevert) {
        Task {
            // A turn still being written holds the edit, and would put it back.
            await dependencies.photoRotator.settle()
            switch await dependencies.photoReverter.revert(request.id) {
            case .cancelled:
                break
            case .failed(let message):
                revertFailure = RevertFailure(request: request, message: message)
            case .reverted:
                photoLibrary.pictureChanged(photoLibrary.libraryAssetId(request.id) ?? request.id)
                photoLibrary.turns.set(request.id, recipe: nil)
                NotificationCenter.default.post(name: .photoPictureChanged, object: request.id)
                dependencies.banner.show(String(localized: "Reverted to original", comment: "Viewer: Revert to Original finished"))
            }
        }
    }

    /// Deletes the current photo. PhotoKit shows its own system confirm; on a
    /// successful delete the source shrinks, so the pager is re-seated to the
    /// same (clamped) index — showing the next photo, iOS-Photos style — or the
    /// viewer dismisses when the album empties.
    /// After the ShotDex confirmation ran: the source drops what went, and
    /// the viewer moves on the way a Photos deletion does.
    private func afterSourceDeletion(_ removed: Set<String>) {
        guard !removed.isEmpty else { return }
        dependencies.externalDisplay.withdraw(removed)
        model.removeDeleted(ids: removed)
        let count = model.photoCount
        guard count > 0 else {
            dismiss()
            return
        }
        currentIndex = min(currentIndex, count - 1)
        reseatToken += 1
        refreshCurrentPhoto()
    }

    private func deleteCurrentPhoto() {
        guard let assetId = model.photoId(at: currentIndex) else { return }
        // A photo in several places asks which copies go (FS-19.04 §1); a failed read runs nothing.
        switch dependencies.startSourceDeletion(photoIds: [assetId], selection: .photos) {
        case .confirm(let request):
            sourceDeletion = request
            return
        case .failed:
            return
        case .photosOnly:
            break
        }
        Task {
            do {
                try await model.deleteAsset(id: assetId)
            } catch {
                // User cancelled the system confirm, or the change failed —
                // leave the viewer as is.
                return
            }
            // Recently Deleted is never on the external screen (FS-26 §4).
            dependencies.externalDisplay.withdraw([assetId])
            let count = model.photoCount
            guard count > 0 else {
                dismiss()
                return
            }
            currentIndex = min(currentIndex, count - 1)
            reseatToken += 1
            refreshCurrentPhoto()
        }
    }

    /// The same lazy share as the grid (FS-02.06 §9, FS-08.06 AC-5): the
    /// share sheet opens at once, and a photo only in iCloud downloads in the
    /// Share modal once a destination asks. A video goes as it is.
    private func share(_ metadata: PhotoMetadata) {
        guard let asset = model.asset(for: metadata.assetId).map(photoLibrary.current) else {
            let library = photoLibrary, queries = dependencies.libraryQueries
            Task { await PhotoShareSheet.shareFiles(of: [metadata.assetId], photoLibrary: library, queries: queries) }
            return
        }
        let downloads = dependencies.originalDownloads
        let unreadable = unsupportedRAWIndex?.assetIds ?? []
        Task { await PhotoShareSheet.share(assets: [asset], downloads: downloads, unreadableRAW: unreadable) }
    }

    private func updateFilename(assetId: String) {
        currentFilename = currentMetadata?.originalFilename
        currentFileSize = currentMetadata?.fileSize
        let needsFilename = currentFilename == nil
        let needsFileSize = currentFileSize == nil
        guard needsFilename || needsFileSize else { return }
        guard let asset = model.asset(for: assetId) else { return }
        // The filename is cheap, but reading `fileSize` (KVC) can trigger an
        // on-demand iCloud metadata fetch — resolve both off the main thread
        // only when the indexed row is missing a value, and apply only if the
        // user hasn't paged away in the meantime.
        Task.detached(priority: .userInitiated) {
            let resources = PHAssetResource.assetResources(for: asset)
            let filename = needsFilename ? resources.first?.originalFilename : nil
            let size: Int? = needsFileSize
                ? ExifReader.photoResource(among: resources).flatMap {
                    ($0.value(forKey: "fileSize") as? NSNumber)?.intValue
                }
                : nil
            await MainActor.run {
                guard model.photoId(at: currentIndex) == assetId else { return }
                if currentFilename == nil {
                    currentFilename = filename
                }
                if currentFileSize == nil {
                    currentFileSize = size
                }
            }
        }
    }
}

/// Reports the bottom action bar's measured height up to `PhotoDetailScreen`,
/// which forwards it to the pager as a video's bottom inset.
private struct ChromeHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Bottom safe-area inset, read via an ignore-safe-area GeometryReader.
private struct SafeAreaBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct SafeAreaTopKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// YouTube-style fullscreen while the app remains portrait-only. The player
/// content rotates inside its own bounds, so Rotation Lock never participates.
private struct VideoFullscreenLayout: ViewModifier {
    let isFullscreen: Bool
    let containerSize: CGSize

    func body(content: Content) -> some View {
        if isFullscreen, containerSize.height > containerSize.width {
            content
                .frame(width: containerSize.height, height: containerSize.width)
                .rotationEffect(.degrees(90))
                .position(x: containerSize.width / 2, y: containerSize.height / 2)
        } else {
            content
                .frame(width: containerSize.width, height: containerSize.height)
        }
    }
}

/// Photos-style video view and bottom transport. The controls intentionally
/// live only at the bottom: the viewer's Close + info chrome owns the top row,
/// so mute and AirPlay can never be covered by it.
private struct DetailVideoPlayer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKeys.autoplayVideos) private var autoplayVideos = true

    let model: VideoPlaybackModel
    let isActive: Bool
    let bottomInset: CGFloat
    let fullscreenEdgeInset: CGFloat
    let isFullscreen: Bool
    let isChromeVisible: Bool
    /// The clip's still frame while it plays on the external screen (FS-26
    /// §4): drawn over the video, under the controls, which keep working.
    let still: UIImage?
    let onFullscreenChange: (Bool) -> Void
    let onPlaybackChange: (Bool) -> Void
    let onInteraction: () -> Void
    let onContentTap: () -> Void
    let onZoomChange: (CGFloat) -> Void

    /// Bumped on every ±10 s seek so the matching centre button re-runs its
    /// bounce. A plain counter rather than a timed overlay: `symbolEffect`
    /// restarts on each new value, which is what makes rapid taps read as
    /// separate skips.
    @State private var skipBackPulse = 0
    @State private var skipForwardPulse = 0
    /// Delays the spinner so a locally cached clip never flashes one — same
    /// grace the image path uses.
    @State private var showBufferingIndicator = false
    @State private var bufferingIndicatorTask: Task<Void, Never>?
    @State private var frameSaveTask: Task<Void, Never>?
    /// Mirrored from the video view own zoom so the centre cluster can get out of
    /// the way. The host's `isZoomed` only drives the viewer chrome, not this.
    @State private var isContentZoomed = false
    /// Whether the opening autoplay window is over. Opening a clip is for watching
    /// it, not for looking at buttons, so during that first window only the bottom
    /// panel appears. Resets per page — this view is rebuilt for each one.
    @State private var hasLeftOpeningAutoplay = false
    /// The user just pressed ▶ on the centre cluster, so chrome has to go away the
    /// moment playback actually starts.
    @State private var hasRequestedHideOnPlay = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let player = model.player {
                    ZoomableVideoView(
                        model: model,
                        player: player,
                        // Fullscreen re-lays-out the video view; a zoom carried
                        // across would frame the wrong region.
                        resetToken: isFullscreen ? 1 : 0,
                        onZoomChange: { scale in
                            isContentZoomed = scale > 1.01
                            onZoomChange(scale)
                        },
                        onSingleTap: handleSingleTap,
                        onDoubleTap: { location, size in
                            handleDoubleTap(
                                at: location,
                                contentSize: size,
                                containerSize: proxy.size
                            )
                        }
                    )
                } else {
                    Color.black
                }

                // On the external screen (FS-26 §4): the device holds the
                // still; taps still reach the video view under it (chrome,
                // double-tap skips).
                if let still {
                    Color.black
                        .transition(.opacity)
                        .overlay {
                            Image(uiImage: still)
                                .resizable()
                                .scaledToFit()
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                // Below `statusOverlay`: the spinner, the iCloud ring and the
                // failure card all share this centre, and a clip that cannot
                // play must not have transport sitting on top of the reason.
                //
                // Opacity rather than `if` + transition: visibility is derived
                // from `model.isPlaying`, which changes outside any
                // `withAnimation`, so an insert/remove transition would pop.
                centerTransport
                    .opacity(isCenterTransportVisible ? 1 : 0)
                    // Invisible must also mean untappable, otherwise the play
                    // button swallows the tap that is supposed to pause.
                    .allowsHitTesting(isCenterTransportVisible)
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: 0.18),
                        value: isCenterTransportVisible
                    )

                statusOverlay

                if isActive && isChromeVisible, model.player != nil {
                    VStack(spacing: 0) {
                        Spacer()
                        transport
                    }
                    .padding(
                        .horizontal,
                        isFullscreen ? fullscreenEdgeInset + 8 : 16
                    )
                    .padding(.bottom, isFullscreen ? 16 : bottomInset + 8)
                    .transition(.opacity)
                }
            }
            // The still comes and goes with a short fade (cut under Reduce Motion).
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: still == nil)
            .modifier(
                VideoFullscreenLayout(
                    isFullscreen: isFullscreen,
                    containerSize: proxy.size
                )
            )
        }
        .onAppear {
            // Autoplay is a preference, the way it is in Photos. Pausing on
            // leaving is not — a page that scrolled away must always stop.
            if isActive, autoplayVideos {
                model.play()
            }
            syncBufferingIndicator(for: model.phase)
        }
        .onChange(of: isActive) { _, active in
            if active {
                if autoplayVideos { model.play() }
            } else {
                model.pause()
            }
        }
        // ← → on a paused video, sent by the viewer's key rule.
        .onReceive(NotificationCenter.default.publisher(for: .viewerStepFrame)) { note in
            guard isActive, let delta = note.userInfo?["delta"] as? Int else { return }
            onInteraction()
            model.stepFrame(by: delta)
        }
        .onChange(of: isChromeVisible) { _, visible in
            if !visible {
                hasLeftOpeningAutoplay = true
            }
        }
        .onChange(of: model.isPlaying) { _, playing in
            if !playing {
                hasLeftOpeningAutoplay = true
            }
            onPlaybackChange(playing)
            // Pressing ▶ has to clear the screen at once — the button must not sit
            // under the finger for another 3 s. Reuse the host's toggle path: the
            // call above already set its `isCurrentVideoPlaying` synchronously, so
            // the toggle resolves to *hide* rather than show.
            if playing, hasRequestedHideOnPlay {
                hasRequestedHideOnPlay = false
                onContentTap()
            }
        }
        .onChange(of: model.phase) { _, phase in
            syncBufferingIndicator(for: phase)
        }
        .onChange(of: model.frameSaveOutcome) { _, outcome in
            scheduleFrameSaveDismissal(outcome)
        }
        .onDisappear {
            model.pause()
            bufferingIndicatorTask?.cancel()
            frameSaveTask?.cancel()
        }
    }

    // MARK: Centre transport

    /// One control set with the bottom panel: panel shown means this is shown,
    /// panel hidden means this is hidden. Gating on `!isPlaying` instead meant a
    /// tap during playback raised only the panel while the centre cluster stayed
    /// hidden — nothing to press.
    ///
    /// `hasLeftOpeningAutoplay || !isPlaying` are two opposite exceptions: during
    /// the opening autoplay window (playing, chrome up, flag not yet set) the
    /// middle of the frame stays clear, while a `.ready` clip that is *not*
    /// playing must show the cluster even before the flag is set — otherwise a clip
    /// that failed to autoplay would have no play button at all.
    ///
    /// Still hidden on its own whenever something else owns the middle of the
    /// frame: the phase overlays, the transient frame-save badge, and a zoomed
    /// video — three 56–68 pt circles sit exactly where the inner pan gesture is
    /// needed.
    private var isCenterTransportVisible: Bool {
        isActive
            && isChromeVisible
            && model.player != nil
            && model.phase.isReady
            && (hasLeftOpeningAutoplay || !model.isPlaying)
            && !isContentZoomed
            && !model.isSavingFrame
            && model.frameSaveOutcome == nil
    }

    /// The primary controls sit over the middle of the picture, Photos-style,
    /// because that is where the thumb already is — a 44 pt play button wedged
    /// between the panel edge and the elapsed label was both small and covered by
    /// the hand reaching for it. Dimmed circles rather than a `GlassPanel`: this
    /// floats directly on the video, not on a panel.
    private var centerTransport: some View {
        VStack(spacing: 18) {
            centerTransportRow
            frameStepRow
                .opacity(model.isPlaying ? 0 : 1)
                // A hidden row must not take the taps meant for the picture.
                .allowsHitTesting(!model.isPlaying)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 0.18),
                    value: model.isPlaying
                )
        }
    }

    private var centerTransportRow: some View {
        HStack(spacing: 28) {
            centerButton(
                systemImage: "gobackward.10",
                accessibilityLabel: "Skip back 10 seconds",
                diameter: 56,
                glyphSize: 22,
                pulse: skipBackPulse
            ) {
                handleSkip(isLeading: true)
            }

            centerButton(
                systemImage: model.isPlaying ? "pause.fill" : "play.fill",
                accessibilityLabel: model.isPlaying ? "Pause" : "Play",
                diameter: 68,
                glyphSize: 30,
                pulse: nil
            ) {
                onInteraction()
                if !model.isPlaying {
                    hasRequestedHideOnPlay = true
                }
                model.togglePlayPause()
            }

            centerButton(
                systemImage: "goforward.10",
                accessibilityLabel: "Skip forward 10 seconds",
                diameter: 56,
                glyphSize: 22,
                pulse: skipForwardPulse
            ) {
                handleSkip(isLeading: false)
            }
        }
    }

    /// Frame stepping, on screen only while the clip is paused.
    ///
    /// It used to be arrow keys alone, on the grounds that the centre row was
    /// already three targets wide and the panel below it six. Keeping it to a
    /// paused clip resolves that: stepping is what someone does when they have
    /// stopped to look at one frame, `stepFrame` pauses anyway, and while the
    /// clip is playing these two targets are not on screen to crowd anything.
    ///
    /// Smaller and lower-contrast than the transport above: this is inspection,
    /// not navigation, and it must not compete with play.
    private var frameStepRow: some View {
        HStack(spacing: 16) {
            frameStepButton(systemImage: "backward.frame.fill", label: "Step back one frame", frames: -1)
            Text("Frame")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.6))
                .accessibilityHidden(true)
            frameStepButton(systemImage: "forward.frame.fill", label: "Step forward one frame", frames: 1)
        }
    }

    private func frameStepButton(
        systemImage: String,
        label: String,
        frames: Int
    ) -> some View {
        Button {
            onInteraction()
            model.stepFrame(by: frames)
        } label: {
            IconDisc(systemImage, side: AppTheme.Size.minTouch,
                     font: .system(size: 15, weight: .semibold), // design-lint: allow system-font — glyph sized to its disc
                     glyph: Self.transportGlyph, fill: Self.transportFill)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func centerButton(
        systemImage: String,
        accessibilityLabel: String,
        diameter: CGFloat,
        glyphSize: CGFloat,
        pulse: Int?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            IconDisc(systemImage, side: diameter,
                     font: .system(size: glyphSize, weight: .semibold), // design-lint: allow system-font — glyph sized to its disc
                     glyph: Self.transportGlyph, fill: Self.transportFill, bounce: pulse)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    /// The transport discs float on the video, not on a panel: a light dim
    /// that keeps the picture readable, and a near-white glyph (D7 — the
    /// drawing is `IconDisc`, these are its colours here).
    private static let transportFill = Color.black.opacity(0.28)
    private static let transportGlyph = Color.white.opacity(0.92)

    /// Single entry point for ±10 s, so the centre buttons and the double-tap
    /// produce identical state — including the bounce.
    private func handleSkip(isLeading: Bool) {
        onInteraction()
        model.skip(by: isLeading
            ? -VideoPlaybackModel.skipInterval
            : VideoPlaybackModel.skipInterval)
        if isLeading {
            skipBackPulse += 1
        } else {
            skipForwardPulse += 1
        }
    }

    /// Two rows in one glass panel: play/pause + scrubber, then six secondary
    /// controls spread across the full width. Moving the *primary* play/pause out
    /// to `centerTransport` is what left room for loop and save-frame to become
    /// permanent buttons instead of entries in an `ellipsis` menu, where a toggle
    /// could not show its own state.
    private var transport: some View {
        GlassPanel(cornerRadius: AppTheme.Radius.xxl) {
            VStack(spacing: 0) {
                timelineRow
                controlsRow
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    private var timelineRow: some View {
        HStack(spacing: 4) {
            // Deliberately a second play/pause, duplicating the centre cluster:
            // the cluster steps aside while the video is zoomed, and this row is
            // the one place still on screen then. It does *not* set
            // `hasRequestedHideOnPlay` — the finger here is not covering the picture,
            // and hiding the panel would pull the scrubber out from under it.
            transportButton(
                systemImage: model.isPlaying ? "pause.fill" : "play.fill",
                accessibilityLabel: model.isPlaying ? "Pause" : "Play"
            ) {
                onInteraction()
                model.togglePlayPause()
            }

            timeLabel(MetadataFormatter.duration(model.displayTime))

            Slider(
                value: Binding(
                    get: { model.displayTime },
                    set: { model.updateScrub($0) }
                ),
                in: 0...model.timelineUpperBound,
                onEditingChanged: scrub
            )
            .tint(.white)
            .accessibilityLabel("Video progress")
            .accessibilityValue(progressAccessibilityValue)

            timeLabel(remainingLabel)
        }
        .frame(height: AppTheme.Size.minTouch)
    }

    /// `Spacer`s rather than fixed spacing: six 44 pt targets spread evenly
    /// across whatever width the panel has. The narrowest case (375 pt phone,
    /// minus the viewer's and the panel's padding) still leaves ~55 pt to
    /// distribute, so nothing gets squeezed.
    private var controlsRow: some View {
        HStack(spacing: 0) {
            rateMenu

            Spacer(minLength: 0)

            transportButton(
                systemImage: model.isMuted
                    ? "speaker.slash.fill"
                    : "speaker.wave.2.fill",
                accessibilityLabel: model.isMuted ? "Unmute" : "Mute"
            ) {
                onInteraction()
                model.isMuted.toggle()
            }

            Spacer(minLength: 0)

            VideoRoutePicker()
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())

            Spacer(minLength: 0)

            loopButton

            Spacer(minLength: 0)

            transportButton(
                systemImage: "camera.viewfinder",
                accessibilityLabel: "Save Frame to Photos"
            ) {
                onInteraction()
                model.saveCurrentFrame()
            }
            .disabled(model.isSavingFrame)

            Spacer(minLength: 0)

            transportButton(
                systemImage: isFullscreen
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right",
                accessibilityLabel: isFullscreen
                    ? "Exit full screen"
                    : "Enter full screen"
            ) {
                onInteraction()
                onFullscreenChange(!isFullscreen)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: AppTheme.Size.minTouch)
    }

    /// Two distinct glyphs, both plain white, rather than one glyph plus a
    /// highlight: on a bright frame a background disc or an opacity shift does not
    /// read as on-vs-off.
    ///
    /// The slash is drawn by hand because SF Symbols has no `repeat.slash` — and
    /// with no such symbol, `.symbolVariant(.slash)` is a no-op. The dark capsule
    /// underneath is the knockout Apple's own `.slash` variants use; without it
    /// the white bar disappears wherever it crosses the glyph's own strokes.
    private var loopButton: some View {
        Button {
            onInteraction()
            model.isLooping.toggle()
        } label: {
            Image(systemName: "repeat")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .overlay {
                    if !model.isLooping {
                        ZStack {
                            Capsule()
                                .fill(.black.opacity(0.65))
                                .frame(width: 5, height: 26)
                            Capsule()
                                .fill(.white)
                                .frame(width: 2, height: 26)
                        }
                        // Lower-left to upper-right, matching `speaker.slash`
                        // and the rest of the family.
                        .rotationEffect(.degrees(45))
                    }
                }
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Loop")
        .accessibilityValue(model.isLooping ? "On" : "Off")
    }

    private var rateMenu: some View {
        Menu {
            Picker("Playback Speed", selection: rateSelection) {
                ForEach(VideoPlaybackModel.supportedRates, id: \.self) { value in
                    Text(Self.rateLabel(value)).tag(value)
                }
            }
        } label: {
            Text(Self.rateLabel(model.rate))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Playback speed")
        .accessibilityValue(Self.rateLabel(model.rate))
        .simultaneousGesture(TapGesture().onEnded { onInteraction() })
    }

    private var rateSelection: Binding<Double> {
        Binding(
            get: { model.rate },
            set: { newValue in
                onInteraction()
                model.rate = newValue
            }
        )
    }

    private func timeLabel(_ text: String) -> some View {
        Text(text)
            // Transport chrome, not a readout: the fixed width below holds
            // "-12:34" in this face, not in mono.
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white)
            // Fixed width so the scrubber does not shift when the digit count
            // changes (0:09 → 0:10, or crossing a minute). Wide enough for
            // "-12:34" — play/pause shares this row, so the slider cannot spare
            // any more.
            .frame(width: 44)
    }

    /// Photos-style trailing label: time left, not total length. Blank until
    /// AVFoundation resolves an iCloud item's duration — a wrong number there is
    /// worse than none.
    private var remainingLabel: String {
        guard let remaining = VideoTransportMath.remainingSeconds(
            current: model.displayTime,
            duration: model.duration
        ) else { return "--:--" }
        return "-" + MetadataFormatter.duration(remaining)
    }

    private static func rateLabel(_ value: Double) -> String {
        value == value.rounded()
            ? String(format: "%.0f×", value)
            : String(format: "%.1f×", value)
    }

    // MARK: Status overlay

    /// Always on top of the video, independent of chrome visibility: a clip
    /// that cannot play must say so even after the transport has faded out.
    @ViewBuilder
    private var statusOverlay: some View {
        switch model.phase {
        case .downloading(let progress):
            VStack(spacing: 8) {
                ICloudDownloadRing(progress: progress)
                    .scaleEffect(1.6)
                Text("Downloading from iCloud")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(20)
            .transition(.opacity)

        case .buffering:
            if showBufferingIndicator {
                ProgressView()
                    .tint(.white)
                    .transition(.opacity)
            }

        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                Button {
                    onInteraction()
                    model.retry()
                } label: {
                    Text("Retry")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(height: AppTheme.Size.minTouch)
                }
                .buttonStyle(.plain)
                .background(
                    Capsule().fill(.white.opacity(0.18))
                )
            }
            .padding(24)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.xl, style: .continuous)
                    .fill(.black.opacity(0.55))
            )
            .transition(.opacity)

        case .idle, .ready:
            if let outcome = model.frameSaveOutcome {
                frameSaveBadge(outcome)
            } else if model.isSavingFrame {
                frameSaveBadge(nil)
            }
        }
    }

    private func frameSaveBadge(_ outcome: VideoFrameSaveOutcome?) -> some View {
        VStack(spacing: 8) {
            switch outcome {
            case .saved:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 26))
                Text("Frame Saved")
                    .font(.footnote.weight(.semibold))
            case .failed(let message):
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 26))
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            case nil:
                ProgressView()
                    .tint(.white)
                Text("Saving Frame…")
                    .font(.footnote)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.lg, style: .continuous)
                .fill(.black.opacity(0.55))
        )
        .transition(.opacity)
    }

    // MARK: Content taps

    /// While the clip runs, a tap anywhere pauses — and pausing pins chrome open,
    /// so that same tap is also how the whole control set comes back. The previous
    /// version only accepted a 160 pt box in the middle, an invisible boundary:
    /// tap outside it and nothing happened, with no way to know why.
    ///
    /// Paused, the tap falls through to the chrome toggle as before.
    /// One tap shows or hides the chrome, playing or paused, as on a photo
    /// (FS-02 §8 D4); the play / pause button in the middle pauses.
    private func handleSingleTap() {
        onContentTap()
    }

    private func handleDoubleTap(
        at location: CGPoint,
        contentSize: CGSize,
        containerSize: CGSize
    ) {
        // In immersive fullscreen the video view is rotated 90° inside its own
        // bounds (`VideoFullscreenLayout`), so the tap arrives in pre-rotation
        // coordinates: the screen's left/right halves are the video view's
        // *vertical* axis. Whether that rotation happened is a property of the
        // container, but the midpoint to compare against belongs to the video view.
        let isRotated = isFullscreen && containerSize.height > containerSize.width
        let isLeading = isRotated
            ? location.y > contentSize.height / 2
            : location.x < contentSize.width / 2
        handleSkip(isLeading: isLeading)
    }

    // MARK: Overlay timing

    private func syncBufferingIndicator(for phase: VideoPlaybackPhase) {
        bufferingIndicatorTask?.cancel()
        guard phase == .buffering else {
            showBufferingIndicator = false
            return
        }
        bufferingIndicatorTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, model.phase == .buffering else { return }
            showBufferingIndicator = true
        }
    }

    private func scheduleFrameSaveDismissal(_ outcome: VideoFrameSaveOutcome?) {
        frameSaveTask?.cancel()
        guard outcome != nil else { return }
        frameSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(outcome == .saved ? 1.4 : 2.6))
            guard !Task.isCancelled else { return }
            model.clearFrameSaveOutcome()
        }
    }

    private var progressAccessibilityValue: String {
        let total = model.duration
        guard total.isFinite, total > 0 else {
            return MetadataFormatter.duration(model.displayTime)
        }
        return "\(MetadataFormatter.duration(model.displayTime)) of \(MetadataFormatter.duration(total))"
    }

    private func transportButton(
        systemImage: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func scrub(_ editing: Bool) {
        onInteraction()
        if editing {
            model.beginScrub()
        } else {
            model.endScrub()
        }
    }
}

/// Per-host visibility signal. UIPageViewController may construct/load neighbour
/// pages before they are visible; only the active host may start a network
/// screen-derivative request.
@MainActor
@Observable
final class DetailPageLoadState {
    var isActive = false
    var videoBottomInset: CGFloat = 0
    var videoFullscreenEdgeInset: CGFloat = 0
    var isVideoFullscreen = false
    var isVideoChromeVisible = true
    /// Live Text on this page. Off unless the viewer's ⋯ menu turns it on, and
    /// reset whenever the viewer pages to another photo.
    var isLiveTextActive = false
}

/// One page of the detail pager: the zoomable full image, or an AVPlayer for
/// videos. Resolves its own asset from the source on appear and keeps it in
/// `@State`, so the parent's per-frame body evaluations (dismiss drag) never
/// re-fetch anything.
struct PhotoDetailPage: View {
    /// Image callbacks can finish out of order. Their quality must only move
    /// upward: PhotoKit may upscale a soft local rendition to the requested
    /// pixel dimensions, so comparing UIImage width/height cannot tell whether
    /// it is sharper than a network-final rendition.
    private enum ImageQuality: Int {
        case none
        case thumbnail
        case local
        case localOriginal
        case displayFinal
        case original
    }

    @Environment(PhotoLibraryService.self) private var photoLibrary
    /// FS-26 §4 Viewer video row: the clip plays on the external screen on
    /// this page's own player; the page shows its still. `nil` in Hidden.
    @Environment(\.externalVideoDisplay) private var externalDisplay

    let source: any PhotoBrowsingSource
    let index: Int
    let loadState: DetailPageLoadState
    var originalFetcher: (any OriginalFetching)?
    /// Bubbled up by the pager so it can suppress swipe-down-dismiss while
    /// the image is zoomed in.
    var onZoomChange: ((CGFloat) -> Void)?
    /// The part of the photo on screen as it zooms and pans (FS-26 §4).
    var onVisibleRegionChange: ((CGRect?) -> Void)?
    /// Reports this page's iCloud download state — (index, progress 0…1,
    /// isDownloading) — so the info-panel ring reflects the visible page.
    var onDownloadStateChange: ((Int, Double, Bool) -> Void)?
    /// Fires on appear so the row's EXIF can be streamed + persisted. Decoupled
    /// from the (deferred) full-resolution image download — the metadata read is
    /// a cheap ~KB header stream, must not wait on a multi-MB original.
    var onMetadataRefresh: ((Int) -> Void)?
    /// Toggles portrait immersive playback without changing orientation.
    var onVideoFullscreenChange: ((Bool) -> Void)?
    /// Keeps outer viewer chrome synchronized with the active player's state.
    var onVideoPlaybackChange: ((Bool) -> Void)?
    var onVideoInteraction: (() -> Void)?
    var onVideoTap: (() -> Void)?

    @State private var image: UIImage?
    @State private var imageQuality: ImageQuality = .none
    /// A file only in the cloud (FS-19.01b §4): the page downloads it, then
    /// shows it.
    @State private var isCloudPlaceholder = false
    /// The photo whose server original this page asked for — what leaving
    /// the page closes, even if the source shifted under it meanwhile.
    @State private var serverOriginalId: String?
    /// The page already drew its server original: swiping back to it shows
    /// that image and does not download the file again.
    @State private var showsServerOriginal = false
    /// Owns the player, its readiness state machine and the PhotoKit video
    /// request. Created per page identity, torn down on disappear.
    @State private var videoModel = VideoPlaybackModel()
    @AppStorage(SettingsKeys.viewFullHDR) private var showsFullHDR = false
    @State private var isVideo = false
    @State private var asset: PHAsset?
    /// The turn ShotDex keeps for a photo drawn from its Photos copy, which
    /// does not have it.
    @State private var copyTurns = 0
    /// Whether this page's asset carries a motion track.
    @State private var isLivePhoto = false
    /// Non-nil only for the length of one playback, then cleared by the
    /// player's end-of-playback callback.
    @State private var livePhoto: PHLivePhoto?
    @State private var isLoadingLivePhoto = false
    /// Whether this photo has been edited, so holding it is worth offering.
    @State private var hasEdits = false
    /// The unedited frame, fetched the first time the user holds the photo and
    /// kept for the rest of the page's life — comparing is something people do
    /// repeatedly, and re-fetching on every press would stutter.
    @State private var originalImage: UIImage?
    @State private var isShowingOriginal = false
    @State private var originalRequestId: PHImageRequestID?
    /// Set once the full-resolution original request has been fired (first
    /// zoom-in), so a later zoom doesn't kick off a second download.
    @State private var hasRequestedFullResolution = false
    /// Fast local preview request. Network is always disabled; it bridges the
    /// few milliseconds until the exact best-local rendition arrives.
    @State private var localPreviewRequestId: PHImageRequestID?
    /// High-quality screen-sized derivative. Only the active page owns one;
    /// neighbours stay local-only until paging completes.
    @State private var displayRequestId: PHImageRequestID?
    /// In-flight full-original request (zoom-to-pixel-peep) — cancelled with the
    /// page too; it pulls the multi-MB original so leaving mid-download must not
    /// keep it running.
    @State private var fullResRequestId: PHImageRequestID?
    /// In-flight exact best-local-rendition request, fired once per page.
    @State private var localBestRequestId: PHImageRequestID?
    /// Actual current-version bytes, read only when already on device and
    /// downsampled to screen size with ImageIO.
    @State private var localOriginalRequestId: PHImageRequestID?
    @State private var hasRequestedLocalBest = false
    @State private var hasRetriedDisplayDerivative = false
    /// Avoids a spinner flash while a preheated/local display proxy resolves.
    /// A genuinely unavailable image still gets feedback after a short grace.
    @State private var showLoadingIndicator = false
    @State private var loadingIndicatorTask: Task<Void, Never>?
    /// Bumped by the frame toolbar's Zoom In (`viewerZoomIn`).
    @State private var zoomInToken = 0
    /// The clip's still frame, shown here while the clip plays on the
    /// external screen (FS-26 §4: the device keeps the still and the
    /// controls). Loaded the first time it is needed.
    @State private var externalStill: UIImage?
    @State private var externalStillRequestId: PHImageRequestID?

    var body: some View {
        Group {
            if isCloudPlaceholder, let id = source.photoId(at: index) {
                CloudDownloadPanel(photoId: id, filename: nil, isActive: loadState.isActive) {
                    isCloudPlaceholder = false
                    loadFilePhoto(id)
                    onMetadataRefresh?(index)
                }
            } else if isVideo {
                // Rendered for every phase, not only once a player exists: the
                // model owns the downloading / buffering / failed states,
                // which is what replaced the old permanently-black screen.
                DetailVideoPlayer(
                    model: videoModel,
                    isActive: loadState.isActive,
                    bottomInset: loadState.videoBottomInset,
                    fullscreenEdgeInset: loadState.videoFullscreenEdgeInset,
                    isFullscreen: loadState.isVideoFullscreen,
                    isChromeVisible: loadState.isVideoChromeVisible,
                    still: playsOnExternalDisplay ? externalStill : nil,
                    onFullscreenChange: { onVideoFullscreenChange?($0) },
                    onPlaybackChange: { onVideoPlaybackChange?($0) },
                    onInteraction: { onVideoInteraction?() },
                    onContentTap: { onVideoTap?() },
                    // Same channel the image path uses, so suppressing
                    // swipe-to-dismiss / swipe-up-for-metadata while zoomed
                    // needs no video-specific plumbing.
                    onZoomChange: handleZoom
                )
            } else if let image {
                ZoomableImageView(
                    image: isShowingOriginal ? (originalImage ?? image) : image,
                    onZoomStart: loadFullResolution,
                    onZoomChange: handleZoom,
                    onVisibleRegionChange: { region in
                        guard loadState.isActive else { return }
                        onVisibleRegionChange?(region)
                    },
                    isLiveTextActive: loadState.isLiveTextActive,
                    showsFullHDR: showsFullHDR,
                    onHoldChange: hasEdits ? { holding in
                        if holding { showOriginal() } else { hideOriginal() }
                    } : nil,
                    // One tap hides / shows the chrome (FS-02 §8 D1).
                    onSingleTap: { onVideoTap?() },
                    zoomToggleToken: zoomInToken
                )
                .onReceive(NotificationCenter.default.publisher(for: .viewerZoomIn)) { note in
                    guard loadState.isActive, let id = note.object as? String, id == source.photoId(at: index) else { return }
                    loadFullResolution()
                    zoomInToken &+= 1
                }
                .overlay {
                    if let livePhoto {
                        LivePhotoPlayerView(livePhoto: livePhoto) {
                            self.livePhoto = nil
                        }
                        .allowsHitTesting(false)
                    }
                }
                // Press and hold to see the photo as it was shot — the
                // comparison the editor has, in the place people actually
                // notice an edit. Offered only on an edited photo; the
                // recognizer itself lives in `ZoomableImageView`.
                // Bottom-centre, not the top: the viewer's own close button
                // and title capsule own the top of the page, and this page
                // draws edge to edge, so a badge up there lands behind them.
                .overlay(alignment: .bottom) {
                    if isShowingOriginal {
                        PhotoOverlayPill(Text("Original"))
                            .padding(.bottom, loadState.videoBottomInset + 12)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                }
                // Bottom-left rather than Photos' top-left: this viewer already
                // owns the top-left with its close button and title capsule, and
                // the page draws edge to edge so it cannot inset itself below
                // them reliably. The bottom-left corner is free at every size.
                .overlay(alignment: .bottomLeading) {
                    if isLivePhoto, loadState.isActive {
                        LivePhotoBadge(isPlaying: livePhoto != nil) {
                            playLivePhoto()
                        }
                        .padding(.leading, 16)
                        .padding(.bottom, loadState.videoBottomInset + 12)
                        .opacity(isLoadingLivePhoto ? 0.5 : 1)
                        .disabled(isLoadingLivePhoto || livePhoto != nil)
                    }
                }
            } else {
                ZStack {
                    Color.black
                    if showLoadingIndicator {
                        ProgressView().tint(.white)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // This page is hosted inside its own UIHostingController. Ignoring the
        // safe area only on the outer pager does not propagate into that host,
        // which previously left permanent black status/home-indicator bands
        // even after the image was zoomed.
        .ignoresSafeArea()
        .onAppear { load() }
        // FS-26 §4: the page on screen hands its clip's player to the
        // external screen once it exists, and again after a re-plug.
        .onChange(of: videoHandover, initial: true) { _, _ in handOverVideo() }
        .onChange(of: playsOnExternalDisplay, initial: true) { _, plays in
            if plays { loadExternalStill() }
        }
        .onChange(of: loadState.isActive) { _, active in
            if active {
                if isVideo {
                    // Neighbour pages exist but were never allowed to request
                    // their clip; this is where the visible one starts.
                    videoModel.load()
                    videoModel.play()
                } else {
                    startDisplayUpgradeWhenReady()
                    // Only the page on screen pulls a server original, as with iCloud.
                    if asset == nil, !isCloudPlaceholder, let id = source.photoId(at: index),
                       photoLibrary.keptFileURL(id) == nil {
                        openServerOriginal(id)
                    }
                }
            } else {
                videoModel.pause()
                cancelDisplayUpgrade()
                // Paged away: the original goes (FS-19.03 §5); the decoded image stays.
                if let serverOriginalId {
                    photoLibrary.serverOriginals.close(serverOriginalId)
                    self.serverOriginalId = nil
                }
            }
        }
        .onDisappear {
            // Leaving the page deletes the server original's scratch folder (FS-19.03 §5).
            if let serverOriginalId {
                photoLibrary.serverOriginals.close(serverOriginalId)
                self.serverOriginalId = nil
            }
            videoModel.tearDown()
            if let externalStillRequestId {
                photoLibrary.cancelThumbnailRequest(externalStillRequestId)
                self.externalStillRequestId = nil
            }
            loadingIndicatorTask?.cancel()
            loadingIndicatorTask = nil
            if let localPreviewRequestId {
                photoLibrary.cancelThumbnailRequest(localPreviewRequestId)
            }
            if let displayRequestId {
                photoLibrary.cancelThumbnailRequest(displayRequestId)
            }
            if let fullResRequestId {
                photoLibrary.cancelThumbnailRequest(fullResRequestId)
            }
            if let localBestRequestId {
                photoLibrary.cancelThumbnailRequest(localBestRequestId)
            }
            if let localOriginalRequestId {
                photoLibrary.cancelThumbnailRequest(localOriginalRequestId)
            }
            localPreviewRequestId = nil
            displayRequestId = nil
            fullResRequestId = nil
            localBestRequestId = nil
            localOriginalRequestId = nil
        }
    }

    // MARK: External display (FS-26 §4 Viewer video row)

    private struct VideoHandover: Equatable {
        var isActive: Bool
        var player: ObjectIdentifier?
        var isProjecting: Bool
    }

    private var videoHandover: VideoHandover {
        VideoHandover(isActive: loadState.isActive,
                      player: videoModel.player.map(ObjectIdentifier.init),
                      isProjecting: externalDisplay?.isProjecting == true)
    }

    /// The page on screen gives the external screen its player: one
    /// `AVPlayer`, a second layer on the external scene, so play, pause,
    /// scrub and the ±10 s skips here drive the clip there.
    private func handOverVideo() {
        guard loadState.isActive, isVideo, let player = videoModel.player,
              let id = asset?.localIdentifier, let externalDisplay, externalDisplay.isProjecting
        else { return }
        externalDisplay.attachVideo(player, assetId: id)
    }

    /// This page's clip is playing on the external screen now — on this
    /// page's own player (a viewer reopened on a clip the screen still holds
    /// shows the clip itself until it has handed its new player over).
    private var playsOnExternalDisplay: Bool {
        guard isVideo, let id = asset?.localIdentifier, let player = videoModel.player,
              let externalDisplay, externalDisplay.playsVideoExternally(id)
        else { return false }
        return externalDisplay.video?.player === player
    }

    private func loadExternalStill() {
        guard externalStill == nil, externalStillRequestId == nil, let asset else { return }
        let requestId = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFit
        ) { image, delivery in
            // A delivery after the page let go (cancelled on disappear) is
            // dropped. A preview shows and waits for the final; the final or
            // a failure settles the request, so the next need asks again.
            guard externalStillRequestId != nil else { return }
            if let image { externalStill = image }
            if image == nil || !delivery.isDegraded { externalStillRequestId = nil }
        }
        externalStillRequestId = requestId == PHInvalidImageRequestID ? nil : requestId
    }

    /// Fetches the motion track on demand and plays it once. Photos only
    /// starts a Live Photo on a deliberate gesture too — loading every one on
    /// sight would pull a video for each page the pager preloads.
    private func showOriginal() {
        guard let asset else { return }
        withAnimation(.easeInOut(duration: 0.15)) { isShowingOriginal = true }
        guard originalImage == nil, originalRequestId == nil else { return }
        originalRequestId = photoLibrary.requestOriginalImage(
            for: asset,
            targetSize: targetSize
        ) { image in
            originalRequestId = nil
            guard let image else { return }
            originalImage = QuarterTurn.image(image, turns: copyTurns)
        }
    }

    private func hideOriginal() {
        guard isShowingOriginal else { return }
        withAnimation(.easeInOut(duration: 0.15)) { isShowingOriginal = false }
    }

    private func playLivePhoto() {
        guard let asset, livePhoto == nil, !isLoadingLivePhoto else { return }
        isLoadingLivePhoto = true
        Task {
            defer { isLoadingLivePhoto = false }
            let loaded = await LivePhotoLoader.load(
                asset: asset,
                targetSize: ActiveDisplay.pixelSize()
            )
            guard let loaded, self.asset?.localIdentifier == asset.localIdentifier else { return }
            livePhoto = loaded
        }
    }

    private func load() {
        guard let assetId = source.photoId(at: index) else { return }
        // Kept on This iPhone: the file here, before PhotoKit or a server is asked.
        let keptURL = photoLibrary.keptFileURL(assetId)
        guard let asset = source.asset(for: assetId).map(photoLibrary.current) else {
            if let keptURL {
                loadFilePhoto(assetId, at: keptURL)
            } else if let copy = photoLibrary.photosCopyToShow(of: assetId) {
                self.asset = copy
                copyTurns = photoLibrary.turns.turns(of: assetId)
                hasEdits = copy.hasAdjustments
                isLivePhoto = copy.mediaSubtypes.contains(.photoLive)
                scheduleLoadingIndicator()
                loadDisplayImage(copy)
            } else if photoLibrary.fileThumbnails.isCloudPlaceholder(assetId) {
                isCloudPlaceholder = true
            } else {
                loadFilePhoto(assetId)
                if loadState.isActive { openServerOriginal(assetId) }
            }
            return
        }
        self.asset = asset
        isLivePhoto = asset.mediaSubtypes.contains(.photoLive)
        // Off the main actor: resource enumeration can reach for on-demand
        // metadata, and this runs for every page the pager builds.
        if asset.mediaType == .image {
            Task.detached(priority: .utility) {
                let edited = PhotoLibraryService.hasEdits(asset)
                await MainActor.run { hasEdits = edited }
            }
        }
        if asset.mediaType == .video {
            isVideo = true
            videoModel.configure(
                asset: asset,
                photoLibrary: photoLibrary
            ) { progress, isDownloading in
                onDownloadStateChange?(index, progress, isDownloading)
            }
            // Only the visible page may pull a video. `UIPageViewController`
            // builds neighbours eagerly, and three concurrent whole-clip iCloud
            // downloads starved the one actually on screen — one of the causes
            // of the endless spinner. The initial page is already marked active
            // before `setViewControllers`, so it does start here.
            if loadState.isActive {
                videoModel.load()
            }
        } else if let keptURL {
            loadFilePhoto(assetId, at: keptURL)
            onMetadataRefresh?(index)
        } else {
            scheduleLoadingIndicator()
            loadDisplayImage(asset)
            // Fill EXIF for incomplete rows now — independent of the image
            // download (streams only the ~KB metadata header).
            onMetadataRefresh?(index)
        }
    }

    private var targetSize: CGSize { ActiveDisplay.pixelSize() }

    /// A photo that opens from a server copy (FS-19.03 §5, AC-34): the
    /// cached preview is up already; the original comes down into a scratch
    /// folder and replaces it, read at screen size like a folder file. No-op
    /// for any other photo.
    private func openServerOriginal(_ id: String) {
        guard serverOriginalId == nil, !showsServerOriginal else { return }
        serverOriginalId = id
        photoLibrary.serverOriginals.open(id) { url in
            guard source.photoId(at: index) == id else { return }
            showsServerOriginal = true
            loadFilePhoto(id, at: url)
        }
    }

    /// A photo only in a folder or on a drive (FS-19.02 §3): its file, read
    /// at screen size by ImageIO — the embedded preview of a RAW when that is
    /// big enough, never a full decode — with the cached tile first.
    private func loadFilePhoto(_ id: String, at fixedURL: URL? = nil) {
        if image == nil, let tile = photoLibrary.fileThumbnails.image(for: id) {
            image = photoLibrary.turned(tile, of: id)
            imageQuality = .thumbnail
        }
        let fallback = photoLibrary.filePhotoURL
        let resolve: @Sendable (String) -> URL? = { id in fixedURL ?? fallback(id) }
        let longSide = Int(max(targetSize.width, targetSize.height))
        Task {
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let url = resolve(id),
                      let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                      let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceCreateThumbnailWithTransform: true,
                          kCGImageSourceThumbnailMaxPixelSize: longSide,
                      ] as CFDictionary)
                else { return nil }
                return UIImage(cgImage: cgImage)
            }.value
            guard let loaded, source.photoId(at: index) == id else { return }
            image = photoLibrary.turned(loaded, of: id)
            imageQuality = .displayFinal
        }
    }

    /// Paging is local-only: paint a cached thumbnail immediately, then replace
    /// it with the exact best-local screen rendition. No iCloud image request
    /// starts just because the user swiped. The full original remains deferred
    /// until an explicit zoom/share action.
    private func loadDisplayImage(_ asset: PHAsset) {
        guard image == nil else { return }
        onDownloadStateChange?(index, 0, false)
        // The cheap local derivative normally hits the grid/PhotoKit cache and
        // prevents a blank frame while the exact local rendition resolves.
        localPreviewRequestId = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFit,
            allowNetwork: false
        ) { result in
            // Photos-style offline fallback: even a small local rendition is
            // preferable to a black screen and an endless spinner. It remains
            // the lowest tier, so any better local/display image replaces it.
            if let result {
                promoteImage(result, to: .thumbnail)
            }
            startDisplayUpgradeWhenReady()
        }
        // Exact screen-sized local rendition. PhotoLibraryService also stores
        // the decoded final so swiping back is immediate.
        loadLocalBest(asset)
        loadLocalOriginal(asset)
        startDisplayUpgradeWhenReady()
    }

    /// Sharp no-network display image: the device-sized rendition "Optimize
    /// iPhone Storage" keeps locally. Never downgrades the fast preview.
    private func loadLocalBest(_ asset: PHAsset) {
        guard !hasRequestedLocalBest else { return }
        hasRequestedLocalBest = true
        localBestRequestId = photoLibrary.requestBestLocalImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFit
        ) { result in
            localBestRequestId = nil
            if let result {
                promoteImage(result, to: .local)
            }
            startDisplayUpgradeWhenReady()
        }
    }

    /// Guaranteed sharp local path: succeeds only when the current-version
    /// source bytes are already on device, then ImageIO downsamples them to the
    /// display target. An iCloud-only original returns nil without downloading.
    private func loadLocalOriginal(_ asset: PHAsset) {
        guard localOriginalRequestId == nil else { return }
        localOriginalRequestId = photoLibrary.requestLocalOriginalScreenImage(
            for: asset,
            targetSize: targetSize
        ) { result in
            localOriginalRequestId = nil
            if let result {
                promoteImage(result, to: .localOriginal)
            }
        }
    }

    /// Starts the screen-sized upgrade immediately and only for the page
    /// UIPageViewController marked active. Local preview/best-local requests
    /// run in parallel, so an offloaded asset cannot leave the viewer stuck on
    /// its grid thumbnail while a local high-quality request waits or returns
    /// nil.
    private func startDisplayUpgradeWhenReady() {
        guard loadState.isActive, displayRequestId == nil, let asset else { return }
        startDisplayUpgrade(for: asset)
    }

    private func startDisplayUpgrade(for asset: PHAsset) {
        guard loadState.isActive, displayRequestId == nil else { return }
        displayRequestId = photoLibrary.requestDetailImage(
            for: asset,
            targetSize: targetSize,
            allowNetwork: true,
            showsTurn: true,
            progress: { value in
                // The local image remains visible. Show network progress only
                // after bytes actually move, never an indeterminate spinner on
                // every page swipe.
                if loadState.isActive, !hasRequestedFullResolution, value > 0 {
                    onDownloadStateChange?(index, value, true)
                }
            }
        ) { result, isDegraded in
            guard loadState.isActive, !hasRequestedFullResolution else { return }
            if !isDegraded {
                let isSharp = result.map { hasDisplayResolution($0, for: asset) } ?? false
                if let result {
                    if isSharp {
                        promoteImage(result, to: .displayFinal)
                    } else if hasUsableDisplayProxy(result, for: asset) {
                        promoteImage(result, to: .local)
                    }
                }
                if isSharp {
                    cancelLocalImageRequests()
                } else if !hasRetriedDisplayDerivative {
                    // Some PhotoKit versions can finish a target-sized request
                    // with a soft local rendition. Retry a larger derivative
                    // before ever considering the multi-megabyte original.
                    hasRetriedDisplayDerivative = true
                    displayRequestId = nil
                    startDisplayUpgrade(
                        for: asset,
                        requestTargetSize: CGSize(
                            width: targetSize.width * 2,
                            height: targetSize.height * 2
                        )
                    )
                    return
                }
                onDownloadStateChange?(index, 1, false)
                displayRequestId = nil
            }
        }
    }

    private func startDisplayUpgrade(
        for asset: PHAsset,
        requestTargetSize: CGSize
    ) {
        guard loadState.isActive, displayRequestId == nil else { return }
        displayRequestId = photoLibrary.requestDetailImage(
            for: asset,
            targetSize: requestTargetSize,
            allowNetwork: true,
            showsTurn: true,
            progress: { value in
                if loadState.isActive, !hasRequestedFullResolution, value > 0 {
                    onDownloadStateChange?(index, value, true)
                }
            }
        ) { result, isDegraded in
            guard loadState.isActive, !hasRequestedFullResolution else { return }
            if !isDegraded {
                let isSharp = result.map { hasDisplayResolution($0, for: asset) } ?? false
                if let result {
                    if isSharp {
                        promoteImage(result, to: .displayFinal)
                    } else if hasUsableDisplayProxy(result, for: asset) {
                        promoteImage(result, to: .local)
                    }
                }
                if isSharp {
                    cancelLocalImageRequests()
                }
                onDownloadStateChange?(index, 1, false)
                displayRequestId = nil
            }
        }
    }

    /// Uses actual rendered pixel dimensions, not PhotoKit's degraded flag.
    /// Compare sorted axes so EXIF orientation cannot swap the verdict.
    private func hasDisplayResolution(_ candidate: UIImage, for asset: PHAsset) -> Bool {
        displayResolutionRatio(candidate, for: asset) >= 0.9
    }

    /// A device-local Photos rendition around 1024 px is visually sound as an
    /// immediate full-screen proxy on a ~1290 px display. Reject the much
    /// smaller grid thumbnail, but do not show a spinner merely because a good
    /// local proxy is a little below the final target.
    private func hasUsableDisplayProxy(_ candidate: UIImage, for asset: PHAsset) -> Bool {
        displayResolutionRatio(candidate, for: asset) >= 0.65
    }

    private func displayResolutionRatio(_ candidate: UIImage, for asset: PHAsset) -> CGFloat {
        let sourceWidth = CGFloat(asset.pixelWidth)
        let sourceHeight = CGFloat(asset.pixelHeight)
        guard sourceWidth > 0, sourceHeight > 0 else { return 1 }
        let fitScale = min(
            1,
            min(targetSize.width / sourceWidth, targetSize.height / sourceHeight)
        )
        let expected = [
            sourceWidth * fitScale,
            sourceHeight * fitScale,
        ].sorted()
        let actual = [
            candidate.size.width * candidate.scale,
            candidate.size.height * candidate.scale,
        ].sorted()
        guard expected[0] > 0, expected[1] > 0 else { return 1 }
        return min(actual[0] / expected[0], actual[1] / expected[1])
    }

    private func cancelDisplayUpgrade() {
        if let displayRequestId {
            photoLibrary.cancelThumbnailRequest(displayRequestId)
        }
        displayRequestId = nil
        onDownloadStateChange?(index, 0, false)
    }

    /// Upgrades to the full original (`PHImageManagerMaximumSize`) for
    /// pixel-peeping when the user zooms in. Pulls the multi-MB original from
    /// iCloud (ring shows). Idempotent — only the first zoom downloads.
    private func loadFullResolution() {
        guard !hasRequestedFullResolution, let asset else { return }
        hasRequestedFullResolution = true
        // The original supersedes the screen derivative. Cancel it so a late
        // smaller result cannot overwrite the full-resolution image.
        cancelDisplayUpgrade()
        guard let originalFetcher else { return requestFullResolution(asset) }
        // PhotoKit's fetcher returns at once and the request below reports
        // its own progress; a scripted one plays its download first, so the
        // simulator can show the ring filling (FS-02.06 AC-2).
        let id = asset.localIdentifier
        let index = index
        let report = onDownloadStateChange
        Task { @MainActor in
            try? await originalFetcher.scriptedTransfer(for: id) { value in
                Task { @MainActor in
                    guard loadState.isActive else { return }
                    report?(index, value, true)
                }
            }
            requestFullResolution(asset)
        }
    }

    private func requestFullResolution(_ asset: PHAsset) {
        fullResRequestId = photoLibrary.requestDetailImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            allowNetwork: true,
            showsTurn: true,
            progress: { value in
                guard loadState.isActive else { return }
                onDownloadStateChange?(index, value, true)
            }
        ) { result, isDegraded in
            guard loadState.isActive else { return }
            if let result, !isDegraded {
                promoteImage(result, to: .original)
            }
            if isDegraded {
                onDownloadStateChange?(index, 0, true)
            } else {
                cancelLocalImageRequests()
                onDownloadStateChange?(index, 1, false)
                fullResRequestId = nil
            }
        }
    }

    /// Applies an image only when it upgrades the source-quality tier. Within
    /// one tier, a larger decoded result may replace a smaller opportunistic
    /// callback. Lower tiers can never overwrite display-final/original even
    /// if PhotoKit reports larger (upscaled) pixel dimensions.
    private func promoteImage(_ candidate: UIImage, to quality: ImageQuality) {
        guard quality.rawValue >= imageQuality.rawValue else { return }
        if quality == imageQuality, let image {
            let currentPixels = image.size.width * image.scale * image.size.height * image.scale
            let candidatePixels =
                candidate.size.width * candidate.scale * candidate.size.height * candidate.scale
            guard candidatePixels > currentPixels else { return }
        }
        image = QuarterTurn.image(candidate, turns: copyTurns)
        imageQuality = quality
        showLoadingIndicator = false
        loadingIndicatorTask?.cancel()
        loadingIndicatorTask = nil
    }

    private func scheduleLoadingIndicator() {
        guard image == nil, loadingIndicatorTask == nil else { return }
        showLoadingIndicator = false
        loadingIndicatorTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, image == nil else { return }
            showLoadingIndicator = true
            loadingIndicatorTask = nil
        }
    }

    private func cancelLocalImageRequests() {
        if let localPreviewRequestId {
            photoLibrary.cancelThumbnailRequest(localPreviewRequestId)
        }
        if let localBestRequestId {
            photoLibrary.cancelThumbnailRequest(localBestRequestId)
        }
        if let localOriginalRequestId {
            photoLibrary.cancelThumbnailRequest(localOriginalRequestId)
        }
        localPreviewRequestId = nil
        localBestRequestId = nil
        localOriginalRequestId = nil
    }

    /// Forwards the zoom scale to the pager (to suppress swipe-down-dismiss) and
    /// upgrades to the full original on the first zoom-in.
    private func handleZoom(_ scale: CGFloat) {
        onZoomChange?(scale)
        // Videos have nothing to upgrade to, and an image request here would
        // fight the player's own iCloud progress for the info-panel ring.
        if scale > 1.01, !isVideo { loadFullResolution() }
    }

}

// MARK: - UIKit pager

/// Horizontal photo pager backed by `UIPageViewController`. Pages are built
/// on demand through its data source, so the source may hold the whole
/// library without materializing every page. Also owns a downward
/// pan-to-dismiss recognizer that yields to horizontal paging and to a
/// zoomed-in image.
private struct PhotoPager: UIViewControllerRepresentable {
    let source: any PhotoBrowsingSource
    let photoLibrary: PhotoLibraryService
    /// Where a page's video plays besides the device (FS-26 §4); `nil` in a
    /// private viewer. Passed into each page: they are UIKit-hosted.
    let externalVideoDisplay: ExternalDisplayModel?
    /// Plays a scripted download before the zoom's own request (FS-02.06);
    /// PhotoKit's returns at once.
    let originalFetcher: any OriginalFetching
    @Binding var currentIndex: Int
    /// Rebuild trigger: when this changes the current page is re-seated even if
    /// `currentIndex` is unchanged (after an in-viewer deletion shifts content).
    let reseatToken: Int
    /// Bottom room reserved on video pages (action bar + home-indicator inset).
    let videoBottomInset: CGFloat
    /// Largest portrait safe-area edge, used after the player rotates in place.
    let videoFullscreenEdgeInset: CGFloat
    let isVideoFullscreen: Bool
    let isVideoChromeVisible: Bool
    /// Live Text for the page currently on screen.
    let isLiveTextActive: Bool
    let onVideoFullscreenChange: (Bool) -> Void
    let onVideoPlaybackChange: (Int, Bool) -> Void
    let onVideoInteraction: () -> Void
    let onVideoTap: () -> Void
    /// Swipe-down in flight: finger travel and the pager's height.
    let onDragProgress: (CGSize, CGFloat) -> Void
    let onDragEnded: (Bool) -> Void
    /// Zoom scale of the current page — drives chrome hide-on-zoom.
    let onZoomChange: (CGFloat) -> Void
    /// The part of a page's photo on screen (unit rect, nil at Fit), for
    /// Match iPad Zoom on the external screen (FS-26 §4).
    let onVisibleRegionChange: (Int, CGRect?) -> Void
    /// Upward swipe on the photo — opens the full-metadata sheet.
    let onSwipeUp: () -> Void
    let onDownloadStateChange: (Int, Double, Bool) -> Void
    let onMetadataRefresh: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: [.interPageSpacing: 20]
        )
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.view.backgroundColor = .clear
        context.coordinator.pager = pager
        if let initial = context.coordinator.makePage(at: currentIndex) {
            // setViewControllers can synchronously trigger the hosted SwiftUI
            // page's onAppear. Mark it active first so that first appearance
            // cannot miss the screen-sized request and remain on a thumbnail.
            initial.loadState.isActive = true
            pager.setViewControllers([initial], direction: .forward, animated: false)
        }
        context.coordinator.preheatDetailImages(around: currentIndex)
        context.coordinator.installGestures(on: pager)
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.reseatIfNeeded(pager, token: reseatToken, to: currentIndex)
        context.coordinator.syncIfNeeded(pager, to: currentIndex)
        context.coordinator.applyVideoChromeState(pager)
        context.coordinator.applyLiveTextState(pager)
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource,
        UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        var parent: PhotoPager
        weak var pager: UIPageViewController?
        /// Zoom scale of the page currently on screen — dismiss is disabled
        /// while zoomed so panning moves the image instead.
        private var currentZoom: CGFloat = 1
        /// Last reseat token acted on — starts at 0 to match the initial
        /// `reseatToken`, so the first update never forces a rebuild.
        private var appliedReseatToken = 0
        /// Local screen-sized PhotoKit preheat window. Three assets is enough
        /// for the current page plus both swipe directions without creating a
        /// second hidden download queue.
        private var preheatedAssets: [PHAsset] = []

        init(_ parent: PhotoPager) {
            self.parent = parent
        }

        /// Builds a page for `index`, or nil when out of range (stops paging
        /// at the library ends).
        func makePage(at index: Int) -> PhotoPageHost? {
            guard index >= 0, index < parent.source.photoCount else { return nil }
            let loadState = DetailPageLoadState()
            loadState.videoBottomInset = parent.videoBottomInset
            loadState.videoFullscreenEdgeInset = parent.videoFullscreenEdgeInset
            loadState.isVideoFullscreen = parent.isVideoFullscreen
            loadState.isVideoChromeVisible = parent.isVideoChromeVisible
            let page = PhotoDetailPage(
                source: parent.source,
                index: index,
                loadState: loadState,
                originalFetcher: parent.originalFetcher,
                onZoomChange: { [weak self] scale in
                    self?.currentZoom = scale
                    self?.parent.onZoomChange(scale)
                },
                onVisibleRegionChange: { [weak self] region in
                    self?.parent.onVisibleRegionChange(index, region)
                },
                onDownloadStateChange: { [weak self] idx, progress, downloading in
                    self?.parent.onDownloadStateChange(idx, progress, downloading)
                },
                onMetadataRefresh: { [weak self] idx in
                    self?.parent.onMetadataRefresh(idx)
                },
                onVideoFullscreenChange: { [weak self] fullscreen in
                    self?.parent.onVideoFullscreenChange(fullscreen)
                },
                onVideoPlaybackChange: { [weak self] playing in
                    self?.parent.onVideoPlaybackChange(index, playing)
                },
                onVideoInteraction: { [weak self] in
                    self?.parent.onVideoInteraction()
                },
                onVideoTap: { [weak self] in
                    self?.parent.onVideoTap()
                }
            )
            .environment(parent.photoLibrary)
            .environment(\.externalVideoDisplay, parent.externalVideoDisplay)
            let isVideo = parent.source.photoId(at: index)
                .flatMap { parent.source.asset(for: $0) }?.mediaType == .video
            let host = PhotoPageHost(
                index: index,
                isVideo: isVideo,
                loadState: loadState,
                rootView: AnyView(page)
            )
            host.view.backgroundColor = .clear
            return host
        }

        /// Pushes chrome measurements and fullscreen mode into the existing page
        /// so entering immersive playback never rebuilds or rewinds its player.
        /// Live Text belongs to the page on screen only — a neighbour page
        /// that is merely preloaded must not start an analysis.
        func applyLiveTextState(_ pager: UIPageViewController) {
            guard let host = pager.viewControllers?.first as? PhotoPageHost else { return }
            host.loadState.isLiveTextActive = parent.isLiveTextActive
        }

        func applyVideoChromeState(_ pager: UIPageViewController) {
            guard let host = pager.viewControllers?.first as? PhotoPageHost,
                  host.isVideo
            else { return }
            host.loadState.videoBottomInset = parent.videoBottomInset
            host.loadState.videoFullscreenEdgeInset = parent.videoFullscreenEdgeInset
            host.loadState.isVideoFullscreen = parent.isVideoFullscreen
            host.loadState.isVideoChromeVisible = parent.isVideoChromeVisible

            updatePageScrollEnabled()
        }

        /// Immersive fullscreen locks paging: a swipe there belongs to the
        /// player, not to the library.
        private func updatePageScrollEnabled() {
            guard let pager else { return }
            let isEnabled = !parent.isVideoFullscreen
            // The UIPageViewController paging scroll view is a direct child.
            for scrollView in pager.view.subviews.compactMap({ $0 as? UIScrollView }) {
                scrollView.isScrollEnabled = isEnabled
            }
        }

        // MARK: Data source

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? PhotoPageHost else { return nil }
            return makePage(at: host.index - 1)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? PhotoPageHost else { return nil }
            return makePage(at: host.index + 1)
        }

        // MARK: Delegate

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            guard completed,
                  let host = pageViewController.viewControllers?.first as? PhotoPageHost
            else { return }
            for previous in previousViewControllers {
                (previous as? PhotoPageHost)?.loadState.isActive = false
            }
            updatePageScrollEnabled()
            host.loadState.isActive = true
            currentZoom = 1
            parent.currentIndex = host.index
            parent.source.loadNextPageIfNeeded(currentIndex: host.index)
            preheatDetailImages(around: host.index)
        }

        /// Forces a rebuild of the current page after an in-viewer deletion.
        /// The item now at `index` is different content (the old array shifted),
        /// so the cached page host must be replaced even when `index` is
        /// unchanged — which `syncIfNeeded` alone would skip.
        func reseatIfNeeded(_ pager: UIPageViewController, token: Int, to index: Int) {
            guard token != appliedReseatToken else { return }
            appliedReseatToken = token
            guard let page = makePage(at: index) else { return }
            let previous = pager.viewControllers?.compactMap { $0 as? PhotoPageHost } ?? []
            previous.forEach { $0.loadState.isActive = false }
            currentZoom = 1
            page.loadState.isActive = true
            pager.setViewControllers([page], direction: .forward, animated: false)
            updatePageScrollEnabled()
            preheatDetailImages(around: index)
        }

        /// Re-seats the pager when `currentIndex` is driven from outside (the
        /// binding no longer matches the displayed page).
        func syncIfNeeded(_ pager: UIPageViewController, to index: Int) {
            let shown = (pager.viewControllers?.first as? PhotoPageHost)?.index
            guard shown != index, let page = makePage(at: index) else { return }
            let direction: UIPageViewController.NavigationDirection =
                (shown ?? index) <= index ? .forward : .reverse
            let previous = pager.viewControllers?.compactMap { $0 as? PhotoPageHost } ?? []
            previous.forEach { $0.loadState.isActive = false }
            currentZoom = 1
            page.loadState.isActive = true
            pager.setViewControllers([page], direction: direction, animated: false)
            updatePageScrollEnabled()
            preheatDetailImages(around: index)
        }

        func preheatDetailImages(around index: Int) {
            let targetSize = ActiveDisplay.pixelSize()
            // ± 2 pages, decoded ahead (FS-02 §8 D6) — a quick double swipe
            // still lands on a sharp photo.
            let newAssets = ViewerPreheat.indices(around: index, count: parent.source.photoCount).compactMap { candidate -> PHAsset? in
                guard candidate >= 0, candidate < parent.source.photoCount,
                      let id = parent.source.photoId(at: candidate),
                      let asset = parent.source.asset(for: id),
                      asset.mediaType == .image
                else { return nil }
                return asset
            }
            if !preheatedAssets.isEmpty {
                parent.photoLibrary.stopCachingDetailImages(
                    for: preheatedAssets,
                    targetSize: targetSize
                )
            }
            preheatedAssets = newAssets
            parent.photoLibrary.startCachingDetailImages(
                for: newAssets,
                targetSize: targetSize
            )
            parent.photoLibrary.prefetchDecodedDetailImages(
                for: newAssets.filter { $0.localIdentifier != parent.source.photoId(at: index) },
                targetSize: targetSize
            )
        }

        // MARK: Gestures

        func installGestures(on pager: UIPageViewController) {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
            pan.delegate = self
            pager.view.addGestureRecognizer(pan)

            // Upward swipe opens the full-metadata sheet (same as the "i"
            // button). Discrete, so it doesn't fight the downward dismiss pan.
            let swipeUp = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipeUp))
            swipeUp.direction = .up
            swipeUp.delegate = self
            pager.view.addGestureRecognizer(swipeUp)
        }

        @objc private func handleSwipeUp() {
            parent.onSwipeUp()
        }

        @objc private func handleDismissPan(_ gesture: UIPanGestureRecognizer) {
            // Measured in the window: the pager itself moves and shrinks
            // under the finger, so its own coordinates would drift.
            let translation = gesture.translation(in: nil)
            switch gesture.state {
            case .changed:
                parent.onDragProgress(
                    CGSize(width: translation.x, height: translation.y),
                    gesture.view?.window?.bounds.height ?? gesture.view?.bounds.height ?? 1
                )
            case .ended:
                let velocity = gesture.velocity(in: nil)
                parent.onDragEnded(
                    ViewerDismissDrag.shouldClose(translationY: translation.y, velocityY: velocity.y)
                )
            case .cancelled, .failed:
                parent.onDragEnded(false)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard !parent.isVideoFullscreen else { return false }
            // Swipe-up (open metadata) only when not zoomed — a zoomed pan
            // still moves the image.
            if gestureRecognizer is UISwipeGestureRecognizer {
                return currentZoom <= 1.01
            }
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            guard currentZoom <= 1.01 else { return false }
            let velocity = pan.velocity(in: pan.view)
            // Downward, vertical-dominant only — horizontal swipes stay with
            // the page view's own paging pan.
            return velocity.y > 0 && abs(velocity.y) > abs(velocity.x)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }
    }
}

/// Hosting model that remembers its page index so the pager's data
/// source can walk to neighbours.
private final class PhotoPageHost: UIHostingController<AnyView> {
    let index: Int
    let isVideo: Bool
    let loadState: DetailPageLoadState

    init(
        index: Int,
        isVideo: Bool,
        loadState: DetailPageLoadState,
        rootView: AnyView
    ) {
        self.index = index
        self.isVideo = isVideo
        self.loadState = loadState
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// The viewer's alert, lifted out of its body: one more `.alert` inline
/// and the type-checker gives up on a view this size.
private extension View {
    func viewerAlerts(
        pendingHide: Binding<PendingHide?>,
        onHide: @escaping (PendingHide) -> Void
    ) -> some View {
        self
            // Hiding in Photos is one-way from inside this app: iOS 16 took
            // the hidden album away from every app but Photos, so ShotDex can
            // set the flag and then never see the photo again to undo it —
            // the case Apple reserves an alert for. Hidden in ShotDex only
            // comes back from Collections › Hidden.
            .alert(
                "Hide this photo?",
                isPresented: Binding(
                    get: { pendingHide.wrappedValue != nil },
                    set: { if !$0 { pendingHide.wrappedValue = nil } }
                ),
                presenting: pendingHide.wrappedValue
            ) { pending in
                Button("Cancel", role: .cancel) { pendingHide.wrappedValue = nil }
                Button("Hide", role: .destructive) {
                    onHide(pending)
                    pendingHide.wrappedValue = nil
                }
            } message: { pending in
                if pending.staysInPhotos {
                    Text("It leaves the library, search, albums and Statistics in ShotDex. Unhide it in Collections › Hidden.")
                } else {
                    Text("It moves to the Hidden album in Photos. ShotDex can't show hidden photos, so you'll need the Photos app to unhide it.")
                }
            }
    }
}

/// Revert to Original's question and its failure, out of the viewer's body
/// for the same reason as `viewerAlerts`.
private extension View {
    func revertAlerts(
        pending: Binding<PendingRevert?>,
        failure: Binding<RevertFailure?>,
        onRevert: @escaping (PendingRevert) -> Void
    ) -> some View {
        self
            .alert(
                "Revert to Original?",
                isPresented: Binding(
                    get: { pending.wrappedValue != nil },
                    set: { if !$0 { pending.wrappedValue = nil } }
                ),
                presenting: pending.wrappedValue
            ) { request in
                Button("Cancel", role: .cancel) {}
                Button("Revert", role: .destructive) { onRevert(request) }
            } message: { request in
                if request.isVideo {
                    Text("This throws away the trim and every other edit saved to this video, including edits made in Photos.")
                } else if request.isInPhotos {
                    Text("This throws away every edit saved to this photo, including edits made in Photos.")
                } else {
                    Text("This throws away every edit saved to this photo. The file itself was never changed.")
                }
            }
            .alert(
                "Couldn't Revert to Original",
                isPresented: Binding(
                    get: { failure.wrappedValue != nil },
                    set: { if !$0 { failure.wrappedValue = nil } }
                ),
                presenting: failure.wrappedValue
            ) { failed in
                Button("OK", role: .cancel) {}
                Button("Try Again") { onRevert(failed.request) }
            } message: { failed in
                Text(failed.message)
            }
    }
}

/// A Revert to Original waiting on the viewer's confirmation.
struct PendingRevert: Equatable {
    let id: String
    let isVideo: Bool
    let isInPhotos: Bool
}

/// A Revert to Original that did not go through, and what to run again.
struct RevertFailure: Equatable {
    let request: PendingRevert
    let message: String
}

/// The navigation bar of a viewer pushed in the iPad frame (FS-21.02 §3):
/// its toolbar, inline, and gone with the rest of the chrome on a tap
/// (FS-02 §8 D1 in the frame, AC-62). On a cover, nothing.
private struct FrameViewerChrome<Items: ToolbarContent>: ViewModifier {
    let isInFrame: Bool
    let showsChrome: Bool
    let reduceMotion: Bool
    @ToolbarContentBuilder let items: () -> Items

    func body(content: Content) -> some View {
        if isInFrame {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { items() }
                .toolbar(showsChrome ? .visible : .hidden, for: .navigationBar)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsChrome)
        } else {
            content
        }
    }
}

/// A Hide waiting on the viewer's confirmation (FS-19.04 §3).
struct PendingHide: Equatable {
    let id: String
    let command: HideCommand
    /// Hidden by ShotDex alone — the photo stays in the Photos app, and
    /// comes back from Collections › Hidden.
    let staysInPhotos: Bool
}

extension Notification.Name {
    /// The picture of the photo whose id is the object changed under the
    /// same id: tiles showing it ask for it again.
    static let photoPictureChanged = Notification.Name("ShotDexPhotoPictureChanged")
    /// The viewer's ← → on a paused video: step the active page's player.
    static let viewerStepFrame = Notification.Name("ShotDexViewerStepFrame")
    /// The frame toolbar's Zoom › Zoom In: the page on screen zooms as a
    /// double tap would.
    static let viewerZoomIn = Notification.Name("ShotDexViewerZoomIn")
}
