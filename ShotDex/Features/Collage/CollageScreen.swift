import Photos
import SwiftUI
import ShotDexKit

/// Immutable payload for presenting the collage editor. Assets live inside the
/// item (see `CompressionPresentation`) so the cover never opens against an
/// older, empty snapshot.
struct CollagePresentation: Identifiable {
    let id = UUID()
    /// Images only, pick order, 2–9 of them.
    let assets: [PHAsset]
}

/// Full-screen collage editor (DESIGN.md tier D, Turn 5). Top to bottom: a
/// floating command band across the Dynamic Island, the Unplaced tray (hidden
/// when empty), the centred collage stage, and a fixed 216pt panel whose content
/// zone switches between Layout / Style / Text while the bottom bar (tabs +
/// Export) stays put. The screen is a thin shell — state lives in
/// `CollageEditorModel`, panel content in `CollagePanelViews`.
struct CollageScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.isDuoInner) private var isDuoInner

    let photos: [PhotoEditOrigin]
    /// Called with the new asset id after a successful export, so the presenter
    /// can open the new photo's detail (§12).
    var onSaved: (String) -> Void = { _ in }
    /// Reopening a collage from Creations: its stored recipe comes back in
    /// place of a fresh layout, and exporting updates that same row.
    var restoring: Creation?
    /// A collage of server photos (FS-17.06 §5b): Export hands the file to
    /// the export sheet, and nothing goes to Photos on its own.
    var serverExport: ServerExportContext?

    init(assets: [PHAsset], onSaved: @escaping (String) -> Void = { _ in }, restoring: Creation? = nil) {
        self.photos = assets.map(PhotoEditOrigin.asset)
        self.onSaved = onSaved
        self.restoring = restoring
    }

    init(serverPhotos: [FetchedServerPhoto], export: ServerExportContext?) {
        self.photos = serverPhotos.map(PhotoEditOrigin.serverFile)
        self.serverExport = export
    }

    @State private var model: CollageEditorModel?
    @State private var isExportPresented = false
    @State private var isDiscardConfirmationPresented = false
    @State private var fillingCellIndex: Int?
    @State private var editingOverlay: PhotoOverlay?
    @State private var isAddingText = false
    @State private var isFontPickerPresented = false
    @State private var isSavingPreset = false
    @State private var presetNameDraft = ""
    @State private var renamingPreset: CollagePreset?
    @State private var renameDraft = ""
    @State private var width: CGFloat = 0
    /// The frame's inspector column (FS-21 K8): Hide Inspector gives the
    /// canvas the window.
    @State private var isInspectorShown = true

    /// The iPad frame's layout (FS-21.02b §2, plan task 50, AC-57): the
    /// canvas left, the 360 inspector right, the commands on a toolbar. The
    /// phone and the Duo keep their own (`ShellLayout.toolInspectorIsColumn`).
    private var usesFrame: Bool { ToolInspectorFrame.applies(toWidth: width) }

    var body: some View {
        modals(rootContent)
    }

    // Split from `body` so the type-checker infers the root chain and the
    // sheet/alert chain separately — one long modifier chain otherwise trips
    // "unable to type-check in reasonable time".
    private var rootContent: some View {
        ZStack {
            EditorTheme.background.ignoresSafeArea()
            if let model, width > 0 {
                if usesFrame {
                    frameEditor(model)
                } else {
                    editor(model)
                }
            } else if model == nil {
                ProgressView()
            }
        }
        .measureWidth(into: $width)
        // Into or out of the frame mid-hold: the canvas never stays bare.
        .onChange(of: usesFrame) { model?.isShowingOriginal = false }
        .preferredColorScheme(.dark)
        // Hide the system clock/battery and let the command band ride up level
        // with the Dynamic Island, like the photo editor. The frame keeps the
        // iPad's status bar, as every tool there does.
        .statusBarHidden(width > 0 && !usesFrame)
        // Over the app, on any iPad window: the menu bar steps aside
        // (FS-21.01 §7), so a ⌘⌫ or ⌥⌘1 cannot reach the grid behind it.
        .focusedSceneValue(\.shellIsCovered, true)
        .task {
            guard model == nil else { return }
            let newModel = CollageEditorModel(
                photos: photos,
                photoLibrary: dependencies.photoLibrary,
                indexPipeline: dependencies.indexPipeline,
                overlayFontRecents: dependencies.overlayFontRecents,
                presetStore: dependencies.collagePresets,
                creationStore: serverExport == nil ? dependencies.creations : nil,
                restoring: restoring,
                serverWorkDirectory: serverExport?.workDirectory
            )
            newModel.originalFetcher = dependencies.originalFetcher
            newModel.indexGate = dependencies.indexInteractionGate
            newModel.embeddedPreviewIds = dependencies.unsupportedRAWIndex.assetIds
            model = newModel
            newModel.loadPreviews()
        }
        .interactiveDismissDisabled(model?.hasEdits == true || model?.isExporting == true)
        .fullScreenCover(isPresented: $isExportPresented) {
            if let model {
                CollageExportScreen(
                    model: model,
                    serverExport: serverExport,
                    onClose: { isExportPresented = false },
                    onServerExported: {
                        serverExport?.onExported()
                        isExportPresented = false
                        dismiss()
                    }
                )
            }
        }
        .onChange(of: model?.didSaveAssetID) { _, assetID in
            if let assetID {
                onSaved(assetID)
                dismiss()
            }
        }
    }

    @ViewBuilder
    private func modals<Content: View>(_ content: Content) -> some View {
        content
        .alert("Discard this collage?", isPresented: $isDiscardConfirmationPresented) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
        .alert(
            "Collage Error",
            isPresented: Binding(
                get: { model?.errorMessage != nil },
                set: { if !$0 { model?.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model?.errorMessage ?? "")
        }
        .sheet(item: fillSheetBinding) { target in
            if let model {
                CollageMediaPicker(
                    model: model,
                    photoLibrary: dependencies.photoLibrary,
                    slotCapacity: max(1, model.emptySlotCount)
                ) { assetIDs in
                    // Picked RAWs iOS can't read: the same question as at the
                    // door (FS-03.04b AC-15).
                    let picked = PhotoLibraryService.fetchAssets(ids: assetIDs)
                    let unreadable = model.embeddedPreviewIds
                    Task { @MainActor in
                        guard let kept = await UnsupportedRAWBatchPrompt.resolve(picked, unreadable: unreadable),
                              !kept.isEmpty else { return }
                        model.fillSlots(startingAt: target.index, with: kept.map(\.localIdentifier))
                    }
                }
                .presentationDetents([.large])
                .presentationCornerRadius(AppTheme.Radius.xxl)
                .presentationBackground(EditorTheme.panelSolid)
            }
        }
        .alert("Save Preset", isPresented: $isSavingPreset) {
            TextField("Name", text: $presetNameDraft)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model?.saveCurrentAsPreset(named: presetNameDraft) }
        } message: {
            Text("Saves the frame and style — not the photos or text.")
        }
        .alert("Rename Preset", isPresented: renameAlertBinding) {
            TextField("Name", text: $renameDraft)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let preset = renamingPreset { model?.renamePreset(preset.id, to: renameDraft) }
            }
        }
        .sheet(isPresented: $isFontPickerPresented) {
            if let model {
                EditorFontPickerSheet(
                    recents: dependencies.overlayFontRecents.recents,
                    current: model.lastFont
                ) { choice in
                    model.rememberFont(choice)
                    model.updateSelectedOverlay { overlay in
                        overlay.fontPostScriptName = choice.postScriptName
                        overlay.fontFamilyName = choice.familyName
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $isAddingText) {
            EditorInlineTextEditor(
                initialText: "",
                tokens: .empty,
                alignment: .center,
                onCommit: { text in
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { model?.addTextOverlay(trimmed) }
                    isAddingText = false
                },
                onCancel: { isAddingText = false }
            )
        }
        .fullScreenCover(item: $editingOverlay) { overlay in
            EditorInlineTextEditor(
                initialText: overlay.text,
                tokens: .empty,
                alignment: overlay.alignment,
                onCommit: { text in
                    model?.updateSelectedOverlay { $0.text = text }
                    editingOverlay = nil
                },
                onCancel: { editingOverlay = nil }
            )
        }
    }

    // MARK: - The iPad frame (FS-21.02b §2)

    private func frameEditor(_ model: CollageEditorModel) -> some View {
        NavigationStack {
            ToolInspectorLayout(isInspectorShown: isInspectorShown, inspectorPadding: 0) {
                CollageFrameWorkArea(
                    model: model,
                    photoLibrary: dependencies.photoLibrary,
                    onFillRequest: { index in fillingCellIndex = index },
                    onEditText: { overlay in
                        model.selectedOverlayID = overlay.id
                        editingOverlay = overlay
                    }
                )
            } inspector: {
                frameInspector(model)
            }
            .background(EditorTheme.background.ignoresSafeArea())
            .background { keyboardShortcuts(model) }
            .environment(\.usesRegularToolChrome, true)
            .environment(\.collageInspectorTileSize, CollageMetrics.frameTemplateCellSize)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { frameToolbar(model) }
            // iOS 26 floats the items over the work area (board `IP_Collage`:
            // the inspector runs up behind Export…); before it, a solid bar.
            .toolbarBackground(EditorTheme.panelSolid, for: .navigationBar)
            .toolbarBackground(usesClearBar ? .hidden : .visible, for: .navigationBar)
        }
    }

    private var usesClearBar: Bool {
        if #available(iOS 26.0, *) { return true } else { return false }
    }

    /// Back · [Undo · Redo] · [Before and After · ⋯] · title, and Hide
    /// Inspector · Export… at the trailing edge (FS-21.02b §2).
    @ToolbarContentBuilder
    private func frameToolbar(_ model: CollageEditorModel) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { close(model) } label: {
                Image(systemName: "chevron.left")
            }
            .tint(.white)
            .accessibilityLabel(AppCommand.back.title)
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        }
        ToolbarItemGroup(placement: .topBarLeading) {
            Button {
                withAnimation(EditorTheme.animation) { model.undo() }
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .tint(.white)
            .disabled(!model.canUndo)
            .accessibilityLabel(AppCommand.undo.title)
            Button {
                withAnimation(EditorTheme.animation) { model.redo() }
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .tint(.white)
            .disabled(!model.canRedo)
            .accessibilityLabel(AppCommand.redo.title)
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        }
        ToolbarItemGroup(placement: .topBarLeading) {
            CollageBeforeAfterButton(model: model)
            Menu {
                Button(role: .destructive) {
                    close(model)
                } label: {
                    Label(String(localized: "Discard", comment: "Collage ⋯ menu: throw the collage away"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .tint(.white)
            .accessibilityLabel(String(localized: "More", comment: "Collage, iPad toolbar: the ⋯ menu"))
        }
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading) { frameTitle(model) }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { frameTitle(model) }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            ToolInspectorToggle(isShown: $isInspectorShown)
            ToolPrimaryToolbarButton(
                title: String(localized: "Export…", comment: "Collage, iPad toolbar: open the export settings"),
                isEnabled: !model.isExporting && model.template != nil && model.placedCount > 0
            ) {
                isExportPresented = true
            }
        }
    }

    private func frameTitle(_ model: CollageEditorModel) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Collage", comment: "Collage, iPad toolbar title")
                .font(.headline)
                .foregroundStyle(.white)
            Text(CollageFrame.subtitle(
                photoCount: model.placedCount + model.unplaced.count,
                placedCount: model.placedCount,
                aspect: model.aspectLabel,
                isSaved: restoring != nil && !model.hasEdits
            ))
            .font(.caption.monospacedDigit())
            .foregroundStyle(EditorTheme.secondaryText)
            .lineLimit(1)
        }
        .fixedSize()
        // A toolbar title: capped so it never pushes Export… off at
        // accessibility sizes.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The board's one column: Layout, Style and Text one under the other
    /// (the phone's three tabs), each under its own heading.
    private func frameInspector(_ model: CollageEditorModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            frameInspectorHeader(String(localized: "Layout", comment: "Collage, iPad inspector heading"))
            CollageLayoutPanel(
                model: model,
                onSavePreset: {
                    presetNameDraft = ""
                    isSavingPreset = true
                },
                onRenamePreset: { preset in
                    renameDraft = preset.name
                    renamingPreset = preset
                }
            )
            frameInspectorDivider
            frameInspectorHeader(String(localized: "Style", comment: "Collage, iPad inspector heading"))
            CollageStylePanel(model: model)
            frameInspectorDivider
            frameInspectorHeader(String(localized: "Text", comment: "Collage, iPad inspector heading"))
            CollageTextPanel(
                model: model,
                onAddText: { isAddingText = true },
                onEditText: { overlay in
                    model.selectedOverlayID = overlay.id
                    editingOverlay = overlay
                },
                onPickFont: { isFontPickerPresented = true }
            )
        }
        .padding(.vertical, AppTheme.Spacing.lg)
    }

    private func frameInspectorHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(EditorTheme.secondaryText)
            .padding(.horizontal, AppTheme.Size.screenMargin)
            .padding(.bottom, AppTheme.Spacing.xs)
            .accessibilityAddTraits(.isHeader)
    }

    private var frameInspectorDivider: some View {
        Rectangle().fill(EditorTheme.hairline).frame(height: 1)
            .padding(.horizontal, AppTheme.Size.screenMargin)
            .padding(.vertical, AppTheme.Spacing.lg)
    }

    // MARK: - Layout

    private func editor(_ model: CollageEditorModel) -> some View {
        // A 216pt panel stapled under a 900pt canvas is a phone sheet on an
        // iPad. With room beside the canvas the tools go there instead, the
        // way the photo editor's sidebar already does — and the canvas keeps
        // the whole height rather than giving a fifth of it to the controls.
        GeometryReader { proxy in
            // One answer for the whole tool: the layout switch below, the
            // command buttons, the canvas cap and the template tiles all read
            // the same measured window instead of `horizontalSizeClass`,
            // which turns `.regular` about 20pt earlier and made the two
            // disagree in the band between.
            let regularChrome = proxy.size.width >= EditorLayoutMetrics.sidebarMinCanvasWidth
                && proxy.size.height >= EditorLayoutMetrics.sidebarMinCanvasHeight

            // Measured on the window, like the editor's sidebar: an iPad
            // Split View half is `.regular` at ~500pt, and a 320pt inspector
            // there would leave the canvas narrower than it is on a phone.
            // Height matters too: a Stage Manager window can be 900 wide and
            // 450 tall, where a side inspector leaves a canvas with no room
            // to be a canvas — the same pair of floors the photo editor's
            // sidebar uses.
            Group {
                if regularChrome {
                    HStack(spacing: 0) {
                        canvasColumn(model, includesPanel: false)
                        inspector(model)
                    }
                    .ignoresSafeArea(.container, edges: .top)
                } else {
                    phoneEditor(model)
                }
            }
            .environment(\.usesRegularToolChrome, regularChrome)
            .background { keyboardShortcuts(model) }
        }
    }

    /// The wide layout ignores the top safe area, which is 0 on the Duo's
    /// inner display; its ~66pt corners took Undo at y 8 and the inspector's
    /// tabs at y 2. Both rows start below them there.
    private var duoInnerTopInset: CGFloat { isDuoInner ? CompareLayout.duoInnerTopInset : 0 }

    /// The command band, the tray and the canvas — everything that is not the
    /// controls. Shared by both layouts.
    @ViewBuilder
    private func canvasColumn(_ model: CollageEditorModel, includesPanel: Bool) -> some View {
        VStack(spacing: 0) {
            CollageCommandBand(model: model)
                .padding(.top, duoInnerTopInset)

            if !model.unplaced.isEmpty {
                CollageUnplacedTray(model: model, photoLibrary: dependencies.photoLibrary)
                    .frame(height: CollageMetrics.trayHeight)
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .padding(.top, AppTheme.Spacing.xs)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            CollageCanvasView(
                model: model,
                onFillRequest: { index in fillingCellIndex = index },
                onEditText: { overlay in
                    model.selectedOverlayID = overlay.id
                    editingOverlay = overlay
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if includesPanel {
                panel(model)
            }
        }
    }

    /// The side inspector: the tab strip at the top where a sidebar's header
    /// goes, the tab's controls under it, and Export pinned to the bottom
    /// where a primary action belongs.
    private func inspector(_ model: CollageEditorModel) -> some View {
        VStack(spacing: 0) {
            CollageInspectorHeader(model: model, onBack: { close(model) })
                .padding(.top, duoInnerTopInset)
            Divider().overlay(EditorTheme.panelTopHairline)
            ScrollView {
                panelContent(model)
                    .padding(.top, AppTheme.Spacing.md)
            }
            .scrollBounceBehavior(.basedOnSize)
            Spacer(minLength: 0)
            Button { isExportPresented = true } label: {
                Text("Export")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: AppTheme.Size.primaryActionHeight)
                    .background(Capsule().fill(EditorTheme.accent))
            }
            .buttonStyle(.plain)
            .padding(AppTheme.Spacing.md)
        }
        .frame(width: CollageMetrics.inspectorWidth)
        .background(EditorTheme.panelSolid)
        .overlay(alignment: .leading) {
            Rectangle().fill(EditorTheme.panelTopHairline).frame(width: 1)
        }
    }

    private func phoneEditor(_ model: CollageEditorModel) -> some View {
        ZStack(alignment: .bottom) {
            // The canvas layout stays structurally constant while a photo is
            // lifted — the tray only appears for genuinely unplaced photos, never
            // as a side effect of the hold. The lift's drop target and HUD are
            // overlays, so `beginLift` never rebuilds the canvas out from under
            // the live gesture (which was cancelling it, leaving photos stuck).
            canvasColumn(model, includesPanel: true)
                // Reclaim the top safe area so the command band sits beside the
                // Dynamic Island rather than below the status bar.
                .ignoresSafeArea(.container, edges: .top)

            if model.isImportingDrop {
                // A drop from another app copies the file into the photo
                // library before it can fill a slot; on a large video or an
                // iCloud original that is seconds, not a frame.
                HStack(spacing: AppTheme.Spacing.sm) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("Adding to your library…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, AppTheme.Spacing.md)
                .padding(.vertical, AppTheme.Spacing.sm)
                .background(Capsule().fill(EditorTheme.panelSolid))
                .padding(.bottom, CollageMetrics.panelHeight + AppTheme.Spacing.md)
                .transition(.opacity)
            } else if model.isLiftingCell {
                CollageSwapHUD()
                    .padding(.bottom, CollageMetrics.panelHeight + AppTheme.Spacing.md)
            } else if let message = model.undoToastMessage {
                CollageUndoToast(message: message) {
                    withAnimation(EditorTheme.animation) { model.undo(); model.undoToastMessage = nil }
                }
                .padding(.bottom, CollageMetrics.panelHeight + AppTheme.Spacing.md)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(4))
                    model.undoToastMessage = nil
                }
            }
        }
        // The set-aside drop banner is an overlay — it must not sit in the VStack
        // flow, or showing it would resize/rebuild the canvas mid-gesture.
        .overlay(alignment: .top) {
            if model.isLiftingCell {
                CollageDropBanner()
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .padding(.top, CollageMetrics.commandBandHeight + AppTheme.Spacing.xs)
            }
        }
        .animation(EditorTheme.panelSpring, value: model.unplaced.isEmpty)
        .animation(EditorTheme.animation, value: model.isLiftingCell)
        .animation(EditorTheme.animation, value: model.undoToastMessage)
    }

    /// Leaves the editor — straight out if untouched, via a discard prompt if not.
    /// The three bindings a desk user reaches for. Zero-size buttons in a
    /// background, the shape the photo editor and the Video Studio both use:
    /// a shortcut on a visible control only fires while that control is in
    /// the hierarchy, and the undo pair lives inside a nested view.
    private func keyboardShortcuts(_ model: CollageEditorModel) -> some View {
        ZStack {
            Button(AppCommand.undo.title) { withAnimation(EditorTheme.animation) { model.undo() } }
                .keyboardShortcut(AppCommand.undo.key?.keyboardShortcut)
                .disabled(!model.canUndo)
            Button(AppCommand.redo.title) { withAnimation(EditorTheme.animation) { model.redo() } }
                .keyboardShortcut(AppCommand.redo.key?.keyboardShortcut)
                .disabled(!model.canRedo)
            Button("Back") { close(model) }
                .keyboardShortcut(.cancelAction)
            // \ shows the bare photos (`AppCommand.showOriginal`), as in the
            // photo editor; the frame's Before and After, from the keyboard.
            Button(AppCommand.showOriginal.title) { model.isShowingOriginal.toggle() }
                .keyboardShortcut(AppCommand.showOriginal.key?.keyboardShortcut)
                .disabled(!usesFrame)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
        // Under the export cover none of these may reach the editor: Esc
        // there is the export's own, and ⌘Z would change what it is saving.
        .disabled(isExportPresented)
    }

    private func close(_ model: CollageEditorModel) {
        model.cancelDropImport()
        if model.hasEdits {
            isDiscardConfirmationPresented = true
        } else {
            dismiss()
        }
    }

    private func panel(_ model: CollageEditorModel) -> some View {
        VStack(spacing: 0) {
            panelContent(model)
                .frame(height: CollageMetrics.panelContentHeight)
            CollageBottomBar(
                model: model,
                onBack: { close(model) },
                onExport: { isExportPresented = true }
            )
            .frame(height: CollageMetrics.panelBottomBarHeight)
            Color.clear.frame(height: CollageMetrics.panelSafeAreaInset)
        }
        .frame(height: CollageMetrics.panelHeight)
        .background(EditorTheme.panelSolid)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorTheme.panelTopHairline).frame(height: 1)
        }
    }

    @ViewBuilder
    private func panelContent(_ model: CollageEditorModel) -> some View {
        switch model.panelGroup {
        case .layout:
            CollageLayoutPanel(
                model: model,
                onSavePreset: {
                    presetNameDraft = ""
                    isSavingPreset = true
                },
                onRenamePreset: { preset in
                    renameDraft = preset.name
                    renamingPreset = preset
                }
            )
        case .style:
            CollageStylePanel(model: model)
        case .text:
            CollageTextPanel(
                model: model,
                onAddText: { isAddingText = true },
                onEditText: { overlay in
                    model.selectedOverlayID = overlay.id
                    editingOverlay = overlay
                },
                onPickFont: { isFontPickerPresented = true }
            )
        }
    }

    // MARK: - Fill sheet plumbing

    private struct FillTarget: Identifiable {
        let index: Int
        var id: Int { index }
    }

    private var fillSheetBinding: Binding<FillTarget?> {
        Binding(
            get: { fillingCellIndex.map(FillTarget.init(index:)) },
            set: { fillingCellIndex = $0?.index }
        )
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(
            get: { renamingPreset != nil },
            set: { if !$0 { renamingPreset = nil } }
        )
    }
}

// MARK: - Command band

/// The floating command row flanking the Dynamic Island, like the photo editor:
/// Undo · Redo on the leading edge, the `N of M · ratio` status readout on the
/// trailing edge. No eye or ⋯ here — leaving the editor is the bottom-bar back
/// button; Export commits.
private struct CollageCommandBand: View {
    @Bindable var model: CollageEditorModel

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            CollageCircleButton(systemImage: "arrow.uturn.backward", isEnabled: model.canUndo) {
                withAnimation(EditorTheme.animation) { model.undo() }
            }
            .accessibilityLabel(String(localized: "Undo"))

            CollageCircleButton(systemImage: "arrow.uturn.forward", isEnabled: model.canRedo) {
                withAnimation(EditorTheme.animation) { model.redo() }
            }
            .accessibilityLabel(String(localized: "Redo"))

            Spacer(minLength: 0)

            EditorPillLabel(text: model.statusText)
        }
        .padding(.horizontal, AppTheme.Size.floatingChromeMargin)
        .padding(.top, EditorLayoutMetrics.editorFloatingCommandRowTopInset)
        .frame(height: EditorLayoutMetrics.editorFloatingCommandRowHeight
            + EditorLayoutMetrics.editorFloatingCommandRowTopInset)
    }
}

