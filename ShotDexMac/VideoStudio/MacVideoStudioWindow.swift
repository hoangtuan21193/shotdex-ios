import AVFoundation
import AppKit
import SwiftUI

/// Window › Video Studio ⌥⌘V (FS-18.04 §5, board `MAC_VideoStudio`): the one
/// window the studio lives in. Tier D — always dark, its chrome too. The
/// media browser (row 49b3), the inspector (49b4) and the timeline (49b2)
/// fill their places in later rows; this row is the window, the viewer and
/// the row under it.
struct MacVideoStudioWindow: View {
    static let id = "video-studio"
    /// FS-18.01 §4: the smallest the window goes; under
    /// `MacVideoStudioMetrics.compactWidth` the panels fold (row 53).
    static let minimumSize = CGSize(width: 1180, height: 760)

    @Environment(MacDependencies.self) private var dependencies
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let controller = dependencies.videoStudio
        Group {
            if let model = controller.model {
                MacVideoStudioDesk(model: model, title: controller.title,
                                   leftOutNotice: controller.notice, dismissNotice: { controller.notice = nil })
                    .id(ObjectIdentifier(model))
            } else if controller.isOpening {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                emptyState
            }
        }
        // The frame's minimum, title bar included (board `MAC_VideoStudioCompact`, AC-5).
        .macWindowFrameMinimum(Self.minimumSize)
        .background(MacTheme.Editor.background)
        .preferredColorScheme(.dark)
        .tint(MacTheme.Editor.accent)
        // Closing the window writes the draft at once — synchronously, so
        // the last change is on disk before the model goes (§5a). The
        // window's own close, not `onDisappear`, which a scene may skip.
        .background(MacWindowCloseObserver(appeared: { window in
            controller.window = window
            #if DEBUG
            // `-ShotDexVideoStudioSize 1180x760`: the route sizes the window
            // (the UI driver cannot drag a window's edge).
            if let raw = UserDefaults.standard.string(forKey: "ShotDexVideoStudioSize") {
                let parts = raw.split(separator: "x").compactMap { Double($0) }
                if parts.count == 2 {
                    DispatchQueue.main.async {
                        var frame = window.frame
                        frame.origin.y += frame.height - parts[1]
                        frame.size = CGSize(width: parts[0], height: parts[1])
                        window.setFrame(frame, display: true)
                    }
                }
            }
            #endif
        }) { controller.windowClosed() })
        .alert(controller.failure?.title ?? "", isPresented: Binding(
            get: { controller.failure != nil }, set: { if !$0 { controller.failure = nil } }
        )) {
            Button(String(localized: "OK", comment: "Mac Video Studio: dismisses an alert"), role: .cancel) {}
        } message: {
            Text(verbatim: controller.failure?.message ?? "")
        }
    }

    /// Nothing open: Window › Video Studio with no draft (§5a sends that
    /// to Video Projects, but a window restored at launch lands here).
    private var emptyState: some View {
        ContentUnavailableView {
            Label(String(localized: "No Video Project Open", comment: "Mac Video Studio: empty window title"), systemImage: "film.stack")
        } description: {
            Text("Open a project from Video Projects, or select photos and videos in the library and choose File › New Video Project. Window › Video Studio (⌥⌘V) comes back here.",
                 comment: "Mac Video Studio: how to open a project")
        } actions: {
            Button(String(localized: "Show Video Projects", comment: "Mac Video Studio: goes to Utilities › Video Projects")) {
                MacVideoStudioRequest.showVideoProjects(openWindow)
            }
        }
        .foregroundStyle(MacTheme.Editor.label)
    }
}

/// Calls back when the window this view sits in is about to close.
private struct MacWindowCloseObserver: NSViewRepresentable {
    let appeared: (NSWindow) -> Void
    let willClose: () -> Void

    func makeNSView(context: Context) -> Probe { Probe(appeared: appeared, willClose: willClose) }
    func updateNSView(_ view: Probe, context: Context) { view.willClose = willClose }

    final class Probe: NSView {
        let appeared: (NSWindow) -> Void
        var willClose: () -> Void
        private var token: NSObjectProtocol?

        init(appeared: @escaping (NSWindow) -> Void, willClose: @escaping () -> Void) {
            self.appeared = appeared
            self.willClose = willClose
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        /// Invisible: clicks go through to the controls drawn over it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            token.map(NotificationCenter.default.removeObserver)
            token = nil
            guard let window else { return }
            appeared(window)
            token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.willClose() }
            }
        }

        deinit { token.map(NotificationCenter.default.removeObserver) }
    }
}

/// The ways other windows reach the studio's window (FS-18.04 §5a).
@MainActor
enum MacVideoStudioRequest {
    /// Opens `creation` in the studio window and brings it forward.
    static func open(_ creation: Creation, dependencies: MacDependencies, openWindow: OpenWindowAction) -> Bool {
        guard dependencies.videoStudio.open(creation) else { return false }
        openWindow(id: MacVideoStudioWindow.id)
        return true
    }

