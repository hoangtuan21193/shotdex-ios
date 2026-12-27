import Photos
import SwiftUI
import ShotDexKit

/// Immutable payload for presenting compression. Keeping the assets inside the
/// item passed to `fullScreenCover(item:)` prevents SwiftUI from opening the
/// cover with an older, empty asset-array snapshot.
struct CompressionPresentation: Identifiable {
    let id = UUID()
    let assets: [PHAsset]
    let sourceAlbum: PHAssetCollection?
}

/// Compress / resize — a tier-D tool (DESIGN.md §2): dark stage, editor slider,
/// drawn controls. It shares the editor's palette and the `EditorValueSlider` so
/// it reads as the same surface as the Photo Editor rather than a system form.
struct CompressionScreen: View {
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
    @Environment(\.appAccent) private var accent

    let assets: [PHAsset]
    let sourceAlbum: PHAssetCollection?

    @State private var controller: CompressionController?
    @State private var isCancelConfirmationPresented = false
    @State private var watermarkModel: WatermarkModel?
    @State private var width: CGFloat = 0
    /// The frame's inspector column (FS-21 K8): Hide Inspector gives the
    /// preview the window.
    @State private var isInspectorShown = true
    @Environment(\.isDuoInner) private var isDuoInner
    /// The panel open beside the Duo's rail; none at first, and the photo
    /// takes the room.
    @State private var duoPanel: DuoResizePanel?

    /// The iPad frame's layout: inspector 360 on the right, the main action
    /// on the toolbar (FS-21.02b §2, AC-39, AC-58).
    private var usesInspectorLayout: Bool { ToolInspectorFrame.applies(toWidth: width) }

    /// The Duo's inner display: each setting is a cell in the strip iOS
    /// keeps for its status bar and opens one narrow panel, as on the Create
    /// tools; Cancel and the main action, in words, go on the toolbar as on
    /// iPad (user 2026-12-13, board `DI_Compress`).
    private var usesDuoRail: Bool { isDuoInner && isWide && !usesInspectorLayout }

    /// iOS 26's toolbar floats its items over the content; before it, the
    /// inspector's scroll would pass under a clear bar and its title.
    private var usesClearBar: Bool {
        guard usesInspectorLayout else { return false }
        if #available(iOS 26.0, *) { return true } else { return false }
    }

    /// What the main button says, wherever it is (FS-28.01 D4).
    private func actionTitle(_ controller: CompressionController) -> String {
        ResizeActionTitle.title(photoCount: assets.count, deletesOriginals: controller.deletesOriginals)
    }

    private var stage: some View {
        ZStack {
            theme.tools.background.ignoresSafeArea()
            Group {
                if let controller {
                    content(controller)
                        .measureWidth(into: $width)
                } else {
                    ProgressView("Preparing original…")
                        .tint(.white)
                        .foregroundStyle(.white)
                }
            }
        }
        .overlay {
            if let controller, controller.isExporting {
                exportOverlay(controller)
            }
        }
        .animation(EditorTheme.animation, value: controller?.isExporting)
    }

