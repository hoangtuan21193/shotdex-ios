import Foundation
import Testing
@testable import ShotDex

/// FS-27 row 29g — the gates on Backup, downloads and source syncing
/// (README §3.2, §5 "Backup khi hết hạn", "Nguồn khi hết hạn"; AC-24…26).

/// A gate that answers from a script: each pass takes the next answer, the
/// last one repeats. Records what was asked.
@MainActor
final class ScriptedPaidWork: PaidWorkGating {
    var answers: [Bool]
    private(set) var asked: [PaidAction] = []

    init(_ answers: Bool...) { self.answers = answers }

    func allowsWork(_ action: PaidAction) async -> Bool {
        asked.append(action)
        guard let first = answers.first else { return true }
        if answers.count > 1 { answers.removeFirst() }
        return first
    }

    /// From now on, always this answer.
    func set(_ allows: Bool) { answers = [allows] }
}

// MARK: - AC-24 Backup

@Suite @MainActor struct BackupGateTests {
    private func coordinator(_ f: BackupFixture, gate: ScriptedPaidWork) -> BackupCoordinator {
        let c = BackupCoordinator(store: f.store, environment: BackupEnvironment(
            makeRunner: { _, retries, onProgress in f.runner(retriesExhausted: retries, onProgress: onProgress) },
            photosChange: { _ in (true, Data("1".utf8)) },
            settle: .milliseconds(20)
        ))
        c.paidWork = gate
        return c
    }

    /// AC-24: after the week no pass starts — nothing is copied, the job and
    /// its settings stay as they were, it asks with `backupContinue`.
    @Test func lockedJobStartsNoPass() async throws {
        let f = try BackupFixture(photos: 3)
        let gate = ScriptedPaidWork(false)
        let c = coordinator(f, gate: gate)
        await c.appBecameActive().value
        await c.waitUntilIdle()
        #expect(f.remoteFiles.isEmpty)
        #expect(c.isHeldForUnlock)
        #expect(gate.asked == [.backupContinue])
        #expect(try f.store.jobs() == [f.job])
        #expect(c.states[f.job.id]?.status != .uploading)
    }

    /// AC-24: the pass in flight when the week ends runs to its end (every
    /// file copied); the next pass does not start; no file on the NAS is
    /// removed; buying runs the next pass with the job untouched.
    @Test func passInFlightFinishesNextWaitsThenResumes() async throws {
        let f = try BackupFixture(photos: 4)
        // First pass allowed; the week ends before the second.
        let gate = ScriptedPaidWork(true, false)
        let c = coordinator(f, gate: gate)
        c.backUpNow(f.job.id)
        await c.waitUntilIdle()
        #expect(f.remoteFiles.count == 4)
        #expect(c.states[f.job.id]?.status == .watching)
        #expect(!c.isHeldForUnlock)

        // Four more photos while locked: Back Up Now's pass is held.
        var items: [BackupSourceItem] = []
        var more = f
        for n in 10..<14 {
            let (item, data) = BackupFixture.item(n, name: "NEW_\(n).HEIC")
            items.append(item)
            more.contents.merge(data) { $1 }
        }
        f.source.add(items)
        let c2 = coordinator(more, gate: gate)
        c2.backUpNow(f.job.id)
        await c2.waitUntilIdle()
        #expect(c2.isHeldForUnlock)
        #expect(more.remoteFiles.count == 4)
        #expect(f.client.removed.isEmpty)

        // Bought: the held job carries on from its ledger.
        gate.set(true)
        c2.accessChanged(allowed: true)
        #expect(!c2.isHeldForUnlock)
        await c2.waitUntilIdle()
        #expect(more.remoteFiles.count == 8)
        #expect(f.client.removed.isEmpty)
        #expect(try f.store.jobs() == [f.job])
    }

