#if os(iOS)
import SwiftUI

/// The iPad frame's way into the menu bar (FS-21 K7): **one object per
/// window**, its closures refreshed on every render of the frame — a
/// focused value that changed with every render (a struct of closures) had
/// the scene re-render forever (`VideoStudioKeyboardTarget`, measured).
@MainActor
final class ShellCommandTarget {
    var perform: (AppCommand) -> Void = { _ in }
    var rate: (Int) -> Void = { _ in }
    var combine: (CombinePurpose) -> Void = { _ in }
}

/// What the menu bar reads: the frame's target, which rows can act now and
/// the two Show ⇄ Hide rows' state. Equal while none of those change, so the
/// menus rebuild when a row greys out or comes back, not on every frame.
struct ShellCommandState: Equatable {
    let target: ShellCommandTarget
    let enabled: Set<AppCommand>
    let isSidebarShown: Bool
    let isInspectorShown: Bool
    /// The Combine Photos purposes the selection can run.
    let combinePurposes: Set<CombinePurpose>

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.target === rhs.target && lhs.enabled == rhs.enabled && lhs.isSidebarShown == rhs.isSidebarShown
            && lhs.isInspectorShown == rhs.isInspectorShown && lhs.combinePurposes == rhs.combinePurposes
    }
}

/// The photo editor's way into the menu bar (row 23b): one object per
/// editor, its closure refreshed on every render, as `ShellCommandTarget`.
@MainActor
final class EditorCommandTarget {
    var perform: (AppCommand) -> Void = { _ in }
}

/// The editor's rows (`CommandCatalog.editorMenuBar`) and which can act now.
/// Equal while the enabled set holds, so the menus rebuild only when a row
/// greys out or comes back.
struct EditorCommandState: Equatable {
    let target: EditorCommandTarget
    let enabled: Set<AppCommand>

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.target === rhs.target && lhs.enabled == rhs.enabled
    }
}

extension FocusedValues {
    @Entry var shellCommands: ShellCommandState?
    /// Set by the photo editor on an iPad while it is up.
    @Entry var editorCommands: EditorCommandState?
    /// Set by a screen that covers the frame and binds keys of its own —
    /// the editor, the viewer, Compare, a burst's frames, the culling pass —
    /// so ⌘⌫ or ⌥⌘1 never act on the window behind it.
    @Entry var shellIsCovered: Bool?
}