    var body: some View {
        NavigationStack {
            stage
            // "Resize", not "Compress", everywhere the user reads it: the entry
            // point in both menus is called Resize, and a screen that renames
            // itself on the way in reads as a different tool.
            .navigationTitle(assets.count == 1 ? "Resize Photo" : "Resize \(assets.count) Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if controller?.didFinish != true {
                        ToolbarCancelButton {
                            if controller?.isExporting == true {
                                isCancelConfirmationPresented = true
                            } else {
                                dismiss()
                            }
                        }
                        // Esc with a keyboard: the toolbar corner is a long reach on 13".
                        .keyboardShortcut(.cancelAction)
                    }
                }
                .prefersVerticalBar(!usesDuoRail)
                // The frame: Hide Inspector, then the main action at the
                // trailing edge — always in sight, never under a scroll. The
                // Duo's rail layout puts it there too, its words whole.
                if usesInspectorLayout || usesDuoRail, let controller, !controller.didFinish {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if usesInspectorLayout {
                            ToolInspectorToggle(isShown: $isInspectorShown)
                        }
                        ToolPrimaryToolbarButton(
                            title: actionTitle(controller),
                            // Only when it still says the whole job: a short
                            // title must never hide "and Delete Originals".
                            shortTitle: controller.deletesOriginals
                                ? nil : ResizeActionTitle.title(photoCount: assets.count, deletesOriginals: false),
                            isEnabled: !controller.isLoading && !controller.isExporting,
                            isDestructive: controller.deletesOriginals
                        ) {
                            runPaid(.resizeSave) { controller.startExport() }
                        }
                    }
                }
            }
            // The frame's tool: the stage runs up under a clear bar and the
            // inspector column behind its trailing items (board `IP_Compress`).
            .toolbarBackground(theme.tools.panelSolid, for: .navigationBar)
            .toolbarBackground(usesClearBar ? .hidden : .visible, for: .navigationBar)
            .navigationDestination(item: $watermarkModel) { model in
                WatermarkScreen(model: model)
            }
        }
        // Back from the Watermark screen, or any change to the remembered
        // watermark: the preview and the gallery stamp again.
        .onChange(of: dependencies.watermarkSettings.settings) {
            controller?.schedulePreviewUpdate()
        }
        .toolsColorScheme()
        // Over the iPad frame: the menu bar steps aside (FS-21.01 §7), so
        // ⌘⌫ or ⌥⌘1 cannot act on the grid behind the tool.
        .focusedSceneValue(\.shellIsCovered, true)
        .task {
            guard controller == nil else { return }
            let newController = CompressionController(
                assets: assets,
                sourceAlbum: sourceAlbum,
                service: dependencies.photoEditing,
                presetStore: dependencies.compressionPresets,
                fetcher: dependencies.originalFetcher,
                gate: dependencies.indexInteractionGate,
                availableBytes: dependencies.originalDownloads.availableBytes,
                watermarkSettings: dependencies.watermarkSettings,
                signaturePresets: dependencies.signaturePresets,
                quarterTurns: { [turns = dependencies.photoLibrary.turns] in turns.turns(of: $0) },
                tokenValues: { [libraryQueries = dependencies.libraryQueries] id in
                    OverlayTokenValues(metadata: try? libraryQueries.metadata(assetId: id))
                },
                imageExists: { [images = dependencies.overlayImages] in images.imageExists(id: $0) }
            )
            controller = newController
            await newController.load()
        }
        .onDisappear { controller?.close() }
        .interactiveDismissDisabled(controller?.isExporting == true)
        .unlockSheet(item: $unlockRequest)
        .onDisappear { paidGate?.cancel() }
        .confirmationDialog(
            "Cancel this export?",
            isPresented: $isCancelConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Cancel Export and Remove Copies", role: .destructive) {
                controller?.cancelExport()
            }
            Button("Continue Export", role: .cancel) {}
        } message: {
            Text("ShotDex will ask Photos to remove every copy already exported.")
        }
        .alert(
            "Resize Error",
            isPresented: Binding(
                get: { controller?.errorMessage != nil },
                set: { if !$0 { controller?.clearError() } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(controller?.errorMessage ?? "")
        }
    }

    /// How wide the form is allowed to get. Matches the reading width the
    /// system's own grouped forms settle on in a regular-width window.
    private static let maximumFormWidth: CGFloat = 700

    @ViewBuilder
    private func content(_ controller: CompressionController) -> some View {
        if controller.didFinish {
            if controller.finishedCleanly {
                Color.clear.onAppear { dismiss() }
            } else {
                CompressionSummary(controller: controller) {
                    dismiss()
                }
            }
        } else if usesInspectorLayout {
            ToolInspectorLayout(isInspectorShown: isInspectorShown) {
                preview(controller, height: nil)
                    .padding(AppTheme.Spacing.xl)
            } inspector: {
                controls(controller)
            }
            .disabled(controller.isExporting)
        } else if usesDuoRail {
            duoLayout(controller)
                .disabled(controller.isExporting)
        } else if width >= WideLayout.minimumWidth {
            // Wide (the Duo's inner display): the photo fills the
            // leading side and the controls are an inspector beside it, with
            // the export button pinned under them (board `DI_Compress`) —
            // not a 700pt form column with black either side of it.
            HStack(spacing: 0) {
                preview(controller, height: nil)
                    .padding(AppTheme.Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 0) {
                    ScrollView {
                        controls(controller)
                            .padding(AppTheme.Spacing.lg)
                    }
                    exportButton(controller)
                        .padding(AppTheme.Spacing.lg)
                }
                .frame(width: Self.inspectorWidth)
                .background(theme.tools.panelSolid)
            }
            .disabled(controller.isExporting)
        } else {
            ScrollView {
                formBody(controller)
                    .padding(AppTheme.Spacing.lg)
                    // A form is read across, and a segmented control stretched
                    // to 1032pt on an iPad is a line of text with three words
                    // a hand's width apart. The column stops at a readable
                    // width and centres; the phone is narrower than the cap so
                    // nothing changes there.
                    .frame(maxWidth: Self.maximumFormWidth)
                    .frame(maxWidth: .infinity)
            }
            .disabled(controller.isExporting)
        }
    }

    /// The wide layout's inspector.
    private static let inspectorWidth: CGFloat = 340

    private func formBody(_ controller: CompressionController) -> some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            preview(controller, height: assets.count == 1 ? 320 : 250)
            controls(controller)
            exportButton(controller)
        }
    }

    /// The one photo, or the batch's gallery. `height` nil fills what the
    /// wide layout gives it. `isFlush` drops the card behind the photo.
    @ViewBuilder
    private func preview(_ controller: CompressionController, height: CGFloat?, isFlush: Bool = false) -> some View {
        if assets.count == 1 {
            CompressionPreview(controller: controller, isFlush: isFlush)
                .frame(height: height)
        } else {
            CompressionGallery(
                assets: assets,
                photoLibrary: dependencies.photoLibrary,
                stamp: { controller.watermarkStamp(for: $0) },
                quarterTurns: controller.quarterTurns,
                isFlush: isFlush
            )
            .frame(height: height)
        }
    }

    // MARK: The Duo's rail

    /// The photo flush to the open panel, the rail in the strip beside it.
    /// A tap on the photo puts the panel away; a drag still moves a Fill
    /// crop.
    private func duoLayout(_ controller: CompressionController) -> some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                preview(controller, height: nil, isFlush: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .duoRailDismissesOnTap(duoPanel != nil) { closeDuoPanel() }
                if let duoPanel {
                    duoPanelView(duoPanel, controller)
                }
                duoRail(controller)
                    .frame(width: DuoRail.width(trailingInset: proxy.safeAreaInsets.trailing))
            }
            .ignoresSafeArea(edges: .trailing)
        }
    }

    /// No round button on top: Cancel and Resize are on the toolbar. The
    /// settings in the order the form has them; Watermark, which changes
    /// the picture, at thumb height.
    private func duoRail(_ controller: CompressionController) -> some View {
        DuoToolRail {
            EmptyView()
        } panels: {
            DuoRailGroup {
                ForEach(DuoResizePanel.allCases, id: \.self) { panel in
                    let deletes = panel == .originals && controller.deletesOriginals
                    DuoRailCell(systemImage: panel.systemImage, accessibilityLabel: panel.title,
                                isSelected: duoPanel == panel, isOn: deletes, onTint: theme.danger) {
                        withAnimation(AppTheme.Motion.standard) { duoPanel = duoPanel == panel ? nil : panel }
                    }
                    .accessibilityValue(duoValue(panel, controller))
                }
            }
        } tools: {
            DuoRailGroup {
                DuoRailCell(systemImage: "signature", accessibilityLabel: WatermarkCopy.watermark(),
                            isOn: controller.watermarkTemplate != nil) {
                    closeDuoPanel()
                    watermarkModel = makeWatermarkModel(controller)
                }
                .accessibilityValue(controller.watermarkRowValue)
            }
        }
    }

    private func closeDuoPanel() {
        withAnimation(AppTheme.Motion.standard) { duoPanel = nil }
    }

    /// What each cell is set to, for VoiceOver: the rail shows only glyphs.
    private func duoValue(_ panel: DuoResizePanel, _ controller: CompressionController) -> String {
        switch panel {
        case .size: controller.selectedPreset.name
        case .quality: "\(Int((controller.quality * 100).rounded()))%"
        case .format: Self.formatTitle(controller.format)
        case .metadata: String(localized: controller.metadata.title)
        case .originals: controller.deletesOriginals ? String(localized: "Delete Originals") : String(localized: "Keep Originals")
        }
    }

    private static func formatTitle(_ format: PhotoOutputFormat) -> String {
        switch format {
        case .preserve: String(localized: "Same as Original")
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        }
    }

    @ViewBuilder
    private func duoPanelView(_ panel: DuoResizePanel, _ controller: CompressionController) -> some View {
        switch panel {
        case .size:
            DuoRailPanel(title: panel.title, width: DuoRail.listWidth, onDismiss: closeDuoPanel) {
                VStack(spacing: 2) {
                    ForEach(controller.presets) { preset in
                        DuoRailListRow(title: preset.name, subtitle: presetDetail(preset),
                                       isSelected: controller.selectedPresetID == preset.id) {
                            controller.choosePreset(preset.id)
                        }
                    }
                    if assets.count > 1 {
                        DuoRailFootnote(text: String(localized: "Bulk Fill presets use a centered crop for every photo."))
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.xs)
            }
        case .quality:
            DuoRailPanel(title: panel.title, width: DuoRail.sliderWidth, onDismiss: closeDuoPanel) {
                DuoRailSlider(
                    value: controller.quality * 100, range: 10...100,
                    valueText: "\(Int((controller.quality * 100).rounded()))%",
                    detail: controller.isEstimating ? String(localized: "Estimating size…") : controller.estimatedSizeText,
                    detent: 80, step: 5,
                    accessibilityName: panel.title,
                    onDrag: {
                        controller.quality = min(1, max(0.1, $0 / 100))
                        controller.scheduleEstimate()
                    },
                    onReset: {
                        controller.quality = 0.8
                        controller.scheduleEstimate()
                    }
                )
            }
        case .format:
            DuoRailPanel(title: panel.title, width: DuoRail.listWidth, onDismiss: closeDuoPanel) {
                VStack(spacing: 2) {
                    ForEach(controller.sourceIsRAW ? [PhotoOutputFormat.jpeg, .heic] : [.preserve, .jpeg, .heic], id: \.self) { format in
                        DuoRailListRow(title: Self.formatTitle(format), isSelected: controller.format == format) {
                            controller.format = format
                            controller.schedulePreviewUpdate()
                        }
                    }
                    if controller.willFallbackToJPEG {
                        DuoRailFootnote(text: String(localized: "HEIC encoding isn't available on this device. ShotDex will save JPEG instead."),
                                        color: theme.warning)
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.xs)
            }
        case .metadata:
            DuoRailPanel(title: panel.title, width: DuoRail.listWidth, onDismiss: closeDuoPanel) {
                VStack(spacing: 2) {
                    ForEach(MetadataLevel.allCases, id: \.self) { level in
                        DuoRailListRow(title: String(localized: level.title), subtitle: String(localized: level.detail),
                                       isSelected: controller.metadata == level) {
                            controller.metadata = level
                            controller.scheduleEstimate()
                        }
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.xs)
            }
        case .originals:
            let locked = controller.isDeleteOriginalsLocked
            DuoRailPanel(title: panel.title, width: DuoRail.listWidth, onDismiss: closeDuoPanel) {
                VStack(spacing: 2) {
                    DuoRailListRow(
                        title: String(localized: "Keep Originals"),
                        subtitle: assets.count == 1
                            ? String(localized: "The resized copy is saved next to the photo")
                            : String(localized: "Each resized copy is saved next to its photo"),
                        isSelected: !controller.deletesOriginals
                    ) {
                        controller.deleteOriginals = false
                    }
                    DuoRailListRow(
                        title: String(localized: "Delete Originals"),
                        // FS-05.04 §5: with a watermark the originals stay,
                        // and the line says why.
                        subtitle: locked
                            ? WatermarkCopy.originalsAreKept()
                            : assets.count == 1
                                ? String(localized: "Remove the source photo after the resized copy is saved")
                                : String(localized: "Remove each source photo after its resized copy is saved"),
                        isSelected: controller.deletesOriginals
                    ) {
                        controller.deleteOriginals = true
                    }
                }
                // Both rows, as the form's toggle: the stored choice waits
                // untouched behind the watermark and comes back with it off.
                .disabled(locked)
                .padding(.horizontal, AppTheme.Spacing.xs)
            }
        }
    }

    private func controls(_ controller: CompressionController) -> some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            presetSection(controller)
            qualitySection(controller)
            formatSection(controller)
            metadataSection(controller)
            watermarkRow(controller)
            deleteOriginalsSection(controller)

            if assets.count > 1 {
                Label(
                    "Bulk Fill presets use a centered crop for every photo.",
                    systemImage: "crop"
                )
                .font(.footnote)
                .foregroundStyle(theme.tools.dimText)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func exportButton(_ controller: CompressionController) -> some View {
        let isDisabled = controller.isLoading || controller.isExporting
        return Button {
            runPaid(.resizeSave) { controller.startExport() }
        } label: {
            Label(actionTitle(controller), systemImage: "arrow.down.circle.fill")
            .font(EditorTheme.font(.button, weight: .semibold))
            // Black on the amber (8.9:1), as tier D's active glyphs (FS-28.01 §4).
            .foregroundStyle(isDisabled ? theme.tools.dimText : AppAccent.onFill)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .frame(height: AppTheme.Size.primaryActionHeight)
            .background(
                isDisabled ? theme.tools.control : accent,
                in: RoundedRectangle.app(AppTheme.Radius.md)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    private func presetSection(_ controller: CompressionController) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            CompressionGroupLabel(text: "Size")
            // In the wide layout's inspector a scrolling row hides half the
            // presets past its edge; two columns show them all.
            if isWide || usesInspectorLayout {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: AppTheme.Spacing.sm), count: 2),
                    spacing: AppTheme.Spacing.sm
                ) {
                    presetButtons(controller, fillsWidth: true)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        presetButtons(controller, fillsWidth: false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isWide: Bool { width >= WideLayout.minimumWidth }

    private func presetButtons(_ controller: CompressionController, fillsWidth: Bool) -> some View {
        ForEach(controller.presets) { preset in
            Button {
                controller.choosePreset(preset.id)
            } label: {
                VStack(spacing: AppTheme.Spacing.xs) {
                    Text(preset.name)
                        .font(.subheadline.weight(controller.selectedPresetID == preset.id ? .semibold : .medium))
                    Text(presetDetail(preset))
                        .font(.caption2)
                        .foregroundStyle(theme.tools.secondaryText)
                }
                .padding(.horizontal, AppTheme.Spacing.md)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 48)
            }
            .buttonStyle(
                CompressionChoiceStyle(
                    selected: controller.selectedPresetID == preset.id
                )
            )
        }
    }

    private func qualitySection(_ controller: CompressionController) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            EditorValueSlider(
                label: "Quality",
                value: controller.quality,
                range: 0.1...1,
                valueText: "\(Int((controller.quality * 100).rounded()))%",
                accessibilityName: "Quality",
                onBeginDrag: {},
                onDrag: {
                    controller.quality = $0
                    controller.scheduleEstimate()
                },
                onEndDrag: { _, _, _ in controller.scheduleEstimate() },
                onReset: {
                    controller.quality = 0.8
                    controller.scheduleEstimate()
                }
            )
            HStack(spacing: AppTheme.Spacing.sm) {
                if controller.isEstimating {
                    ProgressView().progressTint(.tool).controlSize(.small)
                    Text("Estimating size…")
                        .font(.caption)
                        .foregroundStyle(theme.tools.secondaryText)
                } else if let text = controller.estimatedSizeText {
                    // The text carries its own "~".
                    Text(text)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.tools.secondaryText)
                }
                Spacer(minLength: 0)
            }
            Text("The size is a fast estimate and may change slightly when the full-resolution file is encoded.")
                .font(.caption)
                .foregroundStyle(theme.tools.dimText)
        }
    }

    private func formatSection(_ controller: CompressionController) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            CompressionGroupLabel(text: "Format")
            Picker(
                "Format",
                selection: Binding(
                    get: { controller.format },
                    set: {
                        controller.format = $0
                        controller.schedulePreviewUpdate()
                    }
                )
            ) {
                if !controller.sourceIsRAW {
                    Text("Same as Original").tag(PhotoOutputFormat.preserve)
                }
                Text("JPEG").tag(PhotoOutputFormat.jpeg)
                Text("HEIC").tag(PhotoOutputFormat.heic)
            }
            .pickerStyle(.segmented)
            if controller.willFallbackToJPEG {
                Label(
                    "HEIC encoding isn't available on this device. ShotDex will save JPEG instead.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(.orange)
            }
        }
    }

    /// The three levels, in the same segmented style as Format above it
    /// (FS-08.06 §4). The copy is a new photo, so it can leave without its
    /// location or without its metadata at all.
    private func metadataSection(_ controller: CompressionController) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            CompressionGroupLabel(text: "Metadata")
            Picker(
                "Metadata",
                selection: Binding(
                    get: { controller.metadata },
                    set: {
                        controller.metadata = $0
                        controller.scheduleEstimate()
                    }
                )
            ) {
                ForEach(MetadataLevel.allCases, id: \.self) { level in
                    Text(level.title).tag(level)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    /// FS-05.04 §4: one 44pt row, the preset's name or Off, into the
    /// Watermark screen. Dimmed and None before any preset exists.
    private func watermarkRow(_ controller: CompressionController) -> some View {
        Button {
            watermarkModel = makeWatermarkModel(controller)
        } label: {
            HStack(spacing: 10) {
                Text(WatermarkCopy.watermark())
                    .font(EditorTheme.font(.subhead, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(controller.watermarkRowValue)
                    .font(EditorTheme.font(.subhead))
                    .foregroundStyle(theme.tools.secondaryText)
                    .lineLimit(1)
                DisclosureChevron(.tool)
            }
            .padding(.leading, AppTheme.Size.toolPanelMargin)
            .padding(.trailing, 12)
            .frame(height: AppTheme.Size.minTouch)
            .background(theme.tools.control, in: RoundedRectangle.app(AppTheme.Radius.md))
            .contentShape(RoundedRectangle.app(AppTheme.Radius.md))
        }
        .buttonStyle(.plain)
        .opacity(controller.hasWatermarkPresets ? 1 : EditorTheme.rowDisabled)
        .accessibilityLabel(WatermarkCopy.watermark())
        .accessibilityValue(controller.watermarkRowValue)
    }

    private func makeWatermarkModel(_ controller: CompressionController) -> WatermarkModel {
        let library = dependencies.photoLibrary
        let turns = controller.quarterTurns
        let pages: [WatermarkPreviewPage] = controller.photos.enumerated().map { index, photo in
            let asset = assets.first { $0.localIdentifier == photo.id }
            // Zoom re-reads a batch page sharper; the one photo's preview is
            // already the form's 2000px render, cropped as the file is.
            var detail: (@MainActor (CGFloat) async -> CGImage?)?
            if assets.count > 1, let asset {
                detail = { longEdge in
                    await library.detailCGImage(for: asset, longEdge: longEdge).map { QuarterTurn.image($0, turns: turns(photo.id)) }
                }
            }
            return WatermarkPreviewPage(
                id: photo.id,
                filename: photo.filename,
                exportSize: controller.exportPixelSize(of: photo),
                tokens: OverlayTokenValues(metadata: try? dependencies.libraryQueries.metadata(assetId: photo.id)),
                load: { @MainActor in
                    // One photo: the form's own preview, cropped as the file
                    // is. A batch: each page from Photos, like the gallery.
                    if assets.count == 1, index == 0 {
                        for _ in 0..<100 where controller.previewBase == nil {
                            try? await Task.sleep(for: .milliseconds(100))
                        }
                        return controller.previewBase
                    }
                    guard let asset else { return nil }
                    return await library.detailCGImage(for: asset, longEdge: 1_200).map { QuarterTurn.image($0, turns: turns(photo.id)) }
                },
                loadDetail: detail
            )
        }
        return WatermarkModel(
            settings: dependencies.watermarkSettings,
            presets: dependencies.signaturePresets,
            pages: pages,
            formTitle: WatermarkCopy.resizeForm(),
            imageExists: { dependencies.overlayImages.imageExists(id: $0) }
        )
    }

    private func deleteOriginalsSection(_ controller: CompressionController) -> some View {
        let locked = controller.isDeleteOriginalsLocked
        let subtitle = if locked {
            WatermarkCopy.originalsAreKept()
        } else if assets.count == 1 {
            "Remove the source photo after the resized copy is saved"
        } else {
            "Remove each source photo after its resized copy is saved"
        }
        return Toggle(
            isOn: Binding(
                get: { controller.deletesOriginals },
                set: { controller.deleteOriginals = $0 }
            )
        ) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                Text("Delete Originals")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(theme.tools.secondaryText)
            }
        }
        .tint(accent)
        // FS-05.04 §5: with a watermark the originals stay — off, dimmed,
        // and the line says why.
        .disabled(locked)
        .opacity(locked ? 0.4 : 1)
    }

    /// Centered modal shown while the batch runs — the shared
    /// `JobProgressCard` (380 pt on regular width) over a scrim that
    /// captures every touch, so the controls below can't be tapped mid-export
    /// (DESIGN.md §11). The originals' download, then the resize, each fill
    /// the same bar; a failure or "not enough space" takes the card's place
    /// at the same width.
    @ViewBuilder
    private func exportOverlay(_ controller: CompressionController) -> some View {
        let download = controller.isPreparing ? controller.preparation : nil
        let downloadState = download?.state
        Group {
            switch downloadState?.phase {
            case .failed?:
                if let download, let downloadState {
                    VStack(spacing: AppTheme.Spacing.md) {
                        downloadFailure(download, state: downloadState)
                    }
                    .jobCardChrome(.editor)
                }
            case .notEnoughSpace(let needed, let free)?:
                VStack(spacing: AppTheme.Spacing.md) {
                    Text(OriginalPreparationState.notEnoughSpaceMessage(needed: needed, free: free))
                        .font(.headline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("OK") { download?.choose(.cancel) }
                        .buttonStyle(.primaryAction)
                }
                .jobCardChrome(.editor)
            default:
                runningCard(controller, download: download)
            }
        }
        .jobProgressScrim()
    }

    private func runningCard(_ controller: CompressionController, download: OriginalPreparation?) -> some View {
        let total = controller.photos.count
        let current = min(controller.processedCount + 1, total)
        let title: String
        let fraction: Double?
        var detail: String?
        if controller.isDeletingOriginals {
            title = String(localized: "Deleting Originals…", comment: "Resize progress card while the originals are deleted")
            fraction = nil
        } else if let state = download?.state, state.downloadCount > 0 {
            // Before any photo is processed, the originals come down
            // (FS-02.06 §5): the same bar, its own words.
            title = state.downloadHeadline
            fraction = state.fraction
            detail = state.downloadDetail
        } else {
            title = String(localized: "Resizing \(current) of \(total)",
                           comment: "Resize progress card headline: the photo being resized, of the batch")
            fraction = controller.progressFraction
            // The card's footnote line: the percent, which the card itself
            // follows with the time left once it can estimate one.
            detail = controller.progressFraction.formatted(.percent.precision(.fractionLength(0)))
        }
        return JobProgressCard(
            title: title,
            fraction: fraction,
            detail: detail,
            cancelRole: .destructive,
            isCancelDisabled: controller.isDeletingOriginals,
            style: .editor,
            onCancel: {
                // Nothing is made while the originals download, so there is
                // nothing to confirm removing (AC-10).
                if controller.isPreparing {
                    controller.cancelExport()
                } else {
                    isCancelConfirmationPresented = true
                }
            }
        ) {
            if download?.isStalled == true {
                Text(OriginalPreparationState.stallMessage)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// Some originals did not come down (FS-02.06 §5 step 4): nothing has
    /// been made or deleted yet. Continue with the rest, try again, or stop.
    @ViewBuilder
    private func downloadFailure(_ download: OriginalPreparation, state: OriginalPreparationState) -> some View {
        Image(systemName: "exclamationmark.icloud")
            .font(EditorTheme.font(size: 28, weight: .medium))
            .foregroundStyle(.orange)
            .accessibilityHidden(true)
        Text(state.failureTitle)
            .font(.headline)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
        Text(state.failureNamesText)
            .font(.subheadline)
            .foregroundStyle(theme.tools.secondaryText)
            .multilineTextAlignment(.center)
        VStack(spacing: AppTheme.Spacing.sm) {
            if state.continueCount > 0 {
                Button {
                    download.choose(.continueWithout)
                } label: {
                    Text("Continue with \(state.continueCount)")
                }
                .buttonStyle(.primaryAction)
            }
            Button {
                download.choose(.retry)
            } label: {
                Text("Retry")
            }
            // Neutral beside Continue, the one accent button (DESIGN.md §3.1).
            .buttonStyle(.primaryAction(state.continueCount > 0 ? .secondary : .prominent))
            Button("Cancel", role: .cancel) { download.choose(.cancel) }
        }
        .tint(accent)
        .padding(.top, AppTheme.Spacing.xs)
    }

    private func presetDetail(_ preset: ResizePreset) -> String {
        switch preset.kind {
        case .original:
            "Full size"
        case .longEdge:
            "Long edge \(preset.longEdge ?? 0)"
        case .exact:
            "\(preset.width ?? 0)×\(preset.height ?? 0) · \(preset.cropMode.displayName)"
        }
    }
}

/// The uppercase tier-D group heading (DESIGN.md §7.2) used above each control.
struct CompressionGroupLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .toolCaps()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CompressionPreview: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: CompressionController
    /// No card behind the photo and no margin round it (the Duo's rail
    /// layout, where the photo runs to the panel).
    var isFlush = false
    @State private var dragStartAnchor: NormalizedPoint?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RoundedRectangle.app(isFlush ? 0 : AppTheme.Radius.lg)
                    .fill(isFlush ? theme.tools.background : theme.tools.panel)
                if let image = controller.previewImage {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(isFlush ? 0 : AppTheme.Spacing.sm)
                } else {
                    ProgressView().tint(.white)
                }

                if canRepositionCrop {
                    VStack {
                        Spacer()
                        EditorPillLabel(text: "Drag to reposition crop", systemImage: "hand.draw")
                            .padding(AppTheme.Spacing.md)
                    }
                }
            }
            .clipShape(RoundedRectangle.app(isFlush ? 0 : AppTheme.Radius.lg))
            .contentShape(RoundedRectangle.app(isFlush ? 0 : AppTheme.Radius.lg))
            .gesture(
                DragGesture()
                    .onChanged { value in
                        guard canRepositionCrop else { return }
                        if dragStartAnchor == nil {
                            dragStartAnchor = controller.cropAnchor
                        }
                        let start = dragStartAnchor ?? .center
                        controller.cropAnchor = NormalizedPoint(
                            x: min(1, max(0, start.x - value.translation.width / proxy.size.width)),
                            y: min(1, max(0, start.y - value.translation.height / proxy.size.height))
                        )
                    }
                    .onEnded { _ in
                        guard canRepositionCrop else { return }
                        dragStartAnchor = nil
                        controller.schedulePreviewUpdate()
                    }
            )
        }
    }

    private var canRepositionCrop: Bool {
        controller.assets.count == 1
            && controller.selectedPreset.kind == .exact
            && controller.selectedPreset.cropMode == .fill
    }
}

/// Swipeable review of the selected photos above the batch controls. Only shown
/// for multi-select — a single photo uses `CompressionPreview` (crop drag). Pages
/// snap natively (`.scrollTargetBehavior(.paging)`), a pill counts position.
private struct CompressionGallery: View {
    @Environment(\.theme) private var theme
    let assets: [PHAsset]
    let photoLibrary: PhotoLibraryService
    /// Each page's watermark, tokens filled for that photo (FS-05.04 §5).
    let stamp: (String) -> WatermarkStamp?
    let quarterTurns: @MainActor (String) -> Int
    var isFlush = false

    @State private var currentIndex: Int?

    private var displayIndex: Int { (currentIndex ?? 0) + 1 }

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(assets.enumerated()), id: \.element.localIdentifier) { index, asset in
                        CompressionGalleryPage(
                            asset: asset,
                            photoLibrary: photoLibrary,
                            stamp: stamp(asset.localIdentifier),
                            turns: quarterTurns(asset.localIdentifier),
                            isFlush: isFlush
                        )
                            .frame(width: proxy.size.width)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $currentIndex)
        }
        .overlay(alignment: .bottom) {
            Text("\(displayIndex) / \(assets.count)")
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .padding(.vertical, AppTheme.Spacing.xs)
                .background(theme.overlayPill, in: Capsule())
                .padding(AppTheme.Spacing.sm)
        }
    }
}