    /// A job the user paused stays paused when ShotDex is bought.
    @Test func userPauseSurvivesUnlock() async throws {
        let f = try BackupFixture(photos: 2)
        let gate = ScriptedPaidWork(false)
        let c = coordinator(f, gate: gate)
        await c.appBecameActive().value
        await c.waitUntilIdle()
        c.pause(f.job.id)
        gate.set(true)
        c.accessChanged(allowed: true)
        await c.waitUntilIdle()
        #expect(f.remoteFiles.isEmpty)
        #expect(c.states[f.job.id]?.status == .pausedByUser)
    }

    /// `accessChanged(allowed: false)` and an unlock with nothing held start
    /// nothing.
    @Test func unlockWithNothingHeldStartsNothing() async throws {
        let f = try BackupFixture(photos: 2)
        let gate = ScriptedPaidWork(true)
        let c = coordinator(f, gate: gate)
        c.accessChanged(allowed: false)
        c.accessChanged(allowed: true)
        await c.waitUntilIdle()
        #expect(gate.asked.isEmpty)
        #expect(f.remoteFiles.isEmpty)
    }
}

// MARK: - The card's words (board PH_Backup `locked`)

@Suite struct BackupHeldStatusTests {
    private func input(_ status: BackupJobState.Status, holds: Bool) -> BackupStatusText.Input {
        var state = BackupJobState(jobId: "J")
        state.status = status
        state.statusDone = 812
        state.statusTotal = 2_940
        return BackupStatusText.Input(state: state, progress: nil, backedUpItems: 4_118, connectionName: "NAS Home",
                                      sourceName: "Photos Library", holdsForUnlock: holds)
    }

    /// `Paused — Backing up needs ShotDex Unlock.`, with Unlock, for every
    /// state a held job can be in.
    @Test func heldJobSaysPausedForUnlock() {
        for status in [BackupJobState.Status.watching, .waitingForWiFi, .waitingToCharge, .waitingForStorage,
                       .unreachable, .pausedBySystem] {
            let text = BackupStatusText.make(input(status, holds: true))
            #expect(text.title == "Paused", "\(status)")
            #expect(text.detail == "Backing up needs ShotDex Unlock.", "\(status)")
            #expect(text.action == .unlock, "\(status)")
            #expect(text.tone == .waiting, "\(status)")
        }
        #expect(BackupStatusText.Action.unlock.title == "Unlock")
    }

    /// The pass in flight keeps its numbers; the user's own pause stays
    /// theirs; nothing changes while ShotDex is open.
    /// A problem the purchase would not fix keeps its words and its fix.
    @Test func problemsThePurchaseWontFixKeepTheirAction() {
        #expect(BackupStatusText.make(input(.signInFailed, holds: true)).action == .editServer)
        #expect(BackupStatusText.make(input(.noPhotosAccess, holds: true)).action == .openSettings)
        #expect(BackupStatusText.make(input(.destinationFull, holds: true)).action == .retry)
        #expect(BackupStatusText.make(input(.sourceOffline, holds: true)).title == "Source Offline")
    }

    @Test func inFlightAndUserPauseAreNotRelabelled() {
        #expect(BackupStatusText.make(input(.uploading, holds: true)).action == .pause)
        #expect(BackupStatusText.make(input(.pausedByUser, holds: true)).action == .resume)
        #expect(BackupStatusText.make(input(.watching, holds: false)).title == "Watching · Up to Date")
    }

    /// Held mid-way: the bar keeps where the last pass stopped.
    @Test func heldKeepsTheFraction() {
        let text = BackupStatusText.make(input(.pausedBySystem, holds: true))
        #expect(text.fraction == 812.0 / 2_940.0)
    }
}

// MARK: - AC-26 Sources