/// A round tier-D glass button; dimmed and inert when disabled (DESIGN.md §9).
struct CollageCircleButton: View {
    let systemImage: String
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CollageCircleGlyph(systemImage: systemImage, isEnabled: isEnabled)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

/// The glass disc + glyph shared by the round buttons and the ⋯ menu label.
struct CollageCircleGlyph: View {
    let systemImage: String
    var isActive: Bool = false
    var isEnabled: Bool = true

    @Environment(\.usesRegularToolChrome) private var usesRegularToolChrome
    private var side: CGFloat {
        CollageMetrics.commandButtonSize(isRegularWidth: usesRegularToolChrome)
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: usesRegularToolChrome ? 18 : 15, weight: .medium))
            .hoverEffect(.lift)
            .foregroundStyle(glyphColor)
            .frame(width: side, height: side)
            .background(isActive ? EditorTheme.accent : Color.clear, in: Circle())
            .editorGlass(Circle())
    }

    private var glyphColor: Color {
        if isActive { return .black }
        return isEnabled ? .white : .white.opacity(0.28)
    }
}

// MARK: - Bottom bar

/// The panel's bottom bar: the Layout/Style/Text group tabs and the Export pill
/// (§12) — Export is a labelled pill, not a round confirm, because it opens its
/// own screen rather than dismissing.
private struct CollageBottomBar: View {
    @Bindable var model: CollageEditorModel
    let onBack: () -> Void
    let onExport: () -> Void

