import Photos
import SwiftUI

private extension View {
    /// Native Liquid Glass for the selection chrome — the same material iOS
    /// Photos uses for its floating bars. On iOS 26 this is real `glassEffect`
    /// (translucent, with vibrancy so monochrome glyphs stay legible); a blurred
    /// material fallback earlier. No dark tint: keep it clean like Photos.
    func selectionGlass(_ shape: some InsettableShape) -> some View {
        glassBackground(shape)
    }
}

/// The floating half of the multi-select chrome, modelled on the iOS Photos
/// app: one bottom bar over the grid — `Share · caption · Delete`. Everything
/// else (the × that leaves selection, and the create/compare/⋯ actions) lives in
/// the hosting screen's own navigation bar via `SelectionToolbarItems`, so the
/// screen title and the grid's pinned date header keep the exact position they
/// have while browsing.
///
/// Nothing here paints a solid background: the grid stays the root scroll view
/// and shows through the gaps, so only the glass controls intercept touches.
struct SelectionOverlay: View {
    let model: SelectionBarModel
    @State private var isSelectedItemsPresented = false
    /// Read when a mark key fires: `model` is a value republished on every
    /// change, and a key command keeps the closure it was registered with.
    @Environment(AppNavigation.self) private var navigation

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            SelectionBottomBar(
                model: model,
                showSelected: { isSelectedItemsPresented = true }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, AppTheme.Spacing.sm)
        }
        .animation(.snappy(duration: 0.2), value: model.selectionCount)
        .sheet(isPresented: $isSelectedItemsPresented) {
            SelectedItemsSheet(model: model)
        }
        // Escape leaves selection, the way it leaves every other mode in the
        // app. On an iPad with a keyboard the ✕ is a long reach for something
        // the user does after every batch.
        .background {
            Button("Done Selecting", action: model.onClose)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            // 0–5 / P / X / U on every selected photo (FS-01.12 §6).
            PhotoMarkKeyButtons(ids: { [navigation] in navigation.selectionBar?.selectedIds ?? [] })
        }
    }
}

// MARK: - Bottom bar

/// Share (leading) · count/size caption (centre) · Delete (trailing) — the
/// Photos arrangement. Share and Delete are 44pt (`minTouch`) glass circles and keep their
/// slots while nothing is picked; the caption then reads "Select Items".
private struct SelectionBottomBar: View {
    let model: SelectionBarModel
    let showSelected: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            SelectionCircleButton(
                systemImage: "square.and.arrow.up",
                iconSize: 21,
                isEnabled: model.selectionCount > 0,
                action: model.onShare
            )
            .accessibilityLabel("Share")

            SelectionCountCaption(model: model, action: showSelected)
                .frame(maxWidth: .infinity)

            if let onRemoveFromDevice = model.onRemoveFromDevice {
                SelectionPillButton(
                    title: String(
                        localized: "Remove from \(KeepDevice.name)",
                        comment: "On This iPhone selection bar: delete the kept copies of the selected photos, not the photos"
                    ),
                    systemImage: "minus.circle",
                    isEnabled: model.selectionCount > 0,
                    action: onRemoveFromDevice
                )
            } else if let onUnhide = model.onUnhide {
                SelectionPillButton(
                    title: String(
                        localized: "Unhide \(model.selectionCount) Photos",
                        comment: "Hidden section selection bar: bring the selected photos back to the library"
                    ),
                    systemImage: "eye",
                    isEnabled: model.selectionCount > 0,
                    action: onUnhide
                )
            } else {
                SelectionCircleButton(
                    systemImage: "trash",
                    iconSize: 20,
                    isEnabled: model.selectionCount > 0 && !model.isDeleting,
                    action: model.onDelete
                )
                .accessibilityLabel("Delete")
            }
        }
    }
}

// MARK: - Count caption

/// Selection count and total file size on a glass pill between Share and
/// Delete, where Photos labels its own selection bar. It is a button: tapping it
/// opens `SelectedItemsSheet`, the way Photos opens the list of what's picked.
/// An empty selection reads "Select Items" and does nothing.
struct SelectionCountCaption: View {
    let model: SelectionBarModel
    let action: () -> Void