@Suite @MainActor struct SourceSyncGateTests {
    private static func model(_ database: AppDatabase, gate: ScriptedPaidWork) -> SourcesModel {
        let servers = FileServerStore(database: database, passwords: InMemoryPasswordStore())
        let model = SourcesModel(database: database,
                                 runner: FolderSourceRunner(database: database, metadataStore: MetadataStore(database: database), thumbnails: nil),
                                 servers: ServerSourceRefresh(database: database, servers: servers, composer: ServerSourceIndexTests.composer) { _, _ in
                                     InMemoryRemoteFileClient()
                                 },
                                 photoLibrary: PhotoLibraryService())
        model.pausedDefaults = UserDefaults(suiteName: "SourceSyncGateTests-\(UUID().uuidString)") ?? .standard
        model.paidWork = gate
        return model
    }

    private static func folder(_ name: String, photos: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SyncGate-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in 0..<photos { try addPhoto(n, to: folder) }
        return folder
    }

    private static func addPhoto(_ n: Int, to folder: URL) throws {
        var options = MetadataFixture.Options()
        options.width += n * 8
        try MetadataFixture.encode(.jpeg, options: options).write(to: folder.appendingPathComponent("C\(n).JPG"))
    }

    /// AC-26: added after the week, `Client Shoots` is in the list with 0
    /// photos indexed, its row says `Not Syncing`; bought, it is read
    /// without being added again.
    @Test func sourceAddedWhileLockedIsListedThenIndexedOnUnlock() async throws {
        let database = try AppDatabase.makeEmpty()
        let gate = ScriptedPaidWork(false)
        let model = Self.model(database, gate: gate)
        let folder = try Self.folder("Client Shoots", photos: 4)

        await model.addFolder(folder, includesSubfolders: true, pairsRawAndJpeg: true)
        let row = try #require(model.rows.first { $0.name == "Client Shoots" })
        #expect(row.text.count == 0)
        #expect(model.failure == nil)
        #expect(model.syncHold.reads.map(\.sourceId) == [row.id])
        #expect(model.syncHold.reads.first?.isAdding == true)
        #expect(gate.asked == [.sourceSync])
        let held = row.text.holdingSync(true)
        #expect(held.isNotSyncing)
        #expect(held.detail() == "Not Syncing")
        #expect(held.dot == .away)
        #expect(!held.needsAttention)

        gate.set(true)
        model.accessChanged(allowed: true)
        for _ in 0..<100 where model.rows.first(where: { $0.id == row.id })?.text.count != 4 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.rows.first { $0.id == row.id }?.text.count == 4)
        #expect(model.rows.filter { $0.name == "Client Shoots" }.count == 1)
        #expect(model.syncHold.isEmpty)
    }

    /// AC-26: `2026 Japan`, indexed in the week, keeps its rows when 3 new
    /// files land after it — they are not read until ShotDex is bought; the
    /// launch / foreground read-all is held too.
    @Test func newFilesOfAnOldSourceWaitForUnlock() async throws {
        let database = try AppDatabase.makeEmpty()
        let gate = ScriptedPaidWork(true)
        let model = Self.model(database, gate: gate)
        let folder = try Self.folder("2026 Japan", photos: 2)
        await model.addFolder(folder, includesSubfolders: true, pairsRawAndJpeg: true)
        let row = try #require(model.rows.first { $0.name == "2026 Japan" })
        #expect(row.text.count == 2)

        gate.set(false)
        for n in 10..<13 { try Self.addPhoto(n, to: folder) }
        await model.readAll()
        await model.read(sourceId: row.id)
        await model.readWhenFree(sourceId: row.id)
        #expect(model.rows.first { $0.id == row.id }?.text.count == 2)
        #expect(model.syncHold.readsAll)
        #expect(model.syncHold.reads.map(\.sourceId) == [row.id])

        gate.set(true)
        model.accessChanged(allowed: true)
        for _ in 0..<100 where model.rows.first(where: { $0.id == row.id })?.text.count != 5 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.rows.first { $0.id == row.id }?.text.count == 5)
    }

    /// The Photos Library is indexed always (FS-27 §3.1): its read never
    /// asks the gate and is never held.
    @Test func photosLibraryIsNeverHeld() async throws {
        let database = try AppDatabase.makeEmpty()
        let gate = ScriptedPaidWork(false)
        let model = Self.model(database, gate: gate)
        await model.read(sourceId: PhotoLibrarySource.id)
        #expect(gate.asked.isEmpty)
        #expect(model.syncHold.isEmpty)
    }

    /// A source removed while held is not read on unlock.
    @Test func removedSourceLeavesTheHold() async throws {
        let database = try AppDatabase.makeEmpty()
        let gate = ScriptedPaidWork(false)
        let model = Self.model(database, gate: gate)
        await model.addFolder(try Self.folder("Gone", photos: 1), includesSubfolders: true, pairsRawAndJpeg: true)
        let row = try #require(model.rows.first { $0.name == "Gone" })
        await model.remove(sourceId: row.id)
        #expect(model.syncHold.isEmpty)
    }
}

