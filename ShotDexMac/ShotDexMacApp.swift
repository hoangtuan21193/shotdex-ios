import SwiftUI
import UserNotifications

/// The executable's entry: the app, or with `--agent` the helper that runs
/// Backup after the app quits (FS-22.06 §2).
@main
enum ShotDexMacMain {
    static func main() {
        if MacAgentProtocol.isAgentLaunch(CommandLine.arguments) {
            MacAgent.run()
        }
        #if DEBUG
        if MacUnitTestHost.isHostingTests { MacUnitTestHost.run() }
        #endif
        ShotDexMacApp.main()
    }
}

#if DEBUG
/// The app as the host of `ShotDexMacTests` (FS-18 AC-66): a bare
/// application and nothing else. The real app would open the Library window
/// on the user's own library, start indexing it and run the helper — none of
/// which a unit test may touch. XCTest starts the tests once the application
/// has finished launching.
enum MacUnitTestHost {
    /// Set only by the ShotDexMacTests scheme's Test action — never by an app
    /// the UI driver launches, which must stay the real app.
    static var isHostingTests: Bool {
        ProcessInfo.processInfo.environment["SHOTDEX_MAC_UNIT_HOST"] == "1"
    }

    static func run() -> Never {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        application.run()
        exit(0)
    }
}
#endif

/// ShotDex for Mac (FS-18): one Library window — sidebar, toolbar, content.
struct ShotDexMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @State private var dependencies: MacDependencies = {
        #if DEBUG
        if MacDemoLibrary.isOn { return MacDemoLibrary.dependencies() }
        #endif
        return MacDependencies.live()
    }()

    init() {
        // Compare's downloads a crash left behind (FS-19.08 §6d). The app
        // only: the helper never shows Compare.
        CompareFileCache.sweepLeftovers()
        #if DEBUG
        MacHangWatchdog.start()
        MacSnapshot.scheduleIfAsked()
        // `-ShotDexAppearance dark|light`: the window's look for screenshots,
        // whatever System Settings says.
        if let index = CommandLine.arguments.firstIndex(of: "-ShotDexAppearance"), index + 1 < CommandLine.arguments.count {
            let name: NSAppearance.Name = CommandLine.arguments[index + 1] == "dark" ? .darkAqua : .aqua
            DispatchQueue.main.async { NSApplication.shared.appearance = NSAppearance(named: name) }
        }
        #endif
    }

    var body: some Scene {
        // One Library window, never a second (few-windows rule, user 2026-11-07 and
        // 2026-11-23): a `Window`, not a `WindowGroup`, so File has no New Window and the
        // tab bar no +. Closed, Window › ShotDex (`MacLibraryWindowCommands`) or the
        // Dock icon brings it back.
        Window(Text(verbatim: "ShotDex"), id: MacMainWindow.id) {
            MacRootWindow()
                .environment(dependencies)
                .onAppear {
                    appDelegate.runs = dependencies.commonPhotos
                    appDelegate.uploads = dependencies.uploads
                    appDelegate.access = dependencies.access
                    dependencies.startGatheringInApp()
                    // FS-27: the Transaction.updates listener, in the app only
                    // (the helper never shows this window).
                    dependencies.purchases.start()
                    dependencies.access.start()
                    // Held Backup / sync / gathering starts once bought (FS-27 §5).
                    dependencies.startPaidWorkLock(inHelper: false)
                    // Smart albums as albums in Photos (FS-06.12 §9).
                    dependencies.startKeepingInPhotos()
                    // Scan for People and Pets, when it is on (FS-18.04 §3).
                    dependencies.startScanningSubjectsInApp()
                    // Which originals are on this Mac (FS-06.10 §4): a
                    // window on screen is the app in front.
                    dependencies.originalPresenceCheck.appBecameActive()
                }
                // The check runs in the app only — the helper never shows
                // this window — and keeps going behind other apps: it is off
                // the main thread and does not slow the UI (user 2026-11-04).
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    dependencies.originalPresenceCheck.appBecameActive()
                    // The On Server check too (FS-19.07 §5): a pass starts unless one runs.
                    dependencies.backupControl.appCameForward()
                    // Show in Photos App: changes made in Photos while away (FS-06.12 §4).
                    dependencies.photosAlbumSync?.setNeedsSync()
                    // A free week that ended while away shows as ended (FS-27 §5).
                    dependencies.access.refreshClock()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
                    // The free week's latest time seen, however short the visit.
                    dependencies.access.flush()
                }
                // The frame's minimum, toolbar included, as the boards draw it (FS-18.01 §4, AC-1).
                .macWindowFrameMinimum(MacWindowMetrics.minimumSize)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified)
        .commands {
            MacBackupCommands()
            MacCommonPhotosCommands()
            MacActivityCommands()
            MacSupportCommands()
            MacFilterCommands()
            MacLibraryCommands()
            MacImageCommands()
            MacGoCommands()
            MacAboutCommands()
            MacLibraryWindowCommands()
            MacVideoStudioCommands(dependencies: dependencies)
        }
        // Window › Video Studio ⌥⌘V (FS-18.04 §5a): one window, tier D.
        Window(String(localized: "Video Studio", comment: "Mac: the Video Studio window's title"), id: MacVideoStudioWindow.id) {
            MacVideoStudioWindow()
                .environment(dependencies)
        }
        .defaultSize(width: 1440, height: 900)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        // Reopened at launch it would come up empty: it opens from a project.
        .restorationBehavior(.disabled)
        // Its Window menu item is `MacVideoStudioCommands` (which opens the latest draft).
        .commandsRemoved()
        Settings {
            MacSettingsWindow()
                .environment(dependencies)
        }
    }
}