    /// Summed indexed bytes and how many of the selected ids had a known size —
    /// `knownCount < selectionCount` prints the total as an estimate (`~`).
    @State private var totalBytes: Int64 = 0
    @State private var knownCount = 0

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        // "0 KB", not "Zero KB", while a selection is still un-indexed.
        formatter.allowsNonnumericFormatting = false
        // Without bytes in the ladder: an un-indexed pick of 0 read "~0bytes".
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return formatter
    }()

    /// e.g. "24.5MB" when every pick is indexed, "~24.5MB" while some size is
    /// still missing (or nothing indexed yet). Space-free so the whole label
    /// stays on one line on a 393pt frame.
    private var sizeText: String {
        let formatted = Self.byteFormatter.string(fromByteCount: totalBytes)
            .replacingOccurrences(of: " ", with: "")
        return knownCount < model.selectionCount ? "~\(formatted)" : formatted
    }

    private var captionText: String {
        guard model.selectionCount > 0 else { return "Select Items" }
        // Beside a worded trailing button (Unhide N Photos) the words go:
        // the pill keeps only what it counts (board `PH_Hidden`).
        if model.onUnhide != nil || model.onRemoveFromDevice != nil { return "\(model.selectionCount)・\(sizeText)" }
        return "Show Selected (\(model.selectionCount)・\(sizeText))"
    }

    var body: some View {
        Button(action: action) {
            Text(captionText)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(model.selectionCount > 0 ? Color.primary : Color.primary.opacity(0.3))
                .padding(.horizontal, AppTheme.Spacing.lg)
                // Same height (`minTouch`) and glass as the Share/Delete circles, so
                // the three read as one bar.
                .frame(height: AppTheme.Size.minTouch)
                .contentShape(Capsule())
                .selectionGlass(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.selectionCount > 0 ? "Show Selected (\(model.selectionCount)・\(sizeText))" : "Select Items")
        .disabled(model.selectionCount == 0)
        .task(id: model.selectedIds) { await recomputeSize() }
    }

    private func recomputeSize() async {
        let ids = model.selectedIds
        guard !ids.isEmpty else {
            totalBytes = 0
            knownCount = 0
            return
        }
        if let result = try? await model.libraryQueries.fileSizeTotal(assetIds: ids) {
            totalBytes = result.bytes
            knownCount = result.knownCount
        }
    }
}

// MARK: - Navigation bar items

/// The navigation-bar half of the selection chrome: a ⋯ menu carrying every
/// action that isn't Share or Delete, plus the × that leaves selection mode.
/// Screens add it to their existing `.toolbar` while selecting — the bar itself
/// never hides, so the title, the date under it and the grid's pinned headers
/// stay put when selection starts.
struct SelectionToolbarItems: ToolbarContent {
    @Environment(\.theme) private var theme
    let model: SelectionBarModel
    /// Compare and Edit as icons, for the Duo's inner display: its vertical
    /// toolbar takes icon items only, so words stay behind in a row of their
    /// own while Filter, ⋯ and × stand in the rail.
    var usesIconItems = false
    /// The iPad frame (FS-21.01 §5, board `IP_LibrarySelect`): no floating
    /// bar, so the whole selection rides the toolbar's trailing side —
    /// Compare · Edit, then `[Share · ⋯ · Delete]` — clear of the title on
    /// the left; Done is the screen's, after the inspector toggle.
    var isInFrame = false

    private var hasMenu: Bool {
        model.onCollage != nil || model.onVideo != nil || model.onMarkup != nil || model.onCompress != nil || model.onCompressVideos != nil || model.onCombine != nil
            || model.onAddToCollection != nil || model.onExportEXIF != nil
            || model.onDuplicate != nil || model.onUploadToServer != nil || model.assetActions != nil
            || model.offersFileExport
            || model.onSelectAll != nil || model.onRemoveFromAlbum != nil
            || model.onKeepOnDevice != nil
    }