// MARK: - Pure rules

@Suite struct SourceSyncHoldTests {
    @Test func holdsInOrderOncePerSourceAndReleasesAll() {
        var hold = SourceSyncHold()
        #expect(hold.isEmpty)
        hold.holdRead(.init(sourceId: "a", isAdding: false))
        hold.holdRead(.init(sourceId: "b", isAdding: true))
        hold.holdRead(.init(sourceId: "a", isAdding: true))
        hold.holdServerRescan("nas")
        hold.holdServerRescan("nas")
        hold.holdReadAll()
        #expect(hold.reads == [.init(sourceId: "a", isAdding: true), .init(sourceId: "b", isAdding: true)])
        #expect(hold.serverRescans == ["nas"])
        let released = hold.release()
        #expect(released.readsAll)
        #expect(released.reads.count == 2)
        #expect(hold.isEmpty)
    }

    @Test func removeDropsTheSource() {
        var hold = SourceSyncHold()
        hold.holdRead(.init(sourceId: "a", isAdding: false))
        hold.holdServerRescan("a")
        hold.remove("a")
        #expect(hold.isEmpty)
    }

    @Test func queueTakeAllEmptiesIt() {
        var queue = SourceReadQueue()
        queue.enqueue("a")
        queue.enqueue("b", isAdding: true)
        #expect(queue.takeAll().map(\.sourceId) == ["a", "b"])
        #expect(queue.pending.isEmpty)
    }

    /// The Photos Library and a source that is away or needs the user never
    /// say `Not Syncing`; nothing does while ShotDex is open.
    @Test func notSyncingOnlyForSourcesThatAreThere() {
        let folder = SourceRowText(kind: .onDevice, status: .online, count: 120)
        #expect(folder.holdingSync(true).isNotSyncing)
        #expect(!folder.holdingSync(false).isNotSyncing)
        #expect(!SourceRowText(kind: .photos, status: .online, count: 9).holdingSync(true).isNotSyncing)
        #expect(!SourceRowText(kind: .drive, status: .offline, count: 9).holdingSync(true).isNotSyncing)
        #expect(!SourceRowText(kind: .onDevice, status: .needsAccess, count: 9).holdingSync(true).isNotSyncing)
        let server = SourceRowText(kind: .server(protocolName: "SMB"), status: .online, count: 3).holdingSync(true)
        #expect(server.detail() == "Not Syncing · 3 items")
        #expect(server.spokenStatus == "Server. Not syncing. Requires ShotDex Unlock.")
    }
}

// MARK: - AC-25 Downloads, and the tap gate

@Suite @MainActor struct DownloadGateTests {
    /// AC-25: a keep of server copies is a download, of drive copies a copy
    /// to this device; Photos Library and folders stay free.
    @Test func keepOfServerOrDriveCopiesIsGated() {
        #expect(KeepEligibility.paidAction(openSourceKinds: ["server"]) == .keepServerPhoto)
        #expect(KeepEligibility.paidAction(openSourceKinds: ["photos", "server"]) == .keepServerPhoto)
        #expect(KeepEligibility.paidAction(openSourceKinds: ["drive", "server"]) == .keepServerPhoto)
        #expect(KeepEligibility.paidAction(openSourceKinds: ["drive"]) == .copyFromDrive)
        #expect(KeepEligibility.paidAction(openSourceKinds: ["photos", "folder"]) == nil)
        #expect(KeepEligibility.paidAction(openSourceKinds: [String]()) == nil)
    }