/// The menu bar of the iPad frame (FS-21.01 §7, board `IP_MenuBar`):
/// ShotDex · File · Edit · View · **Image** · **Go** · Window · Help — the
/// system's menus with ShotDex's rows in them, and Image and Go of its own.
/// Rows and keys come from `CommandCatalog.builtMenuBar`; File's system New
/// Window is replaced (few-windows rule, 2026-11-23), and the Window menu
/// keeps only the system's rows. Every row is off while the window has no
/// frame (a phone-sized window — the phone layout keeps its own buttons and
/// tabs), while a cover with keys of its own is up (Video Studio, editor,
/// viewer, Compare, burst frames, culling) or a sheet is open; the editor's
/// own rows (Copy / Paste / Sync Edits, Revert to Original…, Show Original)
/// then answer for it (`EditorCommandState`).
struct ShellCommands: Commands {
    @FocusedValue(\.shellCommands) private var state: ShellCommandState?
    @FocusedValue(\.videoStudioKeyboard) private var videoStudio: VideoStudioKeyboardState?
    @FocusedValue(\.shellIsCovered) private var shellIsCovered: Bool?
    @FocusedValue(\.editorCommands) private var editor: EditorCommandState?

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            rows(.app)
        }
        // Replacing the system's New Window (⌘N): ShotDex opens one window.
        CommandGroup(replacing: .newItem) {
            rows(.file)
        }
        CommandGroup(after: .pasteboard) {
            rows(.edit)
        }
        // The system's own sidebar toggle is replaced so ⌃⌘S is listed once.
        CommandGroup(replacing: .sidebar) {
            rows(.view)
        }
        CommandMenu(Text("Image", comment: "iPad menu bar: the Image menu")) {
            rows(.image)
        }
        CommandMenu(Text("Go", comment: "iPad menu bar: the Go menu")) {
            rows(.go)
        }
    }

    /// The live state, or nil while nothing in the frame should answer.
    private var activeState: ShellCommandState? {
        videoStudio == nil && shellIsCovered != true ? state : nil
    }

    @ViewBuilder
    private func rows(_ menu: AppCommand.Menu) -> some View {
        let groups = CommandCatalog.builtMenuBar(menu)
        ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
            // design-lint: allow divider — menu bar commands; the system draws the separator
            if index > 0 { Divider() }
            ForEach(group, id: \.command) { row in
                self.row(row)
            }
        }
    }

    @ViewBuilder
    private func row(_ row: CommandCatalog.MenuRow) -> some View {
        let state = activeState
        let command = row.command
        switch command {
        case .rating:
            Menu(command.title) {
                ForEach(Array(StarRating.range.reversed()), id: \.self) { stars in
                    Button(stars == 0 ? MarkCopy.noRating : MarkCopy.stars(stars)) { state?.target.rate(stars) }
                }
            }
            .disabled(state?.enabled.contains(command) != true)
        case .combine:
            Menu(command.title) {
                ForEach(CombinePurpose.menuRows) { purpose in
                    Button(purpose.title) { state?.target.combine(purpose) }
                        .disabled(state?.combinePurposes.contains(purpose) != true)
                }
            }
            .disabled(state?.enabled.contains(command) != true)
        default:
            if !row.children.isEmpty {
                Menu(command.title) {
                    ForEach(row.children) { child in
                        button(child, state: state)
                    }
                }
                .disabled(!row.children.contains { state?.enabled.contains($0) == true })
            } else {
                button(command, state: state)
            }
        }
    }

    @ViewBuilder
    private func button(_ command: AppCommand, state: ShellCommandState?) -> some View {
        if CommandCatalog.editorMenuBar.contains(command), editor != nil || !CommandCatalog.viewerMenuBar.contains(command) {
            // The editor's rows answer for the photo on its canvas; with no
            // editor up, Revert to Original… is the viewer's.
            Button(command.title) { editor?.target.perform(command) }
                .menuKey(command.menuKey)
                .disabled(editor?.enabled.contains(command) != true)
        } else {
            shellButton(command, state: state)
        }
    }

    private func shellButton(_ command: AppCommand, state: ShellCommandState?) -> some View {
        let shown: Bool = switch command {
        case .toggleSidebar: state?.isSidebarShown ?? false
        case .toggleInspector: state?.isInspectorShown ?? false
        default: false
        }
        return Button(command.title(shown: shown)) { state?.target.perform(command) }
            .menuKey(command.menuKey)
            .disabled(state?.enabled.contains(command) != true)
    }
}

private extension View {
    @ViewBuilder
    func menuKey(_ key: VideoShortcut.Key?) -> some View {
        if let key {
            keyboardShortcut(key)
        } else {
            self
        }
    }
}

/// Publishes the frame's menu-bar state. A child of its own so the selection
/// it reads re-renders this, not the whole split view.
struct ShellCommandPublisher: View {
    let target: ShellCommandTarget
    let isSidebarShown: Bool
    let canGoBack: Bool
    /// The content is a Library grid at its root: the screen with an inspector.
    var showsInspectorScreen = false
    /// One of the frame's own sheets (Add Source, New Smart Album) is up.
    var isSheetOpen = false
    /// The photo viewer pushed in the content column: its rows replace the
    /// selection's while it is open.
    var viewer: ShellViewerPresence?