/// The window's fixed numbers (FS-18 01 §1, `MAC_STYLE.md`).
enum MacWindowMetrics {
    static let minimumSize = CGSize(width: 1024, height: 700)
    static let sidebarWidth: CGFloat = 228
    static let inspectorWidth: CGFloat = 300
}

/// File › sources and New Backup…, View › as Grid/List, Edit › Search
/// (FS-22.06 §5.1, FS-18.01b); Image and Go are `MacLibraryCommands.swift`.
struct MacBackupCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .newItem) {
            // File › sources (FS-18.01b §2): the keyboard's way to the sidebar's +.
            Divider()
            Button(String(localized: "Add Source…", comment: "Mac menu: File › Add Source… (the Add a Source sheet)")) {
                NotificationCenter.default.post(name: .macShowAddSource, object: nil)
            }
            Button(MacCommand.addFolder.title) {
                NotificationCenter.default.post(name: .macAddFolder, object: nil)
            }
            .macKey(.addFolder)
            Button(String(localized: "Add Photos Library…", comment: "Mac menu: File › Add Photos Library…")) {
                NotificationCenter.default.post(name: .macAddPhotosLibrary, object: nil)
            }
            Button(MacCommand.importFromCard.title) {
                NotificationCenter.default.post(name: .macImportFromCard, object: nil)
            }
            .macKey(.importFromCard)
            Button(MacCommand.connectToServer.title) {
                NotificationCenter.default.post(name: .macAddServer, object: nil)
            }
            .macKey(.connectToServer)
            Divider()
            Button(MacCommand.newSmartAlbum.title) {
                NotificationCenter.default.post(name: .macNewSmartAlbum, object: nil)
            }
            .macKey(.newSmartAlbum)
            Button(String(localized: "New Backup…", comment: "Mac menu: File › New Backup…")) {
                NotificationCenter.default.post(name: .macNewBackup, object: nil)
            }
        }
        // View › as Grid · as List: `MacLibraryCommands` (a culling pass has its own Loupe/Grid).
        // Edit › Search ⌘F (FS-18.01b §2): the toolbar's search field.
        CommandGroup(after: .pasteboard) {
            Divider()
            Button(MacCommand.search.title) {
                NotificationCenter.default.post(name: .macFocusSearchRequest, object: nil)
            }
            .macKey(.search)
        }
    }
}

/// File › Find Common Photos… ⇧⌘F (FS-19.08 §3): opens with the folders
/// picked in the front window's server browser, maybe none. Only a server
/// source has a browser, so a connection that is only an upload
/// destination has no way in.
struct MacCommonPhotosCommands: Commands {
    @FocusedValue(\.macServerBrowser) private var browser

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(MacCommand.findCommonPhotos.title) {
                browser?.findCommonPhotosInSelection()
            }
            .macKey(.findCommonPhotos)
            .disabled(browser == nil)
        }
    }
}