    /// A gate that starts something new never says a backup was paused.
    @Test func newWorkSaysNothingStarted() {
        #expect(PaidAction.uploadToServer.followUp == .nothingUploaded)
        #expect(UnlockCopy.followUp(.nothingUploaded, subject: "NAS Home") == "Nothing was uploaded.")
        #expect(PaidAction.backupCreateJob.followUp == .nothingCopied)
        #expect(PaidAction.commonPhotosTransfer.followUp == .nothingTransferred)
        #expect(PaidAction.backupNow.followUp == .backupPaused)
        #expect(PaidAction.backupContinue.followUp == .backupPaused)
    }

    /// AC-25: the three download rows open `gateDownload`.
    @Test func serverDownloadIsGated() {
        for action in [PaidAction.importFromServer, .keepServerPhoto, .saveServerPhotoToPhotos] {
            #expect(action.reason.kind == .download)
            #expect(PurchaseGate.decide(action, state: .locked(.trialEnded)) == .needsUnlock(action))
        }
        #expect(UnlockBoardState(PaidAction.saveServerPhotoToPhotos.reason.kind) == .gateDownload)
    }

    /// The tap gate: allowed → runs now; locked → the sheet's prompt with
    /// the subject, and the work as its resume — run once bought, never
    /// before.
    @Test func tapGateRunsOrHandsOverTheWork() async {
        var ran = 0
        var presented: (UnlockPrompt, @MainActor () async -> Void)?
        let now = await PaidActionGate.run(.uploadToServer, decide: { _ in .proceed },
                                           present: { presented = ($0, $1) }, work: { ran += 1 })
        #expect(now)
        #expect(ran == 1)
        #expect(presented == nil)

        let held = await PaidActionGate.run(.saveServerPhotoToPhotos, subject: "NAS Home",
                                            decide: { .needsUnlock($0) },
                                            present: { presented = ($0, $1) }, work: { ran += 1 })
        #expect(!held)
        #expect(ran == 1)
        #expect(presented?.0 == .gate(.saveServerPhotoToPhotos, subject: "NAS Home"))
        await presented?.1()
        #expect(ran == 2)

        // A purchase still unread counts as not bought: the sheet, no wait.
        presented = nil
        await PaidActionGate.run(.sourceSync, decide: { _ in .checkPurchase }, present: { presented = ($0, $1) }, work: { ran += 1 })
        #expect(presented?.0 == .gate(.sourceSync))
        #expect(ran == 2)
    }

    /// A second tap on the same action while the first is still asking
    /// does nothing; the work runs once.
    @Test func secondTapWhileAskingIsDropped() async {
        let access = PaidWorkLockTests.lockedStore()
        let presented = Counter()
        let first = Task { await access.runPaid(.uploadToServer, present: { _ in presented.value += 1 }, work: {}) }
        let second = Task { await access.runPaid(.uploadToServer, present: { _ in presented.value += 1 }, work: {}) }
        _ = await (first.value, second.value)
        #expect(presented.value == 1)
        #expect(access.askingForTap.isEmpty)
        access.stop()
    }

    @MainActor final class Counter { var value = 0 }

    /// Only a week known to be over holds paid work on screen; a purchase
    /// still being read never shows `Paused` / `Not Syncing`.
    @Test func onlyLockedHoldsPaidWork() {
        #expect(AccessState.locked(.trialEnded).holdsPaidWork)
        #expect(AccessState.locked(.refunded).holdsPaidWork)
        #expect(!AccessState.checking.holdsPaidWork)
        #expect(!AccessState.unlocked(.purchased).holdsPaidWork)
        #expect(!AccessState.trial(daysLeft: 3, endsAt: Date()).holdsPaidWork)
    }
}

// MARK: - The lock, through AccessStore