    @Environment(AppNavigation.self) private var navigation

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .focusedSceneValue(\.shellCommands, isCovered ? nil : state)
    }

    /// Settings, the frame's own sheets, or a sheet the root hosts for the
    /// selection (Export, Caption & Keywords, a culling pass) is up.
    private var isCovered: Bool {
        navigation.isSettingsSheetPresented || isSheetOpen || navigation.fileExportRequest != nil
            || navigation.captionKeywordsRequest != nil || navigation.cullRequest != nil || navigation.markupRequest != nil
    }

    private var state: ShellCommandState {
        let bar = navigation.selectionBar
        let viewerCommands = viewer?.isOpen == true ? viewer?.enabledCommands : nil
        let enabled = Self.enabled(
            selection: bar.map(SelectionFacts.init),
            inspectorShown: showsInspectorScreen ? (navigation.frameInspectorShown ?? false) : nil,
            canGoBack: canGoBack,
            canSearch: Self.hasToolbarSearchField,
            viewerCommands: viewerCommands
        )
        let purposes = bar.map { bar in Set(CombinePurpose.menuRows.filter { $0.isEnabled(imageCount: bar.imageSelectionCount) }) } ?? []
        return ShellCommandState(
            target: target,
            enabled: enabled,
            isSidebarShown: isSidebarShown,
            // Over the viewer, its own inspector (row 22f2).
            isInspectorShown: viewerCommands != nil ? viewer?.isInspectorShown == true
                : showsInspectorScreen && navigation.frameInspectorShown == true,
            combinePurposes: bar?.onCombine == nil || viewerCommands != nil ? [] : purposes
        )
    }

    /// The frame's search field is the iOS 26 toolbar's (`FrameSearch`);
    /// before that ⌘F has no field to put the caret in.
    static var hasToolbarSearchField: Bool {
        if #available(iOS 26.0, *) { true } else { false }
    }

    /// What the selection offers, as plain facts.
    struct SelectionFacts {
        var count: Int
        var imageCount: Int
        var offered: Set<AppCommand>

        init(count: Int, imageCount: Int, offered: Set<AppCommand>) {
            self.count = count
            self.imageCount = imageCount
            self.offered = offered
        }

        @MainActor
        init(_ bar: SelectionBarModel) {
            count = bar.selectionCount
            imageCount = bar.imageSelectionCount
            var offered: Set<AppCommand> = [.delete]
            if bar.onEdit != nil { offered.insert(.edit) }
            if bar.onCompare != nil { offered.insert(.compare) }
            if bar.onCollage != nil { offered.insert(.createCollage) }
            if bar.onVideo != nil { offered.formUnion([.createVideo, .newVideoProject]) }
            if bar.onMarkup != nil { offered.insert(.markup) }
            if bar.onCombine != nil { offered.insert(.combine) }
            if bar.onCompress != nil { offered.insert(.resize) }
            if bar.onDuplicate != nil { offered.insert(.duplicate) }
            if bar.onExportEXIF != nil { offered.insert(.exportEXIF) }
            if bar.offersFileExport { offered.insert(.exportPhotos) }
            if bar.assetActions != nil {
                offered.formUnion([.favorite, .rating, .pick, .reject, .clearFlag, .adjustDate, .adjustLocation, .hide, .startCullingPass,
                                   .rotateCounterclockwise, .rotateClockwise, .print])
            }
            // Which Hide rows apply is a database read: asked when the row
            // runs (one way hides, two ask which, all hidden unhides), not
            // on every render of a 55k selection (R1 review).
            if CaptionKeywordsSelectionRow.isOffered(screenOffers: bar.offersCaptionKeywords) { offered.insert(.captionKeywords) }
            self.offered = offered
        }
    }

    /// The rows that can act now. `viewerCommands`: a viewer is open in
    /// the content column and answers these for its photo (FS-21.02 §3) —
    /// the grid's selection behind it answers nothing, and Back closes it.
    static func enabled(
        selection: SelectionFacts?, inspectorShown: Bool?, canGoBack: Bool, canSearch: Bool,
        viewerCommands: Set<AppCommand>? = nil
    ) -> Set<AppCommand> {
        var enabled: Set<AppCommand> = [.settings, .newSmartAlbum, .connectToServer, .advancedSearch, .toggleSidebar, .goToDate]
        enabled.formUnion(AppCommand.allCases.filter { $0.sidebarItem != nil })
        if canSearch { enabled.insert(.search) }
        if let viewerCommands {
            enabled.insert(.back)
            enabled.formUnion(viewerCommands.intersection(CommandCatalog.viewerMenuBar))
            return enabled
        }
        // The Library at its root: its inspector, and Grid / List.
        if inspectorShown != nil { enabled.formUnion([.toggleInspector, .asGrid, .asList]) }
        if canGoBack { enabled.insert(.back) }
        guard let selection, selection.count > 0 else { return enabled }
        // ⌘I opens the Library's inspector on the chosen photos.
        if inspectorShown != nil { enabled.insert(.getInfo) }
        for command in selection.offered {
            let usable: Bool = switch command {
            case .edit, .resize, .exportEXIF, .rotateCounterclockwise, .rotateClockwise, .print: selection.imageCount >= 1
            case .compare: selection.count >= CompareSession.minimumCount
            case .createCollage: CollageTemplateCatalog.supportedCounts.contains(selection.imageCount)
            case .markup: selection.count == 1 && selection.imageCount == 1
            default: true
            }
            if usable { enabled.insert(command) }
        }
        if enabled.contains(.exportPhotos) || enabled.contains(.exportEXIF) { enabled.insert(.exportMenu) }
        if !enabled.isDisjoint(with: [.createCollage, .createVideo, .markup]) { enabled.insert(.create) }
        return enabled
    }
}
#endif
