import Foundation
import notify
import ServiceManagement

/// The line between the app and its helper (FS-22.06 §2–§3). The helper is
/// this same executable started by launchd with `--agent`, registered as a
/// LaunchAgent so it keeps running Backup after the app quits.
///
/// - App → helper: commands in the app group's defaults, then a Darwin
///   notification.
/// - Helper → app: job states in the shared database, the live run in the
///   app group's defaults, then a Darwin notification.
enum MacAgentLink {
    static let plistName = MacAgentProtocol.plistName
    static let agentArgument = MacAgentProtocol.agentArgument
    /// Darwin notification names, scoped by the app group.
    static let commandsPosted = "\(AppDatabase.macAppGroup).agent.commands"
    static let agentChanged = "\(AppDatabase.macAppGroup).agent.changed"
    static let onServerChanged = "\(AppDatabase.macAppGroup).agent.onServer"
    /// Keep gathering changed a set or a run (FS-19.08 §6c): read again.
    static let commonPhotosChanged = "\(AppDatabase.macAppGroup).agent.commonPhotos"

    typealias Action = MacAgentProtocol.Action
    typealias Command = MacAgentProtocol.Command
    typealias Run = MacAgentProtocol.Run
    typealias OnServerState = MacAgentProtocol.OnServerState

    static var defaults: UserDefaults { UserDefaults(suiteName: AppDatabase.macAppGroup) ?? .standard }
    private static var mailbox: MacAgentProtocol.Mailbox { MacAgentProtocol.Mailbox(defaults: defaults) }
    static var service: SMAppService { SMAppService.agent(plistName: plistName) }

    /// The service's state without ServiceManagement, for the decisions in
    /// `MacAgentProtocol`.
    static var serviceStatus: MacAgentServiceStatus { MacAgentServiceStatus(service.status) }

    // MARK: Commands

    static func post(_ command: Command) {
        mailbox.post(command)
        notify_post(commandsPosted)
    }

    /// The helper's side: every command since the last call, oldest first.
    static func takeCommands() -> [Command] { mailbox.takeCommands() }

    static func postCommonPhotosChanged() { notify_post(commonPhotosChanged) }
    /// The helper took a click on a Keep-gathering notice for the running app.
    static let noticeClicked = "\(AppDatabase.macAppGroup).agent.noticeClicked"
    static func post(noticeClicked: Void) { notify_post(Self.noticeClicked) }

    // MARK: The run in flight

    static func publish(_ run: Run?) {
        mailbox.publish(run)
        notify_post(agentChanged)
    }

    static func currentRun() -> Run? { mailbox.currentRun() }

    // MARK: The On Server check (FS-19.07 §11)

    static func publish(_ state: OnServerState) {
        mailbox.publish(state)
        notify_post(onServerChanged)
    }

    static func currentOnServer() -> OnServerState { mailbox.currentOnServer() }

    /// A server source exists, so the check has something to do — the
    /// helper's other reason to run besides Backup jobs (FS-22.06 §2).
    static func hasOnServerWork(_ database: AppDatabase) -> Bool {
        !((try? SourceStore(database: database).serverConnections()) ?? [:]).isEmpty
    }

    // MARK: Liveness and registration

    static func beat() { mailbox.beat() }

    /// The helper wrote a heartbeat in the last 5 seconds.
    static var isAgentAlive: Bool { mailbox.isAgentAlive() }

    /// Keep Working After Quit (FS-22.06 §5.4); on until the user turns it off.
    static var keepsWorkingAfterQuit: Bool {
        get { mailbox.keepsWorkingAfterQuit }
        set { mailbox.keepsWorkingAfterQuit = newValue }
    }

    /// The helper is the one running jobs: registered, allowed and alive.
    static var agentRunsJobs: Bool { serviceStatus == .enabled && isAgentAlive }

    /// Register the helper when there is work for it, and start it again if
    /// it left (it quits when idle). Does nothing when the user turned it
    /// off or macOS wants approval first.
    static func ensureAgent(hasWork: Bool) {
        let service = service
        switch MacAgentProtocol.registration(hasWork: hasWork, keepsWorkingAfterQuit: keepsWorkingAfterQuit,
                                             status: MacAgentServiceStatus(service.status), isAlive: isAgentAlive) {
        case .none:
            break
        case .register:
            try? service.register()
        case .restart:
            Task {
                try? await service.unregister()
                try? service.register()
            }
        }
    }

    /// Calls `handler` on the main queue each time `name` is posted.
    @discardableResult
    static func observe(_ name: String, handler: @escaping @MainActor () -> Void) -> Int32 {
        var token: Int32 = 0
        notify_register_dispatch(name, &token, .main) { _ in MainActor.assumeIsolated { handler() } }
        return token
    }
}

extension MacAgentServiceStatus {
    init(_ status: SMAppService.Status) {
        switch status {
        case .enabled: self = .enabled
        case .requiresApproval: self = .requiresApproval
        case .notFound: self = .notFound
        default: self = .notRegistered
        }
    }
}
