import Foundation

/// What the Mac app and its helper agree on (FS-22.06 §2–§3): the launch
/// argument, the commands, the run in flight, the On Server state, the
/// heartbeat, and the decisions each side takes from them. Pure Foundation
/// over a `UserDefaults` it is handed, so it builds for iOS too and the
/// tests run on the iOS test host; `MacAgentLink` (Mac only) adds the Darwin
/// notifications and ServiceManagement.
enum MacAgentProtocol {
    /// launchd's label; the plist in `ShotDexMacLaunchAgent/` carries it.
    static let label = "com.hoangtuan.shotdex.agent"
    static var plistName: String { label + ".plist" }
    /// The helper is this same executable started with this argument.
    static let agentArgument = "--agent"
    /// A heartbeat older than this means the helper is gone.
    static let heartbeatWindow: TimeInterval = 5

    /// `CommandLine.arguments` of a launch by launchd as the helper. The
    /// first element is the executable's path and never counts.
    static func isAgentLaunch(_ arguments: [String]) -> Bool {
        arguments.dropFirst().contains(agentArgument)
    }

    // MARK: Commands (app → helper)

    /// `checkOnServer`: the app came forward — list the servers again
    /// (FS-19.07 §5) and hash what is left.
    /// `gatherNow` (jobId: a Keep-gathering set's id), `watchesChanged`: a
    /// set was turned on or off (FS-19.08 §6c).
    enum Action: String, CaseIterable, Sendable {
        case pause, resume, backUpNow, retry, jobsChanged, start, checkOnServer, gatherNow, watchesChanged
        /// ShotDex Unlock may have been bought or refunded (FS-27 §5): the
        /// helper reads the purchase again and starts what it held.
        case accessChanged
    }

    struct Command: Equatable, Sendable {
        var action: Action
        var jobId: String?
    }

    /// The run in flight, as the helper publishes it for the app.
    struct Run: Equatable, Sendable {
        var jobId: String
        var progress: BackupProgress
        var bytesPerSecond: Double?
    }

    /// What the helper's check waits for and when it last finished; the
    /// counts themselves are in the shared database.
    struct OnServerState: Equatable, Sendable {
        var waits: [String: OnServerSchedule.Wait] = [:]
        var photosWait: OnServerSchedule.Wait?
        var finishedAt: Date?
        var isRunning = false
        var stage: OnServerCheck.Stage?
        /// The helper's batch count: a new one makes the app read the counts again.
        var batch = 0
    }

    /// The app group's defaults as the two processes share them. Every
    /// write here is followed by a Darwin notification in `MacAgentLink`.
    /// `@unchecked`: UserDefaults is documented thread-safe.
    struct Mailbox: @unchecked Sendable {
        let defaults: UserDefaults

        /// One key per command (`agentCommand.<nanoseconds>.<uuid>`): the app posts
        /// while the helper takes, from two processes, and a single list
        /// key would lose a command posted between the helper's read and its
        /// removal.
        static let commandPrefix = "agentCommand."
        private static let runKey = "agentRun"
        private static let heartbeatKey = "agentHeartbeat"
        private static let keepsWorkingKey = "agentKeepsWorkingAfterQuit"
        private static let onServerKey = "agentOnServer"

        /// Stores a command; the helper takes them all, oldest first.
        func post(_ command: Command, at now: Date? = nil) {
            var entry = ["action": command.action.rawValue]
            entry["jobId"] = command.jobId
            // Nanoseconds, zero-padded, so the keys sort in posting order.
            let nanoseconds = now.map { UInt64($0.timeIntervalSince1970 * 1_000_000_000) } ?? clock_gettime_nsec_np(CLOCK_REALTIME)
            let stamp = String(format: "%020llu", nanoseconds)
            defaults.set(entry, forKey: "\(Self.commandPrefix)\(stamp).\(UUID().uuidString)")
        }