@Suite @MainActor final class PaidWorkLockTests {
    typealias T = TrialClockTests
    private var stores: [AccessStore] = []

    deinit {
        let stores = stores
        Task { @MainActor in stores.forEach { $0.stop() } }
    }

    private func defaults() -> UserDefaults {
        let name = "PaidWorkLockTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    /// Week over, not bought, nothing remembered as bought.
    static func lockedStore() -> AccessStore {
        let client = ScriptedPurchaseClient(.init())
        let defaults = UserDefaults(suiteName: "PaidWorkLockTests-\(UUID().uuidString)")!
        defaults.set(PurchaseEntitlement.notPurchased.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        let purchases = PurchaseStore(client: client, defaults: defaults)
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 10, 12))
        return AccessStore(purchases: purchases,
                           storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                           appTransactions: ScriptedAppTransactionSource(.unavailable),
                           now: { clock.now }, calendar: T.calendar(), ownerBuild: false, readDeadline: .seconds(5))
    }

    /// Week over, not bought: `allowsWork` says no for each action without
    /// a sheet; buying (a transaction read on the next check) flips the lock
    /// once, with `allowed` true — what wakes Backup, sources and the check.
    @Test func lockFiresWhenBoughtAndWorkIsAllowed() async {
        let client = ScriptedPurchaseClient(.init())
        let defaults = defaults()
        defaults.set(PurchaseEntitlement.notPurchased.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        let purchases = PurchaseStore(client: client, defaults: defaults)
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 10, 12))
        let access = AccessStore(purchases: purchases,
                                 storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                                 appTransactions: ScriptedAppTransactionSource(.unavailable),
                                 now: { clock.now }, calendar: T.calendar(), ownerBuild: false, readDeadline: .seconds(5))
        stores.append(access)
        #expect(await access.allowsWork(.backupContinue) == false)
        #expect(await access.allowsWork(.sourceSync) == false)
        #expect(access.holdsPaidWork)

        let lock = PaidWorkLock(access: access)
        var calls: [Bool] = []
        lock.onChange { calls.append($0) }
        lock.start()
        lock.check()
        #expect(calls.isEmpty)

        client.edit { $0.current = [PurchaseEntitlementRulesTests.record()] }
        await purchases.refreshEntitlement()
        lock.check()
        #expect(calls == [true])
        #expect(await access.allowsWork(.onServerCheck))
        #expect(!access.holdsPaidWork)
    }

    /// The week ending while open: held work shows (`holds` changes) even
    /// though nothing was allowed to start.
    @Test func weekEndingTellsTheHandlers() async {
        let client = ScriptedPurchaseClient(.init())
        let defaults = defaults()
        defaults.set(PurchaseEntitlement.notPurchased.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        let purchases = PurchaseStore(client: client, defaults: defaults)
        await purchases.refreshEntitlement()
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 3, 12))
        let access = AccessStore(purchases: purchases,
                                 storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                                 appTransactions: ScriptedAppTransactionSource(.unavailable),
                                 now: { clock.now }, calendar: T.calendar(), ownerBuild: false, readDeadline: .seconds(5))
        stores.append(access)
        let lock = PaidWorkLock(access: access)
        var calls: [Bool] = []
        lock.onChange { calls.append($0) }
        lock.start()
        #expect(await access.allowsWork(.backupContinue))

        clock.set(T.date(2026, 12, 10, 12))
        access.refreshClock()
        lock.check()
        #expect(calls == [false])
        #expect(access.holdsPaidWork)
    }
}

// MARK: - On-Server Check

@Suite @MainActor struct OnServerCheckGateTests {
    private final class Counter: @unchecked Sendable {
        var server = 0
        var photos = 0
    }

