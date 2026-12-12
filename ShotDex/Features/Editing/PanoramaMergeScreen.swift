import Photos
import ShotDexKit
import SwiftUI

/// What the panorama screen was opened with.
struct PanoramaMergePresentation: Identifiable {
    let photos: [PhotoEditOrigin]
    /// Server photos (FS-17.06 §5b): Save opens the export sheet instead of
    /// writing to Photos.
    var serverExport: ServerExportContext?

    init(assets: [PHAsset]) {
        self.photos = assets.map(PhotoEditOrigin.asset)
    }

    init(serverPhotos: [FetchedServerPhoto], export: ServerExportContext?) {
        self.photos = serverPhotos.map(PhotoEditOrigin.serverFile)
        self.serverExport = export
    }

    var id: String { photos.first?.id ?? UUID().uuidString }
}

/// Joins a run of overlapping frames into one photo.
///
/// A tier-D tool (DESIGN.md §10.3): Cancel and Save on a top bar, the picture
/// on a black stage, one panel of controls. Not a mode of Combine Photos — the
/// combine modes stack frames that sit on top of each other, and this joins
/// frames that sit beside each other.
struct PanoramaMergeScreen: View {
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
    @Environment(PhotoLibraryService.self) private var photoLibrary

    let presentation: PanoramaMergePresentation
    var onSaved: ((String) -> Void)?
    /// "Choose Other Photos" on a stage that could not join the frames.
    /// Called as the screen closes; nil just closes (a selection host
    /// keeps its selection).
    var onChooseOther: (() -> Void)?

    @State private var model: PanoramaMergeModel?
    /// The Duo's rail panel; its cell closes it and the picture takes the room.
    /// The panel open beside the Duo's rail.
    @State private var duoPanel: DuoPanoramaPanel?
    @State private var serverExportModel: ServerExportModel?