    /// A new project from library items, then the window.
    static func newProject(ids: [String], dependencies: MacDependencies, openWindow: OpenWindowAction) {
        guard !ids.isEmpty else {
            askToSelectFirst(goToAllPhotos: nil)
            return
        }
        // The window opens once there is a project to show; a failure is
        // said on the window that asked (FS-18.04 §5a).
        dependencies.videoStudio.newProject(ids: ids) { openWindow(id: MacVideoStudioWindow.id) }
    }

    /// An alert as a sheet on the front window.
    static func say(_ failure: MacVideoStudioController.Failure) {
        let alert = NSAlert()
        alert.messageText = failure.title
        alert.informativeText = failure.message
        alert.addButton(withTitle: String(localized: "OK", comment: "Mac Video Studio: dismisses an alert"))
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    /// Window › Video Studio ⌥⌘V: the window if a project is open, else the
    /// latest draft, else Video Projects in the Library window.
    static func showStudio(dependencies: MacDependencies, openWindow: OpenWindowAction) {
        let controller = dependencies.videoStudio
        if controller.model != nil || controller.isOpening {
            openWindow(id: MacVideoStudioWindow.id)
            return
        }
        Task {
            if let draft = await controller.mostRecentDraft(), controller.open(draft) {
                openWindow(id: MacVideoStudioWindow.id)
            } else {
                showVideoProjects(openWindow)
            }
        }
    }

    /// "Select photos or videos in the library first." — a sheet on the
    /// front window, so nothing waits on the main thread while it is up.
    /// With `goToAllPhotos` it offers to go there.
    static func askToSelectFirst(goToAllPhotos: (() -> Void)?) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Select photos or videos in the library first.", comment: "Mac Video Studio: New Video Project with nothing selected")
        alert.informativeText = String(localized: "Select them in the library, then choose File › New Video Project.",
                                       comment: "Mac Video Studio: how to start a project")
        if goToAllPhotos != nil {
            alert.addButton(withTitle: String(localized: "Go to All Photos", comment: "Mac Video Projects: New Video Project"))
            alert.addButton(withTitle: String(localized: "Cancel", comment: "Mac Video Projects"))
        } else {
            alert.addButton(withTitle: String(localized: "OK", comment: "Mac Video Studio: dismisses an alert"))
        }
        let answered: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertFirstButtonReturn { goToAllPhotos?() }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: answered)
        } else {
            answered(alert.runModal())
        }
    }

    static func showVideoProjects(_ openWindow: OpenWindowAction) {
        MacMainWindow.bringForward(openWindow)
        NotificationCenter.default.post(name: .macGoTo, object: MacSidebarItem.videoProjects)
    }
}

// MARK: - The desk

/// The board's regions at 1440×900: media browser 8…236, stage 256…1072,
/// meter 1092…1124, inspector 1140…1440; top bar 0…56, row under the frame
/// 508…548, timeline from 556.
enum MacVideoStudioMetrics {
    /// Narrower than this (the 1180 minimum, board `MAC_VideoStudioCompact`)
    /// the browser and inspector fold into toolbar buttons: with both in
    /// place the frame would drop under ~600pt.
    static let compactWidth: CGFloat = 1300
    static let browserWidth: CGFloat = 228
    static let browserInset: CGFloat = 8
    static let stageLeading: CGFloat = 256
    static let meterWidth: CGFloat = 32
    static let inspectorWidth: CGFloat = 300
    static let topBarHeight: CGFloat = 56
    static let underRowHeight: CGFloat = 40
    /// The stage inside its column (frame 273…1055 × 64…504 at 1440×900).
    static let stageInset = EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 20)
    static let meterTrailing: CGFloat = 16
    /// The row under the frame spans stage and meter: x 252…1100.
    static let underRowInset = EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 40)
    /// The browser's floating panel.
    static let panelRadius: CGFloat = 12
    /// Top bar controls (board y 12…48).
    static let barControlHeight: CGFloat = 36
    static let barIconSize = CGSize(width: 34, height: 30)
    /// Transport glyph buttons and the round Play.
    static let transportButton: CGFloat = 28
    static let playButton: CGFloat = 34
    /// A control drawn but not wired yet (§5a): its board look, faded.
    static let laterOpacity: Double = 0.45
    static let laterAccentGround: Double = 0.35
    /// The timeline: 344 at 900 tall, never under 180 (FS-18.01 §4).
    static func timelineHeight(windowHeight: CGFloat, isCompact: Bool = false) -> CGFloat {
        // Compact board: the timeline from y 452 (308 at 760) — four lanes in view.
        isCompact ? max(180, windowHeight - compactTimelineTop) : min(344, max(180, windowHeight - 556))
    }
    static let compactTimelineTop: CGFloat = 452
    /// The floating panels at compact (MAC_STYLE: a floating sidebar, r18, inset 8).
    static let floatingRadius: CGFloat = 18
}