private struct CompressionGalleryPage: View {
    @Environment(\.theme) private var theme
    let asset: PHAsset
    let photoLibrary: PhotoLibraryService
    let stamp: WatermarkStamp?
    /// Clockwise turns drawn into the picture, so the stamp goes on it turned.
    let turns: Int
    var isFlush = false

    @State private var image: UIImage?
    /// `image` with the stamp, by the same raster as the file.
    @State private var stamped: CGImage?
    @State private var requestId: PHImageRequestID?
    private static let renderer = WatermarkPreviewRenderer()

    var body: some View {
        ZStack {
            RoundedRectangle.app(isFlush ? 0 : AppTheme.Radius.lg)
                .fill(isFlush ? theme.tools.background : theme.tools.panel)
            if let stamped, stamp != nil {
                Image(decorative: stamped, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(isFlush ? 0 : AppTheme.Spacing.sm)
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(isFlush ? 0 : AppTheme.Spacing.sm)
            } else {
                ProgressView().tint(.white)
            }
        }
        .clipShape(RoundedRectangle.app(isFlush ? 0 : AppTheme.Radius.lg))
        .padding(.horizontal, isFlush ? 0 : AppTheme.Spacing.xs)
        .onAppear(perform: load)
        .onDisappear(perform: cancel)
        .task(id: StampKey(hasImage: image != nil, stamp: stamp)) {
            guard let cgImage = image?.cgImage, stamp != nil else { return }
            stamped = await Self.renderer.stamped(cgImage, stamp: stamp)
        }
    }

    private struct StampKey: Equatable {
        let hasImage: Bool
        let stamp: WatermarkStamp?
    }

    private func load() {
        guard image == nil else { return }
        requestId = photoLibrary.requestDetailImage(
            for: asset,
            targetSize: CGSize(width: 1_200, height: 1_200),
            allowNetwork: true,
            progress: { _ in }
        ) { result, _ in
            guard let result else { return }
            image = turns == 0 ? result : result.cgImage.map { UIImage(cgImage: QuarterTurn.image($0, turns: turns)) }
        }
    }

    private func cancel() {
        if let requestId { photoLibrary.cancelThumbnailRequest(requestId) }
        requestId = nil
    }
}

private struct CompressionSummary: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: CompressionController
    let done: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The reading width of the summary on an iPad or the Duo's inner
    /// display: a grouped list stretched across 1376 pt is a line per screen.
    private static let regularContentWidth: CGFloat = 760