        /// The helper's side: every command since the last call, oldest
        /// first, each removed as it is taken. An entry it cannot read (a
        /// newer app's action) is dropped alone.
        func takeCommands() -> [Command] {
            let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(Self.commandPrefix) }.sorted()
            return keys.compactMap { key in
                let entry = defaults.dictionary(forKey: key)
                defaults.removeObject(forKey: key)
                guard let action = (entry?["action"] as? String).flatMap(Action.init(rawValue:)) else { return nil }
                return Command(action: action, jobId: entry?["jobId"] as? String)
            }
        }

        func publish(_ run: Run?) {
            guard let run else {
                defaults.removeObject(forKey: Self.runKey)
                return
            }
            var entry: [String: Any] = [
                "jobId": run.jobId, "done": run.progress.done, "total": run.progress.total,
                "bytesDone": run.progress.bytesDone, "bytesTotal": run.progress.bytesTotal,
                "isFirstRun": run.progress.isFirstRun, "failed": run.progress.failed,
            ]
            entry["file"] = run.progress.currentFile
            entry["bytesPerSecond"] = run.bytesPerSecond
            defaults.set(entry, forKey: Self.runKey)
        }

        func currentRun() -> Run? {
            guard let entry = defaults.dictionary(forKey: Self.runKey), let jobId = entry["jobId"] as? String else { return nil }
            var progress = BackupProgress()
            progress.done = entry["done"] as? Int ?? 0
            progress.total = entry["total"] as? Int ?? 0
            progress.bytesDone = (entry["bytesDone"] as? NSNumber)?.int64Value ?? 0
            progress.bytesTotal = (entry["bytesTotal"] as? NSNumber)?.int64Value ?? 0
            progress.isFirstRun = entry["isFirstRun"] as? Bool ?? false
            progress.failed = entry["failed"] as? Int ?? 0
            progress.currentFile = entry["file"] as? String
            return Run(jobId: jobId, progress: progress, bytesPerSecond: entry["bytesPerSecond"] as? Double)
        }

        func publish(_ state: OnServerState) {
            var entry: [String: Any] = ["waits": state.waits.mapValues(MacAgentProtocol.encode), "isRunning": state.isRunning]
            entry["photosWait"] = state.photosWait.map(MacAgentProtocol.encode)
            entry["finishedAt"] = state.finishedAt?.timeIntervalSince1970
            entry["stage"] = state.stage?.rawValue
            entry["batch"] = state.batch
            defaults.set(entry, forKey: Self.onServerKey)
        }

        func currentOnServer() -> OnServerState {
            guard let entry = defaults.dictionary(forKey: Self.onServerKey) else { return OnServerState() }
            return OnServerState(
                waits: (entry["waits"] as? [String: String] ?? [:]).compactMapValues(MacAgentProtocol.decode),
                photosWait: (entry["photosWait"] as? String).flatMap(MacAgentProtocol.decode),
                finishedAt: (entry["finishedAt"] as? Double).map(Date.init(timeIntervalSince1970:)),
                isRunning: entry["isRunning"] as? Bool ?? false,
                stage: (entry["stage"] as? String).flatMap(OnServerCheck.Stage.init(rawValue:)),
                batch: entry["batch"] as? Int ?? 0
            )
        }

        func beat(now: Date = Date()) { defaults.set(now.timeIntervalSince1970, forKey: Self.heartbeatKey) }

        /// The helper wrote a heartbeat within `heartbeatWindow`. One from
        /// the future (the clock was set back) does not count, or a dead
        /// helper would read as alive until the clock caught up.
        func isAgentAlive(now: Date = Date()) -> Bool {
            let age = now.timeIntervalSince1970 - defaults.double(forKey: Self.heartbeatKey)
            return age >= 0 && age < MacAgentProtocol.heartbeatWindow
        }