struct MacVideoStudioDesk: View {
    @State private var exportSheet: MacVideoExportSheet.Mode?
    @Bindable var model: VideoStudioModel
    @Environment(MacDependencies.self) private var dependencies
    /// The media browser's list, kept while the window shows this project.
    @State private var browser: MacVideoMediaBrowserModel?
    /// Hide Sidebar: the browser folds and the stage takes its width.
    @State private var showsBrowser = true
    /// Hide Inspector: the stage takes its width too.
    @State private var showsInspector = true
    /// Below `compactWidth` (board `MAC_VideoStudioCompact`, 1180×760) the
    /// browser and the inspector fold into toolbar buttons; one at a time
    /// floats over the stage, which keeps its size.
    enum CompactPanel { case browser, inspector }
    @State private var compactPanel: CompactPanel?
    let title: String
    /// "2 items left out — …", from the controller; nil once dismissed.
    let leftOutNotice: String?
    let dismissNotice: () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        GeometryReader { proxy in
            let isCompact = proxy.size.width < MacVideoStudioMetrics.compactWidth
            let timeline = MacVideoStudioMetrics.timelineHeight(windowHeight: proxy.size.height, isCompact: isCompact)
            let browserShown = isCompact ? compactPanel == .browser : showsBrowser
            let inspectorShown = isCompact ? compactPanel == .inspector : showsInspector
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    if !isCompact, showsBrowser, let browser {
                        MacVideoMediaBrowser(model: model, browser: browser, append: append,
                                             hide: { withAnimation(.snappy) { showsBrowser = false } })
                            .frame(width: MacVideoStudioMetrics.browserWidth)
                            .background(MacTheme.Editor.panel, in: RoundedRectangle(cornerRadius: MacVideoStudioMetrics.panelRadius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: MacVideoStudioMetrics.panelRadius, style: .continuous).strokeBorder(MacTheme.Editor.hairline))
                            .padding(MacVideoStudioMetrics.browserInset)
                            .transition(.move(edge: .leading))
                    }
                    VStack(spacing: 0) {
                        MacVideoStudioTopBar(model: model, title: title,
                                             showBrowser: browserShown ? nil : {
                                                 withAnimation(.snappy) { if isCompact { compactPanel = .browser } else { showsBrowser = true } }
                                             },
                                             showsInspector: inspectorShown,
                                             toggleInspector: {
                                                 withAnimation(.snappy) {
                                                     if isCompact {
                                                         // Not before the looks are there: an on button with nothing showing.
                                                         guard dependencies.videoStudio.looks != nil || compactPanel == .inspector else { return }
                                                         compactPanel = compactPanel == .inspector ? nil : .inspector
                                                     } else { showsInspector.toggle() }
                                                 }
                                             })
                            .frame(height: MacVideoStudioMetrics.topBarHeight)
                        HStack(spacing: 0) {
                            // Board: frame y 64…504, row 508…548 running under
                            // the meter (x 252…1100), timeline from 556.
                            VStack(spacing: 0) {
                                HStack(spacing: 0) {
                                    MacVideoStage(model: model)
                                        .padding(.leading, MacVideoStudioMetrics.stageInset.leading)
                                        .padding(.trailing, MacVideoStudioMetrics.stageInset.trailing)
                                    MacVideoMeterColumn()
                                        .frame(width: MacVideoStudioMetrics.meterWidth)
                                        .padding(.trailing, MacVideoStudioMetrics.meterTrailing)
                                }
                                .padding(.top, MacVideoStudioMetrics.stageInset.top)
                                .padding(.bottom, MacVideoStudioMetrics.stageInset.bottom)
                                MacVideoUnderFrameRow(model: model)
                                    .frame(height: MacVideoStudioMetrics.underRowHeight)
                                    .padding(.leading, MacVideoStudioMetrics.underRowInset.leading)
                                    .padding(.trailing, MacVideoStudioMetrics.underRowInset.trailing)
                                    .padding(.bottom, MacVideoStudioMetrics.underRowInset.bottom)
                            }
                            if !isCompact, showsInspector, let looks = dependencies.videoStudio.looks {
                                MacVideoInspector(model: model, looks: looks.presets, luts: looks.luts, thumbnails: looks.thumbnails)
                                    .frame(width: MacVideoStudioMetrics.inspectorWidth)
                                    .overlay(alignment: .leading) { Rectangle().fill(MacTheme.Editor.hairline).frame(width: 1) }
                                    .transition(.move(edge: .trailing))
                            }
                        }
                    }
                }
                .frame(height: proxy.size.height - timeline)
                // Compact with a panel out: the frame dims under it, and a
                // click there (or Esc) puts the panel away.
                // Only for the browser: the inspector floats beside a stage
                // that stays live (a title tuned there is dragged there).
                .overlay {
                    if isCompact, compactPanel == .browser {
                        Color.black.opacity(0.35)
                            .padding(.top, MacVideoStudioMetrics.topBarHeight)
                            // The transport row stays clickable under it.
                            .padding(.bottom, MacVideoStudioMetrics.underRowHeight + MacVideoStudioMetrics.underRowInset.bottom)
                            .contentShape(Rectangle())
                            .onTapGesture { withAnimation(.snappy) { compactPanel = nil } }
                            .accessibilityLabel(String(localized: "Close Panel", comment: "Mac Video Studio compact: the dimmed frame behind a floating panel"))
                            .accessibilityAddTraits(.isButton)
                            .transition(.opacity)
                    }
                }
                // Esc puts a floating panel away, before the Clip menu's Deselect sees it.
                .background(MacVideoKeyMonitor { event in
                    guard event.keyCode == 53, isCompact, compactPanel != nil,
                          !(NSApp.keyWindow?.firstResponder is NSText) else { return false }
                    withAnimation(.snappy) { compactPanel = nil }
                    return true
                })
                // Wide again: the panel that was out stays, docked.
                .onChange(of: isCompact) { _, compact in
                    guard !compact, let open = compactPanel else { return }
                    if open == .browser { showsBrowser = true } else { showsInspector = true }
                    compactPanel = nil
                }
                // Compact: selecting something brings its inspector out, as the
                // docked one would show it.
                .onChange(of: model.inspectorTarget) { _, target in
                    guard isCompact, target != .none, compactPanel == nil, dependencies.videoStudio.looks != nil else { return }
                    withAnimation(.snappy) { compactPanel = .inspector }
                }
                // Compact: the inspector floats at the right, under the toolbar.
                .overlay(alignment: .topTrailing) {
                    if isCompact, compactPanel == .inspector, let looks = dependencies.videoStudio.looks {
                        MacVideoInspector(model: model, looks: looks.presets, luts: looks.luts, thumbnails: looks.thumbnails)
                            .frame(width: MacVideoStudioMetrics.inspectorWidth)
                            .clipShape(RoundedRectangle(cornerRadius: MacVideoStudioMetrics.floatingRadius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: MacVideoStudioMetrics.floatingRadius, style: .continuous).strokeBorder(MacTheme.Editor.hairline))
                            .shadow(color: .black.opacity(0.22), radius: 15, y: 10)
                            .padding(MacVideoStudioMetrics.browserInset)
                            .padding(.top, MacVideoStudioMetrics.topBarHeight)
                            // Stops above the transport row, which stays clickable.
                            .padding(.bottom, MacVideoStudioMetrics.underRowHeight + MacVideoStudioMetrics.underRowInset.bottom)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                // Compact: the browser floats at the left, over the stage.
                .overlay(alignment: .topLeading) {
                    if isCompact, compactPanel == .browser, let browser {
                        MacVideoMediaBrowser(model: model, browser: browser, append: append,
                                             hide: { withAnimation(.snappy) { compactPanel = nil } })
                            .frame(width: MacVideoStudioMetrics.browserWidth)
                            .background(MacTheme.Editor.panel, in: RoundedRectangle(cornerRadius: MacVideoStudioMetrics.floatingRadius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: MacVideoStudioMetrics.floatingRadius, style: .continuous).strokeBorder(MacTheme.Editor.hairline))
                            .shadow(color: .black.opacity(0.22), radius: 15, y: 10)
                            .padding(MacVideoStudioMetrics.browserInset)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                }
                MacVideoTimeline(model: model)
                    .frame(height: timeline, alignment: .top)
                    .clipped()
                    .overlay(alignment: .top) { Rectangle().fill(MacTheme.Editor.hairline).frame(height: 1) }
                    // A frame a script can measure (AC-5: ≥ 180 at the window's minimum); the clips stay elements inside.
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("studio.timeline")
            }
        }
        .ignoresSafeArea()
        // The Clip menu acts on this project while the window is key.
        .focusedSceneValue(\.macVideoStudio, model)
        .background(MacVideoTypingWatcher(model: model))
        // Export Video / Video Settings (FS-18.04 §5j): the toolbar, the
        // pill, the inspector and Clip › Export… all open it.
        .onReceive(NotificationCenter.default.publisher(for: .macVideoOpenExport)) { note in
            // Never over a sheet already up: its unsaved choices would go.
            guard exportSheet == nil, !model.isExportBusy, model.frameTrim == nil else { return }
            exportSheet = (note.object as? String).flatMap(MacVideoExportSheet.Mode.init(rawValue:)) ?? .export
        }
        .sheet(item: $exportSheet) { mode in
            MacVideoExportSheet(model: model, mode: mode, projectTitle: title)
                .interactiveDismissDisabled(model.isExportBusy)
        }
        .onAppear {
            if browser == nil { browser = MacVideoMediaBrowserModel(dependencies: dependencies) }
            dependencies.videoStudio.prepareLooks()
        }
        // Loading: the desk is there but not yet the project's — dimmed, untouchable.
        .opacity(model.phase == .ready ? 1 : 0.35)
        .disabled(model.phase != .ready)
        .overlay {
            if model.phase == .loading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large)
                    Text("Loading project…", comment: "Mac Video Studio: the project's media is being read")
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                }
            } else if case .failed(let message) = model.phase {
                ContentUnavailableView {
                    Label(message, systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Its photos and videos may have been deleted, or their originals are offline.",
                         comment: "Mac Video Studio: why a project could not open")
                } actions: {
                    Button(String(localized: "Try Again", comment: "Mac Video Studio: reads the project's media again")) {
                        Task { await model.load() }
                    }
                    Button(String(localized: "Show Video Projects", comment: "Mac Video Studio: goes to Utilities › Video Projects")) {
                        MacVideoStudioRequest.showVideoProjects(openWindow)
                    }
                }
                .foregroundStyle(MacTheme.Editor.label)
                .background(MacTheme.Editor.background)
            }
        }
        // Clips left out at load, or items a new project could not take
        // (FS-12.04 §7): said, never silent.
        .overlay(alignment: .top) {
            if let text = notice {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(MacTheme.Editor.accent)
                    Text(verbatim: text).foregroundStyle(MacTheme.Editor.label).fixedSize(horizontal: false, vertical: true)
                    Button {
                        model.errorMessage = nil
                        dismissNotice()
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(MacTheme.Editor.secondaryText)
                    .accessibilityLabel(String(localized: "Dismiss", comment: "Mac Video Studio: closes a notice"))
                }
                .font(.system(size: 12))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(maxWidth: 560)
                .background(MacTheme.Editor.control, in: Capsule())
                .overlay(Capsule().strokeBorder(MacTheme.Editor.hairline))
                .padding(.top, MacVideoStudioMetrics.topBarHeight + 8)
            }
        }
    }

    private var notice: String? { model.errorMessage ?? leftOutNotice }

    /// The browser's double-click, E and Append to Timeline (FS-18.04 §5c).
    private func append(_ items: [MacVideoMediaItem]) {
        dependencies.videoStudio.append(
            ids: items.map(\.id),
            kinds: Dictionary(items.map { ($0.id, $0.isVideo ? VideoClipKind.video : .photo) }, uniquingKeysWith: { first, _ in first }),
            durations: Dictionary(items.compactMap { item in item.duration.map { (item.id, $0) } }, uniquingKeysWith: { first, _ in first })
        )
    }
}