    @Environment(\.usesRegularToolChrome) private var usesRegularToolChrome

    var body: some View {
        HStack(spacing: 0) {
            backButton
            Spacer(minLength: AppTheme.Spacing.sm)
            HStack(spacing: AppTheme.Spacing.lg) {
                ForEach(CollageEditorModel.PanelGroup.allCases) { group in
                    groupTab(group)
                }
            }
            Spacer(minLength: AppTheme.Spacing.sm)
            exportButton
        }
        .padding(.horizontal, AppTheme.Size.screenMargin)
    }

    private var backButton: some View {
        Button(action: onBack) {
            Image(systemName: "chevron.left")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Close"))
    }

    private func groupTab(_ group: CollageEditorModel.PanelGroup) -> some View {
        Button {
            withAnimation(EditorTheme.animation) { model.panelGroup = group }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: group.systemImage)
                    .font(.system(size: 15, weight: .medium))
                Text(group.title)
                    .font(EditorTheme.tabLabel)
            }
            .foregroundStyle(model.panelGroup == group ? EditorTheme.accent : EditorTheme.dimText)
            .frame(minWidth: 52)
            .frame(maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.panelGroup == group ? .isSelected : [])
    }

    private var exportButton: some View {
        Button(action: onExport) {
            Group {
                if model.isExporting {
                    ProgressView().tint(.black)
                } else {
                    Text("Export")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                }
            }
            .frame(height: CollageMetrics.exportPillHeight(isRegularWidth: usesRegularToolChrome))
            .padding(.horizontal, AppTheme.Spacing.xl)
            .background(EditorTheme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(model.isExporting || model.template == nil || model.placedCount == 0)
        .opacity(model.template == nil || model.placedCount == 0 ? 0.4 : 1)
    }
}

// MARK: - Unplaced tray

/// Thumbnails of photos set aside from the collage (§3). Normally a plain strip;
/// while a photo is lifted it becomes the "set aside" drop target — dashed
/// yellow on a faint accent wash, its own photos dimmed, its label swapped for a
/// centred prompt (§7). It pulses once whenever a photo lands.
private struct CollageUnplacedTray: View {
    @Bindable var model: CollageEditorModel
    let photoLibrary: PhotoLibraryService

    @State private var flashActive = false

    var body: some View {
        strip
            .padding(.horizontal, AppTheme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background)
            .onChange(of: model.trayFlashToken) { _, _ in pulse() }
    }

    private var strip: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 0) {
                Text("UNPLACED")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.6)
                Text("\(model.unplaced.count)")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(EditorTheme.secondaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: CollageMetrics.trayThumbnailSpacing) {
                    ForEach(model.unplaced, id: \.self) { id in
                        CollageTrayThumbnail(assetID: id, model: model, photoLibrary: photoLibrary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle.app(AppTheme.Radius.md)
        shape.fill(Color.white.opacity(0.05))
        shape.strokeBorder(EditorTheme.accent, lineWidth: flashActive ? 2 : 0)
    }

    private func pulse() {
        withAnimation(EditorTheme.animation) { flashActive = true }
        Task {
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(EditorTheme.animation) { flashActive = false }
        }
    }
}

/// The set-aside drop target shown at the top while a photo is lifted (§7). An
/// overlay, not part of the layout flow, so appearing it never disturbs the live
/// canvas gesture underneath.
struct CollageDropBanner: View {
    var body: some View {
        Text("Drop here to set aside")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(EditorTheme.accent)
            .frame(maxWidth: .infinity)
            .frame(height: CollageMetrics.trayExpandedHeight)
            .background(
                RoundedRectangle.app(AppTheme.Radius.md).fill(EditorTheme.accent.opacity(0.1))
            )
            .overlay(
                RoundedRectangle.app(AppTheme.Radius.md)
                    .strokeBorder(EditorTheme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5]))
            )
            .allowsHitTesting(false)
    }
}

/// Bottom hint shown while a cell is lifted, naming the other branch of the
/// gesture so the tray's "set aside" prompt is not read as the only option (§7).
struct CollageSwapHUD: View {
    var body: some View {
        Text("Or drop on another photo to swap")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, AppTheme.Spacing.lg)
            .frame(height: AppTheme.Size.pillHeightDark)
            .editorGlass(Capsule())
            .allowsHitTesting(false)
    }
}

