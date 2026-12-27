import Photos
import ShotDexKit
import SwiftUI

/// Markup: text, shapes, pictures and drawings on one photo (FS-05).
struct MarkupScreen: View {
    enum Layout { case panel, rail, split, inspector }

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(AppDependencies.self) private var dependencies

    let origin: PhotoEditOrigin
    /// The id ShotDex knows the photo by, when it is not the origin's.
    var photoId: String?
    /// What the text tokens read.
    var metadata: PhotoMetadata?
    /// The album it was opened from: a copy goes there too.
    var sourceAlbum: PHAssetCollection?
    var requestedSource: PhotoEditSource?
    /// A server photo: Save becomes Export… (FS-05.05 §8).
    var export: ServerExportContext?
    var onSaved: (MarkupModel.Saved) -> Void = { _ in }

    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    @State private var model: MarkupModel?
    @State private var chrome = MarkupChrome()
    @State private var placeholder: UIImage?
    @State private var fileName: String?
    @State private var showsInspector = true

    @State private var gateSession: GateSession?
    @State private var unlockRequest: UnlockRequest?
    @State private var savedAsJPEG: MarkupModel.Saved?

    @State private var isSaveShown = false
    @State private var exportModel: ServerExportModel?
    @State private var isDiscardShown = false
    @State private var isFontPickerShown = false
    @State private var isPresetListShown = false
    @State private var isRemoveAllShown = false
    @State private var isRenameShown = false
    @State private var isPresetNameShown = false
    @State private var isImagePickerShown = false
    @State private var replacesImage = false
    @State private var isAddingImage = false
    @State private var isImageFailureShown = false
    @State private var name = ""

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                theme.tools.background.ignoresSafeArea()
                if let model {
                    editor(model, proxy)
                        .modifier(dialogs(model, layout(for: proxy)))
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        // Outside that: its token chips ride on the keyboard.
        .overlay {
            if let model, model.isEditingText, let layer = model.selectedLayer {
                GeometryReader { proxy in
                    EditorInlineTextEditor(
                        initialText: layer.text, tokens: model.tokens, alignment: layer.alignment,
                        onCommit: { model.commitText($0) }, onCancel: { model.cancelTextEntry() }
                    )
                    .safeAreaPadding(typingInsets(layout(for: proxy)))
                }
            }
        }
        .toolsColorScheme()
        .statusBarHidden(!isPad)
        .focusedSceneValue(\.shellIsCovered, true)
        .interactiveDismissDisabled(model?.hasChanges == true || model?.isSaving == true)
        .task { await open() }
        .onChange(of: dependencies.access.state, initial: true) { _, state in
            if gateSession == nil {
                gateSession = GateSession(startedWith: state)
            } else {
                gateSession?.observe(state)
            }
        }
        .onAppear { dependencies.duplicateAutoCheck?.toolOpened() }
        .onDisappear {
            dependencies.duplicateAutoCheck?.toolClosed()
            model?.close()
        }
    }

    private func open() async {
        guard model == nil else { return }
        let model = MarkupModel(
            origin: origin, service: dependencies.photoEditing, sourceAlbum: sourceAlbum, metadata: metadata,
            requestedSource: requestedSource, shotDexTurns: dependencies.photoLibrary.turns.turns(of: photoId ?? origin.id)
        )
        self.model = model
        fileName = metadata?.originalFilename ?? origin.localFileURL?.lastPathComponent
            ?? origin.asset.flatMap { PHAssetResource.assetResources(for: $0).first?.originalFilename }
        async let quick = Self.quickPicture(of: origin)
        async let loaded: Void = model.load()
        placeholder = await quick
        await loaded
        keepALayerInHand(model)
        if let assetId = model.origin.asset?.localIdentifier, let decoded = model.openedRAW {
            await dependencies.unsupportedRAWIndex.recordOpening(assetId: assetId, decoded: decoded)
        }
    }