// MARK: Top bar

/// Title and status on the left; Undo, Redo, the settings pill, the
/// inspector switch and Export… on the right (§5a).
struct MacVideoStudioTopBar: View {
    @Environment(MacDependencies.self) private var dependencies
    @Bindable var model: VideoStudioModel
    let title: String
    /// Set while the media browser is hidden: its Show Sidebar button.
    var showBrowser: (() -> Void)? = nil
    var showsInspector = true
    var toggleInspector: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            if let showBrowser {
                // Clear of the traffic lights, which stay at the window's corner.
                MacVideoIconButton(systemImage: "sidebar.left", label: String(localized: "Show Sidebar", comment: "Mac Video Studio: shows the media browser"),
                                   help: String(localized: "Show Sidebar (⌃⌘S)", comment: "Mac Video Studio: help on Show Sidebar"),
                                   size: MacVideoStudioMetrics.barIconSize, action: showBrowser)
                    .padding(3)
                    .background(MacTheme.Editor.fill, in: Capsule())
                    .macKey(.toggleSidebar)
                    .padding(.leading, 70)
                    .padding(.trailing, 12)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MacTheme.Editor.label)
                    .accessibilityIdentifier("studio.title")
                Text(verbatim: subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(model.hasFailedDraftSave ? MacTheme.redText : MacTheme.Editor.secondaryText)
            }
            .lineLimit(1)
            Spacer(minLength: 16)
            // Undo and Redo share one pill (board x 984.8…1052.8).
            HStack(spacing: 0) {
                MacVideoIconButton(systemImage: "arrow.uturn.backward", label: String(localized: "Undo", comment: "Mac Video Studio toolbar"),
                                   isEnabled: model.canUndo, size: MacVideoStudioMetrics.barIconSize) { model.undo() }
                    .macKey(.undo)
                MacVideoIconButton(systemImage: "arrow.uturn.forward", label: String(localized: "Redo", comment: "Mac Video Studio toolbar"),
                                   isEnabled: model.canRedo, size: MacVideoStudioMetrics.barIconSize) { model.redo() }
                    .macKey(.redo)
            }
            .padding(3)
            .background(MacTheme.Editor.fill, in: Capsule())
            .padding(.trailing, 12)
            settingsPill
                .padding(.trailing, 12)
            // On while the inspector shows (⌥⌘I, as the Library's).
            MacVideoIconButton(systemImage: "sidebar.right",
                               label: showsInspector ? String(localized: "Hide Inspector", comment: "Mac Video Studio toolbar")
                                                     : String(localized: "Show Inspector", comment: "Mac Video Studio toolbar"),
                               isOn: showsInspector,
                               help: showsInspector ? String(localized: "Hide Inspector (⌥⌘I)", comment: "Mac Video Studio toolbar")
                                                    : String(localized: "Show Inspector (⌥⌘I)", comment: "Mac Video Studio toolbar"),
                               size: MacVideoStudioMetrics.barIconSize, action: toggleInspector)
                .padding(3)
                .background(MacTheme.Editor.fill, in: Capsule())
                .macKey(.toggleInspector)
                .padding(.trailing, 14)
            // The default button, accent-filled (board): Export Video.
            Button { NotificationCenter.default.post(name: .macVideoOpenExport, object: MacVideoExportSheet.Mode.export.rawValue) } label: {
                Label(String(localized: "Export…", comment: "Mac Video Studio toolbar"), systemImage: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MacTheme.Editor.background)
                    .padding(.horizontal, 14)
                    .frame(height: MacVideoStudioMetrics.barControlHeight)
                    .background(MacTheme.Editor.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            // FS-27 §5: the lock dot after the free week; the sheet's Export asks.
            .overlay(alignment: .topTrailing) {
                if dependencies.access.state.holdsPaidWork { MacUnlockDot().offset(x: 3, y: -3) }
            }
            .accessibilityValue(dependencies.access.state.holdsPaidWork ? UnlockCopy.requiresUnlock : "")
            .disabled(model.isExportBusy || model.frameTrim != nil)
            .help(String(localized: "Export Video (⌘E)", comment: "Mac Video Studio toolbar: Export help"))
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.top, 4)
    }

