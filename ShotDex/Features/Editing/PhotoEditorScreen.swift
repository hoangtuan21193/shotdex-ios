import PencilKit
import Photos
import SwiftUI
import ShotDexKit

/// Photo editor (Turn 31): a Dynamic Island band, the photo, and a fixed panel.
///
/// There is no top bar and no in-panel command row. A floating command row rides
/// the band over the Dynamic Island: undo / redo / hold-for-original on the leading
/// edge, the histogram mini (taps to expand the floating card) and the ⋯ menu on
/// the trailing edge. The panel height is fixed for the whole session and never
/// resizes — its tiers, top to bottom, are the scrolling parameter zone (an
/// optional Grade target strip is its first row, so the panel is the same height on
/// every tab), the group strip — a snap wheel flanked by Back and Save — and a bare
/// home-indicator inset. The wheel is the one horizontally-scrolling tier and sits
/// above only the 10pt inset, which the system's vertical edge swipe leaves alone.
/// Only full-bleed takes the panel away. Every session opens on the Adjust tab.
struct PhotoEditorScreen: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(\.dynamicTypeSize) private var typeSize

    let origin: PhotoEditOrigin
    /// Every photo opened together, when the editor was entered from a multi-photo
    /// selection. `origin` is whichever of them is on the canvas first. Empty (the
    /// single-photo case) means no filmstrip and no sync.
    var siblings: [PhotoEditOrigin] = []
    let sourceAlbum: PHAssetCollection?
    /// The indexed row for this photo, when the presenter already has it. Only used
    /// to expand `{camera}`-style tokens in text overlays; everything else in the
    /// editor reads the original file.
    var metadata: PhotoMetadata?
    /// Called with the saved asset's local identifier as the editor closes after
    /// a successful save — Save Changes hands back this asset's own id, Save
    /// Copy the new copy's. The presenter uses it to put that photo on screen.
    var onSaved: ((String) -> Void)?
    /// The file of a RAW + JPEG pair *Edit which version?* chose (FS-03.04b
    /// §3); nil when there was no question.
    var editSource: PhotoEditSource?

    init(
        asset: PHAsset,
        siblings: [PHAsset] = [],
        sourceAlbum: PHAssetCollection?,
        metadata: PhotoMetadata? = nil,
        editSource: PhotoEditSource? = nil,
        onSaved: ((String) -> Void)? = nil
    ) {
        self.editSource = editSource
        self.origin = .asset(asset)
        self.siblings = siblings.map(PhotoEditOrigin.asset)
        self.sourceAlbum = sourceAlbum
        self.metadata = metadata
        self.onSaved = onSaved
    }

    /// Server originals fetched to this device (FS-17.06 §5): the same
    /// editor, one filmstrip for the run, and Export… in place of Save.
    init(serverPhotos: [FetchedServerPhoto], export: ServerExportContext?) {
        let photos = serverPhotos.map(PhotoEditOrigin.serverFile)
        self.origin = photos[0]
        self.siblings = photos.count > 1 ? photos : []
        self.sourceAlbum = nil
        self.serverExport = export
    }

    /// A photo's file copy (FS-19.02 §3): the same editor, and its recipe
    /// saves as it changes — no Save, no Done (D16).
    init(fileCopy: FileCopyPhoto, metadata: PhotoMetadata? = nil) {
        self.origin = .fileCopy(fileCopy)
        self.sourceAlbum = nil
        self.metadata = metadata
    }

    /// Set for a server run: where Export… writes from.
    private var serverExport: ServerExportContext?
    /// The open export sheet's run, made once when it opens.
    @State private var exportModel: ServerExportModel?

    /// A server run has nothing in Photos to save to: it exports.
    private var saveTitle: String {
        session?.isServerRun == true
            ? String(localized: "Export", comment: "Editor: the save button on server photos (FS-17.06)")
            : String(localized: "Save", comment: "Editor: the save button")
    }

    /// Save on a library photo; Export… on a server run (FS-17.06 §5).
    private func presentSave(_ controller: PhotoEditorController) {
        // FS-27 §3.2 (row 29f): Save opens the Unlock sheet once the free
        // week is over and this session never could save; the edit, its
        // Undo and the run stay as they are, and after a purchase the save
        // sheet opens by itself (AC-2, AC-22).
        let isServerRun = serverExport != nil && session?.isServerRun == true
        let access = dependencies.access
        editorGate?.cancel()
        editorGate = Task {
            await access.runPaid(isServerRun ? .serverEditSave : .editorSave, session: gateSession,
                                 present: { unlockRequest = $0 }) {
                openSaveSheet(controller)
            }
        }
    }

    private func openSaveSheet(_ controller: PhotoEditorController) {
        if let serverExport, session?.isServerRun == true {
            exportModel = makeExportModel(controller, context: serverExport)
        }
        isSaveSheetPresented = true
    }

    /// FS-27 §5 (row 29f): the start gate of this editor session, the Unlock
    /// sheet its Save opened, and the one-time pill.
    @State private var gateSession: GateSession?
    @State private var unlockRequest: UnlockRequest?
    @State private var hasShownUnlockPill = false
    /// Save's read of the purchase (up to 3 s): cancelled when the editor goes.
    @State private var editorGate: Task<Void, Never>?

    /// Saving from here would open the Unlock sheet now: the lock dot on
    /// Save, and a file photo's autosave held.
    private var savingNeedsUnlock: Bool {
        currentGateSession.savingNeedsUnlock(now: dependencies.access.state)
    }

    /// The session, or — before the first state change reached the view —
    /// the one it is about to start with: never fail open.
    private var currentGateSession: GateSession {
        gateSession ?? GateSession(startedWith: dependencies.access.state)
    }

    /// A file photo's autosave waits: locked, or the purchase still read.
    private var holdsFileWrites: Bool {
        currentGateSession.holdsWrites(now: dependencies.access.state)
    }

    /// `Editing is free. Saving needs ShotDex Unlock.` — 4 s, once per
    /// session, the first time saving would need the purchase (AC-22).
    private func showUnlockPillIfDue() {
        guard controller != nil, let gateSession,
              EditorUnlockPill.shows(session: gateSession, state: dependencies.access.state,
                                     alreadyShown: hasShownUnlockPill) else { return }
        hasShownUnlockPill = true
        withAnimation(EditorTheme.animation) { chrome.showsUnlockPill = true }
        AccessibilityNotification.Announcement(UnlockCopy.editorPill).post()
        let chrome = chrome
        Task {
            try? await Task.sleep(for: EditorUnlockPill.duration)
            withAnimation(EditorTheme.animation) { chrome.showsUnlockPill = false }
        }
    }

    @State private var controller: PhotoEditorController?
    @State private var session: EditorSession?
    @State private var syncSheet: EditorSyncRequest?

    /// Whether leaving now would throw work away — the photo on the canvas
    /// **or** any other photo in the run.
    ///
    /// `hasSessionChanges` only knows about the controller currently on
    /// screen, and Sync, Auto Sync, Paste Edits and Apply Previous all park
    /// drafts on photos that are not. A run where the live photo happened to
    /// net back to its baseline therefore dismissed without a word and took
    /// every parked draft with it.
    private var hasUnsavedWork: Bool {
        // A file copy has nothing to lose: every change is already saved.
        if isFileCopy { return hasHeldFileEdit }
        let canvasHasChanges = controller?.hasSessionChanges == true
        return session?.hasUnsavedWork(canvasHasChanges: canvasHasChanges) ?? canvasHasChanges
    }
    @State private var chrome = EditorChromeModel()
    /// The last recipe written for a file copy, and the write waiting on
    /// the edit to settle.
    @State private var autosavedRecipe: PhotoEditRecipe?
    @State private var autosaveTask: Task<Void, Never>?
    @State private var isSaveSheetPresented = false
    /// The tool whose ✕ is waiting on "Discard changes to …?".
    /// The name of the tool whose ✕ is waiting on "Discard changes to …?".
    @State private var pendingToolCancel: String?
    @State private var isDiscardConfirmationPresented = false
    @State private var isRevertConfirmationPresented = false
    @State private var isFallbackNoticePresented = false
    @State private var isRenamePresented = false
    @State private var isLayerRenamePresented = false
    @State private var renameText = ""
    /// Set while the text field opened on a layer that was created for it, so
    /// cancelling out of a caption that was never typed drops the empty layer rather
    /// than leaving an "Empty text" row behind.
    @State private var textEntryIsNew = false
    @State private var isFontPickerPresented = false
    @State private var isImagePickerPresented = false
    /// Up from the moment a photo is chosen for an image layer until it has been
    /// decoded, stored and placed — the decode/store is a visible beat and would
    /// otherwise read as the editor freezing.
    @State private var isImportingImage = false
    @State private var isSignatureLibraryPresented = false
    @State private var isSignatureNamePresented = false
    @State private var signatureName = ""
    @State private var drawSession = EditorDrawSession()
    /// Every photo of a multi-photo run at full quality, on disk for the
    /// length of the run (FS-03.09b §2): a tap on the filmstrip shows the
    /// picture at once instead of "Loading full-quality preview…".
    @State private var previewCache = EditorPreviewCache()
    /// Fills `previewCache` in the background. Held so dismissing the editor
    /// stops it: it allows network access, so it can still be waiting on
    /// iCloud when the screen goes, and finishing after
    /// `releaseCachedSessions()` would put a session back into a cache that
    /// no longer has an owner to release it.
    @State private var preloader: EditorPreviewPreloader?

    /// Wide-screen sidebar: which side it is parked on, how wide, and whether
    /// it is collapsed. All three are the user's, so all three persist — but
    /// as scene-local state read from and written back to defaults, not as a
    /// live `@AppStorage` binding. A binding pushes every change to every
    /// observer, so on an iPad with two editor windows open, dragging one
    /// window's sidebar resized the other window's canvas mid-edit.
    @State private var sidebarEdgeRaw = UserDefaults.standard.string(
        forKey: SettingsKeys.editorSidebarEdge
    ) ?? EditorSidebarEdge.trailing.rawValue
    @State private var storedSidebarWidth = UserDefaults.standard.object(
        forKey: SettingsKeys.editorSidebarWidth
    ) as? Double ?? Double(EditorLayoutMetrics.sidebarDefaultWidth)
    @State private var isSidebarHidden = UserDefaults.standard.bool(
        forKey: SettingsKeys.editorSidebarHidden
    )
    /// Live width while the edge is being dragged; written back on release so a
    /// drag is one `UserDefaults` write rather than one per frame.
    @State private var sidebarDragWidth: CGFloat?
    /// Heights of the panel's sections and of its scroll viewport, for the
    /// tail that lets the last section scroll up to the top (FS-03.09 AC-5).
    @State private var sidebarSectionHeights: [EditorGroup: CGFloat] = [:]
    @State private var sidebarViewportHeight: CGFloat = 0
    /// The section a header tap last brought to the top.
    @State private var sidebarScrollAnchor: EditorGroup?
    /// Width the drag started from. `DragGesture` reports translation from the
    /// gesture's start, not from the last frame, so adding it to the live width
    /// every frame integrates the drag and the sidebar slams into its clamp
    /// after a few tens of points.
    @State private var sidebarDragStartWidth: CGFloat?
    @State private var batchSaver = EditorBatchSaver()
    /// Mirrors the saver's failure flag into view state. A `Binding` closure that
    /// reads an `@Observable` does not register a dependency, so an alert bound
    /// straight to the saver never appeared.
    @State private var showsBatchFailures = false
    @State private var isSaveLookPresented = false
    @State private var lookName = ""
    /// The iPad frame's left sidebar on Presets (FS-21.02 §4). History has
    /// its own flag (`chrome.showsHistoryPanel`); either one shows the column.
    @State private var isFramePresetsShown = false
    /// The file name the frame's toolbar shows, read once per photo.
    @State private var frameFileName: String?
    /// The menu bar's way in (iPad): one per editor, its closure refreshed
    /// on every render.
    @State private var commandTarget = EditorCommandTarget()
    /// The indexed row of the photo on the frame's canvas, for its EXIF
    /// strip and the toolbar's camera; read once per photo.
    @State private var frameMetadata: PhotoMetadata?
    /// The Look Amount field's text while it is being typed into; nil
    /// shows the photo's own value.
    @State private var lookAmountDraft: String?
    @FocusState private var isLookAmountFocused: Bool
    /// Ties the band's histogram pill to the floating card so expanding /
    /// collapsing animates as one object moving between the two.
    @Namespace private var histogramNamespace

    var body: some View {
        ZStack {
            theme.tools.background.ignoresSafeArea()
            if let controller {
                editor(controller)
                    .onChange(of: controller.recipe) { _, recipe in scheduleAutosave(recipe) }
                    // FS-26 §4 Editor row: the edit follows on the external
                    // screen by itself — no button, no pill (AC-20).
                    .projectsEditToExternalDisplay(controller)
            } else {
                ProgressView("Opening original…")
                    .tint(.white)
                    .foregroundStyle(.white)
            }
            importingImageOverlay
            if let controller, controller.isEditingText {
                inlineTextEditor(controller)
            }
            #if DEBUG
            // `-ShotDexFakeExternalDisplay pip`: the app-level corner is
            // under this cover, so the editor draws the external screen too.
            if ExternalScreenPreview.showsPictureInPicture {
                ExternalScreenPictureInPicture()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .ignoresSafeArea()
            }
            #endif
        }
        .background {
            if let controller {
                editorKeyboardShortcuts(controller)
            }
        }
        // The iPad frame's menu bar steps aside while the editor is up: its
        // ⌃⌘S and ⌘E would act on the window behind (FS-21.01 §7).
        .focusedSceneValue(\.shellIsCovered, true)
        // …and its own rows answer for this photo (row 23b).
        .focusedSceneValue(\.editorCommands, editorCommandState)
        .toolsColorScheme()
        .statusBarHidden()
        .task {
            guard controller == nil else { return }
            if session == nil {
                let run = siblings.isEmpty ? [origin] : siblings
                let start = run.firstIndex { $0.id == origin.id } ?? 0
                session = EditorSession(photos: run, startIndex: start)
                session?.originalFetcher = dependencies.originalFetcher
            }
            await openCurrentPhoto()
            showUnlockPillIfDue()
        }
        // FS-06.06 §14.3: no automatic duplicate check while editing.
        .onChange(of: dependencies.access.state, initial: true) { _, state in
            // The session starts with the editor (FS-27 §5 "Chặn ở lúc bắt đầu").
            if gateSession == nil {
                gateSession = GateSession(startedWith: state)
            } else {
                gateSession?.observe(state)
            }
            showUnlockPillIfDue()
            // Bought (or the purchase read) while a file photo's edit was held.
            if !holdsFileWrites { flushAutosave() }
        }
        .unlockSheet(item: $unlockRequest)
        .onDisappear { editorGate?.cancel() }
        .onAppear { dependencies.duplicateAutoCheck?.toolOpened() }
        .onDisappear {
            dependencies.duplicateAutoCheck?.toolClosed()
            flushAutosave()
            preloader?.cancel()
            controller?.close()
            // The cached sessions belong to this editor run: their temporary
            // directories have to go with it, or a long browse leaves three
            // photos' worth of files behind every time. The previews too.
            dependencies.photoEditing.releaseCachedSessions()
            previewCache.clear()
        }
        // A sync changed what other photos will open with: draw them again.
        .onChange(of: session?.draftRevision) {
            if let session { startPreloading(session, canvas: controller) }
        }
        .interactiveDismissDisabled(hasUnsavedWork)
        // An alert, not a confirmation dialog: on iOS 26 the dialog floats over the
        // photo with its cancel-role button hidden, so only the red Discard shows.
        .alert(
            "Revert to Original?",
            isPresented: $isRevertConfirmationPresented
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Revert", role: .destructive) { revertToOriginal() }
        } message: {
            Text(revertMessage)
        }
        .alert(
            "Discard changes to \(pendingToolCancel ?? "")?",
            isPresented: Binding(
                get: { pendingToolCancel != nil },
                set: { if !$0 { pendingToolCancel = nil } }
            )
        ) {
            Button("Discard Changes", role: .destructive) {
                if let controller { discardTool(in: controller) }
                pendingToolCancel = nil
            }
            Button("Cancel", role: .cancel) {}
        }
        // Short of memory: caches go, the session stays (FS-03.13a §6).
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            controller?.handleMemoryWarning()
            previewCache.handleMemoryWarning()
        }
        .alert("Discard this editing session?", isPresented: $isDiscardConfirmationPresented) {
            Button("Discard Changes", role: .destructive) { dismiss() }
            // FS-27 §3.2 (row 29f): a file photo's edit held for ShotDex
            // Unlock can still be kept — buy, it is written, then leave.
            if hasHeldFileEdit && savingNeedsUnlock {
                Button(String(localized: "Unlock ShotDex…", comment: "Editor, iOS and Mac: in the leave-without-saving alert, opens the Unlock sheet to save the edits held for ShotDex Unlock")) {
                    unlockHeldFileEdit(thenLeave: true)
                }
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            if hasHeldFileEdit && savingNeedsUnlock {
                Text(String(localized: "Your edits haven't been saved, and saving needs ShotDex Unlock. Discarding them can't be undone.", comment: "Editor, iOS and Mac: leaving with file photo edits held because saving needs ShotDex Unlock"))
            } else if session?.isServerRun == true {
            // A server run keeps nothing once it closes (FS-17.06 §5).
                Text("The copies downloaded from the server are deleted too. The originals on the server stay as they are.")
            }
        }
        .alert("Rename Mask", isPresented: $isRenamePresented) {
            TextField("Mask name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                controller?.renameSelectedMask(renameText)
            }
        }
        .alert("Rename Layer", isPresented: $isLayerRenamePresented) {
            TextField("Layer name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                controller?.renameSelectedOverlay(renameText)
            }
        }
        .alert(
            "Editor Error",
            isPresented: Binding(
                get: { controller?.errorMessage != nil },
                set: { if !$0 { controller?.clearError() } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(controller?.errorMessage ?? "")
        }
        // A photo that would not open: nothing to edit, so every way out of
        // the alert also leaves the editor (FS-03.09 AC-15).
        .modifier(EditorLoadFailureAlert(
            controller: controller, close: { dismiss() }, skip: skipUnreadablePhoto, shareOriginal: shareUnreadableOriginal
        ))
        .alert("Saved as JPEG", isPresented: $isFallbackNoticePresented) {
            Button("OK") { dismiss() }
        } message: {
            Text("Photos doesn't support HEIC as the edited version of this photo, so ShotDex saved a maximum-quality JPEG instead.")
        }
        .sheet(item: $syncSheet) { request in
            EditorSyncSheet(ticks: request.ticks, photoCount: max(0, (session?.photos.count ?? 1) - 1)) { ticks in
                sync(ticks)
            }
        }
        .sheet(isPresented: $isFontPickerPresented) {
            if let controller {
                EditorFontPickerSheet(
                    recents: dependencies.overlayFontRecents.recents,
                    current: currentFontChoice(controller)
                ) { choice in
                    controller.updateSelectedOverlay {
                        $0.fontPostScriptName = choice.postScriptName
                        $0.fontFamilyName = choice.familyName
                    }
                    // Remembered on the controller for the next layer, and in the
                    // store for the next photo.
                    controller.lastFont = choice
                    dependencies.overlayFontRecents.remember(choice)
                }
            }
        }
        // Import XMP Preset (FS-03.14a): many files at once, then the report.
        .fileImporter(
            isPresented: Binding(
                get: { dependencies.lookExchange.isPickingFiles },
                set: { dependencies.lookExchange.isPickingFiles = $0 }
            ),
            allowedContentTypes: LookExchangeModel.importTypes,
            allowsMultipleSelection: true
        ) { result in
            if case let .success(urls) = result { dependencies.lookExchange.startImport(urls) }
        }
        .sheet(isPresented: Binding(
            get: { dependencies.lookExchange.isSheetPresented },
            set: { if !$0 { dependencies.lookExchange.dismissReport() } }
        )) {
            LookImportReportSheet(model: dependencies.lookExchange)
                .toolsColorScheme()
        }
        .sheet(isPresented: $isImagePickerPresented) {
            if let controller {
                EditorSignatureImagePicker(
                    onPick: { data, assetIdentifier in
                        applyPickedImage(
                            data: data,
                            assetIdentifier: assetIdentifier,
                            controller: controller
                        )
                    },
                    onFailure: { isImportingImage = false },
                    onBegin: { isImportingImage = true }
                )
            }
        }
        .sheet(isPresented: $isSignatureLibraryPresented) {
            if let controller {
                EditorSignatureSheet(
                    presets: dependencies.signaturePresets.presets,
                    onApply: { controller.applySignature($0) },
                    onRename: { id, name in
                        dependencies.signaturePresets.rename(id: id, to: name)
                    },
                    onDelete: { dependencies.signaturePresets.delete(id: $0) }
                )
            }
        }
        .alert("Save Preset", isPresented: $isSignatureNamePresented) {
            TextField("Name", text: $signatureName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let controller { saveSignature(controller) }
            }
        } message: {
            Text("Saves every layer on this photo as a preset, so it can be stamped onto another one.")
        }
    }

    /// ⇧B blanks the external screen while one shows ShotDex (FS-26 §5
    /// Editor); B stays Compare.
    private var hasExternalBlankKey: Bool {
        let external = dependencies.externalDisplay
        return ExternalEditProjection.blankKeyIsActive(
            isProjecting: external.isProjecting,
            isInPrivateContext: external.projection.isInPrivateContext
        )
    }

    /// The on-photo text field. Selecting a text layer and typing happen here rather
    /// than in a sheet; Cancel on a layer that was just created and never typed drops
    /// it so the list is not left with an empty row.
    /// Keyboard for a desktop-shaped editor: a Magic Keyboard iPad running a
    /// Lightroom-style layout. Every key comes from `EditorShortcut`, the one
    /// list the Mac editor uses too (FS-18.01b §3, AC-23): ⇧⌘C/⇧⌘V copy and
    /// paste the edit (⌘C/⌘V stay the text's), \ shows the original, Z is fit
    /// ⇄ fill, ⌃⌘S the tools panel, ⌘↩ Done (Save), Esc backs out.
    ///
    /// Zero-size buttons in a background rather than modifiers on the visible
    /// controls, because two of these (Copy/Paste Edits) live inside a `Menu`,
    /// and a shortcut attached to a menu item only fires while that menu is open.
    private func editorKeyboardShortcuts(_ controller: PhotoEditorController) -> some View {
        ZStack {
            Button(EditorShortcut.undo.title) {
                // A typed Amount lands first, so ⌘Z undoes it, not the step before.
                endLookAmountEditing(controller, commits: true)
                controller.undo()
            }
                .keyboardShortcut(EditorShortcut.undo.key)
                .disabled(!controller.canUndo)
            Button(EditorShortcut.redo.title) { controller.redo() }
                .keyboardShortcut(EditorShortcut.redo.key)
                .disabled(!controller.canRedo)
            Button(EditorShortcut.showOriginal.title) { toggleSplitCompare() }
                .keyboardShortcut(EditorShortcut.showOriginal.key)
                // A bare key is text while a text layer or the Look Amount
                // field is typed into.
                .disabled(isTyping(controller))
            // B: Compare's own key (FS-03.18 §6, FS-21.02 AC-72), always —
            // an external display does not change it (user 2026-11-27).
            Button(EditorShortcut.compare.title) { toggleSplitCompare() }
                .keyboardShortcut(EditorShortcut.compare.key)
                .disabled(isTyping(controller))
            // ⇧B: Blank Display while an external display shows ShotDex
            // (FS-26 §5 Editor, AC-20) — no button on the band; without a
            // keyboard the touch path is back in the Viewer, its External
            // Display menu (user 2026-11-27).
            if hasExternalBlankKey {
                // Says what the key does next: blank, or show again.
                Button(ExternalDisplayBlankKey.title(isBlank: dependencies.externalDisplay.isBlank)) {
                    ExternalDisplayBlankKey.toggle(dependencies.externalDisplay)
                }
                .keyboardShortcut(ExternalEditProjection.blankKey)
                // ⇧B types a capital B into a text layer.
                .disabled(isTyping(controller))
            }
            Button(EditorShortcut.done.title) {
                endLookAmountEditing(controller, commits: true)
                controller.commitCropSession()
                if isFileCopy {
                    if hasHeldFileEdit { unlockHeldFileEdit() } else { flushAutosave() }
                } else {
                    presentSave(controller)
                }
            }
            .keyboardShortcut(EditorShortcut.done.key)
            .disabled(controller.isLoading || controller.isSaving)
            // On an iPad the menu bar's Edit rows bind ⇧⌘C / ⇧⌘V
            // (`editorCommandState`); a second binding here would race them.
            if !Self.hasMenuBar {
                Button(EditorShortcut.copyEdits.title) { dependencies.editClipboard.copy(from: controller.recipe) }
                    .keyboardShortcut(EditorShortcut.copyEdits.key)
                    .disabled(controller.recipe.isIdentity)
                Button(EditorShortcut.pasteEdits.title) { controller.pasteEdits(from: dependencies.editClipboard) }
                    .keyboardShortcut(EditorShortcut.pasteEdits.key)
                    .disabled(!dependencies.editClipboard.hasContent)
            }
            Button(EditorShortcut.zoomFitActual.title) { chrome.requestFillZoomToggle() }
                .keyboardShortcut(EditorShortcut.zoomFitActual.key)
                .disabled(isTyping(controller))
            Button(EditorShortcut.toggleSidebar.title) {
                // The frame's sidebar is the Presets/History column; the
                // inspector has its own key (⌥⌘I, on its toolbar button).
                if usesFrameEditor && chrome.isWideLayout {
                    toggleFrameSidebar(controller)
                } else {
                    setSidebarHidden(!isSidebarHidden)
                }
            }
                .keyboardShortcut(EditorShortcut.toggleSidebar.key)
            // Esc unwinds one level, it does not leave. With a mode up — Crop,
            // Mask, Markup, Presets — it backs out of the mode (and out of Crop
            // *without* applying the frame, like the rail's repeat tap); only
            // from plain Edit does it leave the editor. It was wired straight to
            // Back, so on a Magic Keyboard iPad the key that means "cancel this"
            // threw the whole session away from inside a crop.
            Button("Cancel") {
                if isLookAmountFocused {
                    // Esc in the Amount field puts the old value back.
                    endLookAmountEditing(controller, commits: false)
                } else if usesFrameEditor, chrome.isWideLayout, showsFrameSidebar {
                    // The frame's Presets/History sidebar is one level too.
                    toggleFrameSidebar(controller)
                } else if railMode != .edit {
                    withAnimation(EditorTheme.animation) {
                        selectGroup(
                            .light,
                            in: controller,
                            discardingCrop: railMode == .crop
                        )
                    }
                } else if hasUnsavedWork {
                    isDiscardConfirmationPresented = true
                } else {
                    dismiss()
                }
            }
            .keyboardShortcut(EditorShortcut.cancel.key)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: Menu bar (iPad)

    /// An iPad draws the menu bar (FS-21.01 §7); the phone and the Duo do not.
    private static var hasMenuBar: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Edit › Copy Edits · Paste Edits · Sync Edits · Revert to Original…
    /// and View › Show Original, answered for the photo on the canvas while
    /// the editor is up (row 23b). Off while a sheet or alert of its own is
    /// up, the photo is opening or saving, or a text layer is being typed.
    private var editorCommandState: EditorCommandState? {
        guard Self.hasMenuBar, let controller else { return nil }
        commandTarget.perform = { command in performMenuCommand(command, controller: controller) }
        // Every sheet and alert of the editor's own: the old hidden key
        // buttons went quiet behind them, menu-bar rows do not.
        let isCovered = isSaveSheetPresented || syncSheet != nil || isRevertConfirmationPresented
            || isDiscardConfirmationPresented || pendingToolCancel != nil || isFallbackNoticePresented
            || isRenamePresented || isLayerRenamePresented || isFontPickerPresented || isImagePickerPresented
            || isSignatureLibraryPresented || isSignatureNamePresented || isSaveLookPresented || showsBatchFailures
            || chrome.isNewMaskSheetPresented || chrome.isMaskPickerPresented || chrome.isHistorySheetPresented
        let facts = CommandCatalog.EditorFacts(
            hasEdit: !controller.recipe.isIdentity,
            hasCopiedEdit: dependencies.editClipboard.hasContent,
            isMultiPhoto: session?.isMultiPhoto == true,
            canRevertToOriginal: controller.canRevertToOriginal,
            isTyping: isTyping(controller),
            isBusy: controller.isLoading || controller.isSaving || isCovered
        )
        return EditorCommandState(target: commandTarget, enabled: CommandCatalog.editorEnabled(facts))
    }

    /// A text layer or the Look Amount field has the keys.
    private func isTyping(_ controller: PhotoEditorController) -> Bool {
        controller.isEditingText || isLookAmountFocused
    }

    private func performMenuCommand(_ command: AppCommand, controller: PhotoEditorController) {
        switch command {
        case .copyEdits: dependencies.editClipboard.copy(from: controller.recipe)
        case .pasteEdits: controller.pasteEdits(from: dependencies.editClipboard)
        case .syncEdits: syncEditsToAll(.look)
        case .revertToOriginal: if controller.canRevertToOriginal { isRevertConfirmationPresented = true }
        // The same toggle as its `\` key and B.
        case .showOriginal: toggleSplitCompare()
        default: break
        }
    }

    // MARK: Multi-photo session

    /// Opens whichever photo the session points at, restoring the edit it was
    /// left with.
    private func openCurrentPhoto(replacing outgoing: PhotoEditorController? = nil) async {
        guard let session, let target = session.current else { return }
        let newController = PhotoEditorController(
            origin: target,
            sourceAlbum: sourceAlbum,
            // The metadata is this screen's *entry* photo only — it expands
            // `{camera}` tokens in text overlays, so handing it to a sibling
            // would stamp the wrong camera on it.
            service: dependencies.photoEditing,
            metadata: target.id == origin.id ? metadata : nil,
            previewCache: session.isMultiPhoto ? previewCache : nil
        )
        // Every session opens on Adjust: the tab the user left last time is
        // rarely the one they want on a different photo.
        newController.selectedTool = .adjust
        newController.snapshotStore = EditorSnapshotStore(database: dependencies.database)
        newController.loadSnapshots()
        // What *Edit which version?* chose is for the photo it was asked on.
        if target.id == origin.id { newController.requestedSource = editSource }
        if let assetId = target.asset?.localIdentifier {
            newController.isRAWSourceUnreadable = dependencies.unsupportedRAWIndex.isCameraUnreadable(assetId: assetId)
        }
        controller = newController
        // Swapped out, so its original can go. After the assignment, not before:
        // closing first is what left the screen with no controller to render.
        outgoing?.close()
        // The session's draft is newer than the asset's own saved edit, and
        // goes on inside `load` so the saved one is never drawn first.
        startPreloading(session, canvas: newController)
        // A RAW the index knows this iOS build can't read is said at once,
        // with nothing downloaded (FS-03.04b AC-3, AC-4).
        if let message = dependencies.unsupportedRAWIndex.message(for: target.id) {
            newController.failWithoutLoading(.unsupportedRAW(message))
            return
        }
        await newController.load(draft: session.draft(for: target))
        // The decoder's answer on a real file settles a camera nobody could
        // judge yet, and a refusal marks its tiles now (FS-03.04b AC-10).
        if let assetId = target.asset?.localIdentifier {
            if newController.loadFailure?.isUnsupportedRAW == true {
                await dependencies.unsupportedRAWIndex.recordEditorResult(assetId: assetId, decoded: false)
            } else if newController.loadedSource?.info.isRAW == true {
                await dependencies.unsupportedRAWIndex.recordEditorResult(assetId: assetId, decoded: true)
            }
        }
        // It opened, so its original is here now (FS-02.06 AC-13).
        if newController.loadFailure == nil, newController.loadedSource != nil {
            session.markOriginalLocal(target.id)
        }
    }

    /// Walks the whole run in the background, outward from the photo on
    /// screen, drawing each photo's full-quality preview into
    /// `previewCache`. It waits while the canvas is busy, so the photo just
    /// opened always goes first.
    private func startPreloading(_ session: EditorSession, canvas: PhotoEditorController?) {
        guard session.isMultiPhoto else { return }
        let preloader = preloader ?? EditorPreviewPreloader(
            service: dependencies.photoEditing,
            cache: previewCache
        )
        self.preloader = preloader
        // A switch restarts the walk with the new canvas, so the one captured
        // here is always the one on screen.
        preloader.follow(session: session) { [weak canvas] in
            canvas?.isBusy ?? true
        }
    }

    /// Skip on a photo of the run the editor can't open (FS-03.04b Q7): on to
    /// the next one; nil — no Skip — when the editor holds one photo.
    private var skipUnreadablePhoto: (() -> Void)? {
        guard let session, session.isMultiPhoto else { return nil }
        return {
            controller?.clearLoadFailure()
            if let target = session.skipTarget { selectPhoto(at: target) }
        }
    }

    /// Share Original on a DNG the decoder refuses (FS-03.04b AC-7). Alone
    /// in the editor it closes first — there is nothing left to edit — and
    /// shares once the editor is gone; in a run the share sheet opens over
    /// the editor and the run stays. Nil for a server file.
    private var shareUnreadableOriginal: (() -> Void)? {
        guard let asset = controller?.origin.asset else { return nil }
        let downloads = dependencies.originalDownloads
        let staysOpen = session?.isMultiPhoto == true
        return {
            if !staysOpen { dismiss() }
            Task { @MainActor in
                if !staysOpen { try? await Task.sleep(for: .milliseconds(600)) }
                await PhotoShareSheet.share(
                    assets: [asset], downloads: downloads, unreadableRAW: [asset.localIdentifier]
                )
            }
        }
    }

    /// Switches the canvas to another photo in the run, parking the current
    /// edit in the session first so coming back restores it.
    private func selectPhoto(at index: Int) {
        guard let session, index != session.index, session.photos.indices.contains(index) else {
            return
        }
        let outgoing = controller
        if let outgoing, let current = session.current {
            outgoing.commitCropSession()
            session.store(outgoing.recipe, for: current)
            // Coming back to this photo shows it at once. Not after a save:
            // the library's copy is the one to show now, and the cache entry
            // was dropped for that reason.
            if !session.isSaved(current) { outgoing.storePreviewInCache() }
        }
        session.moveToPhoto(at: index)
        // The outgoing controller is *not* dropped here. The body renders
        // `editor(controller)` only when the controller is non-nil, so nilling
        // it unmounted the band, the filmstrip the user had just tapped and the
        // panel — five frames of a walk were five full teardowns, for a wait
        // the prewarm had already made short. `openCurrentPhoto` swaps the new
        // controller in with one assignment and closes the old one after.
        Task { await openCurrentPhoto(replacing: outgoing) }
    }

    /// How many photos a Save All would write: every parked draft, plus the photo
    /// on the canvas when it has been touched.
    private var pendingSaveCount: Int {
        guard let session, session.isMultiPhoto else { return 0 }
        var count = session.draftCount
        if let controller, !controller.recipe.isIdentity, !session.hasDraft(session.photos[session.index]) {
            count += 1
        }
        return count
    }

    /// Writes every edited photo in the run. The photo on the canvas is parked
    /// into the session first so it goes through the same path as its siblings.
    private func saveWholeRun(
        _ controller: PhotoEditorController,
        format: PhotoOutputFormat,
        metadata: MetadataLevel,
        savesCopy: Bool
    ) {
        guard let session, let current = session.current else { return }
        controller.commitCropSession()
        session.store(controller.recipe, for: current)

        let items: [(asset: PHAsset, recipe: PhotoEditRecipe)] = session.photos.compactMap { photo in
            guard let asset = photo.asset, let recipe = session.draft(for: photo) else { return nil }
            return (asset, recipe)
        }
        guard !items.isEmpty else { return }

        batchSaver.run(
            items: items,
            service: dependencies.photoEditing,
            libraryQueries: dependencies.libraryQueries,
            format: format,
            metadata: metadata,
            savesCopy: savesCopy,
            album: sourceAlbum,
            onSaved: { assetID in
                previewCache.invalidate(assetID: assetID)
                session.markSaved(
                    assetID,
                    recipe: savesCopy ? nil : items.first { $0.asset.localIdentifier == assetID }?.recipe
                )
                onSaved?(assetID)
            },
            onFinished: {
                // Everything that could be written has been; what is left is the
                // failures, which keep their drafts so they can be retried.
                if session.draftCount == 0 { dismiss() }
            }
        )
    }

    /// The export of a server run (FS-17.06 §6): every photo carrying an
    /// edit — the canvas one parked first — or, alone in its run, the photo
    /// as it is.
    private func makeExportModel(_ controller: PhotoEditorController, context: ServerExportContext) -> ServerExportModel {
        controller.commitCropSession()
        let selection = session?.exportSelection(canvasRecipe: controller.recipe) ?? []
        let photos = selection.map(\.photo)
        let recipes = Dictionary(selection.map { ($0.photo.id, $0.recipe) }, uniquingKeysWith: { first, _ in first })
        return ServerExportModel.make(photos: photos, recipes: recipes, context: context, dependencies: dependencies)
    }

    private var batchSaveFailureMessage: String {
        let names = batchSaver.failures.prefix(3).map(\.filename).joined(separator: ", ")
        let extra = batchSaver.failures.count - min(batchSaver.failures.count, 3)
        let tail = extra > 0 ? " and \(extra) more" : ""
        let reason = batchSaver.failures.first?.message ?? ""
        return "\(names)\(tail). Their edits are still here — try saving them again.\n\n\(reason)"
    }

    /// After a save in a multi-photo run, move to the next photo that still has
    /// an edit waiting instead of closing the editor. Returns false when there is
    /// nothing left to go to — the single-photo case, and the end of a run — and
    /// the caller dismisses.
    ///
    /// Closing on the first save is what made the run pointless: sync a look to
    /// twenty frames, save one, and the other nineteen drafts went with the
    /// screen.
    private func advanceAfterSave() -> Bool {
        guard let session, session.isMultiPhoto else { return false }
        let order = session.photos.indices
        // Look forward from here first, then wrap: the run reads left to right.
        let forward = order.filter { $0 > session.index }
        let behind = order.filter { $0 < session.index }
        let next = (forward + behind).first { session.hasDraft(session.photos[$0]) }
        guard let next else { return false }
        selectPhoto(at: next)
        return true
    }

    /// Lightroom's Sync Settings: this photo's edit onto every other photo in
    /// the run. They are applied as drafts, so nothing is written until each
    /// photo is saved.
    /// Sync Look… / Sync Everything…: the sheet of ticks, starting from the
    /// remembered ticks for Sync Look and from every group for Everything.
    private func syncEditsToAll(_ scope: EditorSyncScope) {
        guard let controller else { return }
        controller.commitCropSession()
        syncSheet = EditorSyncRequest(ticks: scope == .everything ? .everything : EditorSyncSheet.rememberedTicks())
    }

    private func sync(_ ticks: EditorSyncGroups) {
        guard let session, let controller, let current = session.current else { return }
        EditorSyncSheet.remember(ticks)
        session.autoSyncScope = ticks
        session.syncToAll(controller.recipe, from: current, scope: ticks)
    }

    /// Applies the previous photo's edit to this one — Lightroom's `Previous`,
    /// the rhythm of a filmstrip: next frame, same treatment, tweak.
    private func applyPreviousEdit(_ controller: PhotoEditorController) {
        guard let recipe = session?.previousRecipe else { return }
        controller.apply(session?.autoSyncScope.apply(recipe, onto: controller.recipe) ?? recipe)
    }

    /// While Auto Sync is on, every committed change lands on the rest of the run.
    private func propagateIfAutoSyncing(_ controller: PhotoEditorController) {
        guard let session, session.isAutoSyncing, session.isMultiPhoto,
              let current = session.current
        else { return }
        session.syncToAll(controller.recipe, from: current, scope: session.autoSyncScope)
    }

    private func inlineTextEditor(_ controller: PhotoEditorController) -> some View {
        EditorInlineTextEditor(
            initialText: controller.selectedOverlay?.text ?? "",
            tokens: controller.overlayTokens,
            alignment: controller.selectedOverlay?.alignment ?? .center,
            onCommit: { text in
                controller.commitText(text)
                textEntryIsNew = false
            },
            onCancel: {
                let wasEmpty = (controller.selectedOverlay?.text ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                controller.endTextEntry()
                if textEntryIsNew, wasEmpty {
                    controller.deleteSelectedOverlay()
                }
                textEntryIsNew = false
            }
        )
        .transition(.opacity)
    }

    /// Opens the on-photo field. A brand-new caption first gets an empty text layer
    /// to type into; editing an existing one just opens the field on it.
    private func startTextEntry(_ controller: PhotoEditorController, isNew: Bool) {
        if isNew {
            controller.addTextOverlay()
        }
        textEntryIsNew = isNew
        controller.beginTextEntry()
    }

    @ViewBuilder
    private var importingImageOverlay: some View {
        if isImportingImage {
            ZStack {
                theme.scrim.ignoresSafeArea()
                ProgressView("Adding image…")
                    .tint(.white)
                    .foregroundStyle(.white)
                    .padding(20)
                    .editorGlass(cornerRadius: AppTheme.Radius.lg)
            }
            .transition(.opacity)
        }
    }

    /// The face the font picker should show as current: the selected layer's, or the
    /// one a new layer would inherit when nothing is selected.
    private func currentFontChoice(_ controller: PhotoEditorController) -> OverlayFontChoice {
        guard let overlay = controller.selectedOverlay, overlay.kind == .text else {
            return controller.lastFont
        }
        guard !overlay.fontPostScriptName.isEmpty else { return .system }
        return OverlayFontChoice(
            postScriptName: overlay.fontPostScriptName,
            familyName: overlay.fontFamilyName,
            displayName: overlay.fontFamilyName.isEmpty
                ? overlay.fontPostScriptName
                : overlay.fontFamilyName
        )
    }

    /// A picked image becomes a file first: the recipe carries an identifier, never
    /// bytes, because it has to fit inside a photo's adjustment data.
    private func applyPickedImage(
        data: Data,
        assetIdentifier: String?,
        controller: PhotoEditorController
    ) {
        defer { isImportingImage = false }
        guard let id = try? dependencies.overlayImages.store(pngData: data) else {
            return
        }
        if controller.selectedOverlay?.kind == .image {
            controller.updateSelectedOverlay {
                $0.imageID = id
                $0.imageAssetIdentifier = assetIdentifier
            }
        } else {
            controller.addImageOverlay(imageID: id, assetIdentifier: assetIdentifier)
        }
    }

    private func saveSignature(_ controller: PhotoEditorController) {
        let name = signatureName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !controller.recipe.overlays.isEmpty else { return }
        dependencies.signaturePresets.upsert(
            SignaturePreset(
                name: name,
                createdAt: Date(),
                layers: controller.recipe.overlays,
                // The shape the layers were placed on, so a watermark stamped
                // on export keeps them together (FS-05.04 §3).
                sourceAspect: controller.editedPreviewImage.map { Double($0.size.width / max(1, $0.size.height)) }
            )
        )
    }

    private func editor(_ controller: PhotoEditorController) -> some View {
        @Bindable var chrome = chrome
        return GeometryReader { proxy in
            // 30c: the panel is one fixed slab glued to the bottom, the photo above
            // it, and a band over the Dynamic Island carrying the histogram and the
            // clipping readout. The editor claims both safe areas so the photo gets
            // that height.
            // The band must reach past the bottom of the Dynamic Island so a tall,
            // aspect-fit photo starts *below* it — the 48pt design height is short of
            // the ~59pt top safe area on Face-ID iPhones, which is what was slicing
            // the top of tall images. Grow it to the real inset when that is larger.
            let bandHeight = max(
                EditorLayoutMetrics.editorTopBandHeight(isRegularWidth: horizontalSizeClass == .regular),
                proxy.safeAreaInsets.top
            )
            // The panel by the photo (FS-03.13a §2): 344 when the letterbox pays
            // for it, else 264, from the shape settled when the photo opened;
            // Curve grows a 264 panel to 315 while its graph is open.
            let isMultiPhoto = session?.isMultiPhoto ?? false
            let basePanel = EditorLayoutMetrics.phonePanelHeight(
                screenHeight: proxy.size.height,
                topBand: bandHeight,
                filmstrip: isMultiPhoto ? EditorPhoneFilmstrip.height : 0,
                stageWidth: proxy.size.width,
                aspect: controller.panelAspect ?? 1.5
            )
            let panelHeight = EditorLayoutMetrics.phonePanelHeight(
                base: basePanel,
                showsCurve: chrome.selectedGroup == .curve,
                hiddenFilmstrip: isMultiPhoto && !showsPhoneFilmstripSlot ? EditorPhoneFilmstrip.height : 0
            )
            // Width, height *and* orientation — see `usesSidebar`. A sidebar is
            // paid for in width, so it is only worth it on a window that has
            // width spare; a portrait iPad pays for it out of the photo.
            let isWide = EditorLayoutMetrics.usesSidebar(
                width: proxy.size.width,
                height: proxy.size.height
            )
            // Each layout is type-erased. Their concrete types nest hundreds of
            // generic levels deep, and resolving all four branches' metadata at
            // once overflowed the 1MB main-thread stack on a real iPhone Duo
            // (iOS 27.2, EXC_BAD_ACCESS in swift_getTypeByMangledName under
            // `Group.init`) — the simulator's larger stack hid it.
            Group {
                if isWide, usesFrameEditor {
                    AnyView(frameBody(
                        controller,
                        rowTop: max(proxy.safeAreaInsets.top, EditorFrameLayout.toolbarTop) + AppTheme.Spacing.sm,
                        safeArea: proxy.safeAreaInsets,
                        canvasWidth: proxy.size.width,
                        canvasHeight: proxy.size.height
                    ))
                } else if isWide {
                    AnyView(wideBody(
                        controller,
                        // The editor claims the safe areas, so the bar has to
                        // carry the top one itself — `max` would tuck the
                        // Back/Save row under an iPad Split View's clock. 52 is
                        // the 44pt row with 4pt of air above and below it. The
                        // Duo's inner display has no top safe area but ~66pt
                        // corner curves, which took Back and Save at y 4.
                        bandHeight: wideCommandRowTop(safeTop: proxy.safeAreaInsets.top) + 48,
                        commandRowTop: wideCommandRowTop(safeTop: proxy.safeAreaInsets.top),
                        safeArea: proxy.safeAreaInsets,
                        canvasWidth: proxy.size.width,
                        canvasHeight: proxy.size.height
                    ))
                } else if EditorLayoutMetrics.usesDuoCoverColumn(
                    isWide: false,
                    windowTrailingInset: chrome.windowTrailingInset
                ) {
                    AnyView(duoCoverBody(controller, bottomInset: proxy.safeAreaInsets.bottom))
                } else {
                    AnyView(narrowBody(
                        controller,
                        bandHeight: bandHeight,
                        panelHeight: panelHeight,
                        canvasHeight: proxy.size.height
                    ))
                }
            }
            .background {
                EditorWindowInsetsReader { insets in
                    if chrome.windowTrailingInset != insets.right { chrome.windowTrailingInset = insets.right }
                }
            }
            // Follows the window, not the device: a Split View that narrows past
            // the threshold puts the graph back on the photo, where the phone
            // layout needs it. `onChange`, not `task`: a task body runs a hop
            // later, so a live Stage Manager drag would spend a frame with the
            // stage on the other layout's rules.
            // Auto Sync rides the recipe itself rather than each mutator: every
            // change lands here once it has settled, whatever made it.
            .onChange(of: controller.recipe) { _, _ in
                propagateIfAutoSyncing(controller)
                // Belt to the context-menu braces: whatever cancelled a
                // hold-to-compare, a recipe write means the user is editing
                // again and the canvas has to show what they are editing. A
                // latched `showsOriginal` is otherwise invisible except as
                // "the sliders do nothing".
                if controller.showsOriginal { controller.showsOriginal = false }
                // An undo that rewrote the drawing layer being drawn on.
                syncDrawing(controller)
            }
            .onChange(of: controller.selectedOverlayID) { _, _ in syncDrawing(controller) }
            .onChange(of: chrome.selectedGroup) { _, _ in syncDrawing(controller) }
            .onChange(of: isWide, initial: true) { _, wide in
                chrome.isWideLayout = wide
                // Full bleed is a phone answer to a phone problem — no room. It
                // has no exit in the wide layout (the sidebar and the band both
                // hide for it), so a window dragged past the threshold while
                // full-bleed would strand the session with no Back and no Save.
                if wide { chrome.isFullBleed = false }
                // And a pinned reference goes with the pane that showed it. The
                // narrow layout never renders `referenceSplit`, and the only
                // control that clears the badge is inside `if let
                // toggleReference`, which is nil there — so a Duo folded with a
                // reference pinned kept a badge on one filmstrip frame that
                // nothing on screen could explain or remove.
                if !wide { session?.referenceIndex = nil }
            }
            .onChange(of: proxy.safeAreaInsets.top, initial: true) { _, top in
                windowTopInset = top
            }
            .ignoresSafeArea(.container, edges: [.top, .bottom])
            // The editor and its fixed panel never move for the keyboard: when the
            // on-photo text field opens, only that overlay reacts (its token bar
            // rides the keyboard). Without this the whole panel is shoved upward.
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .overlay(alignment: .bottom) {
            if let toast = chrome.undoToast {
                undoToastView(controller, toast: toast)
                    // Above the panel, not on it. Bottom-aligned with 24pt it
                    // sat at y 806–850 on a 402×874 phone and the group wheel
                    // sits at 795–849 — a complete overlap, and the toast has
                    // its own Undo button so it swallowed the taps rather than
                    // passing them through. It is raised on drags under 250ms,
                    // i.e. exactly the accidental flick, where the next move is
                    // usually "get out of this group". The letterbox above the
                    // panel is empty and hit-tests to nothing.
                    .padding(.bottom, undoToastBottomInset)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(EditorTheme.animation, value: chrome.isFullBleed)
        .animation(EditorTheme.animation, value: chrome.undoToast?.id)
        .appBannerHost(dependencies.banner, bottomInset: undoToastBottomInset, dark: true)
        // FS-26 §6: unplugged mid-edit — the edit and Undo stay (AC-10).
        .externalDisplayDisconnectToast(top: 64, dark: true)
        .overlay {
            if batchSaver.isRunning {
                EditorBatchSaveOverlay(saver: batchSaver)
            }
        }
        .onChange(of: batchSaver.hasFinishedWithFailures) { _, hasFailures in
            showsBatchFailures = hasFailures
        }
        .alert("Save Look", isPresented: $isSaveLookPresented) {
            TextField("Name", text: $lookName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                dependencies.lookPresets.save(controller.recipe, name: lookName)
            }
            // A blank name is refused by the store, and the alert used to
            // close as though it had saved — no chip, no reason.
            .disabled(lookName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Saves tone, color, curve and film look. Crop, masks and markup stay with this photo.")
        }
        .alert("Some Photos Didn't Save", isPresented: $showsBatchFailures) {
            Button("OK") { batchSaver.clearFailures() }
        } message: {
            Text(batchSaveFailureMessage)
        }
        .sheet(isPresented: $isSaveSheetPresented) {
            if let exportModel {
                ServerExportSheet(model: exportModel) {
                    serverExport?.onExported()
                    isSaveSheetPresented = false
                    dismiss()
                }
            } else {
            PhotoEditorSaveSheet(
                controller: controller,
                subtitle: saveSheetSubtitle,
                usesCards: usesSaveCards,
                pendingCount: pendingSaveCount,
                saveAll: { format, metadata, savesCopy in
                    isSaveSheetPresented = false
                    saveWholeRun(
                        controller,
                        format: format,
                        metadata: metadata,
                        savesCopy: savesCopy
                    )
                }
            ) {
                isSaveSheetPresented = false
                // Announced here, once, not in the fallback alert's OK button:
                // the JPEG fallback still saved an asset worth revealing.
                if let savedAssetID = controller.savedAssetID {
                    previewCache.invalidate(assetID: savedAssetID)
                    // Save Changes hands back this photo's own id; Save Copy a
                    // new asset's, and the photo keeps its draft.
                    session?.markSaved(
                        savedAssetID,
                        recipe: savedAssetID == controller.asset?.localIdentifier ? controller.recipe : nil
                    )
                    onSaved?(savedAssetID)
                }
                if controller.didFallbackToJPEG {
                    isFallbackNoticePresented = true
                } else if !advanceAfterSave() {
                    dismiss()
                }
            }
            // At medium on the Duo's 669pt inner display the sheet ended inside
            // Save as Copy's footnote, with Save Changes — the main action —
            // below the fold.
            .modifier(EditorSaveSheetSizing(usesCards: usesSaveCards))
            // Dark like the editor it rose from (Darkroom 18i, D9): a light
            // sheet over a photo being graded flashes the whole screen.
            .toolsColorScheme()
            }
        }
        .sheet(isPresented: $chrome.isNewMaskSheetPresented) {
            EditorNewMaskSheet(
                previewImage: controller.previewImage,
                hasDepth: controller.hasDepthSource,
                hasFaces: controller.hasFaces
            ) { option in
                controller.addMask(option: option)
                controller.editSelectedMaskAdjustments()
            }
            // At medium on the Duo's 669pt inner display the list showed four
            // of its kinds and cut the fifth; a list of choices opens whole.
            .presentationDetents(isDuoInner ? [.large] : [.medium, .large])
        }
        .sheet(isPresented: $chrome.isMaskPickerPresented) {
            EditorMaskPickerSheet(
                masks: controller.recipe.masks,
                selectedID: controller.selectedMaskID,
                thumbnails: controller.maskThumbnails
            ) { id in
                controller.selectMask(id)
                controller.editSelectedMaskAdjustments()
            }
            .presentationDetents(isDuoInner ? [.large] : [.medium])
        }
        .sheet(isPresented: $chrome.isHistorySheetPresented) {
            EditorHistorySheet(controller: controller)
                .presentationDetents([.medium, .large])
        }
        .alert(
            "Enter value",
            isPresented: Binding(
                get: { chrome.numericEntryKind != nil },
                set: { if !$0 { chrome.numericEntryKind = nil } }
            )
        ) {
            TextField("Value", text: $chrome.numericEntryText)
                .keyboardType(.numbersAndPunctuation)
            Button("Cancel", role: .cancel) { chrome.numericEntryKind = nil }
            Button("Set") {
                guard let kind = chrome.numericEntryKind,
                      let value = EditorAdjustmentCatalog.value(
                          fromDisplayText: chrome.numericEntryText,
                          of: kind
                      )
                else { return }
                controller.setAdjustment(kind, value: value)
                chrome.numericEntryKind = nil
            }
        } message: {
            if let kind = chrome.numericEntryKind {
                Text(kind.displayName)
            }
        }
    }

    // MARK: Layouts

    /// The Duo cover (FS-03.17c §2): the band across the whole 382pt safe
    /// width, then the photo and the 300pt list, with the six tools in a 56pt
    /// column beside them — beside iOS's vertical bar, not in it (DESIGN.md
    /// §10.1b). Save sits at the column's foot; inside a tool ✕ and ✓ take it.
    private func duoCoverBody(_ controller: PhotoEditorController, bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            if !chrome.isFullBleed {
                // Above the photo, so the touch areas hanging 19pt below
                // the band win over the photo's gestures (row 19b2).
                duoCoverBand(controller)
                    .zIndex(1)
            }
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    imageStage(controller)
                    if !chrome.isFullBleed {
                        duoCoverList(controller)
                        Color.clear.frame(height: bottomInset)
                    }
                }
                if !chrome.isFullBleed {
                    EditorToolColumn(
                        current: EditorTool.tool(for: chrome.selectedGroup),
                        isInSubTool: chrome.selectedGroup == .curve,
                        select: { tool in selectTool(tool, in: controller) },
                        cancel: { cancelTool(in: controller) },
                        apply: { applyTool(in: controller) }
                    ) {
                        // Drawn 36 like the DC boards, touched at 44 (DESIGN.md:
                        // every button ≥ 44, the drawing stays).
                        saveButton(controller, side: EditorToolColumn<EmptyView>.saveDiscSide, growsHitTarget: true)
                    }
                    .padding(.bottom, bottomInset)
                    .background(theme.tools.background)
                }
            }
        }
        .background(theme.tools.background)
        .environment(\.editorUsesPanelStyle, true)
        .onAppear { chrome.phonePanelHeight = EditorLayoutMetrics.duoCoverListHeight }
    }

    /// The DC boards' band (FS-03.17c §2): Back · Undo · Redo · History ·
    /// Reset All · Revert · Recall … Compare · histogram — no ⋯ (the rest is
    /// the Undo disc's hold menu), no tool name (the lit cell in the column
    /// and VoiceOver say which tool is open), the same in a tool as out of
    /// one, like the upright inner band. Save is in the column.
    private func duoCoverBand(_ controller: PhotoEditorController) -> some View {
        let side = EditorLayoutMetrics.editorFloatingCommandButtonSize
        let histogramHit = EditorLayoutMetrics.duoCoverBandHitSize(.histogram)
        // Every item's layout frame *is* its touch area (row 19b2): 44 tall
        // from y19, below the dead band, the drawing riding 10pt above it at
        // y9 (the boards). So the items sit flush (spacing 0 — each area
        // carries half the drawn 5pt gap) and the row hangs 19pt below the
        // 44pt band, over the photo's top edge.
        return HStack(alignment: .top, spacing: 0) {
            // Seven areas from 13.5, then Compare (which carries the band's
            // 4pt slack) and the histogram to 382 − 2.5: the areas fill the
            // band edge to edge. The group still flexes, so a cover a point
            // wider or narrower only moves the seam, never the discs' order.
            HStack(alignment: .top, spacing: 0) {
                backButton(controller, side: side, coverHit: true)
                undoHoldMenu(controller, coverHit: true)
                circleCommand("arrow.uturn.forward", isEnabled: controller.canRedo, coverHit: .disc) {
                    controller.redo()
                }
                .accessibilityLabel("Redo")
                editStateDiscs(controller, coverHit: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            beforeAfterButton(controller, coverHit: true)
            EditorHistogramPill(
                histogram: controller.histogram,
                namespace: histogramNamespace,
                hitPadding: EditorLayoutMetrics.duoCoverBandHitPadding(.histogram)
            ) {
                withAnimation(EditorHistogramTransition.animation) {
                    chrome.isHistogramCollapsed = false
                }
            }
            .frame(width: histogramHit.width, height: histogramHit.height)
        }
        // DC boards: Back at x 16, the histogram ending 4pt short of the
        // vertical bar — less the half gap each end area carries.
        .padding(.leading, EditorLayoutMetrics.duoCoverBandLeadingInset)
        .padding(.trailing, EditorLayoutMetrics.duoCoverBandTrailingInset)
        .padding(.top, EditorLayoutMetrics.duoCoverDeadBandHeight)
        .frame(height: EditorLayoutMetrics.duoCoverBandHeight, alignment: .top)
        .background(theme.tools.background)
    }

    /// The panel's zone without its tool bar: fixed at 300 on the cover.
    private func duoCoverList(_ controller: PhotoEditorController) -> some View {
        let hasTarget = panelHasTargetStrip(controller)
        let slab = RoundedRectangle(cornerRadius: EditorLayoutMetrics.duoCoverListRadius, style: .continuous)
        return VStack(spacing: 0) {
            Color.clear.frame(height: EditorLayoutMetrics.editorParamZoneTopInset)
            if hasTarget {
                targetStrip(controller)
                    .frame(height: EditorLayoutMetrics.editorTargetStripHeight)
            }
            toolPanel(controller)
                .frame(maxHeight: .infinity)
        }
        .frame(height: EditorLayoutMetrics.duoCoverListHeight)
        .background(theme.tools.panelSolid, in: slab)
        .clipShape(slab)
    }

    /// Phone layout: band on top, photo, one fixed slab of tools glued to the
    /// bottom.
    private func narrowBody(
        _ controller: PhotoEditorController,
        bandHeight: CGFloat,
        panelHeight: CGFloat,
        canvasHeight: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            // Drawing is a full takeover, like Crop: the band steps aside and a
            // Clear / Done bar takes the top, clear of the tool picker below.
            if controller.isEditingDrawing, chrome.isWideLayout {
                drawTopBar(controller)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else if !chrome.isFullBleed {
                commandBand(controller, height: bandHeight)
                    .transition(.opacity)
            }

            imageStage(controller)

            filmstrip(controller, canvasHeight: canvasHeight)

            // No bottom panel while drawing: the tool picker owns that space and
            // Clear / Done live in the top bar.
            if !chrome.isFullBleed, !controller.isEditingDrawing || !chrome.isWideLayout {
                panel(controller, height: panelHeight)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: panelHeight, initial: true) { _, height in
            chrome.phonePanelHeight = height
        }
    }

    /// Wide layout (iPad, the Duo's inner display, a wide window): Lightroom on a
    /// desktop. The tools stand beside the photo as a sidebar of collapsible
    /// groups instead of a slab under it, which is the only way a landscape photo
    /// gets height — a 264pt panel takes a third of an iPad's short side. Back
    /// and Save move up into the band so they stay reachable with the sidebar
    /// collapsed.
    /// Where the wide band's row of discs starts: under the top safe area, and
    /// on the Duo's inner display clear of its corner curves.
    private func wideCommandRowTop(safeTop: CGFloat) -> CGFloat {
        max(safeTop + AppTheme.Spacing.xs, isDuoInner ? CompareLayout.duoInnerTopInset : 0)
    }

    private func wideBody(
        _ controller: PhotoEditorController,
        bandHeight: CGFloat,
        commandRowTop: CGFloat,
        safeArea: EdgeInsets,
        canvasWidth: CGFloat,
        canvasHeight: CGFloat
    ) -> some View {
        // Drawing keeps the panel and the rail on a wide window: there is room
        // beside the photo for Clear and Done, and a bar floating over the
        // picture while a stroke is being drawn covers the one thing being
        // worked on. The phone, with no panel to put them in, still floats them.
        let showsPanel = !isSidebarHidden
        let showsRail = true
        // A window too short to hold a parameter group in the panel. The panel
        // gives up its histogram and its Look row there; the band takes the
        // histogram back as its pill.
        let isShortColumn = canvasHeight < EditorLayoutMetrics.sidebarShortColumnHeight
        // How much of the window the chrome on the tool side takes, for the
        // reference split's arithmetic.
        let toolsWidth = (showsPanel ? sidebarWidth(in: canvasWidth) : 0)
            + (showsRail ? EditorLayoutMetrics.sidebarRailWidth : 0)
        return VStack(spacing: 0) {
            // One toolbar across the whole window, the way every tablet editor
            // draws it: Back on the leading edge, the document commands on the
            // trailing one. It used to appear only when the tools were away, on
            // the grounds that a second strip of chrome costs the photo 56pt —
            // but the panel was then paying for the same controls twice over,
            // in a title row and a command row it could not scroll, which is
            // 88pt of the dimension the parameter list is actually short of.
            commandBand(
                    controller,
                    height: bandHeight,
                    showsDocumentControls: true,
                    // The panel carries the histogram whenever it is up — on a
                    // short column too, at 56pt. The pill only comes back when
                    // there is no panel to hold it.
                    showsHistogram: !showsPanel,
                    // Save lives in the band on a wide window whether the panel
                    // is up or not: the panel's foot is gone, and a document
                    // command belongs with the document commands.
                    showsSave: true,
                    // The commands belong over the tools they act on. With the
                    // panel on the leading edge that is the leading edge: an
                    // undo disc 800pt away from the slider the hand is holding
                    // is the measured cost of not mirroring this.
                    mirrored: sidebarEdge == .leading,
                    topInset: commandRowTop
                )
                .transition(.opacity)

            HStack(spacing: 0) {
                if sidebarEdge == .leading {
                    if showsRail { toolRail(controller, safeArea: safeArea) }
                    if showsPanel {
                        sidebarColumn(
                            controller,
                            safeArea: safeArea,
                            canvasWidth: canvasWidth,
                            canvasHeight: canvasHeight,
                            isShortColumn: isShortColumn
                        )
                        .transition(.move(edge: .leading))
                        resizeHandle(canvasWidth: canvasWidth)
                    }
                }

                VStack(spacing: 0) {
                    if let reference = session?.referencePhoto, !chrome.isFullBleed,
                       !controller.isEditingDrawing {
                        referenceSplit(
                            controller,
                            reference: reference,
                            canvas: CGSize(
                                width: canvasWidth - toolsWidth,
                                height: canvasHeight
                            )
                        )
                        .transition(.opacity)
                    } else {
                        imageStage(controller)
                    }

                    filmstrip(controller, canvasHeight: canvasHeight)
                }

                if sidebarEdge == .trailing {
                    if showsPanel {
                        resizeHandle(canvasWidth: canvasWidth)
                        sidebarColumn(
                            controller,
                            safeArea: safeArea,
                            canvasWidth: canvasWidth,
                            canvasHeight: canvasHeight,
                            isShortColumn: isShortColumn
                        )
                        .transition(.move(edge: .trailing))
                    }
                    if showsRail { toolRail(controller, safeArea: safeArea) }
                }
            }
        }
        .animation(EditorTheme.animation, value: showsPanel)
        .animation(EditorTheme.animation, value: sidebarEdge)
    }

    // MARK: iPad frame (FS-21.02 §4–§5)

    /// The current photo's metadata row for the inspector's EXIF strip, and
    /// a half-typed Amount dropped — it belongs to the photo it was typed on.
    /// The iPad frame and the Duo's inner column both run it per photo.
    private func loadFrameMetadata() async {
        if isLookAmountFocused { endLookAmountEditing(nil, commits: false) }
        let current = session?.current ?? origin
        frameMetadata = current.id == origin.id ? metadata : nil
        guard case .asset(let asset) = current else { return }
        let id = asset.localIdentifier
        let queries = dependencies.libraryQueries
        let row = await Task.detached(priority: .utility) { try? queries.metadata(assetId: id) }.value
        guard !Task.isCancelled else { return }
        if let row { frameMetadata = row }
    }

    /// The iPad in its frame, not the Duo (FS-03.17b) and not a phone.
    private var usesFrameEditor: Bool {
        EditorFrameLayout.applies(
            isPad: UIDevice.current.userInterfaceIdiom == .pad,
            isDuoInner: isDuoInner,
            isWideEditor: true
        )
    }

    /// The left sidebar is up: Presets, History, or a Look being browsed.
    private var showsFrameSidebar: Bool {
        isFramePresetsShown || chrome.showsHistoryPanel || railMode == .presets
    }

    private func toggleFrameSidebar(_ controller: PhotoEditorController) {
        withAnimation(EditorTheme.animation) {
            if showsFrameSidebar {
                isFramePresetsShown = false
                chrome.showsHistoryPanel = false
                if railMode == .presets { selectGroup(.light, in: controller) }
            } else {
                isFramePresetsShown = true
            }
        }
    }

    /// Boards `IP1_Edit` / `IPP1_Edit`: the toolbar across the top, the
    /// photo and its filmstrip, the 360 inspector on the right running up
    /// behind the toolbar, and the 320 Presets/History sidebar on the left
    /// when it is asked for. Replaces FS-03.17a's rail, resizable column and
    /// floating band (AC-73).
    private func frameBody(
        _ controller: PhotoEditorController,
        rowTop: CGFloat,
        safeArea: EdgeInsets,
        canvasWidth: CGFloat,
        canvasHeight: CGFloat
    ) -> some View {
        let toolsOnRow = EditorFrameLayout.toolsFitOnToolbarRow(width: canvasWidth)
        let toolbarHeight = rowTop + EditorFrameLayout.control + AppTheme.Spacing.sm
            + (toolsOnRow ? 0 : EditorFrameLayout.control + AppTheme.Spacing.sm)
        let showsInspector = !isSidebarHidden
        // The second row (portrait) sits over the photo only: the inspector
        // runs up beside it to the first row (`IPP1_Edit`), unless the row
        // spans the window (a narrow one, the name on it too).
        let secondRowOverPhoto = !toolsOnRow
            && EditorFrameLayout.titleFitsOnToolbarRow(width: canvasWidth)
            && EditorFrameLayout.toolsFitOverPhoto(width: canvasWidth, showsInspector: showsInspector)
        let inspectorTop = secondRowOverPhoto ? rowTop + EditorFrameLayout.control + AppTheme.Spacing.sm : toolbarHeight
        let showsSidebar = showsFrameSidebar
        let isShortColumn = canvasHeight < EditorLayoutMetrics.sidebarShortColumnHeight
        let sidebarOverlays = EditorFrameLayout.sidebarOverlaysPhoto(
            windowWidth: canvasWidth, showsInspector: showsInspector
        )
        let sideWidth = (showsInspector ? EditorFrameLayout.inspectorWidth : 0)
            + (showsSidebar && !sidebarOverlays ? EditorFrameLayout.sidebarWidth : 0)
        return HStack(spacing: 0) {
            if showsSidebar, !sidebarOverlays {
                frameSidebar(controller, top: toolbarHeight, safeArea: safeArea)
                    .transition(.move(edge: .leading))
            }
            VStack(spacing: 0) {
                Color.clear.frame(height: toolbarHeight)
                if let reference = session?.referencePhoto, !controller.isEditingDrawing {
                    referenceSplit(
                        controller,
                        reference: reference,
                        canvas: CGSize(width: canvasWidth - sideWidth, height: canvasHeight - toolbarHeight)
                    )
                    .transition(.opacity)
                } else {
                    imageStage(controller)
                }
                filmstrip(controller, canvasHeight: canvasHeight)
            }
            // A narrow window (Split View, Stage Manager) cannot hold the
            // photo between two columns: the sidebar floats over it there.
            .overlay(alignment: .leading) {
                if showsSidebar, sidebarOverlays {
                    // One ZStack: the overlay's own alignment places the pair
                    // as a whole, so without it the sidebar sat centred over
                    // the photo (measured portrait, row 23b).
                    ZStack(alignment: .leading) {
                    // A tap on the dimmed photo puts the floating sidebar
                    // away, as a popover's outside tap does.
                    theme.scrim
                        .padding(.top, toolbarHeight)
                        .contentShape(Rectangle())
                        .onTapGesture { toggleFrameSidebar(controller) }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    frameSidebar(controller, top: toolbarHeight, safeArea: safeArea)
                        .shadow(color: .black.opacity(0.5), radius: 12)
                        .accessibilityAction(.escape) { toggleFrameSidebar(controller) }
                        // The dimmed photo and inspector behind it are out
                        // of reach for VoiceOver too; escape closes it.
                        .accessibilityAddTraits(.isModal)
                        .transition(.move(edge: .leading))
                    }
                }
            }
            if showsInspector {
                sidebarColumn(
                    controller,
                    safeArea: safeArea,
                    canvasWidth: canvasWidth,
                    canvasHeight: canvasHeight - inspectorTop,
                    isShortColumn: isShortColumn,
                    frameTop: inspectorTop
                )
                .transition(.move(edge: .trailing))
            }
        }
        .overlay(alignment: .top) {
            frameToolbar(controller, toolsOnRow: toolsOnRow, rowTop: rowTop, width: canvasWidth)
        }
        .animation(EditorTheme.animation, value: showsInspector)
        .animation(EditorTheme.animation, value: showsSidebar)
        .task(id: session?.current?.id ?? origin.id) {
            frameFileName = nil
            let current = session?.current ?? origin
            let nameTask = Task { await Self.fileName(of: current) }
            await loadFrameMetadata()
            let name = await nameTask.value
            guard !Task.isCancelled else { return }
            frameFileName = name
        }
    }

    /// Show Sidebar · Back · name over source line · tools · [Undo · Redo]
    /// [History · Reset All · Revert · Recall] · Fit · Hide Inspector ·
    /// Compare · Save (FS-21.02 §4; no `⋯`, user 2026-11-23). Portrait: the
    /// tools take a second row under it (`IPP1_Edit`).
    private func frameToolbar(
        _ controller: PhotoEditorController,
        toolsOnRow: Bool,
        rowTop: CGFloat,
        width: CGFloat
    ) -> some View {
        let titleOnRow = toolsOnRow || EditorFrameLayout.titleFitsOnToolbarRow(width: width)
        let toolsOverPhoto = EditorFrameLayout.toolsFitOverPhoto(width: width, showsInspector: !isSidebarHidden)
        let sidebarTitle = showsFrameSidebar
            ? String(localized: "Hide Sidebar", comment: "iPad editor toolbar: hide the Presets and History sidebar")
            : String(localized: "Show Sidebar", comment: "iPad editor toolbar: show the Presets and History sidebar")
        let inspectorTitle = isSidebarHidden
            ? String(localized: "Show Inspector", comment: "iPad editor toolbar: show the adjustments column")
            : String(localized: "Hide Inspector", comment: "iPad editor toolbar: hide the adjustments column")
        return VStack(spacing: AppTheme.Spacing.sm) {
            HStack(spacing: 0) {
                frameCapsule {
                    frameIcon("sidebar.leading", label: sidebarTitle, isActive: showsFrameSidebar, announcesState: false) {
                        toggleFrameSidebar(controller)
                    }
                    frameSeparator
                    frameIcon("chevron.backward", label: String(localized: "Back", comment: "iPad editor toolbar: leave the editor")) {
                        if hasUnsavedWork { isDiscardConfirmationPresented = true } else { dismiss() }
                    }
                }
                if toolsOnRow {
                    // A fixed column, so the tools stand where the board
                    // puts them (x 408 at 1376) whatever the name's length.
                    frameTitle(controller)
                        .padding(.leading, EditorFrameLayout.groupGap)
                        .frame(width: EditorFrameLayout.titleColumnWidth(width: width), alignment: .leading)
                    frameToolPicker(controller)
                        .padding(.leading, EditorFrameLayout.groupGap)
                } else if titleOnRow {
                    frameTitle(controller)
                        .padding(.leading, EditorFrameLayout.groupGap)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(-1)
                }
                Spacer(minLength: EditorFrameLayout.groupGap)
                HStack(spacing: EditorFrameLayout.groupGap) {
                    frameCapsule {
                        frameIcon("arrow.uturn.backward", label: String(localized: "Undo", comment: "iPad editor toolbar"), isEnabled: controller.canUndo) {
                            endLookAmountEditing(controller, commits: true)
                            controller.undo()
                        }
                        frameIcon("arrow.uturn.forward", label: String(localized: "Redo", comment: "iPad editor toolbar"), isEnabled: controller.canRedo) {
                            controller.redo()
                        }
                        frameSeparator
                        // History · Reset All · Revert · Recall (FS-03.17 §3):
                        // Revert and Recall dim when there is nothing to do
                        // and never disappear, so the toolbar does not jump.
                        frameIcon("clock.arrow.circlepath", label: String(localized: "History", comment: "iPad editor toolbar: open the History sidebar"), isActive: chrome.showsHistoryPanel) {
                            if chrome.showsHistoryPanel {
                                withAnimation(EditorTheme.animation) { chrome.showsHistoryPanel = false }
                            } else {
                                showHistory()
                            }
                        }
                        frameIcon("arrow.counterclockwise", label: String(localized: "Reset All", comment: "iPad editor toolbar"), isEnabled: !controller.recipe.isIdentity) {
                            controller.reset()
                        }
                        frameIcon("arrow.uturn.backward.circle", label: String(localized: "Revert to Original", comment: "iPad editor toolbar"), isEnabled: controller.canRevertToOriginal) {
                            isRevertConfirmationPresented = true
                        }
                        frameIcon("arrow.trianglehead.clockwise", label: String(localized: "Recall Last ShotDex Edit", comment: "iPad editor toolbar"), isEnabled: controller.recalledRecipe != nil && controller.canRecall) {
                            controller.recallLastEdit()
                        }
                        frameSeparator
                        frameIcon(
                            isFillingCanvas
                                ? "arrow.down.forward.and.arrow.up.backward"
                                : "arrow.up.backward.and.arrow.down.forward",
                            label: isFillingCanvas
                                ? String(localized: "Fit Photo", comment: "iPad editor toolbar: show the whole photo")
                                : String(localized: "Fill Screen", comment: "iPad editor toolbar: fill the canvas with the photo"),
                            isActive: isFillingCanvas,
                            announcesState: false
                        ) {
                            chrome.requestFillZoomToggle()
                        }
                        frameIcon("sidebar.trailing", label: inspectorTitle, isActive: !isSidebarHidden, announcesState: false) {
                            withAnimation(EditorTheme.animation) { setSidebarHidden(!isSidebarHidden) }
                        }
                        .keyboardShortcut("i", modifiers: [.option, .command])
                        frameSeparator
                        // Compare is the last command before Save (FS-03.18 §6).
                        frameIcon("rectangle.split.2x1", label: String(localized: "Compare Before and After", comment: "iPad editor toolbar: split the photo, original left"), isActive: chrome.showsSplitCompare) {
                            toggleSplitCompare()
                        }
                    }
                    frameSaveButton(controller)
                }
            }
            .frame(height: EditorFrameLayout.control)
            if !toolsOnRow {
                if titleOnRow {
                    // Centred over the photo, not the whole window (`IPP1_Edit`).
                    frameToolPicker(controller)
                        .frame(maxWidth: .infinity)
                        .padding(.trailing, isSidebarHidden || !toolsOverPhoto ? 0 : EditorFrameLayout.inspectorWidth - EditorFrameLayout.edgeInset)
                } else {
                    // A narrow window: the name leads the second row, the
                    // tools end it.
                    HStack(spacing: EditorFrameLayout.groupGap) {
                        frameTitle(controller)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            .layoutPriority(-1)
                        frameToolPicker(controller)
                    }
                }
            }
        }
        .padding(.horizontal, EditorFrameLayout.edgeInset)
        .padding(.top, rowTop)
        .padding(.bottom, AppTheme.Spacing.sm)
        // One 44pt row: its text stops growing at xxLarge rather than clip
        // (tier D keeps fixed chrome; VoiceOver reads every name in full).
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Editor toolbar", comment: "VoiceOver: the iPad editor's toolbar"))
    }

    /// A glass capsule of 44×40 toolbar buttons (board `IP1_Edit`).
    private func frameCapsule<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 0) { content() }
            .padding(.horizontal, EditorFrameLayout.capsuleInset)
            .frame(height: EditorFrameLayout.control)
            .background { Color.clear.editorGlass(Capsule()) }
    }

    private var frameSeparator: some View {
        Hairline(.toolRule, axis: .vertical)
            .frame(height: EditorFrameLayout.separatorHeight)
            .padding(.horizontal, (EditorFrameLayout.separatorWidth - 1) / 2)
            .accessibilityHidden(true)
    }

    /// One toolbar glyph: 44 wide, 40 drawn, a 44 touch row; filled when on,
    /// dimmed (not removed) when there is nothing to do. The name is the
    /// VoiceOver label and the pointer's tooltip.
    private func frameIcon(
        _ systemName: String,
        label: String,
        isEnabled: Bool = true,
        isActive: Bool = false,
        /// Off for a button whose label already flips (Show / Hide): the
        /// state is said once, not as "Hide Inspector, selected".
        announcesState: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(EditorTheme.font(.headline, weight: .medium))
                .foregroundStyle(isEnabled ? Color.white : theme.tools.glyphDisabled)
                .frame(width: EditorFrameLayout.control, height: EditorFrameLayout.toolSegmentHeight)
                .background {
                    if isActive { Capsule().fill(theme.tools.chipSelected) }
                }
                .frame(height: EditorFrameLayout.control)
                .contentShape(Rectangle())
                .contentShape(.hoverEffect, Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive && announcesState ? .isSelected : [])
        .help(label)
    }

    /// Save: the accent pill at the toolbar's height (board 78×44). A file
    /// copy saves itself and shows its status instead (FS-19.02 §8).
    @ViewBuilder
    private func frameSaveButton(_ controller: PhotoEditorController) -> some View {
        if isFileCopy {
            saveButton(controller, side: EditorFrameLayout.control)
        } else {
            Button {
                controller.commitCropSession()
                presentSave(controller)
            } label: {
                Text(saveTitle)
                    .font(EditorTheme.font(.headline, weight: .semibold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .padding(.horizontal, AppTheme.Spacing.xl)
                    .frame(height: EditorFrameLayout.control)
                    .background(theme.accent, in: Capsule())
                    .contentShape(Capsule())
                    .unlockDot(savingNeedsUnlock)
            }
            .buttonStyle(.plain)
            .disabled(controller.isLoading || controller.isSaving)
            .hoverEffect(.lift)
            .accessibilityLabel(saveTitle)
        }
    }

    /// The file name over "Photos Library · Fujifilm X-T5 · 3 of 48".
    private func frameTitle(_ controller: PhotoEditorController) -> some View {
        let current = session?.current ?? origin
        let index = session.flatMap { session in session.photos.firstIndex { $0.id == current.id } }
        let subtitle = EditorFrameLayout.subtitle(
            source: Self.sourceName(of: current),
            camera: (frameMetadata ?? (current.id == origin.id ? metadata : nil)).flatMap { $0.normalizedCameraModel ?? $0.cameraModel },
            index: index,
            count: session?.photos.count ?? 1
        )
        let text = VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: AppTheme.Spacing.xs) {
                Text(frameFileName ?? "")
                    .font(.headline)
                    .foregroundStyle(.white)
                if controller.sourceOptions.count > 1 {
                    MenuChevron(.tool, compact: true)
                }
            }
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(theme.tools.secondaryText)
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        // The name ▾ is the Edit Version menu of a RAW + JPEG pair
        // (FS-21.02 §4) — the Source rows the old ⋯ carried.
        return Group {
            if controller.sourceOptions.count > 1 {
                Menu {
                    ForEach(controller.sourceOptions) { option in
                        sourceMenuItem(option, controller: controller)
                    }
                } label: {
                    text.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityLabel(String(localized: "Edit Version", comment: "iPad editor toolbar: the file name, a menu of RAW / JPEG versions to edit"))
                .accessibilityValue([frameFileName, subtitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
            } else {
                text
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHidden(frameFileName == nil && subtitle.isEmpty)
            }
        }
    }

    /// Adjust · Crop · Mask · Heal · Markup — one capsule, the open tool
    /// filled (board: 386 wide, segments 76×40).
    private func frameToolPicker(_ controller: PhotoEditorController) -> some View {
        let selected: EditorRailMode = railMode == .presets ? .edit : railMode
        return HStack(spacing: 0) {
            ForEach(EditorFrameLayout.tools) { mode in
                let isSelected = mode == selected
                Button {
                    withAnimation(EditorTheme.animation) {
                        // A tool's Apply / Cancel live in the inspector: bring
                        // it back, the way the old rail did.
                        if isSidebarHidden { setSidebarHidden(false) }
                        guard mode != selected else { return }
                        selectGroup(mode.group, in: controller, discardingCrop: false)
                    }
                } label: {
                    Text(Self.frameToolTitle(mode))
                        .font(EditorTheme.font(.subhead, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : theme.tools.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: EditorFrameLayout.toolSegmentWidth, height: EditorFrameLayout.toolSegmentHeight)
                        .background {
                            if isSelected { Capsule().fill(theme.tools.chipSelected) }
                        }
                        // Drawn 40, touched 44 (DESIGN.md §6, tier D).
                        .frame(height: EditorFrameLayout.control)
                        .contentShape(Rectangle())
                        .contentShape(.hoverEffect, Capsule())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, EditorFrameLayout.toolPickerInset)
        .frame(height: EditorFrameLayout.control)
        .background { Color.clear.editorGlass(Capsule()) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Tool", comment: "VoiceOver: the iPad editor's Adjust / Crop / Mask / Heal / Markup picker"))
    }

    private static func frameToolTitle(_ mode: EditorRailMode) -> String {
        switch mode {
        case .edit: EditorTool.edit.title
        case .crop: EditorTool.transform.title
        case .mask: EditorTool.mask.title
        case .heal: EditorTool.heal.title
        case .markup: EditorTool.markup.title
        case .presets: EditorTool.presets.title
        }
    }

    /// Presets (My Looks · Presets · LUTs) or History, 320 wide, under the
    /// toolbar (FS-21.02 §4).
    private func frameSidebar(
        _ controller: PhotoEditorController,
        top: CGFloat,
        safeArea: EdgeInsets
    ) -> some View {
        let showsHistory = chrome.showsHistoryPanel
        return VStack(spacing: 0) {
            Color.clear.frame(height: top)
            Picker(String(localized: "Sidebar", comment: "iPad editor: the left sidebar's Presets / History switch"), selection: Binding(
                get: { showsHistory },
                set: { history in
                    withAnimation(EditorTheme.animation) {
                        chrome.showsHistoryPanel = history
                        isFramePresetsShown = !history
                    }
                }
            )) {
                Text(EditorTool.presets.title).tag(false)
                Text("History").tag(true)
            }
            .pickerStyle(.segmented)
            .colorScheme(.dark)
            .padding(.horizontal, AppTheme.Spacing.md)
            .padding(.bottom, AppTheme.Spacing.sm)
            ScrollView(.vertical) {
                if showsHistory {
                    EditorHistoryPanel(controller: controller)
                } else {
                    sidebarSectionBody(.presets, controller: controller)
                }
                Color.clear.frame(height: safeArea.bottom + AppTheme.Spacing.xxl)
            }
            .environment(\.editorPanelScrolls, false)
        }
        .environment(\.editorSliderStacked, true)
        .environment(\.editorUsesPanelStyle, true)
        .environment(\.editorPanelShowsTitle, false)
        .frame(width: EditorFrameLayout.sidebarWidth)
        .background(theme.tools.panelSolid)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Sidebar", comment: "VoiceOver: the iPad editor's Presets and History column"))
    }

    /// Show Shadow Clipping / Show Highlight Clipping on the inspector's
    /// histogram, top corners (board `IP1_Edit`): the same toggles the
    /// phone's floating card carries.
    private func frameClippingButtons(_ controller: PhotoEditorController) -> some View {
        HStack {
            clippingToggle(
                isOn: controller.showsShadowClipping,
                tint: DataColors.shadowClipping,
                corner: "arrowtriangle.down.fill",
                label: String(localized: "Show Shadow Clipping", comment: "iPad editor inspector: mark pure-black pixels on the photo")
            ) { controller.showsShadowClipping.toggle() }
            Spacer()
            clippingToggle(
                isOn: controller.showsHighlightClipping,
                tint: DataColors.clipping,
                corner: "arrowtriangle.up.fill",
                label: String(localized: "Show Highlight Clipping", comment: "iPad editor inspector: mark pure-white pixels on the photo")
            ) { controller.showsHighlightClipping.toggle() }
        }
        .padding(.horizontal, -AppTheme.Spacing.xs)
        .padding(.top, -AppTheme.Spacing.xs)
    }

    /// ISO 400 · 56 mm · f/1.4 · 1/250 s, spread across the histogram
    /// card's foot (board `IP1_Edit`). Empty, it keeps its height.
    private func frameExifStrip(_ cells: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                if index > 0 { Spacer(minLength: AppTheme.Spacing.xs) }
                Text(verbatim: cell)
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(theme.tools.secondaryText)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        // Fixed chrome in tier D: the line stops growing at xxLarge rather
        // than spill out of the card (VoiceOver reads it in full).
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(maxWidth: .infinity, minHeight: EditorFrameLayout.exifStripHeight, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Exposure", comment: "VoiceOver: the iPad editor's ISO, focal length, aperture and shutter line"))
        .accessibilityValue(cells.joined(separator: ", "))
        .accessibilityHidden(cells.isEmpty)
    }

    /// The look's name: a film look's, an imported LUT's, or Original.
    private func lookName(_ controller: PhotoEditorController) -> String {
        if let id = controller.recipe.lutID,
           let lut = dependencies.importedLUTs.luts.first(where: { $0.id == id }) {
            return lut.displayName
        }
        return controller.recipe.filter.displayName
    }

    private func hasLook(_ controller: PhotoEditorController) -> Bool {
        controller.recipe.filter != .original || controller.recipe.lutID != nil
    }

    /// Look · [the look ▾] · Amount [100] — board `IP1_Edit`. The look's
    /// name opens the Presets sidebar (the old Browse); Amount is how much
    /// of it is mixed in, typed 0–100 (Return, Tab or a tap elsewhere keeps
    /// it, Esc puts the old value back), off while the photo has no look.
    private func frameLookRow(_ controller: PhotoEditorController) -> some View {
        let hasLook = hasLook(controller)
        let amount = Int((controller.recipe.filterIntensity * 100).rounded())
        let name = lookName(controller)
        return HStack(spacing: AppTheme.Spacing.sm) {
            Text("Look")
                .font(.body)
                .foregroundStyle(theme.tools.secondaryText)
                .fixedSize()
                .accessibilityHidden(true)
            Button {
                withAnimation(EditorTheme.animation) {
                    chrome.showsHistoryPanel = false
                    // The Duo has no left sidebar: its rail's Presets stop
                    // is where the looks live.
                    if usesFrameEditor {
                        isFramePresetsShown = true
                    } else {
                        selectGroup(EditorRailMode.presets.group, in: controller)
                    }
                }
            } label: {
                HStack(spacing: AppTheme.Spacing.sm) {
                    Text(verbatim: name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    MenuChevron(.tool)
                }
                .font(.subheadline)
                .foregroundStyle(.white)
                .padding(.leading, AppTheme.Spacing.md)
                .padding(.trailing, AppTheme.Spacing.sm)
                .frame(height: EditorFrameLayout.inspectorControlHeight)
                .background(theme.tools.chipIdle, in: RoundedRectangle.app(AppTheme.Radius.md))
                .frame(height: EditorFrameLayout.control)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel(String(localized: "Look", comment: "VoiceOver: the iPad editor's look picker; opens the Presets sidebar"))
            .accessibilityValue(name)
            .accessibilityHint(String(localized: "Opens Presets in the sidebar.", comment: "VoiceOver hint: the iPad editor's look picker"))
            Text("Amount", comment: "iPad editor inspector: how much of the look is mixed in")
                .font(.subheadline)
                .foregroundStyle(theme.tools.secondaryText)
                .fixedSize()
                .accessibilityHidden(true)
            TextField(
                String(localized: "Amount", comment: "iPad editor inspector: how much of the look is mixed in"),
                text: Binding(
                    get: { lookAmountDraft ?? String(amount) },
                    // A field resigning can write its text back late: only
                    // while it has focus is that a draft.
                    set: { if isLookAmountFocused { lookAmountDraft = $0 } }
                )
            )
                .focused($isLookAmountFocused)
                // A Return key on the iPad's own keyboard (the number pad has none).
                .keyboardType(.numbersAndPunctuation)
                .submitLabel(.done)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(hasLook ? Color.white : theme.tools.dimText)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .frame(width: EditorFrameLayout.lookAmountWidth, height: EditorFrameLayout.inspectorControlHeight)
                .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.md))
                .overlay {
                    RoundedRectangle.app(AppTheme.Radius.md).strokeBorder(theme.tools.hairline, lineWidth: 1)
                }
                .minimumHitTarget(drawnHeight: EditorFrameLayout.inspectorControlHeight)
                .hoverEffect(.highlight)
                .disabled(!hasLook)
                .onSubmit { endLookAmountEditing(controller, commits: true) }
                .onChange(of: isLookAmountFocused) { _, focused in
                    // Focus went elsewhere (a tap, Tab): keep what was typed.
                    if !focused { commitLookAmount(controller) }
                }
                .accessibilityLabel(String(localized: "Look Amount", comment: "VoiceOver: the iPad editor's look strength field, 0 to 100"))
                .accessibilityHint(hasLook ? "" : String(localized: "Turns on after you pick a look.", comment: "VoiceOver hint: the iPad editor's Look Amount field while the photo has no look"))
        }
        // One fixed row of the inspector: its words stop growing at
        // xxLarge (tier D), VoiceOver reads them in full.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(height: EditorLayoutMetrics.sidebarLookRowHeight)
    }

    /// Leaves the Amount field, keeping the typed value or not. With no
    /// controller (the photo changed under it) nothing is written.
    private func endLookAmountEditing(_ controller: PhotoEditorController?, commits: Bool) {
        guard isLookAmountFocused else { return }
        if commits, let controller { commitLookAmount(controller) }
        lookAmountDraft = nil
        isLookAmountFocused = false
    }

    /// The typed Amount, clamped to 0–100; anything else (or a photo that
    /// has lost its look meanwhile) leaves the value as it was.
    private func commitLookAmount(_ controller: PhotoEditorController) {
        defer { lookAmountDraft = nil }
        guard hasLook(controller), let draft = lookAmountDraft,
              let value = EditorFrameLayout.lookAmount(typed: draft) else { return }
        let intensity = Double(value) / 100
        if abs(intensity - controller.recipe.filterIntensity) > 0.0001 {
            controller.setFilterIntensity(intensity)
        }
    }

    private func clippingToggle(
        isOn: Bool,
        tint: Color,
        corner: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: corner)
                .font(EditorTheme.font(.caption, weight: .bold))
                .foregroundStyle(isOn ? tint : theme.tools.secondaryText)
                .frame(width: EditorFrameLayout.clippingButton, height: EditorFrameLayout.clippingButton)
                .background {
                    if isOn { RoundedRectangle.app(AppTheme.Radius.sm).fill(theme.tools.chipSelected) }
                }
                .frame(width: EditorFrameLayout.control, height: EditorFrameLayout.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Where the photo lives, for the toolbar's second line.
    private static func sourceName(of origin: PhotoEditOrigin) -> String? {
        switch origin {
        case .asset: String(localized: "Photos Library", comment: "iPad editor toolbar subtitle: the photo is in the Photos library")
        case .serverFile(let photo): photo.primaryURL.deletingLastPathComponent().lastPathComponent
        case .fileCopy(let file): file.url.deletingLastPathComponent().lastPathComponent
        }
    }

    /// The original file's name; PhotoKit's resource lookup off the main actor.
    private static func fileName(of origin: PhotoEditOrigin) async -> String? {
        switch origin {
        case .asset(let asset):
            let id = asset.localIdentifier
            return await Task.detached(priority: .utility) {
                guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
                return PHAssetResource.assetResources(for: asset).first?.originalFilename
            }.value
        case .serverFile(let photo): return photo.primaryURL.lastPathComponent
        case .fileCopy(let file): return file.url.lastPathComponent
        }
    }

    /// Save Edit as the iPad frame's 600pt card sheet (FS-21 AC-34).
    private var usesSaveCards: Bool {
        PhotoEditorSaveSheet.usesCards(
            isPad: UIDevice.current.userInterfaceIdiom == .pad,
            isRegular: horizontalSizeClass == .regular && chrome.isWideLayout,
            isDuoInner: isDuoInner,
            isAccessibilitySize: typeSize.isAccessibilitySize
        )
    }

    /// "DSCF4127.RAF · Photos Library · 9 adjustments" for the iPad Save Edit sheet.
    private var saveSheetSubtitle: String {
        EditorFrameLayout.saveSubtitle(
            fileName: frameFileName,
            source: Self.sourceName(of: session?.current ?? origin),
            adjustmentCount: controller.map { EditorAdjustmentSummary.adjustmentCount(of: $0.recipe) } ?? 0
        )
    }

    /// The canvas cut in two, the way round that leaves both frames biggest.
    @ViewBuilder
    private func referenceSplit(
        _ controller: PhotoEditorController,
        reference: PhotoEditOrigin,
        canvas: CGSize
    ) -> some View {
        let axis = EditorLayoutMetrics.referenceSplit(
            canvas: canvas,
            aspectRatio: controller.previewAspectRatio
        )
        let pane = EditorReferencePane(
            photo: reference,
            photoLibrary: dependencies.photoLibrary,
            zoomScale: chrome.zoomScale,
            zoomOffset: chrome.zoomOffset,
            isLocked: session?.isReferenceLocked ?? true,
            toggleLock: { session?.isReferenceLocked.toggle() }
        ) {
            withAnimation(EditorTheme.animation) {
                session?.referenceIndex = nil
            }
        }
        if axis == .horizontal {
            HStack(spacing: 0) {
                pane
                imageStage(controller)
            }
        } else {
            VStack(spacing: 0) {
                pane
                imageStage(controller)
            }
        }
    }

    /// The phone filmstrip is out while a tool — Curve included — is open
    /// (FS-03.13d §2); the panel then takes its 56 back.
    private var showsPhoneFilmstripSlot: Bool {
        !EditorTool.tool(for: chrome.selectedGroup).isSession && chrome.selectedGroup != .curve
    }

    /// The run of photos under the canvas. Nothing at all for a single photo, and
    /// nothing while a tool has taken the screen over (drawing, full bleed) —
    /// switching photos mid-stroke is not something anyone means to do.
    @ViewBuilder
    private func filmstrip(
        _ controller: PhotoEditorController,
        canvasHeight: CGFloat
    ) -> some View {
        if let session, session.isMultiPhoto, !chrome.isFullBleed, !controller.isEditingDrawing, !chrome.isWideLayout {
            // The phone (FS-03.13d §2): 56pt, and gone while a tool is open —
            // a mask, a spot, a layer belong to one photo.
            if showsPhoneFilmstripSlot {
                EditorPhoneFilmstrip(
                    session: session,
                    photoLibrary: dependencies.photoLibrary,
                    currentHasEdits: !controller.recipe.isIdentity,
                    sync: EditorFilmstripSync(
                        canSync: !controller.recipe.isIdentity,
                        hasPrevious: session.previousRecipe != nil,
                        syncLook: { syncEditsToAll(.look) },
                        syncEverything: { syncEditsToAll(.everything) },
                        applyPrevious: { applyPreviousEdit(controller) },
                        isAutoSyncing: Binding(
                            get: { session.isAutoSyncing },
                            set: { session.isAutoSyncing = $0 }
                        )
                    )
                ) { index in
                    selectPhoto(at: index)
                }
                .transition(.opacity)
            }
        } else if let session, session.isMultiPhoto, !chrome.isFullBleed, !controller.isEditingDrawing {
            EditorFilmstrip(
                session: session,
                photoLibrary: dependencies.photoLibrary,
                currentHasEdits: !controller.recipe.isIdentity,
                toggleReference: chrome.isWideLayout
                    ? { index in
                        withAnimation(EditorTheme.animation) {
                            session.toggleReference(at: index)
                        }
                    }
                    : nil,
                // Height, not layout. Tying this to `isWideLayout` gave the
                // Duo's 644pt cover the phone's 124pt strip — a constant sized
                // for an iPhone 17's 874 — which left the stage 226pt, 35% of
                // the screen. The compact pair returns 52 of those.
                isCompact: canvasHeight < EditorLayoutMetrics.sidebarShortColumnHeight
            ) { index in
                selectPhoto(at: index)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// The photo itself, with the floating histogram card over it. Shared by both
    /// layouts — only the chrome around it differs.
    private func imageStage(_ controller: PhotoEditorController) -> some View {
        stageContent(controller)
            // A secondary click on the photo reaches the same commands as the ⋯
            // button. Pointer users expect the canvas itself to answer; without
            // it a trackpad right-click on an iPad does nothing anywhere in the
            // editor.
            //
            // Regular width only. On a touch phone `UIContextMenuInteraction`
            // claims the same press at ~0.5s that `holdBeforeGesture` claimed at
            // 0.3s, so the sequenced drag's `onEnded` never runs and
            // `showsOriginal` latches on for the rest of the session — measured:
            // one 1.2s press leaves the before/after disc accent-filled two
            // screens later, and every slider after that moves nothing visible.
            // The ⋯ menu carries all five commands anyway.
            .contextMenu { stageContextMenu(controller) }
            // Undo, within reach of the hand that is on the sliders. Compact
            // width only: the wide layout's undo disc is already over the
            // tools, and a two-finger tap there would fight the trackpad.
            .background {
                if horizontalSizeClass == .compact {
                    EditorTwoFingerTapCatcher {
                        guard controller.canUndo,
                              Date().timeIntervalSince(chrome.lastPhotoTurn)
                                > EditorChromeModel.twoFingerUndoQuietAfterTurn
                        else { return }
                        controller.undo()
                    }
                }
            }
    }

    /// The stage's secondary-click menu — the same commands as ⋯, where a
    /// pointer user expects to find them.
    ///
    /// **Regular width only, and that is the fix for a measured bug.** On a
    /// touch phone `UIContextMenuInteraction` claims the same press at ~0.5s
    /// that `holdBeforeGesture` claimed at 0.3s, so the sequenced drag's
    /// `onEnded` never runs and `controller.showsOriginal` latches on for the
    /// rest of the session: one 1.2s press leaves the before/after disc
    /// accent-filled two screens later and every slider after it moves nothing
    /// visible. Emitting no items leaves the long press to the compare gesture,
    /// which is what the phone wants anyway — the phone has no Copy/Paste,
    /// Reset All or History since row 18d — and `holdBeforeGesture` is the only thing on a phone that
    /// wants a long press on the photo.
    @ViewBuilder
    private func stageContextMenu(_ controller: PhotoEditorController) -> some View {
        if horizontalSizeClass == .regular {
            Button {
                dependencies.editClipboard.copy(from: controller.recipe)
            } label: {
                Label("Copy Edits", systemImage: "doc.on.doc")
            }
            .disabled(controller.recipe.isIdentity)
            Button {
                controller.pasteEdits(from: dependencies.editClipboard)
            } label: {
                Label("Paste Edits", systemImage: "doc.on.clipboard")
            }
            .disabled(!dependencies.editClipboard.hasContent)
            Divider()
            Button {
                controller.reset()
            } label: {
                Label("Reset All", systemImage: "arrow.counterclockwise")
            }
            .disabled(controller.recipe.isIdentity)
            Button {
                showHistory()
            } label: {
                Label("History", systemImage: "clock.arrow.circlepath")
            }
        }
    }

    private func stageContent(_ controller: PhotoEditorController) -> some View {
        // The only thing allowed over the image is the histogram card, and only
        // when the user taps the band mini open — every other control lives in
        // the tools. It parks back to the mini on tap / close. (The curve graph
        // is the one exception, and it is drawn by the stage itself; the card
        // stays parked while it is up.)
        EditorImageStage(
            controller: controller,
            chrome: chrome,
            drawSession: drawSession,
            onClose: { dismiss() }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            GeometryReader { proxy in
                if !chrome.isHistogramCollapsed, chrome.selectedGroup != .curve {
                    EditorHistogramCard(
                        histogram: controller.histogram,
                        chrome: chrome,
                        bounds: CGRect(origin: .zero, size: proxy.size),
                        namespace: histogramNamespace,
                        showsShadowClipping: controller.showsShadowClipping,
                        showsHighlightClipping: controller.showsHighlightClipping,
                        toggleShadowClipping: { controller.showsShadowClipping.toggle() },
                        toggleHighlightClipping: { controller.showsHighlightClipping.toggle() }
                    )
                    .transition(.identity)
                }
            }
        }
    }

    // MARK: Wide-screen sidebar

    /// Where the undo toast parks: clear of whatever chrome owns the bottom.
    private var undoToastBottomInset: CGFloat {
        if chrome.isFullBleed { return 40 }
        if chrome.isWideLayout { return AppTheme.Spacing.xxl }
        return chrome.phonePanelHeight + AppTheme.Spacing.md
    }

    /// Whether the photo is currently filling the canvas rather than fitted into
    /// it. Read from the zoom the fill sets, with a margin for float error — a
    /// hand-pinched zoom reads as filled too, which is what the fit button should
    /// undo anyway.
    private var isFillingCanvas: Bool { chrome.zoomScale > 1.02 }

    /// Whether the *window* has a Dynamic Island / notch worth routing the band
    /// around, read from the safe area rather than from the idiom.
    ///
    /// A cutout is what pushes the top inset past a plain status bar's 24pt, so
    /// that is the test. The idiom is not: the iPhone Duo reports `.phone` on
    /// both displays and its cover has a 24pt inset and no cutout there, so the
    /// band reserved `editorHistogramPillLeading(bandWidth: 382)` − 20 − 112 =
    /// **125pt of `Color.clear`** — a third of a 382pt band — for a cutout that
    /// is not at that x, leaving the histogram pill about 37pt wide.
    @State private var windowTopInset: CGFloat = 0

    private var hasTopCutout: Bool { windowTopInset > 24 }

    /// Collapsed or not, persisted for the next window rather than pushed
    /// into the one already open.
    private func setSidebarHidden(_ hidden: Bool) {
        isSidebarHidden = hidden
        UserDefaults.standard.set(hidden, forKey: SettingsKeys.editorSidebarHidden)
    }

    private var sidebarEdge: EditorSidebarEdge {
        EditorSidebarEdge.resolved(sidebarEdgeRaw)
    }

    private func sidebarWidth(in canvasWidth: CGFloat) -> CGFloat {
        clampedSidebarWidth(sidebarDragWidth ?? CGFloat(storedSidebarWidth), in: canvasWidth)
    }

    /// Inside the scale, and never more than a cramped window can spare: a stored
    /// 420 in a 700pt Stage Manager window would leave the photo 270pt, narrower
    /// than the tools beside it.
    private func clampedSidebarWidth(_ width: CGFloat, in canvasWidth: CGFloat) -> CGFloat {
        let range = EditorLayoutMetrics.sidebarWidthRange
        let ceiling = max(range.lowerBound, min(range.upperBound, canvasWidth * 0.45))
        return min(max(width, range.lowerBound), ceiling)
    }

    private func resizeHandle(canvasWidth: CGFloat) -> some View {
        EditorSidebarResizeHandle(edge: sidebarEdge) { delta in
            let base = sidebarDragStartWidth ?? sidebarWidth(in: canvasWidth)
            sidebarDragStartWidth = base
            sidebarDragWidth = clampedSidebarWidth(base + delta, in: canvasWidth)
        } onEnd: {
            if let width = sidebarDragWidth {
                storedSidebarWidth = Double(width)
                UserDefaults.standard.set(storedSidebarWidth, forKey: SettingsKeys.editorSidebarWidth)
            }
            sidebarDragWidth = nil
            sidebarDragStartWidth = nil
        }
    }

    private func sidebarColumn(
        _ controller: PhotoEditorController,
        safeArea: EdgeInsets,
        canvasWidth: CGFloat,
        canvasHeight: CGFloat,
        isShortColumn: Bool,
        frameTop: CGFloat? = nil
    ) -> some View {
        // The iPad frame's inspector (FS-21.02 §4): fixed 360 under the
        // toolbar, no mode title (the toolbar's tools name it), History and
        // Presets in the left sidebar instead.
        let isInFrame = frameTop != nil
        let showsHistory = chrome.showsHistoryPanel && !isInFrame
        let mode: EditorRailMode = isInFrame && railMode == .presets ? .edit : railMode
        return VStack(spacing: 0) {
            if let frameTop { Color.clear.frame(height: frameTop) }
            // The histogram is the first thing in the panel and it never leaves,
            // the way every desktop raw editor has it: it is read continuously
            // while the sliders move, so parking it behind a tap (the phone's
            // band mini) would be one tap per glance. Lightroom floats it over
            // the photo instead; this stays put, because a graph that moves is
            // a graph that has to be found again.
            //
            // A short column keeps it too and pays by shrinking it to the graph
            // band alone: 56pt instead of 92. Handing it back to the command
            // band — which is what this used to do — cost a tap per glance on
            // the one device where the glance matters most.
            // The frame's card carries the photo's exposure under the graph
            // (board `IP1_Edit`: ISO · focal length · aperture · shutter).
            // The Duo's inner column carries the same strip (editor-look D5):
            // the photo it opened on has its row already.
            let exif: [String] = isInFrame || isDuoInner
                ? EditorFrameLayout.exifStrip(frameMetadata) : []
            VStack(spacing: 0) {
                EditorHistogramSparkline(histogram: controller.histogram)
                    .padding(isShortColumn ? AppTheme.Spacing.xs : AppTheme.Spacing.sm)
                    .frame(
                        height: EditorLayoutMetrics.sidebarHistogramHeight(
                            forColumnHeight: canvasHeight,
                            isDuoInner: isDuoInner
                        )
                    )
                    .accessibilityElement()
                    .accessibilityLabel("RGB histogram")
                    .accessibilityValue(histogramClippingSummary(controller))
                // The strip's height is kept while the next photo's row
                // loads, so the inspector does not jump on every step.
                if isInFrame || isDuoInner {
                    frameExifStrip(exif)
                }
            }
                .background(
                    theme.tools.control,
                    in: RoundedRectangle.app(AppTheme.Radius.lg)
                )
                // Inside the card's top corners (board `IP1_Edit`).
                .overlay(alignment: .top) {
                    if isInFrame { frameClippingButtons(controller) }
                }
                .padding(.horizontal, AppTheme.Spacing.md)
                .padding(.top, AppTheme.Spacing.md)
                .padding(.bottom, AppTheme.Spacing.sm)

            // The mode title, except on the Duo's inner display, where the
            // rail beside the panel already names it and the 40pt goes to the
            // cards. History keeps it there too: it carries Done.
            if isInFrame || (isDuoInner && mode == .edit && !chrome.showsHistoryPanel) {
                if mode == .edit { frameLookRow(controller) }
            } else if !isDuoInner || chrome.showsHistoryPanel {
                sidebarModeHeader(controller)
            }

            Color.clear.frame(height: 0)
                .task(id: isDuoInner && !isInFrame ? (session?.current ?? origin).id : nil) {
                    guard isDuoInner, !isInFrame else { return }
                    await loadFrameMetadata()
                }

            ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    if showsHistory {
                        EditorHistoryPanel(controller: controller)
                    } else if mode == .edit {
                        ForEach(Self.sidebarParameterGroups) { group in
                            EditorSidebarSection(
                                group: group,
                                isExpanded: chrome.expandedSidebarGroups.contains(group),
                                // Open is not active: no Adjust group holds the
                                // stage, so the chevron stays grey (accent is Save's).
                                isActive: false,
                                hasEdits: groupHasEdits(group, controller: controller),
                                toggle: { toggleSidebarSection(group, in: controller) },
                                reset: { resetSection(group, in: controller) },
                                // Only once there is a photo to read: a chip that
                                // does nothing when tapped is worse than none.
                                auto: group == .light && controller.canApplyAutoLight
                                    ? { applyAutoLight(controller) } : nil
                            ) {
                                sidebarSectionBody(group, controller: controller)
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                sidebarSectionHeights[group] = height
                            }
                            .id(group)
                        }
                    } else {
                        // A stage tool takes the panel over rather than sitting
                        // on top of the adjustment stack: the rail already says
                        // which mode the editor is in, and the eight headers
                        // underneath were a list of things this tool is not.
                        if controller.isEditingDrawing {
                            sidebarDrawControls(controller)
                        } else {
                            sidebarSectionBody(mode.group, controller: controller)
                                .padding(.top, AppTheme.Spacing.sm)
                        }

                        // Mask with nothing masked yet shows the five sections
                        // greyed under the empty state. It answers the question
                        // the empty panel raises — *adjust what, exactly?* —
                        // without a sentence, and it is why the `+` above is the
                        // only live control on the panel.
                        if mode == .mask, controller.recipe.masks.isEmpty {
                            ForEach(Self.sidebarParameterGroups) { group in
                                EditorSidebarSection(
                                    group: group,
                                    isExpanded: false,
                                    isActive: false,
                                    toggle: {}
                                ) {
                                    EmptyView()
                                }
                            }
                            .opacity(EditorTheme.rowDisabled)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                    }
                    Color.clear.frame(height: sidebarTailPadding)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                sidebarViewportHeight = height
            }
            // One switch for the whole stack: no panel inside the sidebar owns a
            // vertical scroll, so every section is exactly as tall as its content
            // and this scroll takes the overflow.
            .environment(\.editorPanelScrolls, false)
            // Same rule as the phone panel: a finger that owns a slider must not
            // also be scrolling the list under it.
            .scrollDisabled(chrome.activeSlider != nil)
            .onChange(of: chrome.sectionToScrollTo) { _, group in
                guard let group else { return }
                // Grow the tail first, then scroll on the next pass: without
                // it the list hits bottom and the last sections stop short of
                // the top (Detail measured 100pt low).
                sidebarScrollAnchor = group
                DispatchQueue.main.async {
                    withAnimation(EditorTheme.animation) {
                        proxy.scrollTo(group, anchor: .top)
                    }
                }
                chrome.sectionToScrollTo = nil
            }
            }

            // Only the three stage modes have a foot. Edit and Presets end with
            // the list, and Save lives in the command band with the rest of the
            // document commands.
            if Self.stageModes.contains(mode), !showsHistory {
                Hairline(.panelDivider)
                sidebarCommitBar(controller, safeArea: safeArea)
            } else {
                Color.clear.frame(height: safeArea.bottom)
            }
        }
        // Every slider in the panel puts its track on its own line. The switch
        // is here rather than at each call site so the mask, grade, curve and
        // markup panels get it without knowing they are in a sidebar.
        .environment(\.editorSliderStacked, true)
        .environment(\.editorUsesPanelStyle, true)
        // And no panel draws its own title: the mode header two rows up already
        // says "MASK", and the panel repeating it in a larger font 40pt below
        // was the same name twice.
        .environment(\.editorPanelShowsTitle, false)
        .frame(width: isInFrame ? EditorFrameLayout.inspectorWidth : sidebarWidth(in: canvasWidth))
        .background(theme.tools.panelSolid)
    }

    /// History goes to the panel on a window that has one and to a sheet on one
    /// that does not — the stage menu, the ⋯ menu and the rail all come here so
    /// there is one answer to that question.
    private func showHistory() {
        guard chrome.isWideLayout else {
            chrome.isHistorySheetPresented = true
            return
        }
        withAnimation(EditorTheme.animation) {
            chrome.showsHistoryPanel = true
            // In the frame History is the left sidebar's; the inspector
            // stays as the user left it.
            if usesFrameEditor { isFramePresetsShown = false; return }
            if isSidebarHidden { setSidebarHidden(false) }
        }
    }

    /// Which rail stop the panel is showing, derived from the selected group so
    /// there is one source of truth — a mask opened from the photo's own context
    /// menu moves the rail too.
    /// Room under the last section so the one a header tap asked for can
    /// reach the top of the list, whatever sits below it. Sections not laid
    /// out yet count as a collapsed header.
    private var sidebarTailPadding: CGFloat {
        let historyInColumn = chrome.showsHistoryPanel && !(usesFrameEditor && chrome.isWideLayout)
        let isEditing = railMode == .edit || (usesFrameEditor && railMode == .presets)
        guard isEditing, !historyInColumn, let anchor = sidebarScrollAnchor,
              let start = Self.sidebarParameterGroups.firstIndex(of: anchor) else {
            return AppTheme.Spacing.xxl
        }
        let below = Self.sidebarParameterGroups[start...].reduce(CGFloat(0)) {
            $0 + (sidebarSectionHeights[$1] ?? EditorLayoutMetrics.sidebarSectionHeaderHeight)
        }
        // Plus the usual tail: measured, the list still stopped 16pt short
        // without it (the scroll view's inset is not in either height), and
        // extra room below costs nothing — `scrollTo(.top)` lands exactly.
        return max(0, sidebarViewportHeight - below) + AppTheme.Spacing.xxl
    }

    private var railMode: EditorRailMode {
        EditorRailMode.containing(chrome.selectedGroup)
    }

    private func toolRail(
        _ controller: PhotoEditorController,
        safeArea: EdgeInsets
    ) -> some View {
        EditorToolRail(
            selected: railMode,
            editedModes: Set(
                EditorRailMode.allCases.filter {
                    $0 != .edit && groupHasEdits($0.group, controller: controller)
                }
            ),
            isPanelHidden: isSidebarHidden,
            isHistoryActive: chrome.showsHistoryPanel,
            edge: sidebarEdge,
            select: { mode in
                withAnimation(EditorTheme.animation) {
                    // Tapping the open mode folds the panel away and leaves the
                    // rail — Lightroom's own toggle, and the only way to get the
                    // photo the whole window now that there is no Hide Tools
                    // button. Tapping it again brings the same mode back.
                    let isRepeat = mode == railMode && !chrome.showsHistoryPanel
                    if isRepeat, !isSidebarHidden {
                        setSidebarHidden(true)
                        return
                    }
                    chrome.showsHistoryPanel = false
                    if isSidebarHidden { setSidebarHidden(false) }
                    guard mode != railMode else { return }
                    selectGroup(mode.group, in: controller)
                }
            },
            showHistory: {
                // The rail stop toggles, the way the five mode stops above it do.
                if chrome.showsHistoryPanel {
                    withAnimation(EditorTheme.animation) { chrome.showsHistoryPanel = false }
                } else {
                    showHistory()
                }
            }
        )
        .padding(.bottom, safeArea.bottom)
    }

    /// The panel's own title line: what it is showing, and Auto — Lightroom's
    /// one-press tone pass, which lived in the ⋯ menu and so was never found.
    private func sidebarModeHeader(_ controller: PhotoEditorController) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Text((chrome.showsHistoryPanel ? "History" : railMode.title))
                .toolCaps()
            Spacer(minLength: 8)
            if chrome.showsHistoryPanel {
                Button {
                    withAnimation(EditorTheme.animation) { chrome.showsHistoryPanel = false }
                } label: {
                    Text("Done")
                        .font(EditorTheme.pillLabel)
                        .foregroundStyle(.white)
                        .padding(.horizontal, AppTheme.Spacing.md)
                        .frame(height: AppTheme.Size.pillHeightDark)
                        .background(theme.tools.control, in: Capsule())
                        .overlay { Capsule().strokeBorder(theme.tools.hairline, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
        }
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(height: EditorLayoutMetrics.sidebarModeHeaderHeight)
    }

    /// The panel's foot: Reset on the leading edge, Save filling the rest.
    /// Lightroom parks its reset in exactly this corner; Save has no Lightroom
    /// counterpart because Lightroom has nothing to save to.
    /// The foot of a stage mode: undo this mode's work, drop it, or keep it.
    /// Only Crop & Geometry, Mask and Markup have one — they are the modes that
    /// build something on the photo, and a thing being built needs a way out
    /// that is not "undo enough times". Edit and Presets have no foot at all,
    /// which is 74pt the parameter list keeps.
    ///
    /// Told apart by colour, not by size: Apply is an accent pill only as wide
    /// as its word, Cancel is bare text, ↺ is a 32pt disc at the far end.
    private func sidebarCommitBar(
        _ controller: PhotoEditorController,
        safeArea: EdgeInsets
    ) -> some View {
        // In the iPad frame the foot is sized like the frame's other
        // controls — 36 drawn, 44 touched, 15pt words — not the phone
        // panel's 32pt pills with 11pt words (row 23b).
        let isFrame = usesFrameEditor && chrome.isWideLayout
        let height = isFrame ? EditorFrameLayout.inspectorControlHeight : EditorLayoutMetrics.editorPrimaryButtonHeight
        let label = isFrame ? Font.subheadline.weight(.semibold) : EditorTheme.pillLabel
        return HStack(spacing: AppTheme.Spacing.md) {
            // Markup's ↺ is on its Layers row (FS-03.09 AC-29): two buttons
            // emptying one stack was one too many.
            if railMode != .markup {
            Button {
                resetStageMode(controller)
            } label: {
                IconDisc("arrow.counterclockwise", side: height, font: EditorTheme.commandGlyph,
                         glyph: stageModeHasWork(controller) ? .white : theme.tools.dimText,
                         fill: theme.tools.control)
                    .minimumHitTarget(drawnHeight: height)
            }
            .buttonStyle(.plain)
            .disabled(!stageModeHasWork(controller))
            .hoverEffect(.highlight)
            .accessibilityLabel("Reset \(railMode.title)")
            }

            Spacer(minLength: 8)

            Button {
                cancelStageMode(controller)
            } label: {
                Text("Cancel")
                    .font(label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(height: height)
                    .padding(.horizontal, AppTheme.Spacing.sm)
                    .minimumHitTarget(drawnHeight: height)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)

            Button {
                applyStageMode(controller)
            } label: {
                Text("Apply")
                    .font(label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(.black)
                    .padding(.horizontal, isFrame ? AppTheme.Spacing.lg : AppTheme.Spacing.md)
                    .frame(height: height)
                    .frame(maxWidth: isFrame ? nil : EditorLayoutMetrics.editorPrimaryButtonMaxWidth)
                    .background(theme.accent, in: Capsule())
                    .minimumHitTarget(drawnHeight: height)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(height: isFrame ? height + AppTheme.Spacing.sm * 2 : EditorLayoutMetrics.sidebarCommitBarHeight)
        // The frame's fixed 36pt pills stop growing at xxLarge (tier D).
        .dynamicTypeSize(isFrame ? ...DynamicTypeSize.xxLarge : ...DynamicTypeSize.accessibility5)
        .padding(.bottom, safeArea.bottom)
        .background(theme.tools.panelSolid)
    }

    /// Whether the mode on screen has anything to put back.
    private func stageModeHasWork(_ controller: PhotoEditorController) -> Bool {
        groupHasEdits(railMode.group, controller: controller)
    }

    /// ↺ in the commit bar: this mode's own reset, one history step.
    private func resetStageMode(_ controller: PhotoEditorController) {
        switch railMode {
        case .crop: controller.resetCrop()
        case .heal: controller.removeAllHealingSpots()
        case .mask: controller.removeAllMasks()
        case .markup: controller.removeAllOverlays()
        default: break
        }
    }

    /// Cancel: leave the mode having kept nothing it built.
    private func cancelStageMode(_ controller: PhotoEditorController) {
        withAnimation(EditorTheme.animation) {
            switch railMode {
            case .crop:
                controller.cancelCropSession()
            case .heal, .mask, .markup:
                controller.restoreStageEntry()
            default:
                break
            }
            selectGroup(EditorRailMode.edit.group, in: controller)
        }
    }

    /// Apply: keep it and go back to adjusting.
    private func applyStageMode(_ controller: PhotoEditorController) {
        withAnimation(EditorTheme.animation) {
            if railMode == .crop { controller.commitCropSession() }
            controller.clearStageEntry()
            selectGroup(EditorRailMode.edit.group, in: controller)
        }
    }

    /// The parameter panels, in pipeline order — the order Lightroom's develop
    /// panels run in, which is also the order an edit is actually made in.
    ///
    /// Six, not fourteen. The four stage-owning tools moved to the strip above
    /// (they are mutually exclusive, so a disclosure triangle promising "open as
    /// many as you like" was lying about them), Mix and Point became segments
    /// inside Color, and Optics and Geo have no parameters to show yet — a
    /// permanent "coming soon" row is unshipped UI, not an empty state. Fourteen
    /// headers plus dividers came to more than the sidebar is tall: the list did
    /// not fit even with everything closed. Optics and Geo came back once they
    /// had controls to show — Geo now carries Upright, which is the reason to
    /// open it.
    /// The four modes that build something on the photo, and so have a commit
    /// bar: a frame, a set of healing spots, a set of masks, a stack of markup
    /// layers.
    private static let stageModes: [EditorRailMode] = [.crop, .heal, .mask, .markup]

    /// The seven sections the panel lists (FS-03.09 AC-1). Curve rides inside
    /// Light, Mix / Point / Grade are tabs inside Color, and Geometry went to
    /// Crop with the frame it shapes. Lens Blur and Calibration stay sections
    /// of their own, as in Lightroom.
    static let sidebarParameterGroups: [EditorGroup] = [
        .light, .curve, .color, .effects, .lensBlur, .detail, .optics, .calibration
    ]

    /// The three ways to work on colour, shown as segments inside one section
    /// the way Lightroom nests HSL under Color.
    private static let colorSegments: [EditorGroup] = [.color, .colorMix, .pointColor, .grade]

    /// What the histogram says out loud. The shape is not describable; what a
    /// photographer reads it for is whether the ends are against the wall.
    private func histogramClippingSummary(_ controller: PhotoEditorController) -> String {
        let histogram = controller.histogram
        switch (histogram.hasClippedShadows, histogram.hasClippedHighlights) {
        case (true, true): return "Shadows and highlights clipped"
        case (true, false): return "Shadows clipped"
        case (false, true): return "Highlights clipped"
        case (false, false): return "No clipping"
        }
    }

    /// Whether this group holds anything on this photo, for the header's dot.
    /// Compared against an untouched recipe rather than tracked separately, so
    /// undo and Reset All put the dots back on their own.
    /// Puts one section back to its defaults, in one history step — the ↺ on a
    /// card's header. It is deliberately narrower than the old Reset All at the
    /// foot of the panel: that button sat under whatever the person was working
    /// on and undid all of it, and its name did not say so.
    private func resetSection(_ group: EditorGroup, in controller: PhotoEditorController) {
        switch group {
        case .light, .effects, .detail, .optics:
            let kinds = catalogGroups(for: group, controller: controller).flatMap(\.kinds)
            controller.resetAdjustments(kinds)
        case .geo:
            let kinds = catalogGroups(for: .geo, controller: controller).flatMap(\.kinds)
            controller.resetAdjustments(kinds)
            controller.resetUpright()
        case .curve:
            controller.resetAllCurves()
        case .calibration:
            controller.resetCalibration()
        case .lensBlur:
            controller.resetLensBlur()
        case .color, .colorMix, .pointColor:
            // Colour is one recipe: basic, mixer and point colour all live in
            // it, and the section shows all three.
            controller.resetColor()
        case .grade:
            for region in ColorGradingRegion.allCases {
                controller.resetColorGrading(region: region)
            }
        case .cropGeometry:
            controller.resetCrop()
        case .heal, .mask, .markup, .presets:
            // These are stage modes with their own commit bar; their reset lives
            // there, next to Cancel and Apply.
            break
        }
    }

    /// The ↺ in the phone panel's head: puts the group at the top back, in
    /// one history step — the same reset as a sidebar card's ↺.
    private func groupResetButton(_ group: EditorGroup, controller: PhotoEditorController) -> some View {
        Button {
            withAnimation(EditorTheme.animation) { resetSection(group, in: controller) }
        } label: {
            IconDisc("arrow.counterclockwise", side: AppTheme.Size.compactButton,
                     font: EditorTheme.font(.footnote, weight: .semibold), fill: theme.tools.control)
                .minimumHitTarget(drawnHeight: AppTheme.Size.compactButton)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Reset \(EditorEditIndex.title(of: group, blackAndWhite: controller.isBlackAndWhite))"))
    }

    private func groupHasEdits(_ group: EditorGroup, controller: PhotoEditorController) -> Bool {
        let recipe = controller.recipe
        let identity = PhotoEditRecipe.identity
        switch group {
        case .light, .detail, .effects, .optics, .geo:
            return catalogGroups(for: group, controller: controller).contains { catalogGroup in
                catalogGroup.kinds.contains { recipe.adjustments[$0] != identity.adjustments[$0] }
            }
        case .curve:
            return recipe.curve != identity.curve
        case .calibration:
            return !recipe.color.calibration.isIdentity
        case .lensBlur:
            return !recipe.lensBlur.isIdentity
        case .color:
            let basic = catalogGroups(for: .color, controller: controller).contains { catalogGroup in
                catalogGroup.kinds.contains { recipe.adjustments[$0] != identity.adjustments[$0] }
            }
            return basic
                || recipe.color.mixer != identity.color.mixer
                || !recipe.color.points.isEmpty
        case .grade:
            return recipe.color.grading != identity.color.grading
        case .presets:
            return recipe.filter != identity.filter
        case .cropGeometry:
            return recipe.crop != identity.crop
        case .heal:
            return !recipe.healing.isEmpty
        case .mask:
            return !recipe.masks.isEmpty
        case .markup:
            return !recipe.overlays.isEmpty
        case .colorMix:
            return controller.isBlackAndWhite
                ? recipe.color.grayMixer != identity.color.grayMixer
                : recipe.color.mixer != identity.color.mixer
        case .pointColor:
            return !recipe.color.points.isEmpty
        }
    }

    /// One section's controls, at their natural height.
    @ViewBuilder
    private func sidebarSectionBody(
        _ group: EditorGroup,
        controller: PhotoEditorController
    ) -> some View {
        VStack(spacing: 0) {
            if group == .color {
                // Four ways to work on colour, one section — Lightroom's own
                // arrangement. Grade used to be a ninth header of its own, which
                // put "colour" in two places in the same list.
                Picker("Colour controls", selection: colorSegmentBinding(controller)) {
                    Text("Basic").tag(EditorGroup.color)
                    Text(controller.isBlackAndWhite ? "B&W Mix" : "Mix").tag(EditorGroup.colorMix)
                    Text("Point").tag(EditorGroup.pointColor)
                    Text("Grade").tag(EditorGroup.grade)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, AppTheme.Spacing.md)
                .padding(.bottom, AppTheme.Spacing.sm)

                // Grade acts on one tonal region at a time, so the region picker
                // has to come with it — without it the tab quietly edits only
                // shadows.
                if colorSegment == .grade {
                    targetStrip(for: .grade, controller: controller)
                        .frame(height: EditorLayoutMetrics.sidebarTargetStripHeight)
                }

                toolPanelContent(for: colorSegment, controller: controller)
            } else if group == .cropGeometry {
                // Crop & Geometry: the frame first, then the six geometry
                // sliders and Upright under a hairline. Both shape the same
                // rectangle, and keeping them two rail stops apart meant
                // straightening a building was a tool change.
                toolPanelContent(for: .cropGeometry, controller: controller)
                Hairline(.panelDivider)
                    .padding(.vertical, AppTheme.Spacing.sm)
                toolPanelContent(for: .geo, controller: controller)
            } else if group == .curve {
                // Its own section under Light (board `IP1_Edit`): closed, the
                // graph and its four strips no longer push Color and the rest
                // a screen down. The graph stays in the panel, not on the
                // photo — a picture with a grid across it is not what a big
                // screen is for.
                toolPanelContent(for: .curve, controller: controller)
                sidebarCurveGraph(controller)
            } else {
                toolPanelContent(for: group, controller: controller)
            }
        }
    }

    /// Which colour segment is showing. Kept on the selected group so the stage
    /// keeps behaving — Point arms the eyedropper on the photo.
    private var colorSegment: EditorGroup {
        Self.colorSegments.contains(chrome.selectedGroup) ? chrome.selectedGroup : .color
    }

    private func colorSegmentBinding(_ controller: PhotoEditorController) -> Binding<EditorGroup> {
        Binding(
            get: { colorSegment },
            set: { selectGroup($0, in: controller) }
        )
    }

    /// The tone-curve plot, square, inside its sidebar section.
    private func sidebarCurveGraph(_ controller: PhotoEditorController) -> some View {
        EditorCurveGraph(controller: controller, chrome: chrome)
            .padding(.horizontal, AppTheme.Spacing.md)
        .padding(.bottom, AppTheme.Spacing.sm)
    }

    /// Light's Auto: sets the tone sliders and opens Light so the result is
    /// on screen, not hidden under a closed header.
    private func applyAutoLight(_ controller: PhotoEditorController) {
        guard controller.applyAutoLight() else { return }
        withAnimation(EditorTheme.animation) {
            _ = chrome.expandedSidebarGroups.insert(.light)
        }
    }

    /// Opening a section also makes it the active group: several panels can be
    /// open at once, but only one of them can own the photo (crop handles, the
    /// mask overlay, the curve graph). Closing one leaves the active group alone.
    private func toggleSidebarSection(_ group: EditorGroup, in controller: PhotoEditorController) {
        withAnimation(EditorTheme.animation) {
            if chrome.expandedSidebarGroups.contains(group) {
                chrome.expandedSidebarGroups.remove(group)
            } else {
                chrome.expandedSidebarGroups.insert(group)
                // Only the adjustment stack is on screen when a section can be
                // opened at all — the rail's other four modes replace the stack
                // rather than sitting above it — so this never has to worry
                // about closing a live crop frame. Colour keeps whichever
                // segment was last showing.
                // Tone Curve's section is a panel, not a stage tool: opening
                // it must not put the phone's curve chrome over the photo.
                selectGroup(group == .color ? colorSegment : group == .curve ? .light : group, in: controller)
                // And bring it to the top of the scroll: a section opened from
                // the bottom of the list otherwise unfolds off-screen, and the
                // user scrolls to find the rows their own tap just produced.
                chrome.sectionToScrollTo = group
            }
        }
    }

    // MARK: Floating command band

    /// The band over the Dynamic Island, carrying the floating command row. The
    /// island splits it: undo / redo / hold-for-original on the leading edge, the
    /// histogram mini and the ⋯ menu on the trailing edge. Both clusters are inset
    /// `editorFloatingCommandSideInset` from their screen edge so the outermost disc
    /// clears the device's rounded corner; they can still butt right up against the
    /// island in the middle. Every control is a 34pt circle — this is where the
    /// panel's old command row went. The histogram mini taps to expand the card.
    /// `showsDocumentControls` is the wide layout: Back and Save ride the band's
    /// two ends there, because the sidebar that used to carry them can be
    /// collapsed and Save must never go with it.
    private func commandBand(
        _ controller: PhotoEditorController,
        height bandHeight: CGFloat,
        showsDocumentControls: Bool = false,
        /// False when the panel beside the photo already draws the graph.
        showsHistogram: Bool = true,
        /// False when the panel's own full-width Save is on screen — two Saves
        /// 300pt apart is one too many, and the panel's is the one that says
        /// what it will do.
        showsSave: Bool = true,
        /// Swaps the two clusters: Back on the trailing edge, the commands on the
        /// leading one. Follows `sidebarEdge`, so the commands always sit over the
        /// tools they act on and Back always sits on the far side from them.
        mirrored: Bool = false,
        /// Where the row of discs starts inside the band. 11 on the phone, which
        /// is what puts them level with the Dynamic Island. A wide window has no
        /// island but does have a top safe area the editor took for the photo,
        /// so the bar has to carry it or the row sits in it.
        topInset: CGFloat = EditorLayoutMetrics.editorFloatingCommandRowTopInset
    ) -> some View {
        let sideInset = EditorLayoutMetrics.editorFloatingCommandSideInset
        let buttonSize = EditorLayoutMetrics.editorFloatingCommandButtonSize(isRegularWidth: horizontalSizeClass == .regular)
        return GeometryReader { geo in
            // The three left discs plus their two 5pt gaps. The pill starts just
            // right of the Dynamic Island, so the fixed reserve is the run from the
            // end of that cluster to there; the pill then flexes out to Compare.
            // Compare sits at the band's end, right before Save, on every device
            // (FS-03.17 §3, user 2026-11-22): after Redo it landed at x 137 on an
            // island phone — under the cutout, which swallows the touch.
            // Back · 12 · Undo · 5 · Redo: 12 between groups, 5 inside one
            // (FS-03.17 §3) — a 2pt spacer between two of the HStack's 5pt gaps.
            let groupGap: CGFloat = 2
            let leftClusterWidth = buttonSize * 3 + 5 * 2 + (showsDocumentControls ? 0 : groupGap + 5)
            // A compact band with room for FS-03.17's edit-state discs (the
            // Duo's inner display held upright, 669pt): History · Reset All ·
            // Revert · Recall ride the band there, as on the DIP boards. An
            // island phone has 118pt right of the cutout and has none of them
            // (user 2026-11-23, row 18d).
            let showsEditStateDiscs = !showsDocumentControls && !hasTopCutout
                && geo.size.width >= EditorLayoutMetrics.editorBandEditStateDiscsMinWidth
            // The reserve keeps the histogram pill clear of the Dynamic Island.
            // Gate it on a device that actually has one: an iPad in a narrow
            // Split View takes the phone layout and was leaving 219pt of empty
            // band in the middle of an unbroken strip. The two 5pt HStack gaps
            // either side of the reserve come off it, so the pill starts right
            // at `editorHistogramPillLeading` (x 267 on a 402 phone) and not
            // 10pt further in.
            let reserve = showsDocumentControls || !hasTopCutout
                ? 0
                : EditorLayoutMetrics.editorPhoneBandReserve(
                    bandWidth: geo.size.width, leftClusterWidth: leftClusterWidth
                )
            let undoRedo = HStack(spacing: EditorLayoutMetrics.editorBandGroupSpacing) {
                if showsEditStateDiscs {
                    // The Duo's upright inner band keeps the Undo hold menu
                    // for what its discs leave out (Copy/Paste Edits, Fit,
                    // Source, Curve's items) until the Duo band is redone.
                    undoHoldMenu(controller)
                } else {
                    // The wide band, and the phone: Undo only undoes. The
                    // phone's hold menu and what it held — History, Reset
                    // All, Revert, Recall, Copy/Paste Edits — are gone
                    // (user 2026-11-23, row 18d). The wide band's ⋯
                    // (`wideOverflowItems`) stays until FS-21.
                    circleCommand(
                        "arrow.uturn.backward",
                        isEnabled: controller.canUndo
                    ) { controller.undo() }
                        .accessibilityLabel("Undo")
                }

                circleCommand(
                    "arrow.uturn.forward",
                    isEnabled: controller.canRedo
                ) { controller.redo() }
                    .accessibilityLabel("Redo")

                if showsDocumentControls {
                    // Fit ⇄ fill, the double tap's visible twin. A gesture
                    // nobody can see is not a feature on a screen this size.
                    // It rode in the sidebar's command row until that row's job
                    // moved up here.
                    circleCommand(
                        isFillingCanvas
                            ? "arrow.down.forward.and.arrow.up.backward"
                            : "arrow.up.backward.and.arrow.down.forward",
                        isEnabled: true,
                        isActive: isFillingCanvas
                    ) {
                        chrome.requestFillZoomToggle()
                    }
                    .accessibilityLabel(isFillingCanvas ? "Fit Photo" : "Fill Screen")
                }
            }

            // … | Compare | Save: Compare is the last command before Save. The
            // phone has no ⋯ (user 2026-09-30, FS-03.17 D4) and, since row 18d,
            // no hold menu on Undo either; the wide band keeps its ⋯ until FS-21.
            let trailingCommands = HStack(spacing: EditorLayoutMetrics.editorBandGroupSpacing) {
                if showsDocumentControls {
                    overflowMenu(controller)
                }
                beforeAfterButton(controller)
                if showsDocumentControls, showsSave {
                    saveButton(controller, side: buttonSize)
                }
            }

            // The pill, or a clear stand-in while the card floats so Compare does
            // not shift. It is the band's one flexible child — wherever a second
            // flexible child exists, an `HStack` splits the slack between them
            // and the commands end up stranded near the middle of a 1376pt bar.
            let pill = Group {
                if chrome.isHistogramCollapsed {
                    EditorHistogramPill(
                        histogram: controller.histogram,
                        namespace: histogramNamespace
                    ) {
                        withAnimation(EditorHistogramTransition.animation) {
                            chrome.isHistogramCollapsed = false
                        }
                    }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 5) {
                if showsDocumentControls, mirrored {
                    // Every command in one cluster over the tools it acts on,
                    // ⋯ and Save included.
                    undoRedo
                    trailingCommands
                    if showsHistogram { pill } else { Spacer(minLength: AppTheme.Spacing.md) }
                    // Back stands alone on the edge away from the tools: it is
                    // the one control that *leaves*, and grouping it with the
                    // ones that change the photo is how a session gets thrown
                    // away by a mis-tap.
                    Color.clear.frame(width: AppTheme.Spacing.md)
                    backButton(controller, side: buttonSize)
                } else if showsDocumentControls {
                    // Same rule the other way round: Back alone on the far edge,
                    // everything that changes the photo gathered over the panel.
                    // Split across a 1210pt bar, the undo disc sat 869pt from the
                    // slider the hand was holding.
                    backButton(controller, side: buttonSize)
                    Color.clear.frame(width: AppTheme.Spacing.md)
                    if showsHistogram { pill } else { Spacer(minLength: AppTheme.Spacing.md) }
                    undoRedo
                    trailingCommands
                } else if showsEditStateDiscs {
                    // The Duo's inner display upright (DIP boards): Back · Undo ·
                    // Redo … History · Reset All · Revert · Recall · histogram ·
                    // Compare · Save.
                    backButton(controller, side: buttonSize)
                    Color.clear.frame(width: groupGap)
                    undoRedo
                    Spacer(minLength: AppTheme.Spacing.md)
                    editStateDiscs(controller)
                    if showsHistogram {
                        pill.frame(
                            width: EditorLayoutMetrics.duoBandHistogramSize.width,
                            height: EditorLayoutMetrics.duoBandHistogramSize.height
                        )
                    }
                    trailingCommands
                    // Compare | Save are two groups: 12pt, so a tap meant for
                    // the toggle does not commit the open tool and open Save.
                    Color.clear.frame(width: groupGap)
                    saveButton(controller, side: buttonSize)
                } else {
                    // The phone (PH01): Back · Undo · Redo on the left,
                    // histogram · Save on the right — Save always there, even
                    // inside a tool. No ⋯ and no hold menu on Undo (row 18d):
                    // Undo is a plain tap-to-undo disc. No Compare disc either
                    // (user 2026-12-12, FS-03.18 §6): its room went to the
                    // histogram, 76pt on a 402 phone; holding the photo still
                    // shows the original.
                    backButton(controller, side: buttonSize)
                    Color.clear.frame(width: groupGap)
                    undoRedo
                    // Fixed reserve for the island; keeps the pill clear of the cutout.
                    Color.clear.frame(width: reserve)
                    if showsHistogram { pill } else { Spacer(minLength: 0) }
                    saveButton(controller, side: buttonSize)
                }
            }
            .frame(height: buttonSize)
            .padding(.horizontal, sideInset)
            .padding(.top, topInset)
            .frame(height: bandHeight, alignment: .top)
        }
        .frame(height: bandHeight)
        .background(theme.tools.background)
    }

    /// Compare (FS-03.18 §6): turns the split view on and off — original left,
    /// edit right, the divider draggable. Holding the photo still shows the
    /// original. A plain button like Undo: every variant that also read a
    /// hold on the disc lost the tap.
    private func beforeAfterButton(_ controller: PhotoEditorController, coverHit: Bool = false) -> some View {
        circleCommand(
            "rectangle.split.2x1",
            isEnabled: true,
            isActive: chrome.showsSplitCompare,
            coverHit: coverHit ? .compare : nil
        ) {
            toggleSplitCompare()
        }
        .accessibilityLabel("Compare Before and After")
        .accessibilityValue(chrome.showsSplitCompare ? Text("Split") : Text("Off"))
    }


    private func toggleSplitCompare() {
        withAnimation(.easeInOut(duration: 0.2)) { chrome.showsSplitCompare.toggle() }
    }

    /// Undo on the Duo's compact bands (cover, inner upright; the phone lost
    /// this menu in row 18d): tap undoes, press and hold opens what the old ⋯
    /// carried — History first (user 2026-09-30: History opens with a long
    /// press on Undo), then Reset All, Revert, Recall, Copy / Paste Edits, Fit,
    /// Source. A menu with a primary action is the system's own tap-or-hold
    /// control, so the tap is never lost to the hold.
    private func undoHoldMenu(_ controller: PhotoEditorController, coverHit: Bool = false) -> some View {
        let size = coverHit
            ? EditorLayoutMetrics.editorFloatingCommandButtonSize
            : EditorLayoutMetrics.editorFloatingCommandButtonSize(isRegularWidth: horizontalSizeClass == .regular)
        return Menu {
            duoUndoMenuItems(controller)
        } label: {
            Image(systemName: "arrow.uturn.backward")
                .font(EditorTheme.font(.subhead, weight: .medium))
                .foregroundStyle(controller.canUndo ? Color.white.opacity(0.9) : Color.white.opacity(0.28))
                .frame(width: size, height: size)
                .background { floatingCircleFill }
                .bandHitShape(coverHit ? .disc : nil)
        } primaryAction: {
            if controller.canUndo { controller.undo() }
        }
        .hoverEffect(.lift)
        .accessibilityLabel("Undo")
        // The menu is never disabled — its rows matter most when there is
        // nothing to undo — so say so rather than go quiet on a double tap.
        .accessibilityValue(controller.canUndo ? Text(verbatim: "") : Text("Nothing to undo"))
        .accessibilityHint(Text("Touch and hold for History, Reset All and more."))
        // The menu's commands as actions, so VoiceOver need not find the hold.
        .accessibilityAction(named: Text("History")) { showHistory() }
        .accessibilityAction(named: Text("Reset All")) {
            if !controller.recipe.isIdentity { controller.reset() }
        }
        .accessibilityAction(named: Text("Revert to Original")) {
            if controller.canRevertToOriginal { isRevertConfirmationPresented = true }
        }
        .accessibilityAction(named: Text("Recall Last ShotDex Edit")) {
            if controller.recalledRecipe != nil, controller.canRecall { controller.recallLastEdit() }
        }
    }

    /// History · Reset All · Revert to Original · Recall Last ShotDex Edit, the
    /// FS-03.17 §3 group. Revert and Recall dim when there is nothing to do and
    /// never disappear, so the band does not jump.
    private func editStateDiscs(_ controller: PhotoEditorController, coverHit: Bool = false) -> some View {
        let hit: DuoCoverBandItem? = coverHit ? .disc : nil
        return HStack(alignment: .top, spacing: coverHit ? 0 : 5) {
            circleCommand("clock.arrow.circlepath", isEnabled: true, coverHit: hit) { showHistory() }
                .accessibilityLabel("History")
            circleCommand("arrow.counterclockwise", isEnabled: !controller.recipe.isIdentity, coverHit: hit) {
                controller.reset()
            }
            .accessibilityLabel("Reset All")
            circleCommand("arrow.uturn.backward.circle", isEnabled: controller.canRevertToOriginal, coverHit: hit) {
                isRevertConfirmationPresented = true
            }
            .accessibilityLabel("Revert to Original")
            circleCommand(
                "arrow.trianglehead.clockwise",
                isEnabled: controller.recalledRecipe != nil && controller.canRecall,
                coverHit: hit
            ) {
                controller.recallLastEdit()
            }
            .accessibilityLabel("Recall Last ShotDex Edit")
        }
    }

    /// A 34pt circular band button: a blurred near-black disc, white glyph. Dims
    /// when disabled; goes white with a black glyph when `isActive`.
    private func circleCommand(
        _ systemName: String,
        isEnabled: Bool,
        isActive: Bool = false,
        coverHit: DuoCoverBandItem? = nil,
        action: @escaping () -> Void
    ) -> some View {
        // The cover's touch areas are worked out for the 34pt disc the DC
        // boards draw, whatever size class the cover reports.
        let size = coverHit != nil
            ? EditorLayoutMetrics.editorFloatingCommandButtonSize
            : EditorLayoutMetrics.editorFloatingCommandButtonSize(isRegularWidth: horizontalSizeClass == .regular)
        return Button(action: action) {
            Image(systemName: systemName)
                .font(EditorTheme.font(.subhead, weight: .medium))
                .foregroundStyle(
                    isActive
                        ? Color.black
                        : (isEnabled ? Color.white.opacity(0.9) : Color.white.opacity(0.28))
                )
                .frame(width: size, height: size)
                .background {
                    if isActive {
                        Circle().fill(.white)
                    } else {
                        floatingCircleFill
                    }
                }
                .bandHitShape(coverHit)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        // `.buttonStyle(.plain)` gets no pointer effect of its own, so without
        // this the whole top bar stayed dead under a trackpad while the panel
        // 40pt away lit up — which reads as the bar being broken rather than as
        // a missing nicety.
        .hoverEffect(.lift)
    }

    /// The blurred near-black disc under every band button. The near-black tint
    /// sits over the shared glass so the disc keeps its dark editor look while the
    /// blur (Liquid Glass on iOS 26) comes through the single glass entrypoint.
    private var floatingCircleFill: some View {
        Color.clear.editorGlass(Circle())
    }

    /// The drawing sub-mode's own top bar: Clear and Done sit up here, level with
    /// the Dynamic Island, because the `PKToolPicker` owns the bottom of the screen
    /// and would otherwise cover a bottom action row.
    /// A drawing session in the panel: the phone's brush rows (draw / erase,
    /// tool, size, opacity, colour, ruler), then Clear and Done. Nothing floats
    /// over the photo — the system palette used to, covering the bottom of the
    /// picture and the panel foot (FS-03.09 AC-30, D8).
    private func sidebarDrawControls(_ controller: PhotoEditorController) -> some View {
        VStack(spacing: AppTheme.Spacing.md) {
            // The colour dot opens the ink-and-colour page in the panel's
            // place, as on the phone; the phone-width colour row (swatches
            // that share the width, a hue-ring custom swatch) instead of the
            // stacked one, whose "Custom" word broke in two at 320pt.
            Group {
                if let palette = chrome.colorPalette {
                    EditorColorPalettePanel(chrome: chrome, request: palette)
                } else {
                    EditorDrawRows(session: drawSession, controller: controller, chrome: chrome)
                }
            }
            .environment(\.editorSliderStacked, false)
            .padding(.horizontal, -AppTheme.Spacing.md)
            .onDisappear { chrome.colorPalette = nil }

            HStack(spacing: AppTheme.Spacing.md) {
                Button("Clear") { drawSession.clear() }
                    .font(EditorTheme.pillLabel)
                    .foregroundStyle(
                        drawSession.isEmpty ? theme.tools.dimText : Color.white.opacity(0.9)
                    )
                    .disabled(drawSession.isEmpty)
                    .frame(height: EditorLayoutMetrics.editorPrimaryButtonHeight)

                Spacer(minLength: 0)

                Button {
                    controller.commitDrawing(
                        data: drawSession.drawing.dataRepresentation(),
                        canvasSize: drawSession.canvasSize
                    )
                } label: {
                    Text("Done")
                        .font(EditorTheme.pillLabel)
                        .foregroundStyle(.black)
                        .padding(.horizontal, AppTheme.Spacing.md)
                        .frame(height: EditorLayoutMetrics.editorPrimaryButtonHeight)
                        .background(theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .padding(.top, AppTheme.Spacing.md)
    }

    private func drawTopBar(_ controller: PhotoEditorController) -> some View {
        HStack(spacing: 8) {
            Button("Clear") {
                drawSession.clear()
            }
            .font(EditorTheme.font(.button))
            .foregroundStyle(
                drawSession.isEmpty ? theme.tools.dimText : theme.tools.secondaryText
            )
            .disabled(drawSession.isEmpty)
            .frame(minWidth: 56, minHeight: AppTheme.Size.minTouch, alignment: .leading)

            Spacer(minLength: 0)

            Button("Done") {
                controller.commitDrawing(
                    data: drawSession.drawing.dataRepresentation(),
                    canvasSize: drawSession.canvasSize
                )
            }
            .font(EditorTheme.font(.button, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(minWidth: 52, minHeight: AppTheme.Size.minTouch, alignment: .trailing)
        }
        .padding(.horizontal, 26)
        .padding(.top, EditorLayoutMetrics.dynamicIslandRowTopInset)
        .background(theme.tools.background)
    }


    /// The wide band's ⋯ menu (iPad, Duo inner landscape; until FS-21 replaces it).
    /// A fixed part (Reset All, History, the conditional Recall / Source) plus a
    /// per-tab part — Crop gets Rotate 90° / Flip Horizontal, an open mask gets Show
    /// Overlay / Invert Selection — following the rule that the most-used action of
    /// the tab is promoted only if there is room, and the rest fall in here.
    private func overflowMenu(_ controller: PhotoEditorController) -> some View {
        let size = EditorLayoutMetrics.editorFloatingCommandButtonSize(isRegularWidth: horizontalSizeClass == .regular)
        return Menu {
            wideOverflowItems(controller)
        } label: {
            Image(systemName: "ellipsis")
                .font(EditorTheme.font(.subhead, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.9))
                .frame(width: size, height: size)
                .background { floatingCircleFill }
                .contentShape(Circle())
        }
        .hoverEffect(.lift)
        .accessibilityLabel("More editor actions")
    }

    /// The Duo compact bands' Undo hold menu (`undoHoldMenu`; the phone lost it
    /// in row 18d), in order: History · Copy Edits · Paste
    /// Edits · Fill Screen / Fit Photo · Revert to Original · Reset All ·
    /// Recall / Source. Undo and Redo are in the band (E2), Sync is at the
    /// filmstrip's end, Rotate / Flip in Transform, the mask overlay in the
    /// Mask row. Curve's type and shapes stay while Curve is open.
    @ViewBuilder
    private func duoUndoMenuItems(_ controller: PhotoEditorController) -> some View {
        if chrome.selectedGroup == .curve {
            curveOverflowItems(controller)
            Divider()
        }
        Button {
            showHistory()
        } label: {
            Label("History", systemImage: "clock.arrow.circlepath")
        }
        Button {
            dependencies.editClipboard.copy(from: controller.recipe)
        } label: {
            Label("Copy Edits", systemImage: "doc.on.doc")
        }
        .disabled(EditClipboard.look(of: controller.recipe).isIdentity)
        if dependencies.editClipboard.hasContent {
            Button {
                controller.pasteEdits(from: dependencies.editClipboard)
            } label: {
                Label("Paste Edits", systemImage: "doc.on.clipboard")
            }
        }
        Button {
            chrome.requestFillZoomToggle()
        } label: {
            Label(
                isFillingCanvas ? "Fit Photo" : "Fill Screen",
                systemImage: isFillingCanvas
                    ? "arrow.down.forward.and.arrow.up.backward"
                    : "arrow.up.backward.and.arrow.down.forward"
            )
        }
        if controller.canRevertToOriginal {
            Button(role: .destructive) {
                isRevertConfirmationPresented = true
            } label: {
                Label("Revert to Original", systemImage: "arrow.uturn.backward")
            }
        }
        Button {
            controller.reset()
        } label: {
            Label("Reset All", systemImage: "arrow.counterclockwise")
        }
        .disabled(controller.recipe.isIdentity)
        recallAndSourceItems(controller)
    }

    /// Curve's own items while it is open: Region and the preset shapes have
    /// no room in its zone (FS-03.13b §2).
    @ViewBuilder
    private func curveOverflowItems(_ controller: PhotoEditorController) -> some View {
        Picker(selection: Binding(
            get: { chrome.curveMode },
            set: { mode in
                chrome.curveMode = mode
                if mode == .region { chrome.curveChannel = .rgb }
            }
        )) {
            ForEach(EditorCurveMode.allCases) { mode in
                Text(mode.displayName).tag(mode)
            }
        } label: {
            Label("Curve Type", systemImage: "chart.xyaxis.line")
        }
        .pickerStyle(.menu)
        if chrome.curveMode == .point {
            Menu {
                ForEach(ToneCurveAdjustments.presets) { preset in
                    Button(preset.name) {
                        controller.applyCurvePreset(preset, to: chrome.curveChannel)
                    }
                }
            } label: {
                Label("Preset Shapes", systemImage: "point.3.connected.trianglepath.dotted")
            }
        }
        Button {
            controller.resetAllCurves()
        } label: {
            Label("Reset Curve", systemImage: "arrow.counterclockwise")
        }
        .disabled(controller.editedCurve.isIdentity)
    }

    /// Last, and only when the photo has them.
    @ViewBuilder
    private func recallAndSourceItems(_ controller: PhotoEditorController) -> some View {
        if controller.recalledRecipe != nil {
            Button {
                controller.recallLastEdit()
            } label: {
                Label("Recall Last ShotDex Edit", systemImage: "arrow.trianglehead.clockwise")
            }
            .disabled(!controller.canRecall)
        }
        if controller.sourceOptions.count > 1 {
            Menu("Source") {
                ForEach(controller.sourceOptions) { option in
                    sourceMenuItem(option, controller: controller)
                }
            }
        }
    }

    /// One row of the Source menu. A RAW iOS can't read is dimmed with the
    /// reason, like Edit RAW in *Edit which version?* (FS-03.04b AC-5).
    @ViewBuilder
    private func sourceMenuItem(_ option: PhotoEditSourceOption, controller: PhotoEditorController) -> some View {
        let isDimmed = option.isRAW && controller.isRAWSourceUnreadable
        Button {
            Task { await controller.switchSource(option) }
        } label: {
            if option.id == controller.selectedSourceOption?.id {
                Label(option.displayName, systemImage: "checkmark")
            } else if isDimmed {
                Text(option.displayName)
                Text("iOS can't read this RAW yet", comment: "Why RAW is dimmed in the editor's Source menu")
            } else {
                Text(option.displayName)
            }
        }
        .disabled(isDimmed)
    }

    /// The sidebar's ⋯: everything the wide layout has no other place for.
    @ViewBuilder
    private func wideOverflowItems(_ controller: PhotoEditorController) -> some View {
        // Undo and Redo are *also* here, not only as the two discs in the
        // band's corner. On a phone that corner is the one place a thumb
        // cannot reach without regripping, 800pt from the slider the hand
        // is on, and the only other route was ⌘Z. A named row costs no
        // screen space; `EditorTwoFingerTapCatcher` on the stage covers the
        // reach, the way Lightroom and Procreate both do it.
        Button {
            controller.undo()
        } label: {
            Label("Undo", systemImage: "arrow.uturn.backward")
        }
        .disabled(!controller.canUndo)

        Button {
            controller.redo()
        } label: {
            Label("Redo", systemImage: "arrow.uturn.forward")
        }
        .disabled(!controller.canRedo)

        Divider()

        // Pinning a reference had exactly one route: a context menu on a
        // 56pt filmstrip thumbnail. HIG *Gestures* — a custom gesture must
        // not be the only way to perform an important action — and
        // `spec.md` calls the reference pane the reason the big screen
        // exists.
        if let session, session.isMultiPhoto {
            Button {
                withAnimation(EditorTheme.animation) {
                    if session.referenceIndex == nil {
                        session.toggleReference(at: session.index)
                    } else {
                        session.referenceIndex = nil
                    }
                }
            } label: {
                Label(
                    session.referenceIndex == nil ? "Use as Reference" : "Clear Reference",
                    systemImage: "rectangle.on.rectangle"
                )
            }
        }

        Divider()

        Picker("Tools Panel", selection: $sidebarEdgeRaw) {
            ForEach(EditorSidebarEdge.allCases) { edge in
                Text(edge.title).tag(edge.rawValue)
            }
        }
        .pickerStyle(.menu)

        Button {
            // Through `setSidebarHidden`, like the rail button and ⌘\ —
            // it is the only thing that writes the preference, so a
            // plain `toggle()` here hid the panel and then brought it
            // back on the next launch.
            withAnimation(EditorTheme.animation) {
                setSidebarHidden(!isSidebarHidden)
            }
        } label: {
            Label(
                isSidebarHidden ? "Show Tools" : "Hide Tools",
                systemImage: isSidebarHidden
                    ? sidebarEdge.expandIcon
                    : sidebarEdge.collapseIcon
            )
        }

        // design-lint: allow divider — menu items (the ⋯ menu's content builder)
        Divider()

        if controller.selectedTool == .crop {
            Button {
                controller.rotate()
            } label: {
                Label("Rotate 90°", systemImage: "rotate.right")
            }
            Button {
                controller.flip()
            } label: {
                Label("Flip Horizontal", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
            }
            // design-lint: allow divider — menu items
            Divider()
        } else if chrome.selectedGroup == .curve {
            // The phone's Curve zone is the graph and its channels; Region
            // and the preset shapes live here (FS-03.13b §2). The sidebar
            // shows both in its own section.
            if !chrome.isWideLayout {
                Picker(selection: Binding(
                    get: { chrome.curveMode },
                    set: { mode in
                        chrome.curveMode = mode
                        if mode == .region { chrome.curveChannel = .rgb }
                    }
                )) {
                    ForEach(EditorCurveMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                } label: {
                    Label("Curve Type", systemImage: "chart.xyaxis.line")
                }
                .pickerStyle(.menu)
                if chrome.curveMode == .point {
                    Menu {
                        ForEach(ToneCurveAdjustments.presets) { preset in
                            Button(preset.name) {
                                controller.applyCurvePreset(preset, to: chrome.curveChannel)
                            }
                        }
                    } label: {
                        Label("Preset Shapes", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                }
            }
            Button {
                controller.resetAllCurves()
            } label: {
                Label("Reset Curve", systemImage: "arrow.counterclockwise")
            }
            .disabled(controller.editedCurve.isIdentity)
            Divider()
        } else if controller.editingMaskAdjustments {
            Button {
                controller.setMaskOverlay(!controller.isMaskOverlayPinned)
            } label: {
                Label(
                    controller.isMaskOverlayPinned ? "Hide Mask Overlay" : "Show Mask Overlay",
                    systemImage: "circle.righthalf.filled"
                )
            }
            Button {
                controller.invertSelectedMask()
            } label: {
                Label("Invert Selection", systemImage: "circle.lefthalf.filled")
            }
            Divider()
        }


        // Tone, colour, curve and filter only — see `EditClipboard`.
        Button {
            dependencies.editClipboard.copy(from: controller.recipe)
        } label: {
            Label("Copy Edits", systemImage: "doc.on.doc")
        }
        .disabled(EditClipboard.look(of: controller.recipe).isIdentity)

        if dependencies.editClipboard.hasContent {
            Button {
                controller.pasteEdits(from: dependencies.editClipboard)
            } label: {
                Label("Paste Edits", systemImage: "doc.on.clipboard")
            }
        }

        if let session, session.isMultiPhoto {
            Toggle(isOn: Binding(
                get: { session.isAutoSyncing },
                set: { session.isAutoSyncing = $0 }
            )) {
                Label("Auto Sync", systemImage: "arrow.triangle.2.circlepath")
            }

            if session.previousRecipe != nil {
                Button {
                    applyPreviousEdit(controller)
                } label: {
                    Label("Apply Previous", systemImage: "arrow.uturn.left.square")
                }
            }

            Menu(
                session.photos.count == 2
                    ? "Sync to 1 Photo"
                    : "Sync to \(session.photos.count - 1) Photos"
            ) {
                Button {
                    syncEditsToAll(.look)
                } label: {
                    Label("Sync Look…", systemImage: "paintpalette")
                }
                Button {
                    syncEditsToAll(.everything)
                } label: {
                    Label("Sync Everything…", systemImage: "square.on.square.dashed")
                }
            }
            .disabled(controller.recipe.isIdentity)
        }

        Button {
            controller.reset()
        } label: {
            Label("Reset All", systemImage: "arrow.counterclockwise")
        }
        .disabled(controller.recipe.isIdentity)

        // Reset All only undoes this session. Revert throws away every edit
        // ever saved to the asset, including edits made in Photos, and is
        // the only way back to the camera's own frame.
        if controller.canRevertToOriginal {
            Button(role: .destructive) {
                isRevertConfirmationPresented = true
            } label: {
                Label("Revert to Original", systemImage: "arrow.uturn.backward")
            }
        }

        Button {
            showHistory()
        } label: {
            Label("History", systemImage: "clock.arrow.circlepath")
        }

        if controller.recalledRecipe != nil {
            Button {
                controller.recallLastEdit()
            } label: {
                Label("Recall Last ShotDex Edit", systemImage: "arrow.trianglehead.clockwise")
            }
            .disabled(!controller.canRecall)
        }

        if controller.sourceOptions.count > 1 {
            Menu("Source") {
                ForEach(controller.sourceOptions) { option in
                    sourceMenuItem(option, controller: controller)
                }
            }
        }
    }

    // MARK: Panel

    /// The phone panel (FS-03.12): one opaque slab of fixed height, top corners
    /// rounded, no hairline. Top to bottom — the parameter zone on a 40pt row grid
    /// (its first row is the target strip when the group has one, so the zone, and
    /// the panel, stay one height on every tab), then the group strip (a snap wheel
    /// flanked by Back and Save), then a bare home-indicator inset. No blur, no
    /// glass; the image never shows through it.
    private func panel(_ controller: PhotoEditorController, height: CGFloat) -> some View {
        let hasTarget = panelHasTargetStrip(controller)
        let zoneHeight = EditorLayoutMetrics.paramZoneHeight(panel: height)
        let rowsHeight = zoneHeight - EditorLayoutMetrics.editorParamZoneTopInset
            - (hasTarget ? EditorLayoutMetrics.editorTargetStripHeight : 0)
        let slab = UnevenRoundedRectangle(
            topLeadingRadius: EditorLayoutMetrics.editorPanelCornerRadius,
            topTrailingRadius: EditorLayoutMetrics.editorPanelCornerRadius,
            style: .continuous
        )
        return VStack(spacing: 0) {
            // Parameter zone: fixed total height — an 8pt inset, the target strip
            // (one grid row) when the group has one, then the rows. Row n of every
            // group therefore sits at the same y.
            VStack(spacing: 0) {
                Color.clear.frame(height: EditorLayoutMetrics.editorParamZoneTopInset)
                if hasTarget {
                    targetStrip(controller)
                        .frame(height: EditorLayoutMetrics.editorTargetStripHeight)
                }
                toolPanel(controller)
                    .frame(height: rowsHeight)
            }
            .frame(height: zoneHeight)
            .overlay(alignment: .bottom) {
                // The fade says "more below" on a list; Curve's zone is a fixed
                // graph and would only lose its bottom corner to it.
                if chrome.selectedGroup != .curve || chrome.curveMode == .region {
                    LinearGradient(
                        colors: [theme.tools.panelSolid.opacity(0), theme.tools.panelSolid],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: EditorLayoutMetrics.editorParamZoneFadeHeight)
                    .allowsHitTesting(false)
                }
            }
            .clipShape(slab)

            groupStripRow(controller)
                .frame(height: EditorLayoutMetrics.editorGroupStripHeight)
            // Bare home-indicator zone: the wheel above takes only horizontal
            // swipes, so the system's vertical bottom-edge gesture never fights it.
            Color.clear.frame(height: EditorLayoutMetrics.editorPanelSafeAreaInset)
        }
        .frame(height: height)
        .background(theme.tools.panelSolid, in: slab)
        .environment(\.editorUsesPanelStyle, true)
    }

    /// The target strip — which area of the photo the controls act on — shows only
    /// where there is one to pick: Grade's tonal region. (Mask keeps its own list /
    /// detail panels for now.)
    private func panelHasTargetStrip(_ controller: PhotoEditorController) -> Bool {
        // The Edit list carries each group's strip under its label.
        if Self.showsEditList(chrome) { return false }
        return switch chrome.selectedGroup {
        case .grade, .presets: true
        // The band swatches pick an HSL band; the B&W Mix lists all eight.
        case .colorMix: !controller.isBlackAndWhite
        case .pointColor: !controller.pointColors.isEmpty && !controller.isBlackAndWhite
        case .mask: !EditorMaskPhonePanel.showsChooser(controller: controller, chrome: chrome)
        case .markup: !EditorMarkupPhonePanel.showsChooser(controller: controller, chrome: chrome)
            && chrome.colorPalette == nil
        default: false
        }
    }

    private func targetStrip(_ controller: PhotoEditorController) -> some View {
        targetStrip(for: chrome.selectedGroup, controller: controller)
    }

    @ViewBuilder
    private func targetStrip(
        for group: EditorGroup,
        controller: PhotoEditorController
    ) -> some View {
        switch group {
        case .grade:
            EditorGradeRegionStrip(controller: controller, chrome: chrome)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .colorMix:
            EditorColorMixBandPicker(
                selection: chrome.sidebarMixBand,
                editedBands: EditorColorMixerSection.editedBands(of: controller),
                showsEditedMarks: false,
                rowHeight: EditorLayoutMetrics.editorTargetStripHeight
            ) { band in
                chrome.sidebarMixBand = band
            }
            .padding(.horizontal, EditorStripLayout.horizontalInset)
        case .pointColor:
            EditorPointColorStrip(controller: controller, chrome: chrome)
        case .presets:
            EditorPresetSourceStrip(chrome: chrome)
        case .mask:
            EditorMaskTopRow(controller: controller, chrome: chrome, rename: { presentRename(controller) })
        case .markup:
            EditorLayerTopRow(
                controller: controller,
                chrome: chrome,
                rename: { presentLayerRename(controller) },
                replaceImage: { isImagePickerPresented = true },
                saveSignature: {
                    signatureName = defaultSignatureName(controller)
                    isSignatureNamePresented = true
                }
            )
        default:
            EmptyView()
        }
    }

    // MARK: Back / Save (group-strip ends)

    /// Back: a chevron on the leading end of the group strip, discard-guarded
    /// when the session has changes.
    ///
    /// 38 is the phone's strip size. On a wide screen Back and Save move up into
    /// the command band, where the circles beside them are 44 — so the caller
    /// passes the band's own size rather than leaving two neighbours six points
    /// apart, both of them under the 44pt minimum.
    private func backButton(_ controller: PhotoEditorController, side: CGFloat = 38, coverHit: Bool = false) -> some View {
        Button {
            if hasUnsavedWork {
                isDiscardConfirmationPresented = true
            } else {
                dismiss()
            }
        } label: {
            IconDisc("chevron.backward", side: side, font: EditorTheme.font(.headline, weight: .semibold),
                     fill: theme.tools.trackChip)
                .bandHitShape(coverHit ? .disc : nil)
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityLabel("Back")
    }

    /// Save (✓): the one accent control on the screen, a filled circle on the
    /// trailing end of the group strip (42) or of the command band (the band's
    /// own size). Commits a draft crop first, then opens the save sheet.
    /// `growsHitTarget` gives the disc a 44×44 target without redrawing it —
    /// only where nothing sits within 4pt of it (the Duo cover's column).
    @ViewBuilder
    private func saveButton(_ controller: PhotoEditorController, side: CGFloat = 42, growsHitTarget: Bool = false) -> some View {
        if isFileCopy {
            fileSaveStatus(controller, side: side, growsHitTarget: growsHitTarget)
        } else {
            librarySaveButton(controller, side: side, growsHitTarget: growsHitTarget)
        }
    }

    private func librarySaveButton(_ controller: PhotoEditorController, side: CGFloat, growsHitTarget: Bool) -> some View {
        Button {
            // Save inside a tool is ✓ and then the sheet (FS-03.13a §3).
            if !chrome.isWideLayout,
               EditorTool.tool(for: chrome.selectedGroup).isSession || chrome.selectedGroup == .curve {
                applyTool(in: controller)
            }
            controller.commitCropSession()
            presentSave(controller)
        } label: {
            if chrome.isWideLayout {
                // A word, not a slab. The panel's old Save was 240×50 of accent
                // sitting beside a photograph whose colour the user is judging;
                // the pill says the same thing in 32pt and lets the picture be
                // the brightest thing on screen.
                Text(saveTitle)
                    .font(EditorTheme.pillLabel)
                    .foregroundStyle(.black)
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .frame(height: EditorLayoutMetrics.editorPrimaryButtonHeight)
                    .frame(maxWidth: EditorLayoutMetrics.editorPrimaryButtonMaxWidth)
                    .background(theme.accent, in: Capsule())
                    .unlockDot(savingNeedsUnlock)
            } else {
                let disc = IconDisc("checkmark", side: side, font: EditorTheme.font(.headline, weight: .bold),
                                    glyph: .black, fill: theme.accent)
                    .unlockDot(savingNeedsUnlock)
                if growsHitTarget {
                    disc.minimumHitTarget(drawnSide: side)
                } else {
                    disc.contentShape(Circle())
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(controller.isLoading || controller.isSaving)
        .hoverEffect(.lift)
        .accessibilityLabel(saveTitle)
    }

    // MARK: File copy autosave (FS-19.02 §8)

    private var isFileCopy: Bool { origin.fileCopy != nil }

    private var revertMessage: String {
        isFileCopy
            ? String(localized: "This throws away every edit saved to this photo. The file itself was never changed.")
            : String(localized: "This throws away every edit saved to this photo, including edits made in Photos.")
    }

    /// A file copy goes back to no recipe and stays open; a library asset
    /// is reverted in Photos and the editor closes.
    private func revertToOriginal() {
        if isFileCopy {
            controller?.reset()
            flushAutosave()
        } else {
            controller?.revertToOriginal { dismiss() }
        }
    }

    /// Where Save sits on a file copy: a quiet status, never accent — there
    /// is nothing to commit. Its menu says why and holds Revert to Original.
    private func fileSaveStatus(_ controller: PhotoEditorController, side: CGFloat, growsHitTarget: Bool) -> some View {
        let isEdited = !controller.recipe.isIdentity
        // The words and the lock only once locked; while the purchase is
        // read the edit waits quietly (it is written the moment it allows).
        let isHeld = hasHeldFileEdit && savingNeedsUnlock
        let status = isHeld
            ? UnlockCopy.editedNotSaved
            : isEdited
            ? OpenCopy.autosavedLabel
            : String(localized: "Original", comment: "Editor toolbar: a file photo with no edits")
        return Menu {
            if isHeld {
                // FS-27 §3.2 (row 29f): held, not written; Save asks first.
                Text(verbatim: UnlockCopy.sentence(.savingEdits, device: UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone))
                Button {
                    unlockHeldFileEdit()
                } label: {
                    Label(String(localized: "Save", comment: "Editor: the save button"), systemImage: "lock")
                }
            } else {
                Text("Saved as you edit. The file itself never changes.")
            }
            Button {
                saveFileCopy()
            } label: {
                Label(String(localized: "Save as Copy", comment: "Editor: write the edited photo as a new file beside the original"),
                      systemImage: "plus.square.on.square")
            }
            .disabled(!isEdited || controller.isSaving)
            Button(role: .destructive) {
                isRevertConfirmationPresented = true
            } label: {
                Label("Revert to Original", systemImage: "arrow.uturn.backward")
            }
            .disabled(!isEdited)
        } label: {
            if chrome.isWideLayout {
                Label(status, systemImage: isHeld ? "lock.fill" : "checkmark")
                    .font(EditorTheme.pillLabel)
                    .foregroundStyle(isEdited ? .white : theme.tools.secondaryText)
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .frame(height: EditorLayoutMetrics.editorPrimaryButtonHeight)
                    .background(theme.tools.trackChip, in: Capsule())
            } else {
                let disc = IconDisc("checkmark", side: side, font: EditorTheme.font(.headline, weight: .semibold),
                                    glyph: isEdited ? .white : theme.tools.secondaryText,
                                    fill: theme.tools.trackChip)
                    .unlockDot(isHeld)
                if growsHitTarget {
                    disc.minimumHitTarget(drawnSide: side)
                } else {
                    disc.contentShape(Circle())
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(controller.isLoading)
        .hoverEffect(.lift)
        .accessibilityLabel(status)
    }

    /// `‹name› (edited).jpg` next to the file; the banner names it.
    private func saveFileCopy() {
        guard let file = origin.fileCopy, let controller else { return }
        let access = dependencies.access
        guard !controller.isSaving else { return }
        Task {
            await access.runPaid(.editorSaveAsCopy, session: gateSession, present: { unlockRequest = $0 }) {
                gateSession?.observe(access.state)
                flushAutosave()
                guard let name = await controller.saveFileCopy(of: file.url) else { return }
                dependencies.banner.show(String(localized: "Saved \(name) next to the original.",
                                                comment: "Editor banner after Save as Copy on a file photo"))
            }
        }
    }

    /// Writes a file copy's recipe once the edit has settled for half a
    /// second — a slider drag is one write, not sixty.
    private func scheduleAutosave(_ recipe: PhotoEditRecipe) {
        guard isFileCopy, let controller, !controller.isLoading else { return }
        autosaveTask?.cancel()
        autosaveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            writeAutosave(recipe)
        }
    }

    private func flushAutosave() {
        autosaveTask?.cancel()
        autosaveTask = nil
        guard isFileCopy, let controller, !controller.isLoading else { return }
        writeAutosave(controller.recipe)
    }

    /// A file photo's recipe is its saved edit (FS-19.02 §8): after the free
    /// week it is held in the editor, not written (FS-27 §3.2, row 29f).
    private var hasHeldFileEdit: Bool {
        guard isFileCopy, holdsFileWrites, let controller, !controller.recipe.isIdentity else { return false }
        let last = autosavedRecipe ?? controller.recalledRecipe ?? .identity
        return controller.recipe != last && !(controller.recipe.isIdentity && last.isIdentity)
    }

    /// `Edited · Not Saved` tapped: the Unlock sheet, and the held edit
    /// written after a purchase.
    private func unlockHeldFileEdit(thenLeave: Bool = false) {
        let access = dependencies.access
        Task {
            await access.runPaid(.editorSave, session: gateSession, present: { unlockRequest = $0 }) {
                gateSession?.observe(access.state)
                flushAutosave()
                if thenLeave { dismiss() }
            }
        }
    }

    private func writeAutosave(_ recipe: PhotoEditRecipe) {
        // Held after the free week — except going back to the original,
        // which is free (FS-27 §3.1 Revert to Original).
        guard let file = origin.fileCopy, !holdsFileWrites || recipe.isIdentity else { return }
        let last = autosavedRecipe ?? controller?.recalledRecipe ?? .identity
        // Opening the photo is not an edit: nothing to write.
        guard recipe != last, !(recipe.isIdentity && last.isIdentity) else { return }
        do {
            try PhotoRecipeStore(database: dependencies.database).save(recipe, photoId: file.photoId)
            autosavedRecipe = recipe
        } catch {
            controller?.showError(error.localizedDescription)
            return
        }
        // The sidecars beside the file carry the recipe on (FS-19.02 §5).
        let queue = dependencies.sidecarQueue
        Task { await queue.schedule([file.photoId]) }
    }

    /// The panel for whichever group the phone layout has open.
    @ViewBuilder
    private func toolPanel(_ controller: PhotoEditorController) -> some View {
        if Self.showsEditList(chrome) {
            EditorEditList(
                controller: controller,
                chrome: chrome,
                content: { group in
                    group == .curve
                        ? AnyView(curveRow(controller))
                        : AnyView(toolPanelContent(for: group, controller: controller, isScrollable: false))
                },
                strip: { group in editListStrip(group, controller: controller) },
                onTopGroupChange: { group in
                    // Curve is a row of the list here; its graph opens only
                    // from Edit Curve.
                    guard group != .curve, chrome.selectedGroup != group else { return }
                    chrome.selectedGroup = group
                    if controller.selectedTool != group.tool { controller.selectedTool = group.tool }
                },
                headerTrailing: { group in
                    guard groupHasEdits(group, controller: controller) else { return nil }
                    return AnyView(groupResetButton(group, controller: controller))
                }
            )
        } else if chrome.selectedGroup == .cropGeometry, !chrome.isWideLayout {
            EditorTransformList(chrome: chrome) { section in
                section == .geometry
                    ? AnyView(EditorAdjustmentGroupsView(
                        controller: controller,
                        chrome: chrome,
                        groups: catalogGroups(for: .geo, controller: controller),
                        isScrollable: false
                    ))
                    : AnyView(EditorTransformSectionView(controller: controller, chrome: chrome, section: section))
            }
        } else {
            toolPanelContent(for: chrome.selectedGroup, controller: controller)
        }
    }

    /// The phone shows Edit as one list (FS-03.13b §1) for every group in
    /// it; Curve is a row of it whose Edit Curve opens the Curve tool.
    static func showsEditList(_ chrome: EditorChromeModel) -> Bool {
        !chrome.isWideLayout && chrome.selectedGroup != .curve
            && EditorEditIndex.groups.contains(chrome.selectedGroup)
    }

    /// A group's strip inside the list, under its label: the HSL bands, the
    /// picked colours, the tonal regions.
    private func editListStrip(_ group: EditorGroup, controller: PhotoEditorController) -> AnyView? {
        switch group {
        case .colorMix where !controller.isBlackAndWhite,
             .grade:
            return AnyView(targetStrip(for: group, controller: controller))
        case .pointColor where !controller.pointColors.isEmpty && !controller.isBlackAndWhite:
            return AnyView(targetStrip(for: group, controller: controller))
        default:
            return nil
        }
    }

    /// Curve as a row of the Edit list: its name, the four channel dots, and
    /// Edit Curve (FS-03.13b §2).
    private func curveRow(_ controller: PhotoEditorController) -> some View {
        HStack(spacing: 10) {
            Text("Curve")
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.secondaryText)
            HStack(spacing: 4) {
                ForEach([Color.white, .red, .green, .blue], id: \.self) { color in
                    Circle().fill(color).frame(width: 8, height: 8)
                }
            }
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            Button("Edit Curve") { selectGroup(.curve, in: controller) }
                .buttonStyle(EditorChipButtonStyle(isSelected: false))
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(height: EditorLayoutMetrics.editorPanelRowHeight)
    }

    /// One group's controls. Takes the group explicitly rather than reading
    /// `chrome.selectedGroup`, because the wide-screen sidebar draws several
    /// groups at once and only one of them is the selected one.
    @ViewBuilder
    private func toolPanelContent(
        for group: EditorGroup,
        controller: PhotoEditorController,
        isScrollable: Bool? = nil
    ) -> some View {
        switch group {
        case .light, .effects, .detail, .optics, .geo:
            adjustmentContent(group, controller: controller, isScrollable: isScrollable)
        case .curve:
            EditorCurvePanel(controller: controller, chrome: chrome)
        case .calibration:
            EditorCalibrationSection(controller: controller, chrome: chrome)
        case .lensBlur:
            EditorLensBlurSection(controller: controller, chrome: chrome)
        case .color:
            colorContent(controller, isScrollable: isScrollable)
        case .colorMix:
            EditorColorMixerSection(controller: controller, chrome: chrome)
        case .pointColor:
            EditorPointColorSection(controller: controller, chrome: chrome)
        case .grade:
            EditorColorGradingSection(controller: controller, chrome: chrome)
        case .presets:
            EditorFiltersPanel(
                controller: controller,
                chrome: chrome,
                lookPresets: dependencies.lookPresets,
                luts: dependencies.importedLUTs,
                saveLook: {
                    lookName = dependencies.lookPresets.suggestedName()
                    isSaveLookPresented = true
                },
                lookExchange: dependencies.lookExchange,
                scrolls: isScrollable ?? !chrome.isWideLayout
            )
        case .markup where !chrome.isWideLayout:
            EditorMarkupPhonePanel(
                controller: controller,
                chrome: chrome,
                addText: { startTextEntry(controller, isNew: true) },
                addImage: { isImagePickerPresented = true },
                startDrawing: { ink in startDrawing(controller, ink: ink, newLayer: true) },
                openSignatures: { isSignatureLibraryPresented = true },
                layerRows: {
                    if controller.selectedOverlay?.kind == .drawing {
                        return AnyView(EditorDrawRows(session: drawSession, controller: controller, chrome: chrome))
                    }
                    return AnyView(
                        EditorTextDetailPanel(
                            controller: controller,
                            chrome: chrome,
                            editText: { startTextEntry(controller, isNew: false) },
                            pickFont: { isFontPickerPresented = true },
                            replaceImage: { isImagePickerPresented = true },
                            saveSignature: {
                                signatureName = defaultSignatureName(controller)
                                isSignatureNamePresented = true
                            }
                        )
                    )
                }
            )
        case .markup:
            // The detail panel shows only when explicitly opened. A merely selected
            // layer keeps the list up and is moved / resized / rotated on the photo.
            if !controller.showsOverlayDetail || controller.selectedOverlay == nil {
                EditorTextPanel(
                    controller: controller,
                    chrome: chrome,
                    addText: { startTextEntry(controller, isNew: true) },
                    addImage: { isImagePickerPresented = true },
                    addShape: { controller.addShapeOverlay($0) },
                    addMagnifier: { controller.addMagnifierOverlay() },
                    startDrawing: { startDrawing(controller) },
                    openPresets: { isSignatureLibraryPresented = true }
                )
            } else {
                EditorTextDetailPanel(
                    controller: controller,
                    chrome: chrome,
                    editText: { startTextEntry(controller, isNew: false) },
                    pickFont: { isFontPickerPresented = true },
                    replaceImage: { isImagePickerPresented = true },
                    saveSignature: {
                        signatureName = defaultSignatureName(controller)
                        isSignatureNamePresented = true
                    }
                )
            }
        case .cropGeometry:
            EditorCropPanel(controller: controller)
        case .heal:
            EditorHealPanel(controller: controller)
        case .mask where !chrome.isWideLayout:
            EditorMaskPhonePanel(
                controller: controller,
                chrome: chrome,
                rename: { presentRename(controller) }
            )
            .environment(\.editMaskCurve, EditMaskCurveAction {
                controller.curveTargetMaskID = controller.selectedMaskID
                selectGroup(.curve, in: controller)
            })
        case .mask:
            if controller.editingMaskAdjustments {
                EditorMaskDetailPanel(
                    controller: controller,
                    chrome: chrome,
                    rename: { presentRename(controller) }
                )
                .environment(\.editMaskCurve, EditMaskCurveAction {
                    controller.curveTargetMaskID = controller.selectedMaskID
                    selectGroup(.curve, in: controller)
                })
            } else {
                EditorMaskListPanel(
                    controller: controller,
                    chrome: chrome,
                    rename: { presentRename(controller) }
                )
            }
        }
    }

    /// The rows for one adjustment-style group. Light / Color / Effects / Detail
    /// map onto the existing catalog groups; Optics and Geo have no parameters yet
    /// (parity work lands later) so they show a placeholder rather than an empty
    /// list.
    @ViewBuilder
    private func adjustmentContent(
        _ group: EditorGroup,
        controller: PhotoEditorController,
        isScrollable: Bool? = nil
    ) -> some View {
        let groups = catalogGroups(for: group, controller: controller)
        if groups.isEmpty {
            placeholderContent(group)
        } else if group == .optics {
            // The profile first: it is the correction the other two sliders
            // clean up after, and Lightroom lists it first for that reason.
            VStack(spacing: 0) {
                EditorLensProfileSection(controller: controller)
                EditorAdjustmentGroupsView(
                    controller: controller,
                    chrome: chrome,
                    // The section above owns the Lens Correction switch.
                    groups: groups.map { group in
                        EditorAdjustmentGroup(
                            id: group.id,
                            title: group.title,
                            kinds: group.kinds.filter { $0 != .lensCorrection }
                        )
                    },
                    isScrollable: isScrollable
                )
            }
        } else if group == .geo {
            // Upright sits above the sliders, the way Lightroom orders them:
            // it is the thing that sets those sliders, so reading it after
            // them is reading the answer before the question.
            VStack(spacing: 0) {
                EditorUprightRow(controller: controller)
                EditorAdjustmentGroupsView(
                    controller: controller,
                    chrome: chrome,
                    groups: groups,
                    isScrollable: isScrollable
                )
            }
        } else {
            EditorAdjustmentGroupsView(
                controller: controller,
                chrome: chrome,
                groups: groups,
                isScrollable: isScrollable
            )
        }
    }

    private func catalogGroups(
        for group: EditorGroup,
        controller: PhotoEditorController
    ) -> [EditorAdjustmentGroup] {
        let all = EditorAdjustmentCatalog.groups(
            isRAWSource: controller.isRAWSource,
            scope: .global,
            hasDepth: controller.hasDepthSource
        )
        let ids: [EditorAdjustmentGroup.Identity]
        switch group {
        case .light: ids = [.light]
        case .color: ids = [.color]
        case .effects: ids = [.effects]
        case .detail: ids = controller.isRAWSource ? [.detail, .raw] : [.detail]
        case .optics: ids = [.lensProfile, .lensManual, .optics]
        case .geo: ids = [.geo]
        default: ids = []
        }
        return ids.compactMap { id in all.first { $0.id == id } }
    }

    private func placeholderContent(_ group: EditorGroup) -> some View {
        VStack(spacing: 8) {
            Image(systemName: group == .optics ? "camera.aperture" : "grid")
                .font(EditorTheme.font(size: 24))
                .foregroundStyle(theme.tools.dimText)
            Text("\(group.title) — coming soon")
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The Color group: the base Temp / Tint / Vibrance / Saturation rows. The HSL
    /// mixer is now its own nav chip (`.colorMix`), not a sub-view reached from a
    /// row here.
    private func colorContent(
        _ controller: PhotoEditorController,
        isScrollable: Bool? = nil
    ) -> some View {
        EditorAdjustmentGroupsView(
            controller: controller,
            chrome: chrome,
            groups: catalogGroups(for: .color, controller: controller),
            isScrollable: isScrollable
        )
    }

    /// The group-strip tier: `[Back] [wheel] [Save]`. The wheel is a snap picker
    /// whose centred chip is the open group; Back and Save flank it. Padding 10,
    /// gap 8, per Turn 31 §4.
    private func groupStripRow(_ controller: PhotoEditorController) -> some View {
        // The six tools (FS-03.13a §4) — Back and Save moved up to the band.
        EditorToolBar(
            current: EditorTool.tool(for: chrome.selectedGroup),
            sessionTitle: chrome.selectedGroup == .curve ? "Curve" : nil,
            select: { tool in selectTool(tool, in: controller) },
            cancel: { cancelTool(in: controller) },
            apply: { applyTool(in: controller) }
        )
        .frame(height: EditorLayoutMetrics.editorGroupStripHeight)
    }

    /// Presets and Edit switch in place; the other four open a session.
    private func selectTool(_ tool: EditorTool, in controller: PhotoEditorController) {
        let current = EditorTool.tool(for: chrome.selectedGroup)
        guard tool != current else { return }
        selectGroup(tool.group(editListGroup: chrome.editListGroup), in: controller)
    }

    /// ✓: the tool's work stays, back to Edit (FS-03.13a §5).
    private func applyTool(in controller: PhotoEditorController) {
        if chrome.selectedGroup == .curve {
            controller.applyCurveSession()
            leaveCurve(controller)
            return
        }
        selectGroup(EditorTool.edit.group(editListGroup: chrome.editListGroup), in: controller)
    }

    /// ✕: the recipe and the history as they were when the tool opened —
    /// asking first once the tool has changed anything (FS-03.13a §5).
    private func cancelTool(in controller: PhotoEditorController) {
        let isCurve = chrome.selectedGroup == .curve
        if isCurve ? controller.curveHasChanges : controller.stageHasChanges {
            pendingToolCancel = isCurve ? "Curve" : EditorTool.tool(for: chrome.selectedGroup).title
        } else {
            discardTool(in: controller)
        }
    }

    private func discardTool(in controller: PhotoEditorController) {
        if chrome.selectedGroup == .curve {
            controller.cancelCurveSession()
            leaveCurve(controller)
            return
        }
        let isCrop = chrome.selectedGroup == .cropGeometry
        controller.restoreStageEntry()
        selectGroup(EditorTool.edit.group(editListGroup: chrome.editListGroup), in: controller, discardingCrop: isCrop)
    }

    /// Out of the Curve tool: a mask's curve goes back to that mask, the
    /// photo's to the Edit list at the Curve row (FS-03.13b §2).
    private func leaveCurve(_ controller: PhotoEditorController) {
        if controller.curveTargetMaskID != nil {
            selectGroup(.mask, in: controller)
        } else {
            chrome.editListGroup = .curve
            selectGroup(.light, in: controller)
        }
    }

    private func undoToastView(
        _ controller: PhotoEditorController,
        toast: EditorChromeModel.UndoToast
    ) -> some View {
        HStack(spacing: 8) {
            Text(toast.message)
                .font(EditorTheme.font(.body).monospacedDigit())
                .foregroundStyle(.white)
            Hairline(.toolRule, axis: .vertical)
                .frame(height: 18)
            Button("Undo") {
                controller.undo()
                chrome.dismissUndoToast()
            }
            .font(EditorTheme.font(.body, weight: .semibold))
            .foregroundStyle(.white)
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(height: AppTheme.Size.minTouch)
        .editorGlass(cornerRadius: AppTheme.Radius.xl)
    }

    /// Switch the panel to a nav group and put the controller in the matching tool.
    /// The six adjustment groups all sit on the global `.adjust` tool and differ
    /// only in which rows `toolPanel` shows.
    private func selectGroup(
        _ group: EditorGroup,
        in controller: PhotoEditorController,
        discardingCrop: Bool = false
    ) {
        chrome.isEyedropperActive = false
        // A cancelled hold-to-compare must not follow the user into the next
        // tool. See `stageContextMenu`.
        controller.showsOriginal = false
        // Inside the phone's Edit list a chip scrolls the list to its group.
        if !chrome.isWideLayout, group != .curve, EditorEditIndex.groups.contains(group),
           Self.showsEditList(chrome) {
            chrome.editListScrollRequest = group
        }
        // 30c has no crop Done: the crop stays live and is committed when its tab is
        // left (or when the edit is saved). Switching to any other group is that
        // moment. Leaving via Save commits too, so a double commit is harmless.
        if chrome.selectedGroup == .cropGeometry, group != .cropGeometry {
            // `discardingCrop` is the repeat-tap on the rail's Crop stop, which
            // the rail advertises as the way out that does not apply the frame.
            // It used to advertise it and then commit anyway — the claim was in
            // the comment and in `spec.md`, and nothing implemented it.
            if discardingCrop {
                controller.cancelCropSession()
            } else {
                controller.commitCropSession()
            }
        }
        // Zoom is state the user built up by hand, and only Crop needs it gone —
        // the crop frame is laid out against the fitted photo. It used to reset
        // on *every* group change, which in the wide layout is on the path of
        // every rail tap, every accordion header and every Color segment: pinch
        // to 400% to judge sharpening, reach for Detail, lose the eyelash.
        if group == .cropGeometry || chrome.selectedGroup == .cropGeometry {
            chrome.resetZoom()
        }
        if group != .cropGeometry {
            chrome.isStraightenToolOn = false
        }
        // A mask's Edit Curve lasts as long as the curve editor is open.
        if chrome.selectedGroup == .curve, group != .curve {
            controller.curveTargetMaskID = nil
        }
        // A stage mode is a session with a way out: snapshot on the way in so
        // Cancel has somewhere to return to, and drop the snapshot on the way
        // out so Apply's work is not still pending a rewind.
        if [EditorGroup.cropGeometry, .heal, .mask, .markup].contains(group) {
            controller.beginStageSession()
        } else if group == .curve, controller.curveTargetMaskID != nil {
            // A mask's Edit Curve opens inside the Mask tool: its entry stays
            // for the Mask's own ✕.
        } else {
            controller.clearStageEntry()
        }
        // The phone's Curve is a tool of its own (FS-03.13b §2); leaving it
        // any other way than ✕ keeps what it did.
        if group == .curve, !chrome.isWideLayout {
            controller.beginCurveSession()
        } else if group != .curve {
            controller.applyCurveSession()
        }
        withAnimation(EditorTheme.animation) {
            chrome.selectedGroup = group
        }
        switch group {
        case .light, .curve, .color, .colorMix, .effects, .lensBlur, .detail, .optics, .geo, .calibration:
            controller.editGlobalAdjustments()
            // The graph carries the histogram behind its curve; the card
            // would say it twice.
            if group == .curve {
                chrome.collapseHistogram()
            }
        case .mask:
            controller.selectedTool = .masks
            controller.scheduleRender()
        case .markup:
            // Always at the list level on arrival: a layer left selected from a
            // previous visit would hand the photo's gestures to it before the user
            // has said which layer they mean.
            controller.selectOverlay(nil)
            controller.selectedTool = .markup
            controller.closeSelectedMaskAdjustments()
        case .heal:
            controller.selectOverlay(nil)
            controller.closeSelectedMaskAdjustments()
            controller.selectedTool = .heal
        case .pointColor, .grade, .cropGeometry, .presets:
            controller.selectedTool = group.tool
            controller.selectOverlay(nil)
            controller.closeSelectedMaskAdjustments()
        }
    }

    /// Loads the current drawing into the canvas and enters the draw sub-mode. Zoom
    /// is reset so canvas points map straight to the fitted photo rect.
    private func startDrawing(
        _ controller: PhotoEditorController,
        ink: EditorDrawInk? = nil,
        newLayer: Bool = false
    ) {
        chrome.resetZoom()
        if let ink { drawSession.ink = ink; drawSession.mode = .draw }
        if newLayer, !chrome.isWideLayout {
            controller.addDrawingLayer()
        } else if newLayer {
            controller.selectOverlay(nil)
        }
        controller.beginDrawing()
        drawSession.load(data: controller.drawingData)
        armStrokeCommits(controller)
    }

    /// Phone: every finished stroke is written into the layer at once, one undo
    /// step each (FS-05.01 §4) — there is no Done.
    private func armStrokeCommits(_ controller: PhotoEditorController) {
        guard !chrome.isWideLayout else {
            drawSession.onStrokeCommitted = nil
            return
        }
        drawSession.onStrokeCommitted = { [weak controller, drawSession] in
            guard let controller, controller.isEditingDrawing else { return }
            let data = drawSession.drawing.dataRepresentation()
            guard data != (controller.drawingData ?? Data()) || !drawSession.isEmpty else { return }
            controller.commitDrawing(
                data: drawSession.isEmpty ? Data() : data,
                canvasSize: drawSession.canvasSize,
                endsSession: false
            )
        }
    }

    /// Phone: a selected drawing layer *is* drawing mode; selecting anything else,
    /// or leaving Markup, ends it. Undo that rewrites the layer reloads the canvas.
    private func syncDrawing(_ controller: PhotoEditorController) {
        guard !chrome.isWideLayout else { return }
        let selected = controller.selectedOverlay
        if chrome.selectedGroup == .markup, let selected, selected.kind == .drawing {
            if !controller.isEditingDrawing || controller.editingDrawingLayerID != selected.id {
                chrome.resetZoom()
                controller.beginDrawing()
                drawSession.load(data: controller.drawingData)
                armStrokeCommits(controller)
            } else if (controller.drawingData ?? Data()) != (drawSession.isEmpty ? Data() : drawSession.drawing.dataRepresentation()) {
                drawSession.load(data: controller.drawingData)
            }
        } else if controller.isEditingDrawing {
            drawSession.onStrokeCommitted = nil
            controller.endDrawing()
        }
    }

    private func presentLayerRename(_ controller: PhotoEditorController) {
        renameText = controller.selectedOverlay?.name ?? ""
        isLayerRenamePresented = true
    }

    /// Names a new signature after what it says, so the library is browsable
    /// without applying every entry.
    private func defaultSignatureName(_ controller: PhotoEditorController) -> String {
        let firstText = controller.recipe.overlays
            .first { $0.kind == .text && !$0.text.isEmpty }
            .map { controller.resolvedText(for: $0) }
            .map { $0.replacingOccurrences(of: "\n", with: " ") }
        guard let firstText, !firstText.isEmpty else { return "Signature" }
        return String(firstText.prefix(40))
    }

    private func presentRename(_ controller: PhotoEditorController) {
        renameText = controller.selectedMask?.name ?? ""
        isRenamePresented = true
    }
}

private struct PhotoEditorSaveSheet: View {
    @Environment(\.theme) private var theme
    /// Accessibility sizes stack the footer: capsules in a row overflow.
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The footer row, or a column at accessibility sizes.
    private var footerLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: AppTheme.Spacing.md))
            : AnyLayout(HStackLayout(alignment: .center, spacing: AppTheme.Spacing.md))
    }
    @Environment(\.dismiss) private var dismiss
    @Bindable var controller: PhotoEditorController
    /// "DSCF4127.RAF · Photos Library" under the iPad sheet's title.
    var subtitle: String?
    /// The iPad frame's card layout (decided by the presenter, which knows
    /// the window; inside a form sheet the size class can read compact).
    var usesCards = false
    /// Photos in this run carrying edits. Zero for a single-photo session, which
    /// hides the batch row entirely.
    var pendingCount: Int = 0
    /// Starts a batch write: format, what a copy keeps, and whether it copies
    /// rather than overwrites.
    var saveAll: ((PhotoOutputFormat, MetadataLevel, Bool) -> Void)?
    let onFinished: () -> Void

    /// Defaults to JPEG: it is the format that always works, and making every save
    /// start with a format decision was friction for no benefit.
    @State private var format: PhotoOutputFormat? = .jpeg
    /// What a copy keeps; starts at the Settings default (FS-08.06 §4).
    @State private var copyMetadata = MetadataLevel.sharingDefault()

    /// The iPad's Save Edit (board `IP12_Save`, FS-21 AC-34): a 600pt sheet
    /// of two cards and a button row, not the phone's grouped list. The Duo
    /// and accessibility text sizes keep the list, which scrolls.
    static func usesCards(isPad: Bool, isRegular: Bool, isDuoInner: Bool, isAccessibilitySize: Bool) -> Bool {
        isPad && isRegular && !isDuoInner && !isAccessibilitySize
    }

    var body: some View {
        if usesCards {
            cardBody
        } else {
            listBody
        }
    }

    private func saveChanges() {
        guard let format else { return }
        Task {
            await controller.saveChanges(format: format)
            if controller.savedAssetID != nil { onFinished() }
        }
    }

    private func saveCopy() {
        guard let format else { return }
        Task {
            await controller.saveCopy(format: format, metadata: copyMetadata)
            if controller.savedAssetID != nil { onFinished() }
        }
    }

    private var canSaveChanges: Bool {
        format != nil && controller.asset?.canPerform(.content) == true
    }

    /// Title · Format · Save Changes card · Save Copy card · [batch card] ·
    /// Cancel … Save Copy · Save Changes. Return saves changes, Esc cancels.
    private var cardBody: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.lg) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Save Edit")
                            .font(.title3.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                        HStack(spacing: AppTheme.Spacing.xl) {
                            Text("Format")
                                .accessibilityHidden(true)
                            Picker("Format", selection: $format) {
                                Text("JPEG").tag(PhotoOutputFormat.jpeg as PhotoOutputFormat?)
                                Text("HEIC").tag(PhotoOutputFormat.heic as PhotoOutputFormat?)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                        }
                        if format == .heic, !controller.supportsHEICEditOutput {
                            Label(
                                "Photos doesn't support an HEIC edited version of this photo. ShotDex will save a maximum-quality JPEG.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        }
                        Text("Full resolution at maximum quality. If Photos doesn't support HEIC for this photo, ShotDex falls back to JPEG and tells you.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    saveCard(title: "Save Changes", systemImage: "square.and.arrow.down") {
                        Text("Save Changes keeps everything — the photo's date, location and metadata — and is non-destructive: Photos keeps the original and ShotDex reopens this photo with the saved crop, sliders and masks. A Live Photo keeps its motion.")
                            .foregroundStyle(.secondary)
                    }
                    saveCard(title: "Save as Copy", systemImage: "plus.square.on.square") {
                        HStack(spacing: AppTheme.Spacing.lg) {
                            Text("Metadata")
                                .foregroundStyle(.primary)
                                .accessibilityHidden(true)
                            Picker("Metadata", selection: $copyMetadata) {
                                ForEach(MetadataLevel.allCases, id: \.self) { level in
                                    Text(level.title).tag(level)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                        }
                        Text("A new still photo with the metadata you choose. No Location also leaves the copy's place empty in Photos; No Metadata dates it today.")
                            .foregroundStyle(.secondary)
                    }
                    if pendingCount > 1, let saveAll {
                        saveCard(title: "Save Changes to \(pendingCount) Photos", systemImage: "square.and.arrow.down.on.square") {
                            Text("Writes every photo in this run that has edits. One that fails keeps its edits so you can try it again.")
                                .foregroundStyle(.secondary)
                            HStack(spacing: AppTheme.Spacing.md) {
                                Button("Save Changes to \(pendingCount) Photos") {
                                    guard let format else { return }
                                    saveAll(format, .all, false)
                                }
                                Button("Save \(pendingCount) Copies") {
                                    guard let format else { return }
                                    saveAll(format, copyMetadata, true)
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(format == nil)
                        }
                    }
                }
                .padding(AppTheme.Spacing.xxl)
            }
            Hairline()
            footerLayout {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.primaryAction(.secondary))
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: AppTheme.Spacing.md)
                Button("Save as Copy") { saveCopy() }
                    .buttonStyle(.primaryAction(.secondary))
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .disabled(format == nil)
                Button("Save Changes") { saveChanges() }
                    .buttonStyle(.primaryAction)
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSaveChanges)
            }
            .padding(.horizontal, AppTheme.Spacing.xxl)
            .padding(.vertical, AppTheme.Spacing.lg)
        }
        .disabled(controller.isSaving)
        .overlay {
            if controller.isSaving {
                ZStack {
                    theme.scrim.ignoresSafeArea()
                    ProgressView("Rendering full resolution…").progressTint(.tool)
                        .padding(AppTheme.Spacing.xl)
                        .glassBackground(RoundedRectangle.app(AppTheme.Radius.lg))
                }
            }
        }
    }

    private func saveCard<Content: View>(
        title: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            Label {
                Text(title).font(.headline)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(theme.accent)
            }
            .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                content()
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppTheme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.raised, in: RoundedRectangle.app(AppTheme.Radius.lg))
        .accessibilityElement(children: .contain)
    }

    private var listBody: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Format", selection: $format) {
                        Text("JPEG").tag(PhotoOutputFormat.jpeg as PhotoOutputFormat?)
                        Text("HEIC").tag(PhotoOutputFormat.heic as PhotoOutputFormat?)
                    }
                    .pickerStyle(.segmented)
                    if format == .heic, !controller.supportsHEICEditOutput {
                        Label(
                            "Photos doesn't support an HEIC edited version of this photo. ShotDex will save a maximum-quality JPEG.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    }
                } footer: {
                    Text("Full resolution at maximum quality. If Photos doesn't support HEIC for this photo, ShotDex falls back to JPEG and tells you.")
                }

                Section {
                    Button {
                        guard let format else { return }
                        Task {
                            await controller.saveChanges(format: format)
                            if controller.savedAssetID != nil { onFinished() }
                        }
                    } label: {
                        Label("Save Changes", systemImage: "square.and.arrow.down")
                    }
                    .disabled(
                        format == nil || controller.asset?.canPerform(.content) != true
                    )
                } footer: {
                    Text("Save Changes keeps everything — the photo's date, location and metadata — and is non-destructive: Photos keeps the original and ShotDex reopens this photo with the saved crop, sliders and masks. A Live Photo keeps its motion.")
                }

                if pendingCount > 1, let saveAll {
                    Section {
                        Button {
                            guard let format else { return }
                            saveAll(format, .all, false)
                        } label: {
                            Label(
                                "Save Changes to \(pendingCount) Photos",
                                systemImage: "square.and.arrow.down.on.square"
                            )
                        }
                        .disabled(format == nil)

                        Button {
                            guard let format else { return }
                            saveAll(format, copyMetadata, true)
                        } label: {
                            Label(
                                "Save \(pendingCount) Copies",
                                systemImage: "plus.square.on.square"
                            )
                        }
                        .disabled(format == nil)
                    } footer: {
                        Text("Writes every photo in this run that has edits. One that fails keeps its edits so you can try it again.")
                    }
                }

                Section {
                    Picker("Metadata", selection: $copyMetadata) {
                        ForEach(MetadataLevel.allCases, id: \.self) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    Button {
                        guard let format else { return }
                        Task {
                            await controller.saveCopy(format: format, metadata: copyMetadata)
                            if controller.savedAssetID != nil { onFinished() }
                        }
                    } label: {
                        Label("Save as Copy", systemImage: "plus.square.on.square")
                    }
                    .disabled(format == nil)
                } header: {
                    Text("Save as Copy")
                } footer: {
                    Text("A new still photo with the metadata you choose. No Location also leaves the copy's place empty in Photos; No Metadata dates it today.")
                }
            }
            .navigationTitle("Save Edit")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(controller.isSaving)
            .overlay {
                if controller.isSaving {
                    ZStack {
                        theme.scrim.ignoresSafeArea()
                        ProgressView("Rendering full resolution…").progressTint(.tool)
                            .padding(20)
                            .glassBackground(RoundedRectangle.app(AppTheme.Radius.lg))
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton("Cancel") { dismiss() }
                }
                .prefersVerticalBar()
            }
        }
    }
}


/// Save Edit's size: a 600pt form sheet on iPad (board `IP12_Save`, FS-21
/// AC-34); the phone's medium/large detents elsewhere, and large on the
/// Duo's 669pt inner display, where medium ended inside Save as Copy's
/// footnote with Save Changes below the fold.
private struct EditorSaveSheetSizing: ViewModifier {
    let usesCards: Bool
    @Environment(\.isDuoInner) private var isDuoInner

    static let width: CGFloat = 600
    static let maxHeight: CGFloat = 760

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), usesCards {
            content
                .frame(idealWidth: Self.width, maxWidth: Self.width, maxHeight: Self.maxHeight)
                .fixedSize(horizontal: false, vertical: true)
                .presentationSizing(.fitted)
        } else {
            content
                .presentationDetents(isDuoInner ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

/// The alert for a photo that would not open (FS-03.09 AC-15). A modifier of
/// its own because the screen's body is already at the type checker's limit.
private struct EditorLoadFailureAlert: ViewModifier {
    let controller: PhotoEditorController?
    let close: () -> Void
    /// Set in a multi-photo run: a RAW the decoder refuses offers Skip, and
    /// closing would throw away the other photos' edits (FS-03.04b Q7).
    var skip: (() -> Void)?
    /// Set for a library photo: a DNG the decoder refuses offers Share
    /// Original (FS-03.04b AC-7).
    var shareOriginal: (() -> Void)?

    func body(content: Content) -> some View {
        content.alert(
            controller?.loadFailure?.title ?? "",
            isPresented: Binding(
                get: { controller?.loadFailure != nil },
                set: { if !$0 { controller?.clearLoadFailure() } }
            ),
            presenting: controller?.loadFailure
        ) { failure in
            if failure.offersShareOriginal, let shareOriginal {
                Button(String(localized: "Share Original", comment: "Alert button: share the original file of a RAW iOS can't read")) {
                    shareOriginal()
                }
            }
            if failure.isUnsupportedRAW, let skip {
                Button("Skip") { skip() }
            } else if failure.offersSettings {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                    close()
                }
                Button("Cancel", role: .cancel) { close() }
            } else {
                Button("OK", role: .cancel) { close() }
            }
        } message: { failure in
            Text(failure.message)
        }
    }
}
