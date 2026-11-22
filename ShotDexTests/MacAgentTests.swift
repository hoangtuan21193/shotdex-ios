import Foundation
import Testing
@testable import ShotDex

/// The Mac helper (FS-22.06 §2–§4): its LaunchAgent, its launch argument,
/// the app↔helper hand-off through the app group's defaults, and the
/// decisions it takes — who runs the jobs, when it quits, when it holds the
/// Mac awake, how a run stopped by sleep or a killed helper picks up. The
/// pieces are in `MacAgentProtocol` (shared), so they run on the iOS test
/// host; what needs a real Mac (launchd, Darwin notify timing, Quit, sleep,
/// `kill -9`) is listed in 06-mac.md §6.
@Suite @MainActor struct MacAgentTests {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// A suite of its own per test, so tests never share commands or a heartbeat.
    private func mailbox() throws -> (MacAgentProtocol.Mailbox, () -> Void) {
        let name = "MacAgentTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        return (MacAgentProtocol.Mailbox(defaults: defaults), { defaults.removePersistentDomain(forName: name) })
    }

    // MARK: LaunchAgent and launch argument

    /// The plist ServiceManagement registers starts this executable with
    /// `--agent` under the label the app looks for, tied to the app's
    /// bundle id; an `exit(0)` when idle is not respawned (AC-47: the
    /// helper leaves, the login item stays) while a crash is.
    @Test func launchAgentPlist() throws {
        let url = Self.repository.appendingPathComponent("ShotDexMacLaunchAgent/\(MacAgentProtocol.plistName)")
        let data = try Data(contentsOf: url)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["Label"] as? String == MacAgentProtocol.label)
        let program = try #require(plist["BundleProgram"] as? String)
        #expect(program == "Contents/MacOS/ShotDex")
        let arguments = try #require(plist["ProgramArguments"] as? [String])
        #expect(arguments.first == program)
        #expect(MacAgentProtocol.isAgentLaunch(arguments))
        #expect(plist["AssociatedBundleIdentifiers"] as? [String] == ["com.hoangtuan.shotdex"])
        #expect(plist["RunAtLoad"] as? Bool == true)
        let keepAlive = try #require(plist["KeepAlive"] as? [String: Bool])
        #expect(keepAlive == ["SuccessfulExit": false])
        #expect(plist["ProcessType"] as? String == "Background")
    }

    /// `SMAppService.agent(plistName:)` finds the plist only in
    /// Contents/Library/LaunchAgents of the app bundle.
    @Test func launchAgentIsCopiedIntoTheBundle() throws {
        let project = try String(contentsOf: Self.repository.appendingPathComponent("ShotDex.xcodeproj/project.pbxproj"), encoding: .utf8)
        let phase = try #require(project.range(of: "/* Copy Launch Agent */ = {"))
        let end = try #require(project.range(of: "\n\t\t};", range: phase.upperBound..<project.endIndex))
        let body = project[phase.upperBound..<end.lowerBound]
        #expect(body.contains("dstPath = Contents/Library/LaunchAgents;"))
        #expect(body.contains("dstSubfolderSpec = 1;"))
        #expect(body.contains("\(MacAgentProtocol.plistName) in Copy Launch Agent"))
    }

    /// Only launchd's `--agent` makes the helper; the path in front never
    /// counts, and the app's own debug arguments do not either.
    @Test func agentArgument() {
        #expect(MacAgentProtocol.isAgentLaunch(["/Applications/ShotDex.app/Contents/MacOS/ShotDex", "--agent"]))
        #expect(MacAgentProtocol.isAgentLaunch(["ShotDex", "-ApplePersistenceIgnoreState", "YES", "--agent"]))
        #expect(!MacAgentProtocol.isAgentLaunch(["/Applications/ShotDex.app/Contents/MacOS/ShotDex"]))
        #expect(!MacAgentProtocol.isAgentLaunch(["ShotDex", "-ShotDexDemoLibrary", "-ShotDexSection", "backup"]))
        #expect(!MacAgentProtocol.isAgentLaunch(["--agent"]))
        #expect(!MacAgentProtocol.isAgentLaunch([]))
    }

    // MARK: App → helper

    /// Commands reach the helper in the order the app sent them, each once;
    /// every action survives the trip.
    @Test func commandsHandOffInOrder() throws {
        let (box, clean) = try mailbox()
        defer { clean() }
        #expect(box.takeCommands().isEmpty)
        box.post(.init(action: .pause, jobId: "J1"))
        box.post(.init(action: .backUpNow, jobId: "J2"))
        box.post(.init(action: .checkOnServer))
        #expect(box.takeCommands() == [.init(action: .pause, jobId: "J1"), .init(action: .backUpNow, jobId: "J2"),
                                       .init(action: .checkOnServer, jobId: nil)])
        #expect(box.takeCommands().isEmpty)

        for action in MacAgentProtocol.Action.allCases { box.post(.init(action: action, jobId: action.rawValue)) }
        #expect(box.takeCommands().map(\.action) == MacAgentProtocol.Action.allCases)
    }

    /// A command this helper does not know (a newer app's) is dropped
    /// alone; the ones around it still run.
    @Test func unknownCommandIsDroppedAlone() throws {
        let (box, clean) = try mailbox()
        defer { clean() }
        let t = Date(timeIntervalSince1970: 1_790_000_000)
        box.post(.init(action: .resume, jobId: "J1"), at: t)
        let prefix = MacAgentProtocol.Mailbox.commandPrefix
        box.defaults.set(["action": "defragment", "jobId": "J1"], forKey: prefix + "01790000000500000000.a")
        box.defaults.set(["jobId": 5], forKey: prefix + "01790000000600000000.b")
        box.post(.init(action: .retry, jobId: "J1"), at: t.addingTimeInterval(1))
        #expect(box.takeCommands() == [.init(action: .resume, jobId: "J1"), .init(action: .retry, jobId: "J1")])
        #expect(!box.defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix(prefix) })
    }

    /// A command posted while the helper takes is not lost: each one is its
    /// own key, so a take removes only what it read.
    @Test func postDuringTakeIsKept() throws {
        let (box, clean) = try mailbox()
        defer { clean() }
        let t = Date(timeIntervalSince1970: 1_790_000_000)
        box.post(.init(action: .pause, jobId: "J1"), at: t)
        let helper = box.takeCommands()
        box.post(.init(action: .resume, jobId: "J1"), at: t.addingTimeInterval(1))
        #expect(helper == [.init(action: .pause, jobId: "J1")])
        #expect(box.takeCommands() == [.init(action: .resume, jobId: "J1")])
    }

    // MARK: Helper → app

    /// AC-45: what the app shows of the helper's run is what the helper
    /// published — every field, byte counts past 4 GB included — and an
    /// ended run clears it.
    @Test func appSeesAgentRun() throws {
        let (box, clean) = try mailbox()
        defer { clean() }
        #expect(box.currentRun() == nil)
        var progress = BackupProgress(done: 5, total: 12)
        progress.bytesDone = 6_000_000_000
        progress.bytesTotal = 9_500_000_000
        progress.isFirstRun = true
        progress.failed = 1
        progress.currentFile = "IMG_0005.HEIC"
        let run = MacAgentProtocol.Run(jobId: "J1", progress: progress, bytesPerSecond: 12_500_000)
        box.publish(run)
        #expect(box.currentRun() == run)
        box.publish(MacAgentProtocol.Run(jobId: "J1", progress: BackupProgress(done: 6, total: 12), bytesPerSecond: nil))
        #expect(box.currentRun()?.progress.done == 6)
        #expect(box.currentRun()?.progress.currentFile == nil)
        #expect(box.currentRun()?.bytesPerSecond == nil)
        box.publish(nil)
        #expect(box.currentRun() == nil)
    }

    /// FS-19.07 §11: the helper's On Server waits, stage and batch reach the
    /// app unchanged — a server name with a colon too.
    @Test func appSeesAgentOnServerState() throws {
        let (box, clean) = try mailbox()
        defer { clean() }
        #expect(box.currentOnServer() == MacAgentProtocol.OnServerState())
        let waits: [OnServerSchedule.Wait] = [.wifi, .charging, .space, .openApp, .iCloudRefusing, .unreachable("NAS: Home")]
        for wait in waits { #expect(MacAgentProtocol.decode(MacAgentProtocol.encode(wait)) == wait) }
        let state = MacAgentProtocol.OnServerState(
            waits: Dictionary(uniqueKeysWithValues: waits.enumerated().map { ("S\($0.offset)", $0.element) }),
            photosWait: .unreachable("NAS: Home"), finishedAt: Date(timeIntervalSince1970: 1_790_000_000),
            isRunning: true, stage: .merging, batch: 41)
        box.publish(state)
        #expect(box.currentOnServer() == state)
        let partial = MacAgentProtocol.OnServerState(finishedAt: Date(timeIntervalSince1970: 1_790_000_100))
        box.publish(partial)
        #expect(box.currentOnServer() == partial)
    }

    /// The app trusts the helper only while it beats: a heartbeat older than
    /// 5 s, or none, means the app runs the jobs itself.
    @Test func heartbeat() throws {
        let (box, clean) = try mailbox()
        defer { clean() }
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(!box.isAgentAlive(now: now))
        box.beat(now: now)
        #expect(box.isAgentAlive(now: now.addingTimeInterval(4.9)))
        #expect(!box.isAgentAlive(now: now.addingTimeInterval(5)))
        #expect(!box.isAgentAlive(now: now.addingTimeInterval(5.1)))
        // A beat from the future (the clock went back) is no proof of life.
        #expect(!box.isAgentAlive(now: now.addingTimeInterval(-60)))
    }

    /// Keep Working After Quit is on until the user turns it off.
    @Test func keepsWorkingAfterQuitDefaultsOn() throws {
        let name = "MacAgentTests-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let app = MacAgentProtocol.Mailbox(defaults: try #require(UserDefaults(suiteName: name)))
        #expect(app.keepsWorkingAfterQuit)
        app.keepsWorkingAfterQuit = false
        // A second reader of the same suite (the other process) sees it.
        let helper = MacAgentProtocol.Mailbox(defaults: try #require(UserDefaults(suiteName: name)))
        #expect(!helper.keepsWorkingAfterQuit)
    }

    /// Text the helper cannot read decodes to nothing, not to a wrong wait.
    @Test func unknownWaitDecodesToNil() {
        #expect(MacAgentProtocol.decode("bogus") == nil)
        #expect(MacAgentProtocol.decode("") == nil)
        #expect(MacAgentProtocol.decode("unreachable:") == .unreachable(""))
    }

    // MARK: Decisions

    /// AC-45: one runner. The helper runs the jobs only when the user wants
    /// it and macOS has it enabled; in every other case the app does, so
    /// there is never none and never two.
    @Test func singleRunner() {
        let rows: [(Bool, MacAgentServiceStatus, Bool)] = [
            (true, .enabled, true),
            (true, .requiresApproval, false), (true, .notRegistered, false), (true, .notFound, false),
            (false, .enabled, false), (false, .requiresApproval, false), (false, .notRegistered, false), (false, .notFound, false),
        ]
        for (keeps, status, helper) in rows {
            #expect(MacAgentProtocol.helperRunsJobs(keepsWorkingAfterQuit: keeps, status: status) == helper, "keeps \(keeps), \(status)")
        }
    }

    /// The app registers the helper when there is work, starts it again
    /// when its heartbeat stopped, and leaves it alone when the user said no
    /// or macOS waits for approval.
    @Test func registration() {
        typealias P = MacAgentProtocol
        #expect(P.registration(hasWork: true, keepsWorkingAfterQuit: true, status: .notRegistered, isAlive: false) == .register)
        #expect(P.registration(hasWork: true, keepsWorkingAfterQuit: true, status: .notFound, isAlive: false) == .register)
        #expect(P.registration(hasWork: true, keepsWorkingAfterQuit: true, status: .enabled, isAlive: false) == .restart)
        #expect(P.registration(hasWork: true, keepsWorkingAfterQuit: true, status: .enabled, isAlive: true) == .none)
        #expect(P.registration(hasWork: true, keepsWorkingAfterQuit: true, status: .requiresApproval, isAlive: false) == .none)
        #expect(P.registration(hasWork: false, keepsWorkingAfterQuit: true, status: .notRegistered, isAlive: false) == .none)
        #expect(P.registration(hasWork: true, keepsWorkingAfterQuit: false, status: .notRegistered, isAlive: false) == .none)
    }

    /// AC-47: the helper quits only with nothing left — no job, no pass, no
    /// check, no gathering, no server source or gathering set. Any one of
    /// them keeps it running.
    @Test func exitsWhenIdle() {
        let idle = MacAgentProtocol.Activity()
        #expect(MacAgentProtocol.shouldQuit(idle))
        let busy: [MacAgentProtocol.Activity] = [
            .init(hasJobs: true), .init(coordinatorIsIdle: false), .init(checkIsRunning: true),
            .init(gathererIsBusy: true), .init(commonPhotosIsRunning: true), .init(hasOtherWork: true),
        ]
        for activity in busy { #expect(!MacAgentProtocol.shouldQuit(activity), "\(activity)") }
    }

    // MARK: Runs the helper picks up

    /// Polls `condition`; fails the test after `seconds` instead of hanging.
    private func waitFor(_ seconds: Double, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            guard Date() < deadline else {
                Issue.record("timed out after \(seconds) s")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func coordinator(_ f: BackupFixture, exporter: any AssetFileExporting) -> BackupCoordinator {
        BackupCoordinator(store: f.store, environment: BackupEnvironment(
            makeRunner: { _, retries, onProgress in f.runner(exporter: exporter, retriesExhausted: retries, onProgress: onProgress) },
            photosChange: { _ in (true, nil) },
            settle: .milliseconds(20)
        ))
    }

    /// AC-49 (the coordinator half): the Mac falls asleep at file 7 of 20.
    /// What `MacAgent` calls on `willSleep` (`systemWillStop`) stops the run
    /// with what is copied kept, the card reads "Mac went to sleep at N of
    /// 20", and what it calls on `didWake` (`appBecameActive`) carries on
    /// with no click, copying each remaining file once. The NSWorkspace
    /// notifications themselves need a real Mac.
    @Test func sleepPausesAndResumes() async throws {
        let f = try BackupFixture(photos: 20, bytes: 64)
        let exporter = CountingExporter(base: FakeAssetExporter(contents: f.contents), delay: .milliseconds(60))
        let c = coordinator(f, exporter: exporter)
        c.backUpNow(f.job.id)
        try await waitFor(10) { (c.progress[f.job.id]?.done ?? 0) >= 7 }
        c.systemWillStop()
        await c.waitUntilIdle()
        let state = try #require(c.states[f.job.id])
        #expect(state.status == .pausedBySystem)
        let done = try #require(state.statusDone)
        #expect((7..<20).contains(done))
        let text = BackupStatusText.make(.init(state: state, backedUpItems: done, connectionName: "NAS Home",
                                               sourceName: "Photos", stopsForSleep: true))
        #expect(text.title == "Paused")
        #expect(text.detail == "Mac went to sleep at \(done.formatted()) of 20. Resumes when it wakes.")
        // The iOS host's default is the iOS line.
        let iOS = BackupStatusText.make(.init(state: state, backedUpItems: done, connectionName: "NAS Home", sourceName: "Photos"))
        #expect(iOS.detail.hasPrefix("iOS stopped ShotDex at"))
        // Sleep changes only this line: a user pause reads the same on both.
        var paused = state
        paused.status = .pausedByUser
        #expect(BackupStatusText.make(.init(state: paused, backedUpItems: done, connectionName: "NAS Home", sourceName: "Photos", stopsForSleep: true))
                == BackupStatusText.make(.init(state: paused, backedUpItems: done, connectionName: "NAS Home", sourceName: "Photos", stopsForSleep: false)))
        let before = exporter.count

        await c.appBecameActive().value
        await c.waitUntilIdle()
        #expect(c.states[f.job.id]?.status == .watching)
        #expect(f.remoteFiles.count == 20)
        #expect(Set(f.remoteFiles.values.map(BackupFixture.sha)).count == 20)
        // The file in flight at sleep may be read again; nothing before it is.
        #expect(exporter.count - before <= 20 - done + 1)
    }

    /// AC-44 (the ledger half): a helper killed mid-run leaves the job
    /// marked as uploading — played here by stopping the run and writing
    /// that state back, since a test cannot `kill -9` itself. The helper launchd starts next is a new
    /// coordinator on the same database; it copies only what the ledger
    /// lacks.
    @Test func resumesAfterKill() async throws {
        let f = try BackupFixture(photos: 12, bytes: 64)
        let first = CountingExporter(base: FakeAssetExporter(contents: f.contents), delay: .milliseconds(60))
        let killed = coordinator(f, exporter: first)
        killed.backUpNow(f.job.id)
        try await waitFor(10) { (killed.progress[f.job.id]?.done ?? 0) >= 4 }
        killed.systemWillStop()
        await killed.waitUntilIdle()
        let copied = try f.store.handledItemCount(jobId: f.job.id)
        #expect((4..<12).contains(copied))
        // What a killed process leaves behind: no pause written.
        var state = try f.store.state(jobId: f.job.id)
        state.status = .uploading
        try f.store.save(state)

        let second = CountingExporter(base: FakeAssetExporter(contents: f.contents), delay: .zero)
        let relaunched = coordinator(f, exporter: second)
        await relaunched.appBecameActive().value
        await relaunched.waitUntilIdle()
        #expect(f.remoteFiles.count == 12)
        #expect(relaunched.states[f.job.id]?.status == .watching)
        #expect(try f.store.handledItemCount(jobId: f.job.id) == 12)
        #expect(second.count <= 12 - copied + 1)
        #expect(f.partFiles.count <= 1)
    }
}

/// Settings › General › Background (FS-22.06 §5.4, AC-46).
@Suite struct MacAgentStatusTests {
    /// Needs Approval shows only when the user wants the helper and macOS
    /// holds it for approval in Login Items.
    @Test func needsApproval() {
        #expect(MacAgentProtocol.needsApproval(keepsWorkingAfterQuit: true, status: .requiresApproval))
        #expect(!MacAgentProtocol.needsApproval(keepsWorkingAfterQuit: false, status: .requiresApproval))
        for status: MacAgentServiceStatus in [.enabled, .notRegistered, .notFound] {
            #expect(!MacAgentProtocol.needsApproval(keepsWorkingAfterQuit: true, status: status))
        }
        // While it waits for approval the app runs the jobs itself (AC-46).
        #expect(!MacAgentProtocol.helperRunsJobs(keepsWorkingAfterQuit: true, status: .requiresApproval))
    }
}

/// Keep Mac Awake While Copying (FS-22.06 §5.4, AC-50).
@Suite struct MacPowerTests {
    /// The assertion is held only while a file is copied, and only as the
    /// setting allows: Never never, Always always, On Power Adapter on the
    /// adapter. The queue running dry lets it go.
    @Test func holdsAwakeOnlyWhileCopying() {
        for keep in MacKeepAwake.allCases {
            for adapter in [true, false] {
                #expect(!MacAgentProtocol.holdsAwake(isCopying: false, keepAwake: keep, onPowerAdapter: adapter))
            }
        }
        #expect(!MacAgentProtocol.holdsAwake(isCopying: true, keepAwake: .never, onPowerAdapter: true))
        #expect(MacAgentProtocol.holdsAwake(isCopying: true, keepAwake: .always, onPowerAdapter: false))
        #expect(MacAgentProtocol.holdsAwake(isCopying: true, keepAwake: .onPowerAdapter, onPowerAdapter: true))
        #expect(!MacAgentProtocol.holdsAwake(isCopying: true, keepAwake: .onPowerAdapter, onPowerAdapter: false))
    }

    /// The raw values Settings stores; renaming one would reset the choice.
    @Test func rawValues() {
        #expect(MacKeepAwake.allCases.map(\.rawValue) == ["never", "onPowerAdapter", "always"])
    }
}

/// Counts exports, waiting before each so a test can act mid-run.
final class CountingExporter: AssetFileExporting, @unchecked Sendable {
    private let base: FakeAssetExporter
    private let delay: Duration
    private let lock = NSLock()
    private var _count = 0
    var count: Int { lock.withLock { _count } }

    init(base: FakeAssetExporter, delay: Duration) {
        self.base = base
        self.delay = delay
    }

    func export(assetId: String, file: AssetUploadFile, into directory: URL) async throws -> URL {
        lock.withLock { _count += 1 }
        if delay > .zero { try await Task.sleep(for: delay) }
        return try await base.export(assetId: assetId, file: file, into: directory)
    }
}