    /// Wired in a later build — said, never a silent click (§5a).
    static let laterHelp = String(localized: "Comes in a later build", comment: "Mac Video Studio: help on a control that is not wired yet")

    /// "5 clips · 16:9 · 0:24.0 · Draft saved".
    private var subtitle: String {
        let clips = MacInflect.string("^[\(model.recipe.clips.count) clip](inflect: true)", comment: "Mac Video Studio: how many clips")
        let status: String = if model.hasFailedDraftSave {
            String(localized: "Couldn’t save draft", comment: "Mac Video Studio: the draft write failed")
        } else if model.drafts?.isSavePending == true {
            String(localized: "Edited", comment: "Mac Video Studio: a change is waiting to be written")
        } else {
            String(localized: "Draft saved", comment: "Mac Video Studio: the draft is on disk")
        }
        return [clips, model.recipe.aspect.displayName, VideoStudioMetrics.compactTimecode(model.totalDuration), status]
            .joined(separator: " · ")
    }

    /// "16:9 · 1080p · 30 fps" — Video Settings (row 52).
    private var settingsPill: some View {
        let text = "\(model.recipe.aspect.displayName) · \(model.recipe.resolution.displayName) · \(model.recipe.frameRate.rawValue) fps"
        return Button { NotificationCenter.default.post(name: .macVideoOpenExport, object: MacVideoExportSheet.Mode.settings.rawValue) } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle")
                Text(verbatim: text).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(MacTheme.Editor.label)
            .padding(.horizontal, 12)
            .frame(height: MacVideoStudioMetrics.barControlHeight)
            .background(MacTheme.Editor.fill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(model.isExportBusy || model.frameTrim != nil)
        .help(String(localized: "Video Settings", comment: "Mac Video Studio: the settings pill's help"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Video Settings, \(text)", comment: "Mac Video Studio: the settings pill"))
        .accessibilityAddTraits(.isButton)
    }
}

/// A 28pt glyph button of the studio's chrome; off is dim, never hidden.
struct MacVideoIconButton: View {
    let systemImage: String
    let label: String
    var isEnabled = true
    var isOn = false
    var help: String?
    /// The key that runs the same thing: the tooltip names it after the
    /// label ("Split at Playhead (S)") whenever no reason replaces it.
    var shortcut: VideoShortcut?
    /// A destructive tool (Delete): its glyph in the timeline's red.
    var tint: Color?
    var size = CGSize(width: MacVideoStudioMetrics.transportButton, height: MacVideoStudioMetrics.transportButton)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Board: 15px glyphs at a 1.9 stroke.
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(MacVideoIconButtonStyle(isOn: isOn))
        .foregroundStyle(isEnabled ? (tint ?? MacTheme.Editor.label) : MacTheme.Editor.dim)
        .disabled(!isEnabled)
        .help(help ?? shortcut.map { "\(label) (\($0.keyLabel))" } ?? label)
        .accessibilityLabel(label)
    }
}

private struct MacVideoIconButtonStyle: ButtonStyle {
    let isOn: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed || isOn ? MacTheme.Editor.pressed : .clear,
                        in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
    }
}

// MARK: Viewer

/// The project's frame, fit into the stage at the project's ratio.
struct MacVideoStage: View {
    @Bindable var model: VideoStudioModel