    private var isRegular: Bool { sizeClass == .regular }

    var body: some View {
        List {
            if isRegular {
                // Regular width: what happened is the headline, not the first
                // row of a list (iPad progress review 2026-11-20).
                Section { hero }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if !isRegular || hasNotes {
                Section {
                    if !isRegular {
                        outcomeRows
                    }
                    noteRows
                }
            }

            if let rollbackErrorMessage = controller.rollbackErrorMessage {
                Section("Cancellation Cleanup") {
                    Text(rollbackErrorMessage)
                        .foregroundStyle(theme.tools.secondaryText)
                }
            }

            if let deleteOriginalsErrorMessage = controller.deleteOriginalsErrorMessage {
                Section("Delete Originals") {
                    Text(deleteOriginalsErrorMessage)
                        .foregroundStyle(theme.tools.secondaryText)
                }
            }

            if !controller.watermarkTally.nothingToStamp.isEmpty {
                // Named, never silent (FS-05.04 §5): nothing in the preset
                // had a value for these photos.
                Section(WatermarkCopy.withoutWatermarkSection()) {
                    ForEach(Array(controller.watermarkTally.nothingToStamp.enumerated()), id: \.offset) { _, name in
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                            Text(name)
                            Text(WatermarkCopy.nothingToStamp(preset: controller.watermarkTally.presetName))
                                .font(.caption)
                                .foregroundStyle(theme.tools.secondaryText)
                        }
                    }
                }
            }

            if !controller.failures.isEmpty {
                Section("Failures") {
                    ForEach(controller.failures) { failure in
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                            Text(failure.filename)
                            Text(failure.message)
                                .font(.caption)
                                .foregroundStyle(theme.tools.secondaryText)
                        }
                    }
                }
            }

            if !isRegular {
                Section {
                    Button("Done", action: done)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: isRegular ? Self.regularContentWidth : .infinity)
        .frame(maxWidth: .infinity)
        .background(theme.tools.background)
    }

    // MARK: Hero (regular width)

    private var savedCount: Int { controller.createdAssetIDs.count }

    /// Sentence case, as the phone's rows say the same thing.
    private var heroTitle: String {
        if controller.wasCancelled {
            return String(localized: "Resize cancelled", comment: "Resize summary headline after the run was cancelled")
        }
        if savedCount == 0, !controller.failures.isEmpty {
            // "0 saved to Photos" under a warning reads like a count, not an
            // outcome; the failures are counted on the line below.
            return String(localized: "Nothing saved", comment: "Resize summary headline: every photo failed, no copy was written")
        }
        return String(localized: "\(savedCount) saved to Photos", comment: "Resize summary headline: resized copies written to Photos")
    }

    /// "2 failed · 3 originals deleted" — the counts the phone shows as rows.
    private var heroDetail: String? {
        var parts: [String] = []
        if controller.wasCancelled, savedCount > 0 {
            parts.append(String(localized: "\(savedCount) saved to Photos", comment: "Resize summary detail: copies saved before cancelling"))
        }
        if !controller.failures.isEmpty {
            parts.append(String(localized: "\(controller.failures.count) failed", comment: "Resize summary detail: photos that failed"))
        }
        if controller.deletedOriginalCount > 0 {
            parts.append(String(localized: "\(controller.deletedOriginalCount) originals deleted", comment: "Resize summary detail: originals deleted after resizing"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The worst thing that happened, so a green check never sits next to an
    /// error section below: copies left behind by a cancel first (the phone's
    /// red octagon row), then the cancel itself, then originals that could
    /// not be deleted or photos that failed.
    private var heroSymbol: (name: String, color: Color) {
        if controller.rollbackErrorMessage != nil { return ("exclamationmark.octagon.fill", .red) }
        if controller.wasCancelled { return ("xmark.circle", theme.tools.secondaryText) }
        if controller.deleteOriginalsErrorMessage != nil || !controller.failures.isEmpty {
            return ("exclamationmark.triangle.fill", .orange)
        }
        return ("checkmark.circle.fill", .green)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            Image(systemName: heroSymbol.name)
                .font(.largeTitle)
                .foregroundStyle(heroSymbol.color)
                .accessibilityHidden(true)
            Text(heroTitle)
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
            if let heroDetail {
                Text(heroDetail)
                    .font(.body)
                    .foregroundStyle(theme.tools.secondaryText)
            }
            Button("Done", action: done)
                .buttonStyle(.primaryAction)
                .fixedSize()
            .padding(.top, AppTheme.Spacing.sm)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, AppTheme.Spacing.xxl)
        .padding(.horizontal, AppTheme.Spacing.lg)
    }

    // MARK: Rows

    /// What happened, as rows — the phone's summary; regular width says it
    /// in the hero instead.
    @ViewBuilder private var outcomeRows: some View {
        if controller.wasCancelled {
            Label("Export cancelled", systemImage: "xmark.circle")
        } else {
            Label(
                "\(controller.createdAssetIDs.count) saved to Photos",
                systemImage: "checkmark.circle.fill"
            )
            .foregroundStyle(.green)
        }
        if !controller.failures.isEmpty {
            Label(
                "\(controller.failures.count) failed",
                systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.orange)
        }
        if controller.deletedOriginalCount > 0 {
            let noun = controller.deletedOriginalCount == 1 ? "original" : "originals"
            Label(
                "\(controller.deletedOriginalCount) \(noun) deleted",
                systemImage: "trash"
            )
        }
    }

    /// Notes both widths show as rows.
    @ViewBuilder private var noteRows: some View {
        if controller.watermarkTally.alreadyStamped > 0 {
            Label(
                WatermarkCopy.alreadyHadWatermark(controller.watermarkTally.alreadyStamped),
                systemImage: "info.circle"
            )
        }
        if !controller.watermarkTally.nothingToStamp.isEmpty {
            Label(
                WatermarkCopy.savedWithoutWatermark(controller.watermarkTally.nothingToStamp.count),
                systemImage: "info.circle"
            )
        }
        if controller.fallbackToJPEGCount > 0 {
            Label(
                "\(controller.fallbackToJPEGCount) saved as JPEG because HEIC wasn't supported",
                systemImage: "info.circle"
            )
        }
        if controller.deleteOriginalsErrorMessage != nil {
            Label(
                "Originals couldn't be deleted",
                systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.orange)
        }
        if controller.rollbackErrorMessage != nil {
            Label(
                "Some exported copies may remain in Photos",
                systemImage: "exclamationmark.octagon.fill"
            )
            .foregroundStyle(.red)
        }
    }

    private var hasNotes: Bool {
        controller.watermarkTally.alreadyStamped > 0
            || !controller.watermarkTally.nothingToStamp.isEmpty
            || controller.fallbackToJPEGCount > 0
            || controller.deleteOriginalsErrorMessage != nil
            || controller.rollbackErrorMessage != nil
    }
}

/// A chosen chip is neutral — a lifted fill and a white ring — not the
/// accent: the screen's Save/Resize button is its one accent button
/// (DESIGN.md §3.1).
struct CompressionChoiceStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        ThemeReader { theme in
            configuration.label
                .foregroundStyle(selected ? Color.white : theme.tools.secondaryText)
                .background(
                    selected
                        ? Color.white.opacity(configuration.isPressed ? 0.12 : 0.18)
                        : theme.tools.control,
                    in: RoundedRectangle.app(AppTheme.Radius.md)
                )
                .overlay {
                    RoundedRectangle.app(AppTheme.Radius.md)
                        .stroke(
                            selected ? Color.white : theme.tools.hairline,
                            lineWidth: 1
                        )
                }
        }
    }
}

/// The Duo rail's cells on Resize, in the form's order (FS-28.01 §4).
private enum DuoResizePanel: CaseIterable {
    case size, quality, format, metadata, originals

    var title: String {
        switch self {
        case .size: String(localized: "Size")
        case .quality: String(localized: "Quality")
        case .format: String(localized: "Format")
        case .metadata: String(localized: "Metadata")
        case .originals: String(localized: "Originals")
        }
    }

    var systemImage: String {
        switch self {
        case .size: "ruler"
        case .quality: "gauge.with.dots.needle.50percent"
        case .format: "doc"
        case .metadata: "info.circle"
        case .originals: "trash"
        }
    }
}