    private func check(_ counter: Counter, gate: ScriptedPaidWork?) -> OnServerCheck {
        let check = OnServerCheck(environment: OnServerCheck.Environment(
            serverSources: { [(id: "S1", name: "NAS Home", connectionId: "C1")] },
            jobRules: { _ in [] },
            conditions: { (false, false) },
            list: { _ in true },
            hashServer: { _, _, _ in counter.server += 1; return ServerFileHashPass.Summary(hashed: 0) },
            hashPhotos: { _ in counter.photos += 1; return PhotosFileHashPass.Summary(hashed: 0) }
        ))
        check.paidWork = gate
        return check
    }

    /// A pass after the week hashes nothing on either side and says it is
    /// held; the pass does not count as finished.
    @Test func lockedPassHashesNothing() async {
        let counter = Counter()
        let gate = ScriptedPaidWork(false)
        let check = check(counter, gate: gate)
        await check.run()
        #expect(counter.server == 0 && counter.photos == 0, "no hashing while held")
        #expect(check.isHeldForUnlock)
        #expect(gate.asked == [.onServerCheck])
        #expect(check.finishedAt == nil)
    }

    /// Buying starts the held pass without a tap; it clears the hold.
    @Test func unlockStartsTheHeldPass() async {
        let counter = Counter()
        let gate = ScriptedPaidWork(false)
        let check = check(counter, gate: gate)
        await check.run()
        gate.set(true)
        check.accessChanged(allowed: true)
        await check.waitForPass()
        #expect(!check.isHeldForUnlock)
        #expect(counter.photos >= 1, "the photos side ran after unlock")
        #expect(counter.server >= 1, "the server side ran after unlock")
    }

    /// Nothing held, or `allowed` false: no pass starts and the gate is not
    /// asked; a still-locked unlock leaves the hold in place.
    @Test func accessChangedWithoutHoldOrWhenStillLockedStartsNothing() async {
        let counter = Counter()
        let gate = ScriptedPaidWork(true)
        let check = check(counter, gate: gate)
        check.accessChanged(allowed: true)
        check.accessChanged(allowed: false)
        await check.waitForPass()
        #expect(gate.asked.isEmpty)
        #expect(counter.photos == 0)

        gate.set(false)
        await check.run()
        check.accessChanged(allowed: false)
        await check.waitForPass()
        #expect(check.isHeldForUnlock)
        #expect(counter.photos == 0)
    }

    /// An allowed pass after a held one clears the hold; no gate runs all.
    @Test func allowedPassClearsHoldAndNilGateRuns() async {
        let counter = Counter()
        let gate = ScriptedPaidWork(false, true)
        let check = check(counter, gate: gate)
        await check.run()
        #expect(check.isHeldForUnlock)
        await check.run()
        #expect(!check.isHeldForUnlock)
        #expect(counter.photos >= 1)

        let free = Counter()
        await self.check(free, gate: nil).run()
        #expect(free.photos >= 1, "a nil gate lets the pass run")
    }
}

// MARK: - Server sources and the keep's source kinds

@Suite @MainActor struct ServerSourceHoldTests {
    private func setup(gate: ScriptedPaidWork) throws -> (SourcesModel, FileServer, AppDatabase) {
        let client = InMemoryRemoteFileClient()
        for n in 1...3 { client.put("Photos/2026/DSC\(n).ARW", try ServerSourceIndexTests.raw(padding: 1_024, seed: UInt8(n))) }
        let database = try AppDatabase.makeEmpty()
        let servers = FileServerStore(database: database, passwords: InMemoryPasswordStore())
        let nas = FileServer(id: "C1", name: "NAS Home", transferProtocol: .smb, host: "127.0.0.1", username: "tester", folder: "Photos/2026")
        try servers.save(nas, password: "secret")
        let refresh = ServerSourceRefresh(database: database, servers: servers, composer: ServerSourceIndexTests.composer) { _, _ in client }
        let model = SourcesModel(database: database,
                                 runner: FolderSourceRunner(database: database, metadataStore: MetadataStore(database: database), thumbnails: nil),
                                 servers: refresh, photoLibrary: PhotoLibraryService())
        model.paidWork = gate
        return (model, nas, database)
    }