    var body: some View {
        GeometryReader { proxy in
            let ratio = max(0.1, model.recipe.aspect.ratio)
            let width = min(proxy.size.width, proxy.size.height * ratio)
            let height = width / ratio
            ZStack {
                Color.black
                if let player = model.player {
                    MacPlayerLayerView(player: player)
                }
                // Titles and stickers, drawn live over the frame (FS-18.04 §5i).
                MacVideoOverlayCanvas(model: model, size: CGSize(width: width, height: height))
            }
            .frame(width: width, height: height)
            .overlay(Rectangle().strokeBorder(MacTheme.Editor.hairline))
            // The label reads the playhead: a view of its own, so the player
            // layer is not updated 30 times a second.
            .overlay(MacVideoStageLabel(model: model))
            // A trim in progress: which edge, where it lands, by how much (board `MAC_VideoClipSelected`).
            .overlay(alignment: .bottomLeading) { MacVideoTrimHUD(model: model).padding(12) }
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}

/// "Photo 2 · End 0:05.4" and "Trimming −0.8 s" over the frame while an
/// edge is dragged.
private struct MacVideoTrimHUD: View {
    let model: VideoStudioModel

    var body: some View {
        if let trim = model.edgeTrimPreview,
           let index = model.recipe.clips.firstIndex(where: { $0.id == trim.clipID }), index < model.clipPlacements.count {
            let placement = model.clipPlacements[index]
            let isStart = trim.edge == .leading
            let at = (isStart ? placement.start : placement.end) + trim.appliedDelta
            let name = VideoItemTitle.clipName(model.recipe.clips[index].kind, index: index)
            HStack(spacing: 6) {
                chip(isStart ? String(localized: "\(name) · Start \(VideoStudioMetrics.captionTime(at))", comment: "Mac Video Studio: trim HUD, the clip and where its start lands")
                             : String(localized: "\(name) · End \(VideoStudioMetrics.captionTime(at))", comment: "Mac Video Studio: trim HUD, the clip and where its end lands"),
                     weight: .semibold)
                chip(String(localized: "Trimming \(trim.appliedDelta < 0 ? "−" : "+")\(String(format: "%.1f", abs(trim.appliedDelta))) s",
                            comment: "Mac Video Studio: trim HUD, how far the edge moved"), weight: .medium)
            }
            .allowsHitTesting(false)
        }
    }

    private func chip(_ text: String, weight: Font.Weight) -> some View {
        Text(verbatim: text)
            .font(.system(size: 12, weight: weight).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(MacTheme.Editor.hud, in: RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.chipCorner))
    }
}

private struct MacVideoStageLabel: View {
    let model: VideoStudioModel

    var body: some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel(String(localized: "Viewer, \(playheadName) at \(VideoStudioMetrics.compactTimecode(model.currentTime))",
                                       comment: "Mac Video Studio: the frame, e.g. Viewer, Clip 2 at 0:08.4"))
    }

    private var playheadName: String {
        guard let index = model.clipIndexUnderPlayhead, index < model.recipe.clips.count else {
            return String(localized: "No Clip", comment: "Mac Video Studio: the playhead is past the end of the project")
        }
        return VideoItemTitle.clipName(model.recipe.clips[index].kind, index: index)
    }
}

/// The preview surface: an `AVPlayerLayer` as the view's layer.
struct MacPlayerLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    final class PlayerView: NSView {
        let playerLayer = AVPlayerLayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspect
            playerLayer.backgroundColor = NSColor.black.cgColor
            layer = playerLayer
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    }
}

/// The level meter's scale (0 / −18 / −36 / −54 dB). The bars come with
/// the audio levels (FS-12.03b); silent until then.
private struct MacVideoMeterColumn: View {
    var body: some View {
        GeometryReader { proxy in
            // Level with the frame: its column starts where the frame does.
            let top: CGFloat = 0
            let bottom = proxy.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2).fill(MacTheme.Editor.control)
                    .frame(width: 6, height: max(0, bottom - top)).offset(x: 0, y: top)
                RoundedRectangle(cornerRadius: 2).fill(MacTheme.Editor.control)
                    .frame(width: 6, height: max(0, bottom - top)).offset(x: 9, y: top)
                ForEach(Array(["0", "−18", "−36", "−54"].enumerated()), id: \.offset) { index, mark in
                    Text(verbatim: mark)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                        .offset(x: 18, y: top - 6 + (bottom - top) * CGFloat(index) / 3)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Row under the frame

/// "Clip 2 under playhead" · transport · timecode · Loop (§5a).
struct MacVideoUnderFrameRow: View {
    @Bindable var model: VideoStudioModel

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                MacVideoPlayheadName(model: model)
                Spacer(minLength: 12)
                MacVideoTimecode(model: model)
                MacVideoIconButton(systemImage: "repeat", label: String(localized: "Loop Playback", comment: "Mac Video Studio transport"),
                                   isOn: model.loopsPlayback) { model.loopsPlayback.toggle() }
                    .padding(.leading, 12)
                    .accessibilityValue(model.loopsPlayback ? String(localized: "On", comment: "Mac Video Studio: a switch is on")
                                                              : String(localized: "Off", comment: "Mac Video Studio: a switch is off"))
                MacVideoIconButton(systemImage: "rectangle.split.2x1", label: String(localized: "Before and After", comment: "Mac Video Studio transport"),
                                   isEnabled: false, help: MacVideoStudioTopBar.laterHelp) {}
                    .padding(.leading, 6)
                // Viewer Zoom (board x 1038, 62×28): wired with the viewer's zoom later.
                HStack(spacing: 6) {
                    Text("Fit", comment: "Mac Video Studio: viewer zoom, the frame fits the stage")
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.Editor.label)
                .padding(.horizontal, 10)
                .frame(height: MacVideoStudioMetrics.transportButton)
                .background(MacTheme.Editor.fill, in: Capsule())
                .opacity(MacVideoStudioMetrics.laterOpacity)
                .help(MacVideoStudioTopBar.laterHelp)
                .padding(.leading, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "Viewer Zoom: Fit", comment: "Mac Video Studio: the zoom pop-up under the frame"))
            }
            .font(.system(size: 12, design: .monospaced))
            transport
        }
    }