    var body: some View {
        GeometryReader { proxy in
            // The same rule as the editor (DESIGN.md §10.3): wide enough, tall
            // enough, and actually landscape. A sidebar is paid for in width,
            // which only a landscape window has spare — and a panorama is the
            // flattest thing this app shows, so height is the thing it cannot
            // give up.
            let wide = EditorLayoutMetrics.usesSidebar(width: proxy.size.width, height: proxy.size.height)
                && proxy.size.width > proxy.size.height

            ZStack {
                theme.tools.background.ignoresSafeArea()
                if let model {
                    if wide, isDuoInner {
                        // The Duo's inner display: Save and Arrange go in the
                        // strip on the right that iOS keeps for its status
                        // bar, as the app's own tab bar does there (user
                        // 2026-12-12, board `DI_Panorama`).
                        VStack(spacing: 0) {
                            topBar(model, savesFromRail: true)
                            HStack(spacing: 0) {
                                // Flush to the panel; a tap on the picture puts
                                // it away, except while arranging, where every
                                // touch moves a frame (user 2026-12-12).
                                stage(model)
                                    .duoRailDismissesOnTap(duoPanel != nil && !model.isArranging) { closeDuoPanel() }
                                if model.hasPicture, let duoPanel {
                                    duoPanelView(duoPanel, model)
                                }
                                duoRail(model)
                                    .frame(width: DuoRail.width(trailingInset: proxy.safeAreaInsets.trailing))
                            }
                            .ignoresSafeArea(edges: .trailing)
                        }
                    } else if wide {
                        VStack(spacing: 0) {
                            topBar(model)
                            HStack(spacing: 0) {
                                stage(model)
                                if model.hasPicture {
                                    panelColumn(model, bottomInset: proxy.safeAreaInsets.bottom)
                                }
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            topBar(model)
                            stage(model)
                            if model.hasPicture {
                                panel(model, bottomInset: proxy.safeAreaInsets.bottom)
                            }
                        }
                    }
                } else {
                    ProgressView().tint(.white)
                }
            }
            .overlay { if let model, model.isSaving { savingOverlay(model) } }
        }
        .toolsColorScheme()
        .interactiveDismissDisabled(model?.isSaving == true)
        .task {
            guard model == nil else { return }
            let workDirectory = presentation.serverExport?.workDirectory
            let created: PanoramaMergeModel
            if let workDirectory {
                created = PanoramaMergeModel(
                    photos: presentation.photos,
                    photoLibrary: photoLibrary,
                    stitch: .composing(into: workDirectory),
                    serverWorkDirectory: workDirectory
                )
            } else {
                created = PanoramaMergeModel(
                    photos: presentation.photos.filter { $0.asset?.mediaType == .image },
                    photoLibrary: photoLibrary,
                    stitch: dependencies.panoramaStitchService
                )
            }
            model = created
            await created.load()
        }
        .onChange(of: model?.savedAssetID) {
            guard let identifier = model?.savedAssetID else { return }
            onSaved?(identifier)
            dismiss()
        }
        .onChange(of: model?.composedFile) {
            guard let file = model?.composedFile, let context = presentation.serverExport else { return }
            serverExportModel = .makeComposed(
                .init(file: file, tool: .panorama, firstFilename: presentation.photos.first?.filename ?? ""),
                photos: presentation.photos.compactMap(\.serverFile),
                context: context,
                dependencies: dependencies
            )
        }
        .unlockSheet(item: $unlockRequest)
        .onDisappear { paidGate?.cancel() }
        .sheet(item: $serverExportModel, onDismiss: { model?.composedFile = nil }) { exportModel in
            ServerExportSheet(model: exportModel) {
                serverExportModel = nil
                presentation.serverExport?.onExported()
                dismiss()
            }
        }
        .alert(
            "Couldn't Save",
            isPresented: Binding(
                get: { model?.errorMessage != nil },
                set: { if !$0 { model?.dismissError() } }
            )
        ) {
            Button("OK") { model?.dismissError() }
        } message: {
            Text(model?.errorMessage ?? "")
        }
    }

    // MARK: Chrome

    private func topBar(_ model: PanoramaMergeModel, savesFromRail: Bool = false) -> some View {
        HStack {
            Button("Cancel") { dismiss() }
                .foregroundStyle(.white)
                .disabled(model.isSaving)
            Spacer()
            Text("Panorama")
                .font(EditorTheme.sidebarTitle)
                .foregroundStyle(.white)
                .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
            Spacer()
            Button(saveTitle) { runPaid(.combineSave) { model.save() } }
                .fontWeight(.semibold)
                .foregroundStyle(model.canSave ? theme.accent : theme.tools.dimText)
                .disabled(!model.canSave)
                .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
                // On the Duo, Save is the rail's round button; this one keeps
                // its room so the title stays centred.
                .opacity(savesFromRail ? 0 : 1)
                .accessibilityHidden(savesFromRail)
                .allowsHitTesting(!savesFromRail)
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(height: AppTheme.Size.minTouch + AppTheme.Spacing.md)
        // The Duo's inner display has no top safe area but ~66pt corner
        // curves; Cancel and Save sat at y 17 in them.
        .padding(.top, isDuoInner ? CompareLayout.duoInnerTopInset - AppTheme.Spacing.lg : 0)
    }

    /// The stage measures itself once and hands the picture's rectangle to
    /// both halves of Arrange. An outline dragged off the picture and a photo
    /// dragged up from the strip below it have to arrive at the same numbers,
    /// which they only do if both are told where the picture is by the same
    /// measurement, in the same coordinate space.
    private func stage(_ model: PanoramaMergeModel) -> some View {
        GeometryReader { proxy in
            let imageRect = model.preview.map { preview in
                PanoramaMergeModel.fittedRect(
                    imageSize: CGSize(width: preview.width, height: preview.height),
                    in: CGRect(origin: .zero, size: proxy.size)
                )
            } ?? .zero
            stageContent(model, imageRect: imageRect)
                .coordinateSpace(name: PanoramaArrangeSpace.name)
                // Where a photo lifted out of the Not Placed strip lands. The
                // whole stage takes the drop, not just the picture: aiming at
                // a panorama one finger-width tall is not a thing to ask of
                // anyone, and a drop beside it still says which end was meant.
                .dropDestination(for: String.self) { items, location in
                    guard model.isArranging,
                          let token = items.first,
                          let frame = PanoramaFrameDrag.frame(from: token),
                          imageRect.width > 0
                    else { return false }
                    model.place(
                        frame: frame,
                        at: CGPoint(
                            x: (location.x - imageRect.minX) / imageRect.width,
                            y: (location.y - imageRect.minY) / imageRect.height
                        )
                    )
                    return true
                }
                .overlay(alignment: .topTrailing) { refiningBadge(model) }
                .overlay(alignment: .bottom) { notPlaced(model, imageRect: imageRect) }
        }
        .background(Color.black)
    }

    private func stageContent(_ model: PanoramaMergeModel, imageRect: CGRect) -> some View {
        ZStack {
            Color.black
            if let preview = model.preview {
                Image(decorative: preview, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Panorama preview")
            }
            if model.isArranging {
                PanoramaArrangeOverlay(model: model, imageRect: imageRect)
            }
            switch model.state {
            case .confirming(let estimate):
                confirmation(model, estimate: estimate)
            case .loading(let done, let total):
                working("Loading \(done + 1) of \(total)…")
            case .stitching(let message):
                working(message)
            case .noOverlap:
                message(
                    "These photos don't overlap",
                    detail: "Frames need to overlap by about a third for ShotDex to join them."
                ) { chooseOtherButton }
            case .unavailable(let count):
                message(
                    "^[\(count) photo](inflect: true) couldn't be downloaded",
                    detail: "They're stored in iCloud. Check your connection and try again."
                ) {
                    // Neutral: recovering is not the screen's step, Save is
                    // (Darkroom 18i, D8).
                    Button("Retry") { Task { await model.load() } }
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, AppTheme.Spacing.lg)
                        .frame(height: AppTheme.Size.minTouch)
                        .background(theme.tools.control, in: Capsule())
                }
            case .failed(let text):
                message("Couldn't build the panorama", detail: "\(text)") { chooseOtherButton }
            case .ready:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The one screen that asks before it starts. Continue is the accented
    /// choice because the photographer picked these photos on purpose; Cancel
    /// is a plain button beside it, and the top bar's Cancel does the same
    /// thing (FS-14.01 §1).
    private func confirmation(_ model: PanoramaMergeModel, estimate: String) -> some View {
        VStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: "pano")
                .font(EditorTheme.font(size: 32))
                .foregroundStyle(theme.tools.dimText)
            Text("This will take a while")
                .font(EditorTheme.sidebarTitle)
                .foregroundStyle(.white)
            Text("About \(estimate) for ^[\(model.photos.count) photo](inflect: true).")
                .font(EditorTheme.maskSubtitle)
                .foregroundStyle(theme.tools.secondaryText)
                .multilineTextAlignment(.center)
            HStack(spacing: AppTheme.Spacing.md) {
                Button("Cancel") { dismiss() }
                    .foregroundStyle(.white)
                Button("Continue") { model.confirmLongStitch() }
                    .fontWeight(.semibold)
                    .foregroundStyle(AppAccent.onFill)
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .frame(height: AppTheme.Size.minTouch)
                    .background(theme.accent, in: Capsule())
            }
            .padding(.top, AppTheme.Spacing.sm)
        }
        .padding(AppTheme.Spacing.xl)
    }

    @ViewBuilder
    private func refiningBadge(_ model: PanoramaMergeModel) -> some View {
        if model.isRefining, model.preview != nil {
            ProgressView()
                .controlSize(.small)
                .tint(.white)
                .padding(AppTheme.Spacing.sm)
                .editorGlass(Circle())
                .padding(AppTheme.Spacing.md)
                .accessibilityLabel("Sharpening the preview")
        }
    }

    /// Frames that could not be joined. Named, never dropped in silence
    /// (FS-14.01 §2), and once Arrange is on, draggable back in.
    @ViewBuilder
    private func notPlaced(_ model: PanoramaMergeModel, imageRect: CGRect) -> some View {
        if model.isArranging {
            VStack(spacing: AppTheme.Spacing.sm) {
                if let message = model.arrangeMessage {
                    Text(message)
                        .font(EditorTheme.maskSubtitle)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AppTheme.Spacing.md)
                        .padding(.vertical, AppTheme.Spacing.sm)
                        .editorGlass(Capsule())
                        .padding(.horizontal, AppTheme.Spacing.md)
                }
                if !model.unplaced.isEmpty {
                    PanoramaNotPlacedStrip(model: model, imageRect: imageRect)
                }
            }
            .padding(.bottom, AppTheme.Spacing.md)
        } else if !model.unplaced.isEmpty {
            Label(
                "^[\(model.unplaced.count) photo](inflect: true) not placed",
                systemImage: "exclamationmark.triangle"
            )
            .font(EditorTheme.maskSubtitle)
            .foregroundStyle(.white)
            .padding(.horizontal, AppTheme.Spacing.md)
            .padding(.vertical, AppTheme.Spacing.sm)
            .editorGlass(Capsule())
            .padding(.bottom, AppTheme.Spacing.md)
        }
    }

    private func working(_ text: String) -> some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            ProgressView().tint(.white)
            Text(text)
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.secondaryText)
        }
    }

    /// The app's one empty state (system sizes, so the line of why is
    /// readable on a 13" display too, where the old 11pt caption was not).
    private func message(
        _ title: LocalizedStringKey,
        detail: LocalizedStringKey,
        @ViewBuilder action: () -> some View = { EmptyView() }
    ) -> some View {
        ThemeEmptyState {
            Label(title, systemImage: "pano")
        } description: {
            Text(detail)
        } actions: {
            action()
        }
    }

    /// Neutral, like Retry: Save is the screen's one accent (Darkroom 18i, D8).
    private var chooseOtherButton: some View {
        Button(String(localized: "Choose Other Photos", comment: "Combine stage button: close and pick different photos")) {
            // Before dismiss: the host still knows which tool this was.
            onChooseOther?()
            dismiss()
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(.white)
    }

    // MARK: Panel

    private var saveTitle: String {
        presentation.serverExport == nil
            ? String(localized: "Save")
            : String(localized: "Export…", comment: "Panorama of server photos: choose where the result goes")
    }

    /// The Duo's right strip: Save alone on top, a cell per setting, Arrange
    /// at thumb height.
    private func duoRail(_ model: PanoramaMergeModel) -> some View {
        DuoToolRail {
            DuoRailButton(
                systemImage: presentation.serverExport == nil ? "checkmark" : "square.and.arrow.up",
                accessibilityLabel: saveTitle,
                isProminent: true,
                isEnabled: model.canSave
            ) {
                runPaid(.combineSave) { model.save() }
            }
        } panels: {
            // One cell per setting, in the order the picture is built
            // (FS-14.01 §3); each opens its own narrow panel.
            DuoRailGroup {
                duoCell(.projection)
                duoCell(.boundaryWarp)
                duoCell(.size)
                // A switch, not a panel: its glyph is lit while it is on.
                DuoRailCell(systemImage: "crop", accessibilityLabel: String(localized: "Auto Crop"),
                            isOn: model.autoCrop) {
                    model.autoCrop.toggle()
                }
                .accessibilityValue(model.autoCrop ? String(localized: "On") : String(localized: "Off"))
                .accessibilityAddTraits(.isToggle)
            }
            .disabled(!model.hasPicture)
        } tools: {
            DuoRailGroup {
                DuoRailCell(systemImage: "square.on.square.dashed",
                            accessibilityLabel: model.isArranging ? String(localized: "Done Arranging") : String(localized: "Arrange"),
                            isSelected: model.isArranging) {
                    model.toggleArrange()
                }
                // Placing a frame takes a moment; its spinner is in the
                // panel row the Duo does not show.
                .disabled(!model.canArrange || model.isArrangingFrame)
            }
        }
        .disabled(model.isSaving)
    }

    private func duoCell(_ panel: DuoPanoramaPanel) -> some View {
        DuoRailCell(systemImage: panel.systemImage, accessibilityLabel: panel.title,
                    isSelected: duoPanel == panel) {
            withAnimation(AppTheme.Motion.standard) { duoPanel = duoPanel == panel ? nil : panel }
        }
    }

    private func closeDuoPanel() {
        withAnimation(AppTheme.Motion.standard) { duoPanel = nil }
    }

    @ViewBuilder
    private func duoPanelView(_ panel: DuoPanoramaPanel, _ model: PanoramaMergeModel) -> some View {
        switch panel {
        case .projection:
            DuoRailPanel(title: panel.title, width: DuoRail.listWidth, onDismiss: closeDuoPanel) {
                VStack(spacing: 2) {
                    ForEach(PanoramaProjectionKind.allCases, id: \.self) { kind in
                        let availability = model.availability.first { $0.kind == kind }
                        DuoRailListRow(title: kind.title,
                                       subtitle: availability?.reason?.sentence ?? kind.explanation,
                                       isSelected: model.projection == kind) {
                            model.projection = kind
                        }
                        .disabled(!(availability?.isAvailable ?? true))
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.xs)
            }
        case .boundaryWarp:
            DuoRailPanel(title: panel.title, width: DuoRail.sliderWidth, onDismiss: closeDuoPanel) {
                DuoRailSlider(
                    value: model.boundaryWarp * 100, range: 0...100,
                    valueText: "\(Int((model.boundaryWarp * 100).rounded()))",
                    detent: 0,
                    accessibilityName: panel.title,
                    onDrag: { model.boundaryWarp = min(1, max(0, $0 / 100)) },
                    onReset: { model.boundaryWarp = 0 }
                )
            }
        case .size:
            DuoRailPanel(title: panel.title, width: DuoRail.sliderWidth, onDismiss: closeDuoPanel) {
                DuoRailSlider(
                    value: model.sizeScale * 100, range: 25...100,
                    valueText: "\(Int((model.sizeScale * 100).rounded()))%",
                    detail: model.estimateText,
                    detailColor: model.spaceShortfall == nil ? nil : theme.danger,
                    detent: 100,
                    accessibilityName: String(localized: "Output size"),
                    onDrag: { model.sizeScale = min(1, max(0.25, $0 / 100)) },
                    onReset: { model.sizeScale = 1 }
                )
            }
        }
    }

    /// `bottomInset` is the home-indicator strip. The panel's background runs
    /// under it, which is right — a slab that stops short leaves a black band —
    /// but the last control must not, or the Size slider ends up under the
    /// indicator where a drag is the system's gesture and not ours.
    private func panel(_ model: PanoramaMergeModel, bottomInset: CGFloat) -> some View {
        PanoramaMergePanel(model: model)
            .padding(AppTheme.Spacing.lg)
            .padding(.bottom, bottomInset)
            .background(theme.tools.panelSolid)
    }

    private func panelColumn(_ model: PanoramaMergeModel, bottomInset: CGFloat) -> some View {
        ScrollView {
            PanoramaMergePanel(model: model)
                .padding(AppTheme.Spacing.lg)
                .padding(.bottom, bottomInset)
        }
        .frame(width: EditorLayoutMetrics.sidebarDefaultWidth)
        .background(theme.tools.panelSolid)
    }

    // MARK: Saving

    /// A full-screen lock while the picture is written (DESIGN.md §10.3): this
    /// can run for a minute on a big panorama, and everything on the screen
    /// behind it would change what is being written.
    private func savingOverlay(_ model: PanoramaMergeModel) -> some View {
        let fraction = model.saveProgress ?? 0
        return JobProgressCard(
            title: String(localized: "Saving Panorama", comment: "Panorama progress card headline while the stitch is written"),
            fraction: fraction,
            detail: String(localized: "\(Int(fraction * 100))%", comment: "Panorama progress card detail: percent written"),
            cancelRole: .destructive,
            style: .editor,
            onCancel: { model.cancelSave() }
        )
        .jobProgressScrim()
    }
}

extension View {
    /// Cancel leaves the selection where it was — the photographer who backs
    /// out of a stitch usually wants to try a different set of frames, not to
    /// pick all of them again (FS-01.09 §3, FS-14.01 §6). Only a save ends
    /// selection, through `onSaved`.
    func panoramaMergeCover(
        _ presentation: Binding<PanoramaMergePresentation?>,
        onSaved: @escaping (String) -> Void,
        onChooseOther: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        fullScreenCover(item: presentation, onDismiss: onDismiss) { presentation in
            PanoramaMergeScreen(presentation: presentation, onSaved: onSaved, onChooseOther: onChooseOther)
        }
    }
}

/// A panel the Duo's rail opens on the panorama screen (board `DI_Panorama`).
private enum DuoPanoramaPanel {
    case projection, boundaryWarp, size

    var title: String {
        switch self {
        case .projection: String(localized: "Projection")
        case .boundaryWarp: String(localized: "Boundary Warp")
        case .size: String(localized: "Size")
        }
    }

    var systemImage: String {
        switch self {
        case .projection: "globe"
        case .boundaryWarp: "arrow.up.left.and.arrow.down.right"
        case .size: "ruler"
        }
    }
}