        /// Keep Working After Quit (FS-22.06 §5.4); on until the user turns it off.
        var keepsWorkingAfterQuit: Bool {
            get { defaults.object(forKey: Self.keepsWorkingKey) as? Bool ?? true }
            nonmutating set { defaults.set(newValue, forKey: Self.keepsWorkingKey) }
        }
    }

    static func encode(_ wait: OnServerSchedule.Wait) -> String {
        switch wait {
        case .wifi: "wifi"
        case .charging: "charging"
        case .space: "space"
        case .openApp: "openApp"
        case .iCloudRefusing: "iCloudRefusing"
        case .unreachable(let name): "unreachable:" + name
        }
    }

    static func decode(_ text: String) -> OnServerSchedule.Wait? {
        if text.hasPrefix("unreachable:") { return .unreachable(String(text.dropFirst("unreachable:".count))) }
        return switch text {
        case "wifi": .wifi
        case "charging": .charging
        case "space": .space
        case "openApp": .openApp
        case "iCloudRefusing": .iCloudRefusing
        default: nil
        }
    }
}

// MARK: - Decisions

/// The helper's registration as macOS reports it — `SMAppService.Status`
/// without ServiceManagement, so the decisions below are testable.
enum MacAgentServiceStatus: Equatable, Sendable {
    case notRegistered, enabled, requiresApproval, notFound
}

/// Keep Mac Awake While Copying (FS-22.06 §5.4): Never · On Power Adapter
/// (default) · Always.
enum MacKeepAwake: String, CaseIterable, Sendable {
    case never, onPowerAdapter, always

    func applies(onPowerAdapter: Bool) -> Bool {
        switch self {
        case .never: false
        case .always: true
        case .onPowerAdapter: onPowerAdapter
        }
    }
}

extension MacAgentProtocol {
    /// Who runs Backup and the On Server check (FS-22.06 §2: one runner at a
    /// time). The helper, only when the user wants it and macOS allows it;
    /// otherwise the app, while it is open.
    static func helperRunsJobs(keepsWorkingAfterQuit: Bool, status: MacAgentServiceStatus) -> Bool {
        keepsWorkingAfterQuit && status == .enabled
    }

    /// Settings › Keep Working After Quit shows `Needs Approval` (AC-46).
    static func needsApproval(keepsWorkingAfterQuit: Bool, status: MacAgentServiceStatus) -> Bool {
        keepsWorkingAfterQuit && status == .requiresApproval
    }

    enum Registration: Equatable, Sendable {
        /// Leave it: no work, the user turned it off, it runs, or macOS
        /// waits for the user's approval.
        case none
        case register
        /// Registered but its heartbeat stopped (it quits when idle):
        /// unregister and register again — launchd starts a LaunchAgent at
        /// load only.
        case restart
    }

    static func registration(hasWork: Bool, keepsWorkingAfterQuit: Bool, status: MacAgentServiceStatus,
                             isAlive: Bool) -> Registration {
        guard hasWork, keepsWorkingAfterQuit else { return .none }
        switch status {
        case .notRegistered, .notFound: return .register
        case .enabled: return isAlive ? .none : .restart
        case .requiresApproval: return .none
        }
    }

    /// What the helper holds that keeps it alive. It quits only when every
    /// one of these is clear (AC-47); it stays a login item either way.
    struct Activity: Equatable, Sendable {
        var hasJobs = false
        var coordinatorIsIdle = true
        var checkIsRunning = false
        var gathererIsBusy = false
        var commonPhotosIsRunning = false
        /// A server source or a Keep-gathering set still exists.
        var hasOtherWork = false
    }

    static func shouldQuit(_ activity: Activity) -> Bool {
        !activity.hasJobs && activity.coordinatorIsIdle && !activity.checkIsRunning && !activity.gathererIsBusy
            && !activity.commonPhotosIsRunning && !activity.hasOtherWork
    }

    /// The power assertion (AC-50): held only while a file is being copied
    /// and Keep Mac Awake allows it.
    static func holdsAwake(isCopying: Bool, keepAwake: MacKeepAwake, onPowerAdapter: Bool) -> Bool {
        isCopying && keepAwake.applies(onPowerAdapter: onPowerAdapter)
    }
}