    private var transport: some View {
        HStack(spacing: 4) {
            MacVideoIconButton(systemImage: "backward.end.fill", label: String(localized: "Go to Start", comment: "Mac Video Studio transport"),
                               help: String(localized: "Go to Start (Home)", comment: "Mac Video Studio transport")) {
                model.seek(to: 0)
            }
            MacVideoIconButton(systemImage: "backward.frame.fill", label: String(localized: "Back a Frame", comment: "Mac Video Studio transport"),
                               help: String(localized: "Back a Frame (⇧←)", comment: "Mac Video Studio transport")) {
                model.stepFrames(-1)
            }
            Button { model.togglePlayback() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(MacTheme.Editor.label)
                    .frame(width: MacVideoStudioMetrics.playButton, height: MacVideoStudioMetrics.playButton)
                    .background(MacTheme.Editor.pressed, in: Circle())
                    .contentShape(Circle())
                    // J / L at 2× or 4× (FS-12.17b §3): the rate on a tag
                    // at the button's corner, as on iOS.
                    .overlay(alignment: .topTrailing) {
                        if let rate = VideoShuttle.label(for: model.shuttleRate) {
                            Text(verbatim: rate)
                                .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(MacTheme.Editor.background)
                                .frame(width: 30, height: 15)
                                .background(Capsule().fill(MacTheme.Editor.label))
                                .offset(x: 10, y: -4)
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(model.player == nil)
            .help(model.isPlaying ? String(localized: "Pause (Space)", comment: "Mac Video Studio transport")
                                  : String(localized: "Play (Space)", comment: "Mac Video Studio transport"))
            .accessibilityLabel(model.isPlaying ? String(localized: "Pause", comment: "Mac Video Studio transport")
                                                : String(localized: "Play", comment: "Mac Video Studio transport"))
            .accessibilityValue(VideoShuttle.label(for: model.shuttleRate) ?? "")
            .padding(.horizontal, 2)
            MacVideoIconButton(systemImage: "forward.frame.fill", label: String(localized: "Forward a Frame", comment: "Mac Video Studio transport"),
                               help: String(localized: "Forward a Frame (⇧→)", comment: "Mac Video Studio transport")) {
                model.stepFrames(1)
            }
            MacVideoIconButton(systemImage: "forward.end.fill", label: String(localized: "Go to End", comment: "Mac Video Studio transport"),
                               help: String(localized: "Go to End (End)", comment: "Mac Video Studio transport")) {
                model.seek(to: model.totalDuration)
            }
        }
    }
}

/// "0:08.4 / 0:24.0" — its own view, so the 30 Hz playhead redraws only
/// this text, not the row's buttons.
private struct MacVideoTimecode: View {
    let model: VideoStudioModel

    var body: some View {
        (Text(verbatim: VideoStudioMetrics.compactTimecode(model.currentTime))
            .foregroundStyle(MacTheme.Editor.label)
        + Text(verbatim: " / \(VideoStudioMetrics.compactTimecode(model.totalDuration))")
            .foregroundStyle(MacTheme.Editor.secondaryText))
            .accessibilityIdentifier("studio.timecode")
    }
}

/// "Clip 2" over "under playhead", as the iPad's play row (FS-12.03b §1).
private struct MacVideoPlayheadName: View {
    @Bindable var model: VideoStudioModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MacTheme.Editor.label)
            Text(VideoStudioCopy.underPlayhead)
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.Editor.secondaryText)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var name: String {
        guard let index = model.clipIndexUnderPlayhead, index < model.recipe.clips.count else {
            return String(localized: "No Clip", comment: "Mac Video Studio: the playhead is past the end of the project")
        }
        return VideoItemTitle.clipName(model.recipe.clips[index].kind, index: index)
    }
}