    var body: some ToolbarContent {
        if isInFrame {
            frameBody
        } else {
            phoneBody
        }
    }

    @ToolbarContentBuilder
    private var frameBody: some ToolbarContent {
        // Only the buttons the screen offers: an empty item would still draw
        // its glass capsule.
        if let onCompare = model.onCompare {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onCompare) { Text("Compare") }
                    .tint(.primary)
                    .disabled(model.selectionCount < CompareSession.minimumCount)
            }
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
        }
        if let onEdit = model.onEdit {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onEdit) { Text(PhotoCommand.edit.title) }
                    .tint(.primary)
                    .disabled(model.imageSelectionCount < 1)
            }
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: model.onShare) { Image(systemName: "square.and.arrow.up") }
                .tint(.primary)
                .disabled(model.selectionCount == 0)
                .accessibilityLabel(String(localized: "Share", comment: "iPad selection toolbar: share the selected photos"))
        }
        if hasMenu {
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
        // Delete is an icon in the group, red — never the prominent action
        // at the edge (FS-21.01 §3). On This iPad's selection removes the
        // kept copies instead, worded as its floating bar words it.
        ToolbarItem(placement: .topBarTrailing) {
            if let onRemoveFromDevice = model.onRemoveFromDevice {
                // Red like Delete beside it on other grids: it deletes the
                // kept copies (the photos stay in the library).
                Button(role: .destructive, action: onRemoveFromDevice) {
                    Text(String(
                        localized: "Remove from \(KeepDevice.name)",
                        comment: "On This iPhone selection bar: delete the kept copies of the selected photos, not the photos"
                    ))
                }
                .tint(theme.danger)
                .disabled(model.selectionCount == 0 || model.isDeleting)
                .accessibilityHint(String(localized: "Deletes the kept copies, not the photos.", comment: "VoiceOver hint: On This iPad's Remove from iPad"))
            } else {
                Button(role: .destructive, action: model.onDelete) { Image(systemName: "trash") }
                    .tint(theme.danger)
                    .disabled(model.selectionCount == 0 || model.isDeleting)
                    .accessibilityLabel(String(localized: "Delete", comment: "iPad selection toolbar: delete the selected photos"))
            }
        }
    }

    private var moreMenu: some View {
        // Rows and their order from the one catalog (FS-21 K5, AC-38):
        // the iPad frame and the phone draw the same list.
        Menu {
            ForEach(Array(CommandCatalog.sections(of: .selectionMenu).enumerated()), id: \.offset) { _, section in
                Section {
                    ForEach(section) { command in
                        row(command)
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .tint(.primary)
        .accessibilityLabel("More selection actions")
    }

    @ToolbarContentBuilder
    private var phoneBody: some ToolbarContent {
        // Compare is the one action with its own button: it takes the leading
        // slot the Settings gear vacates when selection starts, spelled out.
        ToolbarItem(placement: .topBarLeading) {
            if let onCompare = model.onCompare {
                Button(action: onCompare) {
                    if usesIconItems {
                        Label("Compare", systemImage: "rectangle.split.2x1")
                    } else {
                        Text("Compare")
                    }
                }
                .tint(.primary)
                .disabled(model.selectionCount < CompareSession.minimumCount)
            }
        }
        // Two text labels side by side merge into one glass pill on iOS 26,
        // so the spacer is what tells the eye where Compare ends and Edit
        // begins — the same break the filter/⋯/× group gets.
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        }
        // Edit sits beside Compare rather than inside ⋯: those two are what
        // a selection is usually made *for*, and a menu is a place to look
        // for the things that are not.
        ToolbarItem(placement: .topBarLeading) {
            if let onEdit = model.onEdit {
                Button(action: onEdit) {
                    if usesIconItems {
                        PhotoCommand.edit.label
                    } else {
                        Text(PhotoCommand.edit.title)
                    }
                }
                .tint(.primary)
                .disabled(model.imageSelectionCount < 1)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if hasMenu { moreMenu }
        }
        // Break the shared Liquid Glass container: × gets its own circle beside
        // the filter/⋯ capsule, the way Photos separates it.
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: model.onClose) {
                Image(systemName: "xmark")
            }
            .tint(.primary)
            .accessibilityLabel("Done selecting")
        }
    }
}

// MARK: - Frame selection toolbar

/// A selecting grid's whole toolbar in the iPad frame (FS-21.01 §5, row
/// 22i10): the grid's name over "N selected" on the left, then the Library's
/// selection items — Compare · Edit · `[Share · ⋯ · Delete]` — and Done, which
/// Esc presses. The frame lays no floating bar over these grids (their
/// `SelectionBarModel.isOnToolbar` is set), so album, smart album, On This
/// Day and On This iPad act on a selection exactly as All Photos does.
/// Screens pair it with `frameSelectionKeys(_:)` for the mark keys.
struct FrameSelectionToolbar: ToolbarContent {
    let title: String
    let model: SelectionBarModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            ShellToolbarTitle(
                title: title,
                subtitle: SelectionSummaryText.toolbarLine(count: model.selectionCount, summary: nil)
            )
            .padding(.horizontal, AppTheme.Spacing.sm)
        }
        SelectionToolbarItems(model: model, isInFrame: true)
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            ToolbarConfirmButton("Done") {
                withAnimation { model.onClose() }
            }
            .keyboardShortcut(.cancelAction)
        }
    }
}