    /// AC-26 for a server: Add as Source after the week lists the source
    /// with 0 photos, reads nothing; unlock lists its folder without adding
    /// it again.
    @Test func serverAddedWhileLockedIsListedThenReadOnUnlock() async throws {
        let gate = ScriptedPaidWork(false)
        let (model, nas, database) = try setup(gate: gate)
        await model.setServerSource(true, connection: nas)
        let row = try #require(model.rows.first { $0.name == "NAS Home" })
        #expect(row.text.count == 0)
        #expect(model.readCount == 0)
        #expect(model.syncHold.serverRescans == [row.id])
        #expect(try LibraryQueries(database: database).count(matching: FilterCriteria()) == 0)

        model.accessChanged(allowed: false)
        #expect(model.syncHold.serverRescans == [row.id], "a still-locked change keeps the hold")

        gate.set(true)
        model.accessChanged(allowed: true)
        for _ in 0..<100 where model.rows.first(where: { $0.id == row.id })?.text.count != 3 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.rows.first { $0.id == row.id }?.text.count == 3)
        #expect(model.rows.filter { $0.name == "NAS Home" }.count == 1)
        #expect(model.syncHold.isEmpty)
    }

    /// Try Again / Rescan on a server row is held, once per source.
    @Test func rescanWhileLockedIsHeldOnce() async throws {
        let gate = ScriptedPaidWork(false)
        let (model, nas, _) = try setup(gate: gate)
        await model.setServerSource(true, connection: nas)
        let id = try #require(model.rows.first { $0.name == "NAS Home" }).id
        await model.rescanServer(sourceId: id)
        await model.rescanServer(sourceId: id)
        #expect(model.syncHold.serverRescans == [id])
        #expect(model.readCount == 0)
    }

    /// Removing a held server source drops its rescan: unlock never
    /// rescans a source that is gone.
    @Test func removedServerLeavesTheHold() async throws {
        let (model, nas, _) = try setup(gate: ScriptedPaidWork(false))
        await model.setServerSource(true, connection: nas)
        await model.setServerSource(false, connection: nas)
        #expect(model.syncHold.isEmpty)
    }

    /// `openSourceKinds`: the kinds of the copies each photo opens — one
    /// copy per photo, so a Photos copy hides a server copy of the same
    /// photo; unknown ids and no ids give an empty set.
    @Test func openSourceKindsFollowTheCopyEachPhotoOpens() throws {
        let database = try AppDatabase.makeEmpty()
        let sources = SourceStore(database: database)
        let nas = try sources.addServer(name: "NAS Home", connectionId: "C1")
        let drive = try sources.addFolder(name: "T7", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true, kind: "drive")
        try database.writer.write { db in
            for (photo, source, kind, asset, path) in [("both", nas, "server", nil, "b.ARW"),
                                                       ("both", PhotoLibrarySource.id, "photos", "both", nil),
                                                       ("nasOnly", nas, "server", nil, "n.ARW"),
                                                       ("driveOnly", drive, "file", nil, "d.ARW")] as [(String, String, String, String?, String?)] {
                try db.execute(sql: "INSERT OR IGNORE INTO photos (id, createdAt) VALUES (?, 1)", arguments: [photo])
                try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey) VALUES (?, ?, ?, ?, ?, ?, ?)",
                               arguments: ["\(photo)-\(kind)", photo, source, kind, asset, path, path?.lowercased()])
            }
        }
        let queries = OpenCopyQueries(database: database)
        #expect(try queries.openSourceKinds(photoIds: ["both"]) == ["photos"])
        #expect(try queries.openSourceKinds(photoIds: ["nasOnly"]) == ["server"])
        #expect(try queries.openSourceKinds(photoIds: ["both", "nasOnly", "driveOnly"]) == ["photos", "server", "drive"])
        #expect(try queries.openSourceKinds(photoIds: ["missing"]).isEmpty)
        #expect(try queries.openSourceKinds(photoIds: []).isEmpty)
    }
}