    private static func quickPicture(of origin: PhotoEditOrigin) async -> UIImage? {
        if let url = origin.localFileURL {
            return await Task.detached { EmbeddedPreview.thumbnail(ofFileAt: url, maxPixelSize: 1024)?.image }.value.map { UIImage(cgImage: $0) }
        }
        guard let asset = origin.asset else { return nil }
        let options = PHImageRequestOptions()
        // One answer, and only what is on this device.
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: 1024, height: 1024), contentMode: .aspectFit, options: options
            ) { image, _ in continuation.resume(returning: image) }
        }
    }

    // MARK: Layouts

    private func layout(for proxy: GeometryProxy) -> Layout {
        Self.layout(for: proxy.size, isPad: isPad, isDuoInner: isDuoInner)
    }

    static func layout(for size: CGSize, isPad: Bool, isDuoInner: Bool) -> Layout {
        if isPad { return ShellLayout.resolve(windowWidth: size.width, idiom: .pad).toolInspectorIsColumn ? .inspector : .panel }
        if isDuoInner, size.width > size.height { return .rail }
        return size.width >= MarkupLayoutMetrics.splitMinimumWidth ? .split : .panel
    }

    @ViewBuilder
    private func editor(_ model: MarkupModel, _ proxy: GeometryProxy) -> some View {
        Group {
            switch layout(for: proxy) {
            case .panel: panelEditor(model, proxy)
            case .rail: railEditor(model, proxy)
            case .split: splitEditor(model, proxy)
            case .inspector: inspectorEditor(model)
            }
        }
        .background { shortcuts(model) }
        // There is always a layer for the rows to change while there is one.
        .onChange(of: model.recipe.overlays.map(\.id)) { keepALayerInHand(model) }
        .onChange(of: model.selectedLayerID) { _, id in
            chrome.closePalette()
            keepALayerInHand(model)
            if id != nil, chrome.panel == .add { chrome.panel = .settings }
        }
    }

    /// On the iPad the caption is typed over the photo, clear of the toolbar
    /// and the inspector.
    private func typingInsets(_ layout: Layout) -> EdgeInsets {
        guard layout == .inspector else { return EdgeInsets() }
        return EdgeInsets(top: MarkupLayoutMetrics.toolbarHeight, leading: 0, bottom: 0,
                          trailing: showsInspector ? ShellLayout.inspectorWidth : 0)
    }

    private func keepALayerInHand(_ model: MarkupModel) {
        guard model.selectedLayerID == nil, let top = model.recipe.overlays.last else { return }
        model.select(top.id)
    }

    /// iPhone and the Duo's cover: one layer at a time in a panel at the
    /// bottom, Close and Save under it.
    private func panelEditor(_ model: MarkupModel, _ proxy: GeometryProxy) -> some View {
        let isShort = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom < MarkupLayoutMetrics.shortWindow
        let height = isShort ? MarkupLayoutMetrics.shortPanelHeight : MarkupLayoutMetrics.panelHeight
        let metrics = MarkupMetrics.panel
        return ZStack(alignment: .bottom) {
            MarkupStage(model: model, chrome: chrome, placeholder: placeholder,
                        insets: EdgeInsets(top: MarkupLayoutMetrics.photoTop, leading: 0, bottom: height + AppTheme.Spacing.lg, trailing: 0),
                        isAddingImage: isAddingImage)
            VStack(spacing: 0) {
                panelTop(model, metrics)
                ScrollView {
                    if shownPanel(model) == .add {
                        tiles(model, metrics)
                    } else if shownPanel(model) == .layers {
                        layerList(model, metrics)
                    } else {
                        settings(model, metrics)
                    }
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(chrome.activePlainSliderID != nil)
                footer(model)
                    .padding(.top, AppTheme.Spacing.xs)
                    .padding(.bottom, isShort ? MarkupLayoutMetrics.shortPanelBottom : MarkupLayoutMetrics.panelBottom)
            }
            .frame(height: height)
            .background(theme.tools.panelSolid, in: MarkupLayoutMetrics.panelShape)
            .accessibilityElement(children: .contain)
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: AppTheme.Spacing.sm) {
                undoRedo(model, side: MarkupLayoutMetrics.smallDisc)
            }
            .padding(.leading, AppTheme.Size.floatingChromeMargin)
            .padding(.top, MarkupLayoutMetrics.undoTop)
        }
        .ignoresSafeArea(.container, edges: [.top, .bottom])
    }

    @ViewBuilder
    private func panelTop(_ model: MarkupModel, _ metrics: MarkupMetrics) -> some View {
        if shownPanel(model) == .add {
            chooserHeader(model, title: Text("Add a layer", comment: "Markup: the grid of layers to add, and the button that opens it"))
                .padding(.horizontal, AppTheme.Spacing.lg)
                .frame(height: MarkupPanelMetrics.rowHeight)
                .padding(.top, 2)
        } else {
            MarkupLayerHeader(model: model, chrome: chrome, metrics: metrics, actions: actions(model))
                .padding(.top, AppTheme.Spacing.xs + 2)
                .padding(.bottom, 2)
        }
    }

    private func chooserHeader(_ model: MarkupModel, title: Text) -> some View {
        HStack(spacing: AppTheme.Spacing.xs) {
            if !model.recipe.overlays.isEmpty {
                Button {
                    chrome.panel = .settings
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(EditorTheme.font(.subhead, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: MarkupPanelMetrics.headerButton, height: MarkupPanelMetrics.rowHeight, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Back to layers", comment: "Markup, VoiceOver: leave the grid without adding a layer"))
            }
            title
                .font(EditorTheme.font(.body))
                .foregroundStyle(theme.tools.panelText)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            MarkupPresetsButton(height: MarkupPanelMetrics.rowHeight) { isPresetListShown = true }
                .modifier(OnceOpen(model: model))
        }
    }

    private func footer(_ model: MarkupModel) -> some View {
        HStack(spacing: 0) {
            closeDisc(model, side: MarkupLayoutMetrics.footerDisc)
            Text("Markup", comment: "Title of the tool that puts text, shapes and drawings on a photo")
                .font(EditorTheme.font(.subhead, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            saveDisc(model, side: MarkupLayoutMetrics.footerDisc)
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
    }

    /// The Duo's inner display on its side: the tools in the strip on the right.
    private func railEditor(_ model: MarkupModel, _ proxy: GeometryProxy) -> some View {
        let panel = shownPanel(model)
        return HStack(spacing: 0) {
            MarkupStage(model: model, chrome: chrome, placeholder: placeholder, insets: EdgeInsets(), isAddingImage: isAddingImage)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        closeDisc(model, side: AppTheme.Size.minTouch)
                        undoRedo(model, side: AppTheme.Size.minTouch)
                    }
                    .padding(.leading, AppTheme.Size.floatingChromeMargin)
                    .padding(.top, MarkupLayoutMetrics.railTop)
                }
            if let panel {
                DuoRailPanel(title: nil, width: MarkupLayoutMetrics.railPanelWidth, onDismiss: { chrome.panel = nil }) {
                    railPanel(panel, model)
                }
                .padding(.leading, AppTheme.Spacing.xs)
            }
            DuoToolRail {
                DuoRailButton(systemImage: saveGlyph, accessibilityLabel: saveTitle,
                              isProminent: true, isEnabled: model.hasChanges && !model.isSaving) { askToSave(model) }
            } panels: {
                DuoRailGroup {
                    railCell(.add, "plus", String(localized: "Add Layer", comment: "Markup: adds a layer"), panel)
                    railCell(.layers, "square.3.layers.3d", String(localized: "Layers", comment: "Markup: the list of layers"), panel)
                        .disabled(model.recipe.overlays.isEmpty)
                    railCell(.settings, "slider.horizontal.3", String(localized: "Layer Settings", comment: "Markup: the rows of the layer in hand"), panel)
                        .disabled(model.recipe.overlays.isEmpty)
                }
            } tools: {
                DuoRailGroup {
                    DuoRailCell(systemImage: "signature", accessibilityLabel: String(localized: "Presets", comment: "Markup: opens the saved sets of layers")) {
                        isPresetListShown = true
                    }
                    .modifier(OnceOpen(model: model))
                }
            }
            .frame(width: DuoRail.width(trailingInset: proxy.safeAreaInsets.trailing))
            .padding(.leading, -AppTheme.Spacing.xs)
        }
        .ignoresSafeArea(.container, edges: [.top, .bottom, .trailing])
        .animation(EditorTheme.animation, value: panel)
    }

    private func railCell(_ panel: MarkupChrome.Panel, _ glyph: String, _ name: String, _ shown: MarkupChrome.Panel?) -> some View {
        DuoRailCell(systemImage: glyph, accessibilityLabel: name, isSelected: shown == panel) {
            chrome.panel = shown == panel ? nil : panel
        }
    }

    @ViewBuilder
    private func railPanel(_ panel: MarkupChrome.Panel, _ model: MarkupModel) -> some View {
        let metrics = MarkupMetrics.rail
        VStack(spacing: 0) {
            switch panel {
            case .add:
                railTitle(Text("Add Layer", comment: "Markup: adds a layer"))
                tiles(model, metrics)
            case .layers:
                railTitle(Text("Layers", comment: "Markup: the list of layers"))
                layerList(model, metrics)
            case .settings:
                MarkupLayerHeader(model: model, chrome: chrome, metrics: metrics, actions: actions(model))
                    .padding(.top, AppTheme.Spacing.xs + 1)
                    .padding(.bottom, AppTheme.Spacing.xs - 1)
                settings(model, metrics)
            }
        }
    }

    private func railTitle(_ title: Text) -> some View {
        title
            .font(EditorTheme.font(.body, weight: .semibold))
            .foregroundStyle(theme.tools.panelText)
            .frame(maxWidth: .infinity)
            .frame(height: MarkupLayoutMetrics.railTitleHeight)
            .accessibilityAddTraits(.isHeader)
    }

    /// The Duo's inner display held upright: the list of layers over the rows
    /// of the one in hand.
    private func splitEditor(_ model: MarkupModel, _ proxy: GeometryProxy) -> some View {
        let metrics = MarkupMetrics.split
        return ZStack(alignment: .bottom) {
            MarkupStage(model: model, chrome: chrome, placeholder: placeholder,
                        insets: EdgeInsets(top: MarkupLayoutMetrics.splitPhotoTop, leading: 0,
                                           bottom: MarkupLayoutMetrics.splitPanelHeight + AppTheme.Spacing.md, trailing: 0),
                        isAddingImage: isAddingImage)
            VStack(spacing: 0) {
                HStack(spacing: AppTheme.Spacing.xs) {
                    if shownPanel(model) == .add {
                        chooserHeader(model, title: Text("Add a layer", comment: "Markup: the grid of layers to add, and the button that opens it"))
                    } else {
                        Text("Layers", comment: "Markup: the list of layers")
                            .font(EditorTheme.font(.body, weight: .semibold))
                            .foregroundStyle(theme.tools.panelText)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        MarkupPresetsButton(height: MarkupPanelMetrics.rowHeight, width: MarkupLayoutMetrics.widePresetsWidth) { isPresetListShown = true }
                            .padding(.trailing, AppTheme.Spacing.xs)
                        MarkupLayerMenu(model: model, actions: actions(model), side: MarkupPanelMetrics.rowHeight)
                        addButton(side: MarkupPanelMetrics.rowHeight)
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.lg)
                .padding(.top, AppTheme.Spacing.xs)
                ScrollView {
                    if shownPanel(model) == .add {
                        tiles(model, metrics)
                            .padding(.top, AppTheme.Spacing.xs)
                    } else {
                        VStack(spacing: 0) {
                            layerList(model, metrics)
                            Hairline(.toolRule)
                                .padding(.horizontal, AppTheme.Spacing.lg)
                                .padding(.top, AppTheme.Spacing.xs + 1)
                                .padding(.bottom, AppTheme.Spacing.xs)
                            settings(model, metrics)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(chrome.activePlainSliderID != nil)
            }
            .frame(height: MarkupLayoutMetrics.splitPanelHeight)
            .background(theme.tools.panelSolid, in: MarkupLayoutMetrics.panelShape)
        }
        .overlay(alignment: .top) {
            ZStack {
                Text("Markup", comment: "Title of the tool that puts text, shapes and drawings on a photo")
                    .font(EditorTheme.font(.subhead, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: AppTheme.Spacing.xs) {
                    closeDisc(model, side: MarkupPanelMetrics.rowHeight).padding(.trailing, AppTheme.Spacing.sm)
                    undoRedo(model, side: MarkupPanelMetrics.rowHeight)
                    Spacer()
                    saveDisc(model, side: MarkupPanelMetrics.rowHeight)
                }
            }
            .padding(.horizontal, AppTheme.Spacing.md)
            .padding(.top, AppTheme.Spacing.sm)
        }
        .ignoresSafeArea(.container, edges: [.top, .bottom])
    }

    private func addButton(side: CGFloat) -> some View {
        Button {
            chrome.panel = .add
            chrome.collapsed.remove(.add)
        } label: {
            Image(systemName: "plus")
                .font(EditorTheme.font(.button, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: side, height: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Add a layer", comment: "Markup: the grid of layers to add, and the button that opens it"))
    }

    // MARK: iPad

    private func inspectorEditor(_ model: MarkupModel) -> some View {
        NavigationStack {
            ToolInspectorLayout(isInspectorShown: showsInspector, inspectorPadding: 0) {
                MarkupStage(model: model, chrome: chrome, placeholder: placeholder,
                            insets: EdgeInsets(top: AppTheme.Spacing.lg, leading: AppTheme.Spacing.lg,
                                               bottom: AppTheme.Spacing.lg, trailing: AppTheme.Spacing.lg),
                            isAddingImage: isAddingImage)
            } inspector: {
                inspector(model)
            }
            .background(theme.tools.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar(model) }
            .toolbarBackground(theme.tools.panelSolid, for: .navigationBar)
            .toolbarBackground(usesClearBar ? .hidden : .visible, for: .navigationBar)
        }
    }

    private var usesClearBar: Bool {
        if #available(iOS 26.0, *) { return true } else { return false }
    }

    @ViewBuilder
    private func inspector(_ model: MarkupModel) -> some View {
        let metrics = MarkupMetrics.inspector
        ScrollViewReader { scroller in
            VStack(spacing: 0) {
                section(.layers, String(localized: "Layers", comment: "Markup: the list of layers")) {
                    MarkupLayerMenu(model: model, actions: actions(model), side: AppTheme.Size.minTouch)
                    addButton(side: AppTheme.Size.minTouch)
                } content: {
                    if model.recipe.overlays.isEmpty {
                        Text("No layers yet. Choose one below to add it to the photo.", comment: "Markup: the empty list of layers")
                            .font(EditorTheme.font(.body))
                            .foregroundStyle(theme.tools.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, AppTheme.Spacing.lg)
                            .padding(.bottom, AppTheme.Spacing.lg + 1)
                    } else {
                        layerList(model, metrics)
                            .padding(.top, 2)
                            .padding(.bottom, AppTheme.Spacing.sm + 2)
                    }
                }
                Hairline(.toolRule)
                if let layer = model.selectedLayer {
                    section(.settings, MarkupModel.kindName(of: layer)) {
                        iconButton("trash", Text("Delete Layer", comment: "Markup, VoiceOver: delete the layer in hand")) { model.delete(layer.id) }
                        iconButton("arrow.clockwise", Text("Reset Style", comment: "Markup, VoiceOver: the layer looks as when it was added")) {
                            if layer.kind == .drawing { chrome.resetPen() } else { model.resetStyle(layer.id) }
                        }
                    } content: {
                        settings(model, metrics)
                            .padding(.top, AppTheme.Spacing.xs)
                            .padding(.bottom, AppTheme.Spacing.md)
                    }
                    Hairline(.toolRule)
                }
                section(.add, String(localized: "Add Layer", comment: "Markup: adds a layer")) {
                    MarkupPresetsButton(height: AppTheme.Size.minTouch, width: MarkupLayoutMetrics.widePresetsWidth) { isPresetListShown = true }
                        .modifier(OnceOpen(model: model))
                        .padding(.trailing, AppTheme.Spacing.sm)
                } content: {
                    tiles(model, metrics)
                        .padding(.top, AppTheme.Spacing.xs + 2)
                }
                .id(MarkupChrome.Section.add)
            }
            .padding(.top, -MarkupLayoutMetrics.inspectorLift)
            .onChange(of: model.selectedLayerID) { _, id in
                guard let id else { return }
                withAnimation(EditorTheme.animation) { scroller.scrollTo(id) }
            }
            .onChange(of: chrome.panel) { _, panel in
                guard panel == .add else { return }
                withAnimation(EditorTheme.animation) { scroller.scrollTo(MarkupChrome.Section.add, anchor: .bottom) }
                chrome.panel = .settings
            }
        }
    }

    private func section(
        _ section: MarkupChrome.Section, _ title: String,
        @ViewBuilder buttons: () -> some View, @ViewBuilder content: () -> some View
    ) -> some View {
        let isOpen = !chrome.collapsed.contains(section)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    withAnimation(EditorTheme.animation) {
                        if isOpen { chrome.collapsed.insert(section) } else { chrome.collapsed.remove(section) }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                        .font(EditorTheme.font(.caption, weight: .semibold))
                        .foregroundStyle(theme.tools.secondaryText)
                        .frame(width: AppTheme.Spacing.xxl, height: MarkupLayoutMetrics.sectionChevronHeight)
                        .minimumHitTarget(drawnHeight: MarkupLayoutMetrics.sectionChevronHeight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isOpen
                    ? Text("Collapse \(title)", comment: "VoiceOver: fold this section of the inspector")
                    : Text("Expand \(title)", comment: "VoiceOver: unfold this section of the inspector"))
                Text(verbatim: title)
                    .font(EditorTheme.font(.headline, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, AppTheme.Spacing.sm)
                Spacer(minLength: 0)
                buttons()
            }
            .padding(.leading, AppTheme.Spacing.sm + 2)
            .padding(.trailing, AppTheme.Spacing.sm)
            .frame(height: AppTheme.Size.minTouch)
            .padding(.top, AppTheme.Spacing.xs - 1)
            if isOpen { content() }
        }
    }

    private func iconButton(_ glyph: String, _ label: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: glyph)
                .font(EditorTheme.font(.subhead))
                .foregroundStyle(theme.tools.secondaryText)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Off while a caption is typed: Save would leave the words out.
    @ToolbarContentBuilder
    private func toolbar(_ model: MarkupModel) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { close(model) } label: { Image(systemName: "xmark") }
                .tint(.white)
                .disabled(model.isSaving || model.isEditingText)
                .accessibilityLabel(Text("Close"))
        }
        if #available(iOS 26.0, *) { ToolbarSpacer(.fixed, placement: .topBarLeading) }
        ToolbarItemGroup(placement: .topBarLeading) {
            Button { undo(model) } label: { Image(systemName: "arrow.uturn.backward") }
                .tint(.white)
                .disabled(!model.canUndo || model.isEditingText)
                .accessibilityLabel(AppCommand.undo.title)
            Button { redo(model) } label: { Image(systemName: "arrow.uturn.forward") }
                .tint(.white)
                .disabled(!model.canRedo || model.isEditingText)
                .accessibilityLabel(AppCommand.redo.title)
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) { toolbarTitle }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { toolbarTitle }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            ToolInspectorToggle(isShown: $showsInspector)
                .disabled(model.isEditingText)
            ToolPrimaryToolbarButton(title: saveTitle, isEnabled: model.hasChanges && !model.isSaving && !model.isEditingText) { askToSave(model) }
        }
    }

    private var toolbarTitle: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Markup", comment: "Title of the tool that puts text, shapes and drawings on a photo")
                .font(.headline)
                .foregroundStyle(.white)
            Text(verbatim: source)
                .font(.caption)
                .foregroundStyle(theme.tools.secondaryText)
                .lineLimit(1)
        }
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "DSCF4127.RAF · Photos Library".
    private var source: String {
        let place = export.map(\.server.name) ?? (origin.asset == nil
            ? origin.localFileURL?.deletingLastPathComponent().lastPathComponent
            : String(localized: "Photos Library"))
        return [fileName, place].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Shared pieces

    private func shownPanel(_ model: MarkupModel) -> MarkupChrome.Panel? {
        MarkupChrome.shown(chrome.panel, hasLayers: !model.recipe.overlays.isEmpty)
    }

    private func tiles(_ model: MarkupModel, _ metrics: MarkupMetrics) -> some View {
        MarkupTiles(metrics: metrics, add: { add($0, to: model) }).modifier(OnceOpen(model: model))
    }

    private func settings(_ model: MarkupModel, _ metrics: MarkupMetrics) -> some View {
        MarkupLayerSettings(model: model, chrome: chrome, metrics: metrics, actions: actions(model))
    }

    private func layerList(_ model: MarkupModel, _ metrics: MarkupMetrics) -> some View {
        MarkupLayerList(model: model, chrome: chrome, metrics: metrics) { id in
            model.select(id)
            if metrics.layout == .panel { chrome.panel = .settings }
        }
    }

    @ViewBuilder
    private func undoRedo(_ model: MarkupModel, side: CGFloat) -> some View {
        disc("arrow.uturn.backward", Text(AppCommand.undo.title), side: side, isEnabled: model.canUndo) { undo(model) }
        disc("arrow.uturn.forward", Text(AppCommand.redo.title), side: side, isEnabled: model.canRedo) { redo(model) }
    }

    private func closeDisc(_ model: MarkupModel, side: CGFloat) -> some View {
        disc("xmark", Text("Close"), side: side, isEnabled: !model.isSaving) { close(model) }
    }

    private func disc(_ glyph: String, _ label: Text, side: CGFloat, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: glyph)
                .font(EditorTheme.font(.subhead, weight: .medium))
                .foregroundStyle(isEnabled ? .white : theme.tools.glyphDisabled)
                .frame(width: side, height: side)
                .editorGlass(Circle())
                .minimumHitTarget(drawnHeight: side)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        // Cancel and Done of the caption being typed sit here.
        .opacity(model?.isEditingText == true ? 0 : 1)
        .accessibilityLabel(label)
    }

    private func saveDisc(_ model: MarkupModel, side: CGFloat) -> some View {
        let isEnabled = model.hasChanges && !model.isSaving
        return Button { askToSave(model) } label: {
            IconDisc(saveGlyph, side: side, font: EditorTheme.font(.button, weight: .semibold),
                     glyph: isEnabled ? theme.onAccentFill : theme.tools.glyphDisabled,
                     fill: isEnabled ? theme.accentFill : theme.tools.control)
                .minimumHitTarget(drawnHeight: side)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(Text(verbatim: saveTitle))
    }

    private func shortcuts(_ model: MarkupModel) -> some View {
        ZStack {
            Button(AppCommand.undo.title) { undo(model) }
                .keyboardShortcut(AppCommand.undo.key?.keyboardShortcut)
                .disabled(!model.canUndo)
            Button(AppCommand.redo.title) { redo(model) }
                .keyboardShortcut(AppCommand.redo.key?.keyboardShortcut)
                .disabled(!model.canRedo)
            Button("Close") { close(model) }.keyboardShortcut(.cancelAction)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
        // Typing has its own Undo and Escape.
        .disabled(model.isEditingText || isSaveShown || exportModel != nil)
    }

    // MARK: Actions

    private func undo(_ model: MarkupModel) {
        withAnimation(EditorTheme.animation) { model.undo() }
    }

    private func redo(_ model: MarkupModel) {
        withAnimation(EditorTheme.animation) { model.redo() }
    }

    private func close(_ model: MarkupModel) {
        if model.hasChanges { isDiscardShown = true } else { dismiss() }
    }

    private func add(_ kind: MarkupKind, to model: MarkupModel) {
        chrome.closePalette()
        switch kind {
        case .text: model.addText()
        case .image:
            replacesImage = false
            isImagePickerShown = true
            return
        case .sign:
            isPresetListShown = true
            return
        case .pen, .marker:
            chrome.pen.ink = kind == .pen ? .pen : .marker
            chrome.pen.mode = .draw
            model.addDrawing()
        case .magnifier: model.addMagnifier()
        case .shape(let style): model.addShape(style)
        }
        chrome.panel = .settings
    }

    private func actions(_ model: MarkupModel) -> MarkupActions {
        MarkupActions(
            add: { add($0, to: model) },
            openPresets: { isPresetListShown = true },
            pickFont: { isFontPickerShown = true },
            replaceImage: {
                replacesImage = true
                isImagePickerShown = true
            },
            rename: {
                name = model.selectedLayer.map { model.displayName(of: $0) } ?? ""
                isRenameShown = true
            },
            savePreset: {
                name = ""
                isPresetNameShown = true
            },
            removeAll: { isRemoveAllShown = true }
        )
    }

    private func place(_ png: Data, _ assetIdentifier: String?, on model: MarkupModel) {
        isAddingImage = false
        guard let id = try? dependencies.overlayImages.store(pngData: png) else {
            isImageFailureShown = true
            return
        }
        if replacesImage, model.selectedLayer?.kind == .image {
            model.updateSelectedLayer {
                $0.imageID = id
                $0.imageAssetIdentifier = assetIdentifier
            }
        } else {
            model.addImage(id: id, assetIdentifier: assetIdentifier)
            chrome.panel = .settings
        }
    }

    private var presetName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func savePreset(_ model: MarkupModel) {
        guard let preset = model.preset(named: presetName) else { return }
        dependencies.signaturePresets.upsert(preset)
    }

    private func save(_ model: MarkupModel, _ work: @escaping () async -> MarkupModel.Saved?) {
        Task {
            await dependencies.access.runPaid(.markupSave, session: gateSession, present: { unlockRequest = $0 }) {
                guard let saved = await work() else { return }
                isSaveShown = false
                if saved.fellBackToJPEG { savedAsJPEG = saved } else { finish(saved) }
            }
        }
    }

    private var saveTitle: String { export == nil ? String(localized: "Save") : ExportCopy.command }
    private var saveGlyph: String { export == nil ? "square.and.arrow.down" : "square.and.arrow.up.on.square" }

    private func askToSave(_ model: MarkupModel) {
        guard let export, let photo = origin.serverFile else { return isSaveShown = true }
        Task {
            await dependencies.access.runPaid(.markupSave, session: gateSession, present: { unlockRequest = $0 }) {
                exportModel = .make(photos: [photo], recipes: [photo.id: model.exportRecipe], context: export,
                                    dependencies: dependencies, keepsOriginals: true)
            }
        }
    }

    private func finish(_ saved: MarkupModel.Saved) {
        onSaved(saved)
        dismiss()
    }

    // MARK: Dialogs

    private func dialogs(_ model: MarkupModel, _ layout: Layout) -> some ViewModifier {
        MarkupDialogs(
            sheets: { AnyView(sheets($0, model, layout)) },
            alerts: { AnyView(alerts($0, model)) },
            questions: { AnyView(questions($0, model)) }
        )
    }

    private func sheets(_ content: AnyView, _ model: MarkupModel, _ layout: Layout) -> some View {
        content
            .sheet(isPresented: $isSaveShown) {
                MarkupSaveSheet(
                    model: model, style: layout == .panel ? .sheet : .card,
                    subtitle: "\(source) · \(String(localized: "\(model.recipe.overlays.count) layers", comment: "Markup: how many layers the photo has"))",
                    saveCopy: { format, metadata in save(model) { await model.saveCopy(format: format, metadata: metadata) } },
                    saveChanges: { save(model) { await model.saveChanges() } }
                )
                .markupCard(layout == .panel ? nil : layout == .inspector ? MarkupSaveMetrics.padCard : MarkupSaveMetrics.duoCard)
                .unlockSheet(item: $unlockRequest)
            }
            .sheet(item: $exportModel) { exporting in
                ServerExportSheet(model: exporting) {
                    export?.onExported()
                    exportModel = nil
                    dismiss()
                }
            }
            // The save sheet shows its own.
            .unlockSheet(item: Binding(get: { isSaveShown ? nil : unlockRequest }, set: { unlockRequest = $0 }))
            .sheet(isPresented: $isFontPickerShown) {
                EditorFontPickerSheet(
                    recents: dependencies.overlayFontRecents.recents,
                    current: model.selectedLayer.map {
                        OverlayFontChoice(postScriptName: $0.fontPostScriptName, familyName: $0.fontFamilyName, displayName: $0.fontFamilyName)
                    } ?? model.nextFont
                ) { font in
                    dependencies.overlayFontRecents.remember(font)
                    model.nextFont = font
                    model.updateSelectedLayer {
                        $0.fontPostScriptName = font.postScriptName
                        $0.fontFamilyName = font.familyName
                    }
                }
            }
            .sheet(isPresented: $isPresetListShown) {
                EditorSignatureSheet(
                    presets: dependencies.signaturePresets.presets,
                    onApply: { preset in
                        model.apply(preset)
                        chrome.panel = .settings
                    },
                    onRename: { dependencies.signaturePresets.rename(id: $0, to: $1) },
                    onDelete: { dependencies.signaturePresets.delete(id: $0) }
                )
            }
            .sheet(isPresented: $isImagePickerShown) {
                EditorSignatureImagePicker(
                    onPick: { png, assetIdentifier in place(png, assetIdentifier, on: model) },
                    onFailure: {
                        isAddingImage = false
                        isImageFailureShown = true
                    },
                    onBegin: { isAddingImage = true }
                )
                .ignoresSafeArea()
            }
    }

    private func alerts(_ content: AnyView, _ model: MarkupModel) -> some View {
        content
            .alert(
                Text(verbatim: model.loadFailure?.title ?? ""),
                isPresented: Binding(get: { model.loadFailure != nil }, set: { _ in }),
                presenting: model.loadFailure
            ) { failure in
                if failure.offersSettings {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) { dismiss() }
                } else {
                    Button("OK", role: .cancel) { dismiss() }
                }
            } message: { Text(verbatim: $0.message) }
            .alert(Text("Couldn't Add Image", comment: "Markup: alert title"), isPresented: $isImageFailureShown) {
                Button("OK", role: .cancel) {}
            } message: { Text("The picture couldn't be added.", comment: "Markup: adding an image layer failed") }
            // A picture that would not draw; the save sheet says its own failures.
            .alert(
                Text("Markup", comment: "Title of the tool that puts text, shapes and drawings on a photo"),
                isPresented: Binding(get: { model.errorMessage != nil && !isSaveShown }, set: { if !$0 { model.errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: { Text(verbatim: model.errorMessage ?? "") }
            .alert(
                Text("Saved as JPEG", comment: "Markup: alert title, HEIC was asked for"),
                isPresented: Binding(get: { savedAsJPEG != nil }, set: { _ in }), presenting: savedAsJPEG
            ) { saved in
                Button("OK", role: .cancel) { finish(saved) }
            } message: { _ in Text("This device can't make HEIC files.", comment: "Markup: why the copy is a JPEG") }
    }

    private func questions(_ content: AnyView, _ model: MarkupModel) -> some View {
        content
            .alert(Text("Discard changes?"), isPresented: $isDiscardShown) {
                Button(role: .destructive) { dismiss() } label: { Text("Discard Changes", comment: "Markup: close without saving") }
                Button("Keep Editing", role: .cancel) {}
            }
            .alert(
                Text("Remove all \(model.recipe.overlays.count) layers?", comment: "Markup: alert title"), isPresented: $isRemoveAllShown
            ) {
                Button(role: .destructive) { model.deleteAll() } label: { Text("Remove All Layers") }
                Button("Cancel", role: .cancel) {}
            }
            .alert(Text("Rename Layer", comment: "Markup: alert title"), isPresented: $isRenameShown) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { if let id = model.selectedLayerID { model.rename(id, to: name) } }
            }
            .alert(Text("Save as Preset", comment: "Markup: keep these layers to put on other photos"), isPresented: $isPresetNameShown) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") { savePreset(model) }.disabled(presetName.isEmpty)
            } message: {
                Text("Saves every layer on this photo. Use it from Presets, or as a watermark when you export.", comment: "Markup: what a preset is")
            }
    }
}

/// The screen's sheets and alerts, in groups the type checker can take.
private struct MarkupDialogs: ViewModifier {
    let sheets: (AnyView) -> AnyView
    let alerts: (AnyView) -> AnyView
    let questions: (AnyView) -> AnyView

    func body(content: Content) -> some View {
        questions(alerts(sheets(AnyView(content))))
    }
}

/// Adding a layer waits for the photo: until its edit is read there is
/// nothing to add to (FS-05.05 AC-93).
private struct OnceOpen: ViewModifier {
    let model: MarkupModel

    func body(content: Content) -> some View {
        content
            .disabled(model.isLoading)
            .opacity(model.isLoading ? EditorTheme.rowDisabled : 1)
    }
}

/// Measures of the four layouts, read off their boards.
private enum MarkupLayoutMetrics {
    static let panelHeight: CGFloat = 344
    static let panelBottom: CGFloat = 33
    /// The Duo's cover.
    static let shortWindow: CGFloat = 740
    static let shortPanelHeight: CGFloat = 338
    static let shortPanelBottom: CGFloat = 46
    static let panelShape = UnevenRoundedRectangle(
        topLeadingRadius: AppTheme.Radius.xl, topTrailingRadius: AppTheme.Radius.xl, style: .continuous
    )
    static let photoTop: CGFloat = 48
    static let undoTop: CGFloat = 11
    static let smallDisc: CGFloat = 34
    static let footerDisc: CGFloat = 38
    static let railTop: CGFloat = 40
    static let railPanelWidth: CGFloat = 284
    static let railTitleHeight: CGFloat = 36
    static let splitMinimumWidth: CGFloat = 600
    static let splitPanelHeight: CGFloat = 319
    static let splitPhotoTop: CGFloat = 60
    static let widePresetsWidth: CGFloat = 76
    /// The first section starts level with the toolbar's foot.
    static let inspectorLift: CGFloat = 9
    /// Under the iPad's toolbar, whose buttons would sit on Cancel and Done.
    static let toolbarHeight: CGFloat = 64
    static let sectionChevronHeight: CGFloat = 28
}

#if DEBUG
/// `-ShotDexMarkup <n>`: Markup on the nth newest photo at launch, for a UI
/// script.
struct MarkupDemo: ViewModifier {
    @Environment(AppDependencies.self) private var dependencies
    @State private var demo: Demo?

    private struct Demo: Identifiable {
        let origin: PhotoEditOrigin
        let metadata: PhotoMetadata?
        var id: String { origin.id }
    }

    func body(content: Content) -> some View {
        content
            .task {
                let arguments = ProcessInfo.processInfo.arguments
                guard let flag = arguments.firstIndex(of: "-ShotDexMarkup"), flag + 1 < arguments.count,
                      let index = Int(arguments[flag + 1]) else { return }
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                let photos = PHAsset.fetchAssets(with: .image, options: options)
                guard index < photos.count else { return }
                let asset = photos.object(at: index)
                demo = Demo(origin: .asset(asset), metadata: try? dependencies.libraryQueries.metadata(assetId: asset.localIdentifier))
            }
            .fullScreenCover(item: $demo) { demo in
                MarkupScreen(origin: demo.origin, metadata: demo.metadata)
            }
    }
}
#endif

extension View {
    @ViewBuilder
    func markupDemo() -> some View {
        #if DEBUG
        modifier(MarkupDemo())
        #else
        self
        #endif
    }
}