extension View {
    /// 0–5 / P / X / U on the selection while a frame grid selects: the
    /// floating bar that hosts them elsewhere is not drawn there.
    func frameSelectionKeys(_ isActive: Bool) -> some View {
        modifier(FrameSelectionKeys(isActive: isActive))
    }
}

private struct FrameSelectionKeys: ViewModifier {
    let isActive: Bool
    /// Read when a key fires: a key command keeps the closure it was
    /// registered with (as `SelectionOverlay`).
    @Environment(AppNavigation.self) private var navigation

    func body(content: Content) -> some View {
        content.background {
            if isActive {
                PhotoMarkKeyButtons(ids: { [navigation] in navigation.selectionBar?.selectedIds ?? [] })
            }
        }
    }
}

// MARK: - Selection menu sections

extension SelectionToolbarItems {
    /// The catalog rows `row(_:)` draws — `CommandCatalogTests` holds them
    /// to `CommandCatalog.commands(on: .selectionMenu)`, so a row added to
    /// the catalog cannot fall into `default` unseen.
    static let handledCommands: Set<AppCommand> = [
        .pasteEdits, .combine, .startCullingPass, .createCollage, .createVideo, .markup, .resize, .compressVideos, .exportPhotos,
        .addToCollection, .captionKeywords, .exportEXIF, .lightroomEdits, .uploadToServer, .duplicate, .keepOnDevice,
        .selectAll, .favorite, .marks, .adjustDate, .adjustLocation, .copy, .print, .hide, .removeFromAlbum,
    ]
}

