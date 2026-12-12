import Photos
import ShotDexKit
import SwiftUI

/// What a combine was opened with.
struct PhotoStackPresentation: Identifiable {
    let photos: [PhotoEditOrigin]
    /// The Combine Photos row that opened it — decides the title, the modes on
    /// offer and the one it starts on.
    let purpose: CombinePurpose
    /// Server photos (FS-17.06 §5b): Save opens the export sheet instead of
    /// writing to Photos.
    var serverExport: ServerExportContext?

    init(assets: [PHAsset], purpose: CombinePurpose) {
        self.photos = assets.map(PhotoEditOrigin.asset)
        self.purpose = purpose
    }

    init(serverPhotos: [FetchedServerPhoto], purpose: CombinePurpose, export: ServerExportContext?) {
        self.photos = serverPhotos.map(PhotoEditOrigin.serverFile)
        self.purpose = purpose
        self.serverExport = export
    }

    var id: String { photos.first?.id ?? UUID().uuidString }
}

/// Combines a run of frames into one photo: Focus Stack, or Stack Exposures
/// with its Average · Lighten · Darken picker (FS-01.09).
///
/// A tier-D tool (DESIGN.md §10.3): Cancel and Save on a top bar, the preview
/// on a black stage, one panel of controls at the bottom. It is not part of the
/// editor — the editor works on one photo through a recipe, and this makes a
/// new photo out of several — so it saves a new asset and gets out of the way.
/// The work lives in `PhotoStackModel`; this view only draws it.
struct PhotoStackScreen: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppDependencies.self) private var dependencies
    /// FS-27 §3.2 (row 29f): the Unlock sheet an output of this screen
    /// opened; after a purchase the output starts by itself.
    @State private var unlockRequest: UnlockRequest?
    /// The gate's read of the purchase (up to 3 s): cancelled when the
    /// screen goes, so nothing starts on a screen that is gone.
    @State private var paidGate: Task<Void, Never>?

    private func runPaid(_ action: PaidAction, _ work: @escaping @MainActor () async -> Void) {
        let access = dependencies.access
        // A second tap while the purchase is read is ignored, not a restart.
        guard paidGate == nil else { return }
        paidGate = Task {
            defer { paidGate = nil }
            // The output itself is not tied to the gate's task: leaving the
            // screen never cancels an export that already started.
            await access.runPaid(action, present: { unlockRequest = $0 }) { Task { await work() } }
        }
    }
    @Environment(\.isDuoInner) private var isDuoInner

    let presentation: PhotoStackPresentation
    /// Called with the new asset's id once it is saved and indexed, just
    /// before the screen closes. Cancel does not call it, so the host keeps the
    /// selection and the user can try another row on the same frames.
    var onSaved: (String) -> Void = { _ in }
    /// "Choose Other Photos" on the stage when the frames will not line up.
    /// Called as the screen closes; a host with a picker reopens it. Nil
    /// just closes — a selection host keeps its selection, which is the same
    /// way back.
    var onChooseOther: (() -> Void)?

    @State private var model: PhotoStackModel?
    /// The stroke under the finger, in normalized picture coordinates, drawn
    /// live until it lifts and becomes a real stroke.
    @State private var liveStroke: [NormalizedPoint] = []
    @State private var serverExportModel: ServerExportModel?
    @State private var isConfirmingDiscard = false
    /// Save asks JPEG or HEIC first — HDR (FS-01.11 §6) and the stacks alike.
    @State private var isChoosingFormat = false
    @State private var width: CGFloat = 0
    /// The Frames list where it collapses (iPhone, the cover, an inspector).
    @State private var isFramesListExpanded = false
    /// The iPad's Frames sidebar; `Hide Sidebar` closes it.
    @State private var isFramesSidebarVisible = true
    /// The Duo's rail panel: Frames, or one control's list or slider. One at a
    /// time, none at first so the picture has the screen; tapping the open
    /// panel's cell, or the picture, closes it.
    @State private var duoPanel: DuoStackPanel?
    @State private var trailingInset: CGFloat = 0

    /// The wide layout's inspector, as wide as Resize's.
    private static let inspectorWidth: CGFloat = 340
    /// The iPad's Frames sidebar (board `IP_StackExposures`), shown from this
    /// width up: below it, sidebar and inspector would leave the photo ~370pt.
    private static let framesSidebarWidth: CGFloat = 320
    private static let framesSidebarMinimumWidth: CGFloat = 1200


    var body: some View {
        ZStack {
            theme.tools.background.ignoresSafeArea()
            if let model {
                content(model)
            }
        }
        .toolsColorScheme()
        .task {
            let model = PhotoStackModel(
                purpose: presentation.purpose,
                photos: presentation.photos,
                photoLibrary: dependencies.photoLibrary,
                indexPipeline: dependencies.indexPipeline,
                serverWorkDirectory: presentation.serverExport?.workDirectory
            )
            model.frameDetails = Self.frameDetails(for: presentation.photos, queries: dependencies.libraryQueries)
            self.model = model
            await model.loadFrames()
        }
        .onDisappear { model?.cancel() }
    }

    @ViewBuilder
    private func content(_ model: PhotoStackModel) -> some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            topBar(model)
            // Wide (the Duo's inner display, an iPad): the panel is an
            // inspector beside the photo, not a slab under it — on the Duo's
            // 669pt it took a third of the height from a landscape preview
            // (boards `DI_FocusStack`, `DI_StackExposures`).
            if usesDuoRail {
                // The Duo's inner display: the buttons go in the strip on the
                // right that iOS keeps for its status bar, as the app's own
                // tab bar does there — Save round under the clock, the tools
                // in a capsule at thumb height (user 2026-12-12, boards
                // `DI_StackExposures`, `DI_FocusStack`). Panels open from the
                // rail as cards the height of their content (`DuoRailPanel`).
                HStack(spacing: 0) {
                    // Flush to the panel: the Duo is short of picture area,
                    // and a margin beside a card only takes more (user
                    // 2026-12-12). A tap on the picture puts the panel away;
                    // while retouching every touch is the brush's.
                    stage(model)
                        .duoRailDismissesOnTap(duoPanel != nil && !model.isRetouching) { closeDuoPanel() }
                    // Frames stays open to a failed line-up: taking out the
                    // one frame that does not belong is the way back.
                    if let duoPanel, !model.cannotLineUp || duoPanel == .frames {
                        duoPanelView(duoPanel, model)
                    }
                    duoRail(model)
                        .frame(width: DuoRail.width(trailingInset: trailingInset))
                        .clearRetouchAlert(model)
                }
                // Retouch swaps the rail's controls: what was open belongs
                // to the other set.
                .onChange(of: model.isRetouching) { closeDuoPanel() }
                .ignoresSafeArea(edges: .trailing)
            } else if width >= WideLayout.minimumWidth {
                wideLayout(model)
            } else {
                stage(model)
                // Nothing to tune on frames that will not line up — only the
                // frames, to take out the one that does not belong.
                if model.cannotLineUp {
                    lineUpFramesPanel(model)
                } else {
                    panel(model)
                }
            }
        }
        .measureWidth(into: $width)
        // The status bar strip iOS 27.1 keeps on the Duo's right, read here
        // where the safe area still applies: views that extend into it see
        // an inset of zero.
        .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.trailing }) { trailingInset = $0 }
        .onChange(of: model.savedAssetID) { _, id in
            if let id {
                onSaved(id)
                dismiss()
            }
        }
        .onChange(of: model.composedFile) { _, file in
            guard let file, let context = presentation.serverExport else { return }
            serverExportModel = .makeComposed(
                .init(file: file, tool: model.composedTool, firstFilename: model.loadedPhotos.first?.filename ?? ""),
                photos: presentation.photos.compactMap(\.serverFile),
                context: context,
                dependencies: dependencies
            )
        }
        .unlockSheet(item: $unlockRequest)
        .onDisappear { paidGate?.cancel() }
        .sheet(item: $serverExportModel, onDismiss: { model.composedFile = nil }) { exportModel in
            ServerExportSheet(model: exportModel) {
                serverExportModel = nil
                presentation.serverExport?.onExported()
                dismiss()
            }
        }
        // Server copies go when the screen closes; retouch strokes are the
        // work that would go with them (FS-17.06 §5b).
        .alert("Discard this combine?", isPresented: $isConfirmingDiscard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
        .alert(
            model.failure?.title ?? "",
            isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
        ) {
            Button("OK") { model.failure = nil }
        } message: {
            Text(model.failure?.message ?? "")
        }
    }

    // MARK: Chrome

    private func topBar(_ model: PhotoStackModel) -> some View {
        HStack {
            Button("Cancel") {
                // Retouch strokes are minutes of painting and live nowhere
                // but this screen, so Cancel asks before it throws them
                // away — for library photos as for server copies.
                if !model.retouchStrokes.isEmpty {
                    isConfirmingDiscard = true
                } else {
                    dismiss()
                }
            }
                .foregroundStyle(.white)
                .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
            if showsFramesSidebar {
                Button {
                    withAnimation(AppTheme.Motion.standard) { isFramesSidebarVisible.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                        .foregroundStyle(isFramesSidebarVisible ? theme.accent : .white)
                        .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(isFramesSidebarVisible
                    ? String(localized: "Hide Sidebar") : String(localized: "Show Sidebar"))
                .keyboardShortcut("s", modifiers: [.command, .control])
            }
            Spacer()
            VStack(spacing: 0) {
                Text(presentation.purpose.title)
                    .font(EditorTheme.sidebarTitle)
                    .foregroundStyle(.white)
                // The rail's mode cells are glyphs; the mode in use is named here.
                if usesDuoRail, presentation.purpose.showsModePicker {
                    Text(model.mode.displayName)
                        .font(EditorTheme.maskSubtitle)
                        .foregroundStyle(theme.tools.secondaryText)
                } else if usesDuoRail, model.isRetouching {
                    // The phone's panel says this over the brush; on the Duo
                    // the rail has only glyphs, so the title bar says it.
                    Text("Paint where the stack went wrong")
                        .font(EditorTheme.maskSubtitle)
                        .foregroundStyle(theme.tools.secondaryText)
                }
            }
            Spacer()
            Button(saveTitle) {
                // Asked before the format, so a closed Unlock sheet does not cost the choice.
                // Every combine asks, as HDR always did: one Save button,
                // one behaviour (a stack was silently JPEG-only).
                runPaid(.combineSave) { isChoosingFormat = true }
            }
                .fontWeight(.semibold)
                .foregroundStyle(model.canSave ? theme.accent : theme.tools.dimText)
                .disabled(!model.canSave)
                .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
                // On the Duo, Save is the rail's round button; this one keeps
                // its room so the title stays centred.
                .opacity(usesDuoRail ? 0 : 1)
                .accessibilityHidden(usesDuoRail)
                .allowsHitTesting(!usesDuoRail)
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(height: AppTheme.Size.minTouch + AppTheme.Spacing.md)
        // The Duo's inner display has no top safe area but ~66pt corner
        // curves; Cancel and Save sat at y 17 in them.
        .padding(.top, isDuoInner ? CompareLayout.duoInnerTopInset - AppTheme.Spacing.lg : 0)
        // An alert, not a confirmation dialog: iOS 26 draws that as a popover
        // with its Cancel hidden (REVIEW_QUEUE 2026-09-19).
        .alert(String(localized: "Save As", comment: "Combine Save: alert title asking for the file format"),
               isPresented: $isChoosingFormat) {
            Button("JPEG") { model.save(format: .jpeg) }
            if model.canSaveHEIC {
                Button("HEIC") { model.save(format: .heic) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if !model.canSaveHEIC {
                Text("This device can't write HEIC, so the photo is saved as JPEG.")
            }
        }
    }

    private func stage(_ model: PhotoStackModel) -> some View {
        stageContent(model)
            // Taking a frame out over retouch strokes asks first. Hosted here,
            // not in the Frames list: the list sits inside the panel, which
            // already presents the focus-options alert, and two alerts on one
            // chain of views drop one (see `panel`).
            .alert(
                "Clear Retouch?",
                isPresented: Binding(get: { model.pendingFrameToggle != nil },
                                     set: { if !$0 { model.pendingFrameToggle = nil } })
            ) {
                Button("Clear Retouch and Change", role: .destructive) { model.confirmPendingFrameToggle() }
                Button("Keep Retouch", role: .cancel) { model.pendingFrameToggle = nil }
            } message: {
                Text("Your retouch strokes were painted over this stack. Changing its frames clears them.")
            }
    }

    private func stageContent(_ model: PhotoStackModel) -> some View {
        ZStack {
            Color.black
            if let preview = model.preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                if model.isRetouching {
                    retouchCanvas(model, imageSize: preview.size)
                }
            }
            if model.cannotLineUp {
                lineUpFailure
            } else if let step = model.blockingStep {
                // Loading and the full-resolution save lock the screen behind
                // the shared progress card (380 pt on regular width): a
                // headline, a bar where the step can measure itself, and the
                // percentage. A preview re-render does not — see below.
                theme.scrim
                JobProgressCard(
                    title: model.statusText
                        ?? String(localized: "Working…", comment: "Stack screen progress card headline when no step is named"),
                    fraction: model.progressFraction,
                    detail: model.progressFraction.map {
                        String(localized: "\(Int($0 * 100))%", comment: "Stack screen progress card detail: percent done")
                    },
                    style: .editor,
                    // Nothing is written until the very end, so stopping
                    // discards the merge: "Cancel", not "Stop". While the
                    // frames load (an iCloud series can take minutes) Cancel
                    // closes the screen; its task stops the load with it.
                    onCancel: step == .saving ? { model.cancel() } : { dismiss() }
                )
            } else if model.isWorking {
                // A preview re-render (a slider, a mode, a retouch stroke):
                // the old preview stays, and only a render that runs past
                // 0.6 s shows a small spinner in the corner.
                PreviewRenderSpinner()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(AppTheme.Spacing.md)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The stage when the frames would not line up: what the tool needs,
    /// and the way to other photos.
    private var lineUpFailure: some View {
        ThemeEmptyState {
            Label(
                String(localized: "These photos don't line up", comment: "Focus Stack / HDR stage title: the picked frames could not be aligned"),
                systemImage: presentation.purpose.systemImage
            )
        } description: {
            Text((presentation.purpose == .hdr
                 ? String(localized: "HDR needs a bracketed series of one scene, shot from one spot.", comment: "HDR stage: why the picked photos could not be merged")
                 : String(localized: "A focus stack needs frames of one scene, shot from one spot, with only the focus changing.", comment: "Focus Stack stage: why the picked photos could not be stacked"))
                + "\n"
                + String(localized: "Take out a frame that doesn't belong in Frames, or choose other photos.", comment: "Focus Stack / HDR stage: the way back from frames that would not line up"))
        } actions: {
            // Neutral: Save is the screen's one accent (Darkroom 18i, D8).
            Button(String(localized: "Choose Other Photos", comment: "Combine stage button: close and pick different photos")) {
                // Before dismiss: the host still knows which tool this was.
                onChooseOther?()
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(.white)
        }
    }

    /// Paints over the preview. Points are kept normalized to the picture —
    /// top-left origin, like every other brush in the editor — so the stroke
    /// replays at full resolution on Save.
    private func retouchCanvas(_ model: PhotoStackModel, imageSize: CGSize) -> some View {
        GeometryReader { geometry in
            let rect = Self.fittedRect(imageSize, in: geometry.size)
            let width = CGFloat(model.brushSize) * min(rect.width, rect.height)
            Path { path in
                let points = liveStroke.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                if points.count == 1 { path.addLine(to: first) }
            }
            // design-lint: allow accent-stroke — brush stroke the user paints
            .stroke(theme.accent.opacity(0.45), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = (value.location.x - rect.minX) / rect.width
                        let y = (value.location.y - rect.minY) / rect.height
                        liveStroke.append(NormalizedPoint(x: min(1, max(0, x)), y: min(1, max(0, y))))
                    }
                    .onEnded { _ in
                        model.addRetouchStroke(points: liveStroke)
                        liveStroke = []
                    }
            )
        }
        .accessibilityLabel("Retouch canvas")
        .accessibilityHint("Paint to take this area from the selected frame.")
    }

    static func fittedRect(_ size: CGSize, in bounds: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: .zero, size: bounds) }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: (bounds.width - fitted.width) / 2, y: (bounds.height - fitted.height) / 2,
                      width: fitted.width, height: fitted.height)
    }

    /// The brush, the frame it paints from, Undo and Done (FS-01.10 §5).
    @ViewBuilder
    private func retouchControls(_ model: PhotoStackModel) -> some View {
        Text(model.picksFrameAutomatically
             ? "Paint where the stack went wrong. Each stroke takes that area from the frame sharpest where it starts."
             : "Paint where the stack went wrong. Strokes take that area from the frame picked below.")
            .font(EditorTheme.maskSubtitle)
            .foregroundStyle(theme.tools.dimText)
            .fixedSize(horizontal: false, vertical: true)

        EditorValueSlider(
            label: String(localized: "Brush", comment: "Focus Stack retouch slider: brush width"),
            value: model.brushSize * 100,
            range: (PhotoStackModel.brushSizeRange.lowerBound * 100)...(PhotoStackModel.brushSizeRange.upperBound * 100),
            valueText: "\(Int((model.brushSize * 100).rounded()))",
            accessibilityName: String(localized: "Brush size", comment: "Focus Stack retouch slider: brush width, accessibility name"),
            onBeginDrag: {},
            onDrag: { model.brushSize = $0 / 100 },
            onReset: { model.brushSize = 0.06 }
        )

        retouchFrameStrip(model)

        HStack {
            Button {
                model.undoRetouchStroke()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.canUndoRetouch)
            .foregroundStyle(model.canUndoRetouch ? .white : theme.tools.dimText)
            Spacer()
            // White, not accent: the top bar's Save is the screen's one
            // accent (Darkroom 18i, D8).
            Button("Done") { model.endRetouch() }
                .fontWeight(.semibold)
                .foregroundStyle(.white)
        }
        .font(EditorTheme.rowLabel)
        .frame(minHeight: AppTheme.Size.minTouch)
    }

    /// Auto, then every frame that lined up, in stacking order — the editor's
    /// filmstrip thumbnails at their compact size.
    private func retouchFrameStrip(_ model: PhotoStackModel) -> some View {
        let side = EditorLayoutMetrics.wideFilmstripThumbnailSide
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.sm) {
                Button {
                    model.pickRetouchFrame(nil)
                } label: {
                    Text("Auto")
                        .font(EditorTheme.rowLabel.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: side, height: side)
                        .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.sm))
                        .selectionRing(model.picksFrameAutomatically, radius: AppTheme.Radius.sm)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pick the sharpest frame automatically")
                .accessibilityAddTraits(model.picksFrameAutomatically ? [.isSelected, .isButton] : .isButton)

                ForEach(model.retouchableFrames, id: \.self) { index in
                    let isCurrent = model.retouchFrame == index
                    Button {
                        model.pickRetouchFrame(index)
                    } label: {
                        EditorFilmstripThumbnail(photo: model.loadedPhotos[index], photoLibrary: dependencies.photoLibrary)
                            .frame(width: side, height: side)
                            .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
                            .overlay {
                                // Accent for a frame the user picked; grey for
                                // the one Auto last chose, so the two never look
                                // like the same choice.
                                RoundedRectangle.app(AppTheme.Radius.sm)
                                    .strokeBorder(
                                        isCurrent ? (model.picksFrameAutomatically ? theme.tools.secondaryText : theme.accent) : Color.clear,
                                        lineWidth: 2
                                    )
                            }
                            .opacity(isCurrent ? 1 : 0.72)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Frame \(index + 1) of \(model.loadedPhotos.count)")
                    .accessibilityAddTraits(isCurrent ? [.isSelected, .isButton] : .isButton)
                }
            }
        }
        .frame(height: side)
    }

    /// Method, and the two sliders Helicon and Zerene both expose (FS-01.10 §3).
    @ViewBuilder
    private func focusControls(_ model: PhotoStackModel) -> some View {
        Picker("Method", selection: Binding(
            get: { model.focusOptions.method },
            set: { model.selectFocusMethod($0) }
        )) {
            ForEach(FocusStackOptions.Method.allCases) { method in
                Text(method.displayName).tag(method)
            }
        }
        .pickerStyle(.segmented)

        Text(model.focusOptions.method.purposeDescription)
            .font(EditorTheme.maskSubtitle)
            .foregroundStyle(theme.tools.dimText)
            .fixedSize(horizontal: false, vertical: true)

        let options = model.focusOptions
        EditorValueSlider(
            label: String(localized: "Radius", comment: "Focus Stack slider: size of the area sharpness is judged over"),
            value: Double(options.radius),
            range: 1...10,
            valueText: "\(options.radius)",
            // The trail starts at the range's floor: from 0 it ran a ninth
            // of the track past the left end, so this track began left of
            // Smoothing's under it.
            anchor: 1,
            accessibilityName: String(localized: "Radius", comment: "Focus Stack slider: size of the area sharpness is judged over"),
            onBeginDrag: {},
            onDrag: { value in
                let radius = Int(value.rounded())
                if radius != model.focusOptions.radius {
                    model.requestFocusOptions(FocusStackOptions(method: options.method, radius: radius, smoothing: model.focusOptions.smoothing))
                }
            },
            onReset: {
                let defaults = FocusStackOptions.defaults(for: options.method)
                model.requestFocusOptions(FocusStackOptions(method: options.method, radius: defaults.radius, smoothing: model.focusOptions.smoothing))
            }
        )
        EditorValueSlider(
            label: String(localized: "Smoothing", comment: "Focus Stack slider: how much the choice between frames is blurred"),
            value: Double(options.smoothing),
            range: 0...10,
            valueText: "\(options.smoothing)",
            accessibilityName: String(localized: "Smoothing", comment: "Focus Stack slider: how much the choice between frames is blurred"),
            onBeginDrag: {},
            onDrag: { value in
                let smoothing = Int(value.rounded())
                if smoothing != model.focusOptions.smoothing {
                    model.requestFocusOptions(FocusStackOptions(method: options.method, radius: model.focusOptions.radius, smoothing: smoothing))
                }
            },
            onReset: {
                let defaults = FocusStackOptions.defaults(for: options.method)
                model.requestFocusOptions(FocusStackOptions(method: options.method, radius: model.focusOptions.radius, smoothing: defaults.smoothing))
            }
        )

        // On the Duo, Retouch is a rail tool.
        if !usesDuoRail {
            retouchButton(model)
        }
    }

    private func retouchButton(_ model: PhotoStackModel) -> some View {
        Button {
            model.beginRetouch()
        } label: {
            Label(model.retouchStrokes.isEmpty ? "Retouch" : "Retouch (\(model.retouchStrokes.count))",
                  systemImage: "paintbrush.pointed")
                .font(EditorTheme.rowLabel.weight(.semibold))
        }
        .foregroundStyle(model.canRetouch ? .white : theme.tools.dimText)
        .disabled(!model.canRetouch)
        .frame(minHeight: AppTheme.Size.minTouch)
    }

    // MARK: HDR (FS-01.11 §3)

    static let hdrDescription = String(
        localized: "Merges a bracketed series into one photo that keeps the highlights and the shadows.",
        comment: "HDR panel: what the screen does"
    )

    /// Deghost, and the one Strength slider.
    @ViewBuilder
    private func hdrControls(_ model: PhotoStackModel) -> some View {
        // Named on screen: four bare levels read as a quality setting, not
        // as how hard the merge hunts for things that moved.
        // Set like the slider names under it (STRENGTH): one panel, one
        // way of naming a control.
        Text(String(localized: "Deghost", comment: "HDR control: how hard the merge looks for things that moved between frames").uppercased())
            .font(EditorTheme.font(.tiny, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(theme.tools.secondaryText)
            .accessibilityHidden(true)

        Picker(String(localized: "Deghost", comment: "HDR control: how hard the merge looks for things that moved between frames"),
               selection: Binding(get: { model.hdrOptions.deghost }, set: { model.hdrOptions.deghost = $0 })) {
            ForEach(HDRDeghost.allCases) { level in
                Text(level.displayName).tag(level)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel(String(localized: "Deghost", comment: "HDR control: how hard the merge looks for things that moved between frames"))

        Text(model.hdrOptions.deghost.purposeDescription)
            .font(EditorTheme.maskSubtitle)
            .foregroundStyle(theme.tools.dimText)
            .fixedSize(horizontal: false, vertical: true)

        let strength = Int((model.hdrOptions.strength * 100).rounded())
        EditorValueSlider(
            label: String(localized: "Strength", comment: "HDR slider: how far the shadows are lifted and the tones compressed"),
            value: Double(strength),
            range: 0...100,
            valueText: "\(strength)",
            accessibilityName: String(localized: "Strength", comment: "HDR slider: how far the shadows are lifted and the tones compressed"),
            onBeginDrag: {},
            onDrag: { value in
                let next = (value.rounded()) / 100
                if abs(next - model.hdrOptions.strength) > 0.001 { model.hdrOptions.strength = next }
            },
            onReset: { model.hdrOptions.strength = HDROptions.standard.strength }
        )
    }

    /// The warnings, or the line about alignment when there are none.
    @ViewBuilder
    private func hdrNotes(_ model: PhotoStackModel) -> some View {
        if model.hdrNotes.isEmpty {
            Label(
                "Frames are lined up before merging, so a handheld series still works — a tripod still works better.",
                systemImage: "info.circle"
            )
            .font(EditorTheme.maskSubtitle)
            .foregroundStyle(theme.tools.dimText)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            ForEach(model.hdrNotes, id: \.self) { note in
                Label(note, systemImage: "exclamationmark.triangle")
                    .font(EditorTheme.maskSubtitle)
                    .foregroundStyle(theme.tools.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func panel(_ model: PhotoStackModel) -> some View {
        @Bindable var model = model
        let isInspector = width >= WideLayout.minimumWidth
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            // An inspector opens with the frames (iPad portrait, the Duo's
            // inner display); the iPad sidebar has its own column.
            if isInspector, !showsFramesSidebar, !usesDuoRail {
                framesSection(model)
            }
            // Only Stack Exposures has a choice to make; Focus Stack is one job.
            if presentation.purpose.showsModePicker {
                Picker("Mode", selection: $model.mode) {
                    ForEach(presentation.purpose.stackModes) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Text(presentation.purpose == .hdr ? Self.hdrDescription : model.mode.purposeDescription)
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if presentation.purpose == .hdr {
                hdrControls(model)
            } else if model.mode == .focusStack {
                if model.isRetouching {
                    retouchControls(model)
                } else {
                    focusControls(model)
                }
            }

            panelNotes(model)

            if !isInspector {
                framesSection(model)
            }
        }
        .padding(AppTheme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.tools.panelSolid)
        // On the panel, not beside the screen's alert: two presentations on
        // one view and the alert never shows. On the Duo the panel is not
        // shown and the rail hosts it.
        .clearRetouchAlert(model)
    }
    /// What the panel says under its controls: frames left out, and how the
    /// frames are lined up. Shared by the panel and Stack Exposures' strip.
    @ViewBuilder
    private func panelNotes(_ model: PhotoStackModel) -> some View {
        // Frames that could not be downloaded, or have another shape, are
        // rows of the Frames list now, with its Retry (FS-01.09 §3b).
        if presentation.purpose == .hdr {
            hdrNotes(model)
        } else if let message = model.excludedFramesMessage {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(EditorTheme.maskSubtitle)
                .foregroundStyle(theme.tools.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else if model.mode.needsAlignment {
            Label(
                "Frames are lined up before stacking, so a handheld sequence still works — a tripod still works better.",
                systemImage: "info.circle"
            )
            .font(EditorTheme.maskSubtitle)
            .foregroundStyle(theme.tools.dimText)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Stage and inspector side by side (iPad).
    private func wideLayout(_ model: PhotoStackModel) -> some View {
        HStack(spacing: 0) {
            if showsFramesSidebar, isFramesSidebarVisible {
                ScrollView {
                    PhotoStackFramesList(model: model)
                        .padding(.horizontal, AppTheme.Spacing.lg)
                }
                .frame(width: Self.framesSidebarWidth)
                .background(theme.tools.panelSolid)
                .transition(.move(edge: .leading))
            }
            stage(model)
            if model.cannotLineUp, !showsFramesSidebar {
                ScrollView {
                    lineUpFramesPanel(model)
                }
                .frame(width: Self.inspectorWidth)
                .background(theme.tools.panelSolid)
            } else if !model.cannotLineUp {
                ScrollView {
                    panel(model)
                }
                .frame(width: Self.inspectorWidth)
                .background(theme.tools.panelSolid)
            }
        }
    }

    /// The iPad's left Frames column: an iPad (not the Duo) wide enough for
    /// it beside the inspector.
    private var showsFramesSidebar: Bool {
        !isDuoInner && width >= Self.framesSidebarMinimumWidth
    }

    /// What the panel keeps when the frames will not line up: the list, open,
    /// so the frame that does not belong can be taken out and the rest tried
    /// again.
    private func lineUpFramesPanel(_ model: PhotoStackModel) -> some View {
        PhotoStackFramesList(model: model)
            .padding(AppTheme.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.tools.panelSolid)
    }

    /// The collapsible Frames list of a panel or an inspector.
    private func framesSection(_ model: PhotoStackModel) -> some View {
        PhotoStackFramesList(
            model: model,
            isExpanded: $isFramesListExpanded,
            visibleRowLimit: PhotoStackFramesList.visibleRows
        )
    }

    /// Name and exposure of each frame from the index; server copies have no
    /// row there and show their file name.
    static func frameDetails(for photos: [PhotoEditOrigin], queries: LibraryQueries) -> [String: StackFrameDetail] {
        let ids = photos.compactMap { $0.asset?.localIdentifier }
        guard let rows = try? queries.metadata(assetIds: ids) else { return [:] }
        return rows.mapValues { row in
            StackFrameDetail(name: row.originalFilename, shutterSeconds: row.shutterSpeedSeconds,
                             aperture: row.aperture, iso: row.iso)
        }
    }

    /// Whether the Duo's right strip carries the buttons.
    private var usesDuoRail: Bool { isDuoInner && width >= WideLayout.minimumWidth }

    /// The Duo's right strip: Save round on top; one cell per control, each
    /// opening its own narrow panel (a list for a choice, a vertical slider
    /// for a value — user 2026-12-12, boards `DI_FocusStack`,
    /// `DI_StackExposures`); the frame tools at thumb height. What each mode
    /// is for stays with VoiceOver, as the hint; its name is under the title.
    private func duoRail(_ model: PhotoStackModel) -> some View {
        DuoToolRail {
            DuoRailButton(
                systemImage: presentation.serverExport == nil ? "checkmark" : "square.and.arrow.up",
                accessibilityLabel: saveTitle,
                isProminent: true,
                isEnabled: model.canSave
            ) {
                runPaid(.combineSave) { isChoosingFormat = true }
            }
        } panels: {
            DuoRailGroup {
                if presentation.purpose.showsModePicker {
                    framesCell(model)
                } else if presentation.purpose == .hdr {
                    duoCell(.deghost)
                    duoCell(.strength)
                } else if model.isRetouching {
                    duoCell(.brush)
                    duoCell(.source)
                    DuoRailCell(systemImage: "arrow.uturn.backward",
                                accessibilityLabel: String(localized: "Undo")) {
                        model.undoRetouchStroke()
                    }
                    .disabled(!model.canUndoRetouch)
                } else {
                    duoCell(.method)
                    duoCell(.radius)
                    duoCell(.smoothing)
                }
            }
            .disabled(model.cannotLineUp)
        } tools: {
            if presentation.purpose.showsModePicker {
                DuoRailGroup {
                    ForEach(presentation.purpose.stackModes) { mode in
                        DuoRailCell(systemImage: mode.systemImage, accessibilityLabel: mode.displayName,
                                    isSelected: model.mode == mode) {
                            model.mode = mode
                        }
                        .accessibilityHint(mode.purposeDescription)
                    }
                }
            } else {
                DuoRailGroup {
                    framesCell(model)
                    if model.mode == .focusStack, presentation.purpose != .hdr {
                        DuoRailCell(systemImage: "paintbrush.pointed",
                                    accessibilityLabel: model.isRetouching
                                        ? String(localized: "Done Retouching", comment: "Duo Focus Stack rail: leaves the retouch brush")
                                        : String(localized: "Retouch"),
                                    isSelected: model.isRetouching) {
                            if model.isRetouching { model.endRetouch() } else { model.beginRetouch() }
                        }
                        .disabled(!model.canRetouch)
                    }
                }
            }
        }
        // A load or a save is running: the tools would wait anyway.
        .disabled(model.blockingStep != nil)
    }

    private func duoCell(_ panel: DuoStackPanel) -> some View {
        DuoRailCell(systemImage: panel.systemImage, accessibilityLabel: panel.title,
                    isSelected: duoPanel == panel) {
            toggleDuoPanel(panel)
        }
    }

    /// Frames, dotted when a frame did not load or the merge has a warning.
    private func framesCell(_ model: PhotoStackModel) -> some View {
        DuoRailCell(systemImage: DuoStackPanel.frames.systemImage,
                    accessibilityLabel: DuoStackPanel.frames.title,
                    isSelected: duoPanel == .frames,
                    hasBadge: model.missingFrameCount > 0
                        || (presentation.purpose == .hdr && !model.hdrNotes.isEmpty)
                        || model.excludedFramesMessage != nil) {
            toggleDuoPanel(.frames)
        }
        .accessibilityValue(model.missingFrameCount > 0
            ? String(localized: "\(model.missingFrameCount) couldn't be downloaded",
                     comment: "Duo Frames cell, VoiceOver: frames that did not load")
            : "")
    }

    private func toggleDuoPanel(_ panel: DuoStackPanel) {
        withAnimation(AppTheme.Motion.standard) {
            duoPanel = duoPanel == panel ? nil : panel
        }
    }

    private func closeDuoPanel() {
        withAnimation(AppTheme.Motion.standard) { duoPanel = nil }
    }

    /// The panel one rail cell opens.
    @ViewBuilder
    private func duoPanelView(_ panel: DuoStackPanel, _ model: PhotoStackModel) -> some View {
        switch panel {
        case .frames:
            DuoRailPanel(title: nil, onDismiss: closeDuoPanel) {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                    PhotoStackFramesList(model: model)
                    // Warnings and the line about alignment: the phone's
                    // panel shows them under its controls.
                    panelNotes(model)
                }
                .padding(.horizontal, AppTheme.Spacing.lg)
            }
        case .method:
            DuoRailPanel(title: panel.title, width: DuoRail.listWidth, onDismiss: closeDuoPanel) {
                VStack(spacing: 2) {
                    ForEach(FocusStackOptions.Method.allCases) { method in
                        DuoRailListRow(title: method.displayName, subtitle: method.purposeDescription,
                                       isSelected: model.focusOptions.method == method) {
                            model.selectFocusMethod(method)
                        }
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.xs)
            }
        case .radius:
            sliderPanel(panel) {
                let options = model.focusOptions
                DuoRailSlider(
                    value: Double(options.radius), range: 1...10, valueText: "\(options.radius)",
                    step: 1, accessibilityName: panel.title,
                    onDrag: { value in
                        let radius = Int(value.rounded())
                        if radius != model.focusOptions.radius {
                            model.requestFocusOptions(FocusStackOptions(method: options.method, radius: radius, smoothing: model.focusOptions.smoothing))
                        }
                    },
                    onReset: {
                        let defaults = FocusStackOptions.defaults(for: options.method)
                        model.requestFocusOptions(FocusStackOptions(method: options.method, radius: defaults.radius, smoothing: model.focusOptions.smoothing))
                    }
                )
            }
        case .smoothing:
            sliderPanel(panel) {
                let options = model.focusOptions
                DuoRailSlider(
                    value: Double(options.smoothing), range: 0...10, valueText: "\(options.smoothing)",
                    step: 1, accessibilityName: panel.title,
                    onDrag: { value in
                        let smoothing = Int(value.rounded())
                        if smoothing != model.focusOptions.smoothing {
                            model.requestFocusOptions(FocusStackOptions(method: options.method, radius: model.focusOptions.radius, smoothing: smoothing))
                        }
                    },
                    onReset: {
                        let defaults = FocusStackOptions.defaults(for: options.method)
                        model.requestFocusOptions(FocusStackOptions(method: options.method, radius: model.focusOptions.radius, smoothing: defaults.smoothing))
                    }
                )
            }
        case .deghost:
            DuoRailPanel(title: panel.title, width: DuoRail.listWidth, onDismiss: closeDuoPanel) {
                VStack(spacing: 2) {
                    ForEach(HDRDeghost.allCases) { level in
                        DuoRailListRow(title: level.displayName, subtitle: level.purposeDescription,
                                       isSelected: model.hdrOptions.deghost == level) {
                            model.hdrOptions.deghost = level
                        }
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.xs)
            }
        case .strength:
            sliderPanel(panel) {
                let strength = Int((model.hdrOptions.strength * 100).rounded())
                DuoRailSlider(
                    value: Double(strength), range: 0...100, valueText: "\(strength)",
                    step: 5, accessibilityName: panel.title,
                    onDrag: { value in
                        let next = value.rounded() / 100
                        if abs(next - model.hdrOptions.strength) > 0.001 { model.hdrOptions.strength = next }
                    },
                    onReset: { model.hdrOptions.strength = HDROptions.standard.strength }
                )
            }
        case .brush:
            sliderPanel(panel) {
                let size = Int((model.brushSize * 100).rounded())
                DuoRailSlider(
                    value: model.brushSize * 100,
                    range: (PhotoStackModel.brushSizeRange.lowerBound * 100)...(PhotoStackModel.brushSizeRange.upperBound * 100),
                    valueText: "\(size)",
                    accessibilityName: String(localized: "Brush size", comment: "Focus Stack retouch slider: brush width, accessibility name"),
                    onDrag: { model.brushSize = $0 / 100 },
                    onReset: { model.brushSize = 0.06 }
                )
            }
        case .source:
            DuoRailPanel(title: panel.title, width: DuoRail.shortListWidth, onDismiss: closeDuoPanel) {
                duoSourceList(model)
            }
        }
    }

    private func sliderPanel<Content: View>(_ panel: DuoStackPanel, @ViewBuilder content: () -> Content) -> some View {
        DuoRailPanel(title: panel.title, width: DuoRail.sliderWidth, onDismiss: closeDuoPanel, content: content)
    }

    /// The frame a retouch stroke paints from: Auto, then each frame — the
    /// phone's strip, stood up.
    private func duoSourceList(_ model: PhotoStackModel) -> some View {
        let side = DuoRail.shortListWidth - 2 * AppTheme.Spacing.md
        return VStack(spacing: AppTheme.Spacing.sm) {
            Button {
                model.pickRetouchFrame(nil)
            } label: {
                Text("Auto")
                    .font(EditorTheme.rowLabel.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: side, height: AppTheme.Size.minTouch)
                    .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.sm))
                    .selectionRing(model.picksFrameAutomatically, radius: AppTheme.Radius.sm)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pick the sharpest frame automatically")
            .accessibilityAddTraits(model.picksFrameAutomatically ? [.isSelected, .isButton] : .isButton)

            ForEach(model.retouchableFrames, id: \.self) { index in
                let isCurrent = model.retouchFrame == index
                Button {
                    model.pickRetouchFrame(index)
                } label: {
                    EditorFilmstripThumbnail(photo: model.loadedPhotos[index], photoLibrary: dependencies.photoLibrary)
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
                        .overlay {
                            RoundedRectangle.app(AppTheme.Radius.sm)
                                .strokeBorder(
                                    isCurrent ? (model.picksFrameAutomatically ? theme.tools.secondaryText : theme.accent) : Color.clear,
                                    lineWidth: 2
                                )
                        }
                        .opacity(isCurrent ? 1 : 0.72)
                        // Two frames of one stack look alike: the number is
                        // how the user tells which one they paint from.
                        .overlay(alignment: .bottomLeading) {
                            Text("\(index + 1)")
                                .font(EditorTheme.font(.caption, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, AppTheme.Spacing.xs)
                                .background(theme.overlayPill, in: RoundedRectangle.app(AppTheme.Radius.sm))
                                .padding(AppTheme.Spacing.xs)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Frame \(index + 1) of \(model.loadedPhotos.count)")
                .accessibilityAddTraits(isCurrent ? [.isSelected, .isButton] : .isButton)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var saveTitle: String {
        presentation.serverExport == nil
            ? String(localized: "Save")
            : String(localized: "Export…", comment: "Combine of server photos: choose where the result goes")
    }
}

extension View {
    /// Presents a Combine Photos screen. There is no onDismiss on purpose:
    /// Cancel leaves the selection as it was (FS-01.09 §3); only a save reports
    /// back, through `onSaved`.
    func photoStackCover(
        _ presentation: Binding<PhotoStackPresentation?>,
        onSaved: @escaping (String) -> Void,
        onChooseOther: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        fullScreenCover(item: presentation, onDismiss: onDismiss) { presentation in
            PhotoStackScreen(presentation: presentation, onSaved: onSaved, onChooseOther: onChooseOther)
        }
    }
}

/// The stage's corner spinner for a preview re-render. It waits 0.6 s before
/// it shows, so a quick render does not blink anything at all.
private struct PreviewRenderSpinner: View {
    @State private var isVisible = false

    var body: some View {
        ProgressView()
            .tint(.white)
            .padding(AppTheme.Spacing.sm)
            .background(.black.opacity(0.5), in: Circle())
            .opacity(isVisible ? 1 : 0)
            .accessibilityLabel(String(localized: "Updating preview", comment: "Stack screen: VoiceOver label of the small spinner shown while the preview re-renders"))
            .task {
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation(.easeIn(duration: 0.15)) { isVisible = true }
            }
    }
}

/// A panel the Duo's rail opens on a stack screen.
private enum DuoStackPanel: Hashable {
    case frames, method, radius, smoothing, deghost, strength, brush, source

    var title: String {
        switch self {
        case .frames: String(localized: "Frames", comment: "Duo create screen: rail button that opens the list of frames")
        case .method: String(localized: "Method", comment: "Focus Stack: how the sharpest frame is chosen")
        case .radius: String(localized: "Radius", comment: "Focus Stack slider: size of the area sharpness is judged over")
        case .smoothing: String(localized: "Smoothing", comment: "Focus Stack slider: how much the choice between frames is blurred")
        case .deghost: String(localized: "Deghost", comment: "HDR control: how hard the merge looks for things that moved between frames")
        case .strength: String(localized: "Strength", comment: "HDR slider: how far the shadows are lifted and the tones compressed")
        case .brush: String(localized: "Brush", comment: "Focus Stack retouch slider: brush width")
        case .source: String(localized: "Source", comment: "Focus Stack retouch: the frame a stroke paints from")
        }
    }

    var systemImage: String {
        switch self {
        case .frames: "square.stack.3d.up"
        case .method: "square.stack.3d.down.right"
        case .radius: "circle.dashed"
        case .smoothing: "drop"
        case .deghost: "figure.walk.motion"
        case .strength: "sun.max"
        case .brush: "paintbrush.pointed"
        case .source: "photo.on.rectangle.angled"
        }
    }
}

extension View {
    /// Asks before a Method, Radius or Smoothing change wipes the retouch.
    /// An alert, not a confirmation dialog: iOS 26 draws that as a popover
    /// with its Cancel hidden (REVIEW_QUEUE 2026-09-19, the Settings blocker).
    fileprivate func clearRetouchAlert(_ model: PhotoStackModel) -> some View {
        alert(
            "Clear Retouch?",
            isPresented: Binding(get: { model.pendingFocusOptions != nil }, set: { if !$0 { model.pendingFocusOptions = nil } })
        ) {
            Button("Clear Retouch and Change", role: .destructive) { model.confirmPendingFocusOptions() }
            Button("Keep Retouch", role: .cancel) { model.pendingFocusOptions = nil }
        } message: {
            Text("Your retouch strokes were painted over this stack. Changing Method, Radius or Smoothing clears them.")
        }
    }
}