/// Toast confirming a set-aside, with a one-tap Undo (§4). Auto-dismissed by the
/// screen after a few seconds.
struct CollageUndoToast: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
            Button(action: onUndo) {
                Text("Undo")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(EditorTheme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(height: AppTheme.Size.pillHeightLight)
        .editorGlass(Capsule())
    }
}

struct CollageTrayThumbnail: View {
    let assetID: String
    @Bindable var model: CollageEditorModel
    let photoLibrary: PhotoLibraryService
    /// The phone's 36pt square; the frame's Set Aside panel draws 3:2.
    var size = CGSize(width: CollageMetrics.trayThumbnailSize, height: CollageMetrics.trayThumbnailSize)
    var label = String(localized: "Unplaced photo, drag to place")

    @State private var image: UIImage?

    var body: some View {
        RoundedRectangle.app(AppTheme.Radius.sm)
            .fill(EditorTheme.control)
            .overlay {
                if let image = image ?? model.image(forAsset: assetID) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
            .frame(width: max(size.width, AppTheme.Size.minTouch), height: max(size.height, AppTheme.Size.minTouch))
            .contentShape(Rectangle())
            .accessibilityLabel(label)
            // Drag a tray photo down onto a cell to place it there (§7) — and
            // out of the app, where it has to be the photo. `.draggable(String)`
            // registers plain text, so a collage photo dropped into Mail used
            // to arrive as `B84E...F1/L0/001`. The library grid's provider
            // carries both payloads: the identifier for ShotDex, the original
            // file for everyone else.
            .onDrag {
                guard let asset = model.asset(id: assetID) else {
                    return NSItemProvider(object: assetID as NSString)
                }
                return PhotoDragItem.provider(for: asset)
            }
            .onAppear {
                guard model.image(forAsset: assetID) == nil, let asset = model.asset(id: assetID) else { return }
                _ = photoLibrary.requestThumbnail(
                    for: asset,
                    // Twice the drawn size, never under the phone's 120.
                    targetSize: CGSize(width: max(120, size.width * 2), height: max(120, size.height * 2)),
                    allowNetwork: false
                ) { result in
                    if let result { image = result }
                }
            }
    }
}

/// The inspector's header: the three tab buttons where a sidebar's title would
/// be, with Back beside them. On the phone these live in the bottom bar; in a
/// side inspector a bottom tab strip would put the tabs furthest from the
/// panel they switch.
private struct CollageInspectorHeader: View {
    @Bindable var model: CollageEditorModel
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Close"))

            Spacer(minLength: 0)

            ForEach(CollageEditorModel.PanelGroup.allCases) { group in
                Button {
                    withAnimation(EditorTheme.animation) { model.panelGroup = group }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: group.systemImage)
                            .font(.system(size: 16, weight: .medium))
                        Text(group.title)
                            .font(EditorTheme.tabLabel)
                    }
                    .foregroundStyle(model.panelGroup == group ? EditorTheme.accent : EditorTheme.dimText)
                    .frame(width: 60, height: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.panelGroup == group ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(height: EditorLayoutMetrics.editorTopBandHeight)
    }
}