private extension SelectionToolbarItems {
    /// One row of the selection's ⋯ (`CommandCatalog.Surface.selectionMenu`).
    /// A row the screen does not offer (its closure is nil) is left out; one
    /// it offers but the selection cannot use dims in place.
    @ViewBuilder
    func row(_ command: AppCommand) -> some View {
        let ids = model.selectedIds
        switch command {
        case .pasteEdits:
            if let onPasteEdits = model.onPasteEdits {
                Button(action: onPasteEdits) {
                    PhotoCommand.pasteEdits.label
                }
                .disabled(model.imageSelectionCount < 1)
            }
        case .combine:
            if let onCombine = model.onCombine {
                // A submenu, not a row per purpose: one entry in ⋯, and the
                // purposes inside it dim — never vanish — below two photos,
                // so the row still says what it can do (FS-01.09 §2).
                Menu {
                    ForEach(CombinePurpose.menuRows) { purpose in
                        Button {
                            onCombine(purpose)
                        } label: {
                            Label(purpose.title, systemImage: purpose.systemImage)
                        }
                        .disabled(!purpose.isEnabled(imageCount: model.imageSelectionCount))
                    }
                } label: {
                    PhotoCommand.combine.label
                }
            }
        case .startCullingPass:
            // Right after Combine (FS-01.12b §5): a pass over what is
            // selected, in capture order.
            CullSelectionRow(ids: ids)
        case .createCollage:
            if let onCollage = model.onCollage {
                Button(action: onCollage) {
                    PhotoCommand.collage.label
                }
                .disabled(!CollageTemplateCatalog.supportedCounts.contains(model.imageSelectionCount))
            }
        case .createVideo:
            if let onVideo = model.onVideo {
                Button(action: onVideo) {
                    PhotoCommand.video.label
                }
                .disabled(model.selectionCount < 1)
            }
        case .markup:
            if let onMarkup = model.onMarkup {
                Button(action: onMarkup) {
                    PhotoCommand.markup.label
                }
                .disabled(model.selectionCount != 1 || model.imageSelectionCount != 1)
            }
        case .resize:
            if let onCompress = model.onCompress {
                Button(action: onCompress) {
                    PhotoCommand.resize.label
                }
                .disabled(model.imageSelectionCount < 1)
            }
        case .compressVideos:
            if let onCompressVideos = model.onCompressVideos {
                Button(action: onCompressVideos) {
                    Label(VideoCompressionCopy.command, systemImage: "film.stack")
                }
                .disabled(model.selectionCount - model.imageSelectionCount < 1)
            }
        case .exportPhotos:
            if model.offersFileExport {
                FileExportSelectionRow(ids: ids)
            }
        case .addToCollection:
            if let onAddToCollection = model.onAddToCollection {
                Button(action: onAddToCollection) {
                    PhotoCommand.addToCollection.label
                }
                .disabled(model.selectionCount < 1)
            }
        case .captionKeywords:
            if CaptionKeywordsSelectionRow.isOffered(screenOffers: model.offersCaptionKeywords) {
                CaptionKeywordsSelectionRow(ids: ids)
            }
        case .exportEXIF:
            if let onExportEXIF = model.onExportEXIF {
                Button(action: onExportEXIF) {
                    PhotoCommand.exportEXIF.label
                }
                .disabled(model.imageSelectionCount < 1)
            }
        case .lightroomEdits:
            LightroomEditsSelectionRow(ids: ids)
        case .uploadToServer:
            if let onUploadToServer = model.onUploadToServer {
                UploadToServerMenuRow(onPick: onUploadToServer)
                    .disabled(model.selectionCount < 1)
            }
        case .duplicate:
            if let onDuplicate = model.onDuplicate {
                Button(action: onDuplicate) {
                    PhotoCommand.duplicate.label
                }
                .disabled(model.selectionCount < 1)
            }
        case .keepOnDevice:
            if let onKeepOnDevice = model.onKeepOnDevice {
                Button(action: onKeepOnDevice) {
                    Label(KeepRequest.menuTitle, systemImage: "arrow.down.circle")
                }
                .disabled(model.selectionCount < 1)
            }
        // Select All, Favorite, the marks, Adjust Date & Time…, Adjust
        // Location…, Copy: the block Photos keeps in its own ⋯ menu.
        case .selectAll:
            if let onSelectAll = model.onSelectAll {
                Button(action: onSelectAll) {
                    Label("Select All", systemImage: "checkmark.circle")
                }
            }
        case .favorite:
            if let actions = model.assetActions {
                let allFavorites = model.isSelectionAllFavorites
                Button {
                    actions.toggleFavorite(ids: ids)
                } label: {
                    Label(
                        allFavorites ? "Unfavorite" : "Favorite",
                        systemImage: allFavorites ? "heart.slash" : "heart"
                    )
                }
                .disabled(model.selectionCount < 1)
            }
        case .marks:
            // Stars and flags sit with Favorite: the three marks a
            // photographer puts on photos (FS-01.12 §6).
            if model.assetActions != nil {
                PhotoMarkMenus(ids: ids)
                    .disabled(model.selectionCount < 1)
            }
        case .adjustDate:
            if let actions = model.assetActions {
                Button { actions.presentAdjustDate(ids: ids) } label: { PhotoCommand.adjustDate.label }
                    .disabled(model.selectionCount < 1)
            }
        case .adjustLocation:
            if let actions = model.assetActions {
                Button { actions.presentAdjustLocation(ids: ids) } label: { PhotoCommand.adjustLocation.label }
                    .disabled(model.selectionCount < 1)
            }
        case .copy:
            if let actions = model.assetActions, model.selectionCount == 1, let id = ids.first {
                Button { actions.copyToPasteboard(id: id) } label: { PhotoCommand.copy.label }
            }
        // The system's print sheet over the photos (FS-21.01b §5, row 22e).
        case .print:
            if model.assetActions != nil {
                PrintSelectionRow(ids: ids)
                    .disabled(model.imageSelectionCount < 1)
            }
        // Rows that take photos out of something, in the last group, so a
        // mis-tap on the additive rows can't land here.
        case .hide:
            if let actions = model.assetActions {
                if model.isSelectionAllHidden {
                    Button {
                        actions.toggleHidden(ids: ids)
                    } label: {
                        Label("Unhide", systemImage: "eye")
                    }
                    .disabled(model.selectionCount < 1)
                } else {
                    // Hide by where the photos live (FS-19.04 §3).
                    ForEach(actions.hideCommands(ids: ids), id: \.title) { hide in
                        Button(role: .destructive) {
                            actions.hide(hide, ids: ids)
                        } label: {
                            Label(hide.title, systemImage: "eye.slash")
                        }
                        .disabled(model.selectionCount < 1)
                    }
                }
            }
        case .removeFromAlbum:
            if let onRemoveFromAlbum = model.onRemoveFromAlbum {
                Button(role: .destructive, action: onRemoveFromAlbum) {
                    Label("Remove from Album", systemImage: "minus.circle")
                }
                .disabled(model.selectionCount < 1)
            }
        default:
            EmptyView()
        }
    }
}