/// Quitting while a common-photos run goes (FS-19.08 §7): asks, then pauses
/// every run and quits once each has stopped between steps; Cancel keeps it going.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    /// Uploads to stop on Stop and Quit (FS-15.02 §9).
    @MainActor weak var uploads: MacUploads?
    /// The free week's clock, written on Quit (FS-27 §5): Cmd-Q from the
    /// front skips resign-active.
    @MainActor weak var access: AccessStore?
    @MainActor weak var runs: MacCommonPhotosRuns? {
        didSet { notices.runs = runs }
    }
    /// Keep gathering's notice (FS-19.08 §6c): set before launch ends, so a
    /// click that launched the app still lands.
    @MainActor private let notices = MacCommonPhotosNotices()

    @MainActor
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = notices
        // A click the helper took (it posts the notices while ShotDex is
        // closed): the app opens on that run's window.
        MacAgentLink.observe(MacAgentLink.noticeClicked) { [notices] in
            if let runId = MacCommonPhotosNotices.takeHandedOver() { notices.received(runId: runId) }
        }
        if let runId = MacCommonPhotosNotices.takeHandedOver() { notices.received(runId: runId) }
    }

    @MainActor
    func applicationWillTerminate(_ notification: Notification) {
        access?.flush()
    }

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A video exporting: asked first; Keep Exporting keeps the app open.
        guard MacVideoStudioController.confirmQuitDuringExport() else { return .terminateCancel }
        if let markup = MacMarkupSession.open, markup.holdsThePage {
            MacMainWindow.bringForward()
            guard markup.confirmLeaving() else { return .terminateCancel }
        }
        // Edits held because saving needs ShotDex Unlock (FS-27 §5): asked
        // first — Unlock in their editor, Discard Changes, or stay.
        // Saving allowed by now (bought, or the read answered): parked edits are written, no question.
        if access?.state.allowsPaidActions == true, !MacEditorModel.parkedHeld.isEmpty { _ = MacEditorModel.writeParkedNow() }
        if MacEditorModel.hasHeldEditsAnywhere {
            let alert = NSAlert()
            alert.messageText = MacHeldEditsCopy.title
            alert.informativeText = MacHeldEditsCopy.message
            let editor = MacEditorModel.editorsWithHeldEdits.first
            if editor != nil { alert.addButton(withTitle: MacHeldEditsCopy.unlock) }
            alert.addButton(withTitle: MacHeldEditsCopy.discard)
            alert.addButton(withTitle: String(localized: "Cancel", comment: "Mac sheet: cancel"))
            let answer = alert.runModal()
            let discards = answer == (editor != nil ? .alertSecondButtonReturn : .alertFirstButtonReturn)
            guard discards else {
                if let editor, answer == .alertFirstButtonReturn {
                    // The editor lives in the Library window: forward, then its sheet.
                    MacMainWindow.bringForward()
                    editor.unlockToSave()
                }
                return .terminateCancel
            }
            MacEditorModel.discardAllHeld()
        }
        // A Photos picture with an edit Photos lacks (FS-18.03 §2): written
        // first, as Done; a refusal keeps the app open on the editor's reason.
        let pending = MacEditorModel.quitsWithoutDone ? [] : MacEditorModel.pendingDones
        if !pending.isEmpty {
            // Bounded: a Photos write that hangs never leaves Quit unanswered.
            // Two racers, settled once; the loser is not waited for.
            let settled = MacQuitSettle()
            let finish: @MainActor @Sendable (Bool?) -> Void = { wrote in
                guard !settled.isSettled else { return }
                settled.isSettled = true
                // This pass only wrote: Quit is asked again, so the upload and
                // common-photos questions below still get their turn.
                sender.reply(toApplicationShouldTerminate: false)
                if wrote == true {
                    sender.terminate(nil)
                    return
                }
                let alert = NSAlert()
                alert.messageText = String(localized: "An edit couldn't be saved to Photos", comment: "Mac quit: Done failed or hung")
                alert.informativeText = wrote == nil
                    ? String(localized: "Photos is taking too long. Quit anyway and the edit is kept as a draft for next time, or stay and let it finish.",
                             comment: "Mac quit: a Photos write did not finish in 30 seconds")
                    : String(localized: "Quit anyway and the edit is kept as a draft for next time, or stay and click Done in its editor, which says why.",
                             comment: "Mac quit: Photos refused an edit")
                alert.addButton(withTitle: String(localized: "Stay", comment: "Mac quit: don't quit"))
                alert.addButton(withTitle: String(localized: "Quit Anyway", comment: "Mac quit: quit without the Photos write"))
                if alert.runModal() == .alertSecondButtonReturn {
                    MacEditorModel.quitsWithoutDone = true
                    sender.terminate(nil)
                }
            }
            let timer = Task { @MainActor in
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled { finish(nil) }
            }
            Task { @MainActor in
                var wrote = true
                for editor in pending {
                    if !(await editor.done()) { wrote = false }
                }
                timer.cancel()
                finish(wrote)
            }
            return .terminateLater
        }
        // An upload under way (FS-15.02 §9): Quit asks, as Stop… does.
        if MacUploadHold.isAnyRunning {
            let alert = NSAlert()
            alert.messageText = String(localized: "Photos are uploading. Stop and quit?", comment: "Mac quit with an upload going")
            alert.informativeText = runs?.isAnyRunning == true
                ? String(localized: "Files already uploaded stay on the server. Common-photos runs pause and resume next time.",
                         comment: "Mac quit with an upload and a common-photos run going: what stays")
                : uploads?.entries.contains(where: { $0.model.stage == .uploading && $0.model.assetIds.allSatisfy { $0.hasPrefix("file:") } }) == true
                ? String(localized: "Files already uploaded stay on the server.", comment: "Mac quit with an upload of Mac files going: what stays")
                : String(localized: "Files already uploaded stay on the server. The upload stays in Activity, where Upload Again… sends the rest.",
                         comment: "Mac quit with an upload going: what stays")
            alert.addButton(withTitle: String(localized: "Keep Uploading", comment: "Mac quit: don't quit"))
            alert.addButton(withTitle: String(localized: "Stop and Quit", comment: "Mac quit: stop the upload and quit"))
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            // One question for everything: each batch removes its half-written file on the
            // server before the app goes (up to 10 s), runs pause between steps.
            let uploads = uploads
            let runs = runs
            Task { @MainActor in
                await uploads?.stopAll()
                if let runs, runs.isAnyRunning {
                    runs.pauseAll { DispatchQueue.main.async { sender.reply(toApplicationShouldTerminate: true) } }
                } else {
                    sender.reply(toApplicationShouldTerminate: true)
                }
            }
            return .terminateLater
        }
        guard let runs, runs.isAnyRunning else { return .terminateNow }
        #if DEBUG
        // `-ShotDexQuitPauses`: answer the question with Pause and Quit, as a test would.
        if ProcessInfo.processInfo.arguments.contains("-ShotDexQuitPauses") {
            runs.pauseAll { sender.reply(toApplicationShouldTerminate: true) }
            return .terminateLater
        }
        #endif
        let alert = NSAlert()
        alert.messageText = String(localized: "A common-photos run is going. Pause it and quit?",
                                   comment: "Mac quit with a common-photos run going")
        alert.informativeText = String(localized: "What is done stays done; Resume continues from there next time.",
                                       comment: "Mac quit with a common-photos run going: what Pause keeps")
        alert.addButton(withTitle: String(localized: "Pause and Quit", comment: "Mac quit: pause the run, then quit"))
        alert.addButton(withTitle: String(localized: "Cancel", comment: "Mac sheet: cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        runs.pauseAll { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

/// The ⌘Q race of a Photos write against its timeout: answered once.
@MainActor
private final class MacQuitSettle {
    var isSettled = false
}

/// Help › ShotDex Support… (FS-18.04 §6, FS-13).
struct MacSupportCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .help) {
            Button(String(localized: "ShotDex Support…", comment: "Mac menu: Help › ShotDex Support…")) {
                // A sheet on the Library window (no window of its own): that
                // window comes forward first, then the front one shows it.
                MacWindowRequest.showsSupport = true
                MacMainWindow.bringForward(openWindow)
                NotificationCenter.default.post(name: .macShowSupport, object: nil)
            }
        }
    }
}