// MARK: - Building blocks

/// A 44pt (`minTouch`) glass circle button (Share / Delete). Bare monochrome glyph — no
/// destructive tint on Delete; PhotoKit's own confirmation is the safety net.
private struct SelectionCircleButton: View {
    let systemImage: String
    var iconSize: CGFloat = 20
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(isEnabled ? Color.primary : Color.primary.opacity(0.3))
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Circle())
                .selectionGlass(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

/// A 44pt (`minTouch`) glass pill with a glyph and a verb — the trailing slot where the
/// screen's one action needs its words (Unhide in the Hidden section).
private struct SelectionPillButton: View {
    let title: String
    let systemImage: String
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .foregroundStyle(isEnabled ? Color.primary : Color.primary.opacity(0.3))
                .padding(.leading, 15)
                .padding(.trailing, AppTheme.Spacing.lg)
                .frame(height: AppTheme.Size.minTouch)
                .contentShape(Capsule())
                .selectionGlass(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .fixedSize()
    }
}

/// A subtle darkening backdrop that fades in toward the bottom edge so overlaid
/// text/controls stay readable over photos. Just a black gradient (no blur) —
/// anchor it to the screen bottom (`ignoresSafeArea`) so it reaches the real edge.
struct BottomScrim: View {
    var height: CGFloat = 220

    var body: some View {
        LinearGradient(
            colors: [.clear, .black.opacity(0.48)],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }
}

#Preview {
    let dependencies = AppDependencies.preview()
    func model(_ count: Int, _ ids: [String]) -> SelectionBarModel {
        SelectionBarModel(
            selectionCount: count,
            imageSelectionCount: count,
            selectedIds: ids,
            photoLibrary: dependencies.photoLibrary,
            libraryQueries: dependencies.libraryQueries,
            isDeleting: false,
            onShare: {},
            onClose: {},
            onDeselect: { _ in },
            onDeselectAll: {},
            onCollage: {},
            onVideo: {},
            onMarkup: {},
            onCompare: {},
            onCompress: {},
            onDelete: {},
            onAddToCollection: {},
            onExportEXIF: {},
            onDuplicate: {}
        )
    }
    return ZStack {
        LinearGradient(colors: [.teal, .indigo], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        SelectionOverlay(model: model(3, ["a", "b", "c"]))
    }
    .environment(dependencies.photoLibrary)
}

/// Selection ⋯ → the upload row (FS-15.02 §1): "Upload to Server…" with no
/// connection yet, "Upload to <name>" with one, and an "Upload to" submenu of
/// names with more. Names only, because one NAS may be saved several times
/// and the name is what the user gave each one.
private struct UploadToServerMenuRow: View {
    /// Absent outside the app's window (previews): the row falls back to the
    /// no-connection form, which still works.
    @Environment(FileServerCatalog.self) private var catalog: FileServerCatalog?
    let onPick: (ServerUploadTarget) -> Void

    var body: some View {
        switch ServerUploadMenu.row(for: catalog?.servers ?? []) {
        case .addFirst:
            Button { onPick(.addConnection) } label: {
                Label("Upload to Server…", systemImage: "server.rack")
            }
        case .single(let item):
            Button { onPick(.connection(item.id)) } label: {
                Label {
                    Text("Upload to \(item.name)", comment: "Selection menu: upload to the only saved connection, by its name")
                    Text(item.detail)
                } icon: {
                    Image(systemName: "server.rack")
                }
            }
        case .list(let items):
            Menu {
                ForEach(items) { item in
                    Button { onPick(.connection(item.id)) } label: {
                        Text(item.name)
                        Text(item.detail)
                    }
                }
                Divider()
                Button { onPick(.addConnection) } label: {
                    Label("Add Connection…", systemImage: "plus")
                }
            } label: {
                Label("Upload to", systemImage: "server.rack")
            }
        }
    }
}

/// `Import Lightroom Edits` in a selection's ⋯, after Export EXIF (FS-19.02
/// §4, AC-53): Lightroom's develop settings in each selected photo's
/// sidecar become its recipe. Only while the library has a folder, drive or
/// server — the Photos library alone has no sidecars to read. The banner
/// says it started, then what it did; the selection stays.
struct LightroomEditsSelectionRow: View {
    let ids: [String]
    @Environment(AppDependencies.self) private var dependencies

    static func isOffered(sourceKinds: [SourceRowText.Kind]) -> Bool {
        sourceKinds.contains { $0 != .photos }
    }

    var body: some View {
        if Self.isOffered(sourceKinds: dependencies.sources.rows.map(\.text.kind)) {
            Button(action: run) {
                Label(String(localized: "Import Lightroom Edits", comment: "Selection ⋯: turn the Lightroom settings in the photos' .xmp sidecars into ShotDex edits"),
                      systemImage: "camera.filters")
            }
            .disabled(ids.isEmpty)
        }
    }

    private func run() {
        let ids = ids, banner = dependencies.banner, roots = dependencies.folderRoots, queue = dependencies.sidecarQueue
        let importer = LightroomEditsImport(database: dependencies.database) { sourceId, path in
            roots.fileURL(sourceId: sourceId, relativePath: path)
        }
        Task { @MainActor in
            var isFirst = true
            _ = await importer.perform(photoIds: ids, sidecarQueue: queue) { line in
                // The progress line stays until the result replaces it.
                banner.show(line, readingTime: isFirst ? .seconds(60) : .seconds(4))
                if !isFirst { AccessibilityNotification.Announcement(line).post() }
                isFirst = false
            }
        }
    }
}

/// Print… in a selection's ⋯ (FS-21.01b §5): the photos in Photos, through
/// the system's print sheet (`PhotoPrinter`).
private struct PrintSelectionRow: View {
    let ids: [String]
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        Button {
            PhotoPrinter.print(ids, photoLibrary: dependencies.photoLibrary, banner: dependencies.banner)
        } label: {
            Label(AppCommand.print.title, systemImage: "printer")
        }
    }
}