/// Window › ShotDex (FS-18.01 §5): the one Library window, brought back
/// after it was closed — there is no File › New Window to open a second.
struct MacLibraryWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(before: .windowArrangement) {
            Button {
                MacMainWindow.bringForward(openWindow)
            } label: {
                Text(verbatim: "ShotDex")
            }
        }
    }
}

/// Window › Video Studio ⌥⌘V (FS-18.04 §5a): the studio window if a
/// project is open, else the latest draft, else Video Projects.
struct MacVideoStudioCommands: Commands {
    let dependencies: MacDependencies
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(before: .windowArrangement) {
            Button(MacCommand.videoStudio.title) {
                MacVideoStudioRequest.showStudio(dependencies: dependencies, openWindow: openWindow)
            }
            .macKey(.videoStudio)
        }
    }
}

/// Window › Activity ⌥⌘0 (FS-18.01b): the front window's Activity popover.
struct MacActivityCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(before: .windowArrangement) {
            Button(MacCommand.activity.title) {
                // From Settings or another app's window too: the Library window comes forward
                // first, then its toolbar opens the popover (only the front one answers).
                MacWindowRequest.showsActivity = true
                MacMainWindow.bringForward(openWindow)
                NotificationCenter.default.post(name: .macShowActivity, object: nil)
            }
            .macKey(.activity)
        }
    }
}

/// ShotDex › About ShotDex: the standard panel, with which build this is
/// (user 2026-11-08: "how do I know it's the new one?") — the build number
/// (the git commit count a release build is stamped with) and when the app
/// was built.
struct MacAboutCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(String(localized: "About ShotDex", comment: "Mac menu: ShotDex › About ShotDex")) {
                NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: Self.credits])
                NSApplication.shared.activate()
            }
        }
    }

    /// `Built 8 Nov 2026 at 11:09`.
    static var credits: NSAttributedString {
        let built = Bundle.main.executableURL
            .flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let line = built.map {
            String(localized: "Built \($0.formatted(date: .abbreviated, time: .shortened))",
                   comment: "Mac About panel: when this copy of the app was built")
        } ?? ""
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return NSAttributedString(string: line, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ])
    }
}
