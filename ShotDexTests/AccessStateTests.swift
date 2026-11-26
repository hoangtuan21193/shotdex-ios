import Foundation
import os
import StoreKit
import Testing
@testable import ShotDex

/// FS-27 §5, AC-12, AC-13, AC-21: the free week, the purchase and the owner
/// flag joined into one `AccessState` — the rules, then `AccessStore` with a
/// fake clock, a fake Keychain and a fake `AppTransaction`.
struct AccessRulesTests {
    typealias T = TrialClockTests
    static let ends = T.date(2026, 12, 8, 9)
    static let inWeek = TrialStatus.active(endsAt: ends, daysLeft: 5)
    static let over = TrialStatus.ended(endedAt: ends)
    static let now = T.date(2026, 12, 9)

    static func state(_ entitlement: PurchaseEntitlement = .notPurchased, trial: TrialStatus = over,
                      owner: Bool = false, appTransaction: AppTransactionReading = .unavailable,
                      override: EntitlementOverride? = nil) -> AccessState {
        AccessRules.state(entitlement: entitlement, trial: trial, ownerBuild: owner, appTransaction: appTransaction,
                          override: override, now: now, calendar: T.calendar())
    }

    @Test func purchaseAndWeekDecide() {
        #expect(Self.state(.purchased) == .unlocked(.purchased))
        #expect(Self.state(.purchased, trial: Self.inWeek) == .unlocked(.purchased))
        #expect(Self.state(.notPurchased, trial: Self.inWeek) == .trial(daysLeft: 5, endsAt: Self.ends))
        #expect(Self.state(.notPurchased) == .locked(.trialEnded))
    }

    /// A refund during the week keeps the week; after it, locked as refunded
    /// (the banner reads the difference, AC-8).
    @Test func revokedPurchaseDuringTheWeek() {
        #expect(Self.state(.revoked, trial: Self.inWeek) == .trial(daysLeft: 5, endsAt: Self.ends))
        #expect(Self.state(.revoked) == .locked(.refunded))
    }

    /// Not read yet: the week covers it; after the week a gate must wait for
    /// the read rather than show the sheet to an owner.
    @Test func unknownPurchase() {
        #expect(Self.state(.unknown, trial: Self.inWeek) == .trial(daysLeft: 5, endsAt: Self.ends))
        #expect(Self.state(.unknown) == .checking)
        #expect(!AccessState.checking.allowsPaidActions)
    }

    @Test func whichStatesAllowPaidActions() {
        #expect(AccessState.trial(daysLeft: 0, endsAt: Self.ends).allowsPaidActions)
        #expect(AccessState.unlocked(.purchased).allowsPaidActions)
        #expect(AccessState.unlocked(.ownerBuild).allowsPaidActions)
        #expect(AccessState.unlocked(.debugOverride).allowsPaidActions)
        #expect(!AccessState.locked(.trialEnded).allowsPaidActions)
        #expect(!AccessState.locked(.refunded).allowsPaidActions)
    }

    // MARK: AC-21 — the owner flag

    @Test func ownerFlagUnlocksAHandInstalledBuild() {
        #expect(Self.state(owner: true) == .unlocked(.ownerBuild))
        #expect(Self.state(owner: true, appTransaction: .unverified) == .unlocked(.ownerBuild))
        let xcode = T.verified(original: T.start, signed: T.start, environment: .xcode)
        #expect(Self.state(owner: true, appTransaction: xcode) == .unlocked(.ownerBuild))
        #expect(Self.state(.purchased, owner: true) == .unlocked(.ownerBuild), "Settings says Developer Build")
    }

    /// The fence reads StoreKit's environment: a wrong mapping of
    /// `.production` would let a flagged App Store build stay unlocked.
    @Test func mapsStoreKitEnvironments() {
        typealias S = StoreKitAppTransactionSource
        #expect(S.environment(.production) == .production)
        #expect(S.environment(.sandbox) == .sandbox)
        #expect(S.environment(.xcode) == .xcode)
        #expect(S.environment(AppStore.Environment(rawValue: "Future")) == .other)
    }

    /// A build the App Store signed ignores the flag — a flagged build that
    /// reached TestFlight or the store still sells.
    @Test func ownerFlagNeverHoldsInAnAppStoreBuild() {
        let store = T.verified(original: T.start, signed: T.start, environment: .production)
        #expect(Self.state(owner: true, appTransaction: store) == .locked(.trialEnded))
        #expect(Self.state(.purchased, owner: true, appTransaction: store) == .unlocked(.purchased))
        #expect(!AccessRules.ownerFlagHolds(ownerBuild: true, appTransaction: store))
        // TestFlight reports `sandbox`: store-signed too.
        let testFlight = T.verified(original: T.start, signed: T.start, environment: .sandbox)
        #expect(!AccessRules.ownerFlagHolds(ownerBuild: true, appTransaction: testFlight))
        #expect(Self.state(owner: true, appTransaction: testFlight) == .locked(.trialEnded))
        let unknownEnvironment = T.verified(original: T.start, signed: T.start, environment: .other)
        #expect(!AccessRules.ownerFlagHolds(ownerBuild: true, appTransaction: unknownEnvironment))
        #expect(!AccessRules.ownerFlagHolds(ownerBuild: false, appTransaction: .unavailable))
    }

    // MARK: DEBUG -ShotDexEntitlement

    @Test func overrideWinsOverFlagAndPurchase() {
        #expect(Self.state(.purchased, owner: true, override: .expired) == .locked(.trialEnded),
                "Debug + expired locks like a real person (AC-21)")
        #expect(Self.state(override: .unlocked) == .unlocked(.debugOverride))
        #expect(Self.state(.purchased, trial: Self.inWeek, owner: true, override: .refunded) == .locked(.refunded),
                "the refund screenshots' state, whatever the real purchase and week (row 29i)")
        #expect(Self.state(.notPurchased, override: .refunded) == .locked(.refunded))
        #expect(Self.state(.purchased, trial: Self.inWeek, owner: true, override: .trial)
                == .trial(daysLeft: 5, endsAt: Self.ends))
    }

    /// `trial` on a week that is over gives a fresh week from now.
    @Test func trialOverrideAfterTheWeekStartsAFreshOne() {
        #expect(Self.state(override: .trial) == .trial(daysLeft: 7, endsAt: Self.now.addingTimeInterval(TrialClock.length)))
    }

    @Test func parsesTheLaunchArgument() {
        typealias O = EntitlementOverride
        #expect(O.parse(["app", "-ShotDexEntitlement", "expired"]) == .expired)
        #expect(O.parse(["app", "-ShotDexEntitlement", "trial"]) == .trial)
        #expect(O.parse(["app", "-ShotDexEntitlement", "unlocked"]) == .unlocked)
        #expect(O.parse(["app", "-ShotDexEntitlement", "refunded"]) == .refunded)
        #expect(O.parse(["app", "-ShotDexEntitlement"]) == nil, "no value")
        #expect(O.parse(["app", "-ShotDexEntitlement", "free"]) == nil, "not one of the cases")
        #expect(O.parse(["app"]) == nil)
        #expect(O.parse(["app", "-ShotDexEntitlement", "trial", "-ShotDexEntitlement", "expired"]) == .expired, "the last wins")
    }

    /// Outside DEBUG the override is never read; the test target is DEBUG,
    /// so this proves only the DEBUG half.
    @Test func ownerBuildInDebug() {
        #expect(OwnerBuild.isOwnerBuild, "Debug builds are owner builds")
        #expect(OwnerBuild.entitlementOverride(arguments: ["app", "-ShotDexEntitlement", "expired"]) == .expired)
    }
}

// MARK: - Fakes

/// A device clock the test sets.
final class TestDeviceClock: Sendable {
    private let value: OSAllocatedUnfairLock<Date>
    init(_ date: Date) { value = OSAllocatedUnfairLock(initialState: date) }
    var now: Date { value.withLock { $0 } }
    func set(_ date: Date) { value.withLock { $0 = date } }
}

/// The Keychain in memory. `failsWrites` stands for an unsigned build,
/// `unreadable` for a device not unlocked since boot.
final class MemoryTrialClockStorage: TrialClockStorage {
    private struct State {
        var record: TrialClockRecord?
        var saves = 0
        var failsWrites: Bool
        var unreadable: Bool
    }
    private let state: OSAllocatedUnfairLock<State>

    init(_ record: TrialClockRecord? = nil, failsWrites: Bool = false, unreadable: Bool = false) {
        state = OSAllocatedUnfairLock(initialState: State(record: record, failsWrites: failsWrites, unreadable: unreadable))
    }

    var record: TrialClockRecord? { state.withLock { $0.record } }
    var saves: Int { state.withLock { $0.saves } }
    func setFailsWrites(_ value: Bool) { state.withLock { $0.failsWrites = value } }
    func setUnreadable(_ value: Bool) { state.withLock { $0.unreadable = value } }

    func load() -> TrialClockLoad {
        state.withLock { state in
            if state.unreadable { return .unreadable }
            return state.record.map { .found($0) } ?? .missing
        }
    }

    func save(_ record: TrialClockRecord) -> Bool {
        state.withLock {
            guard !$0.failsWrites, !$0.unreadable else { return false }
            $0.record = record
            $0.saves += 1
            return true
        }
    }
}

/// `AppTransaction.shared` as a script: answers `reading`, optionally after a
/// gate opens.
final class ScriptedAppTransactionSource: AppTransactionSource {
    private let state: OSAllocatedUnfairLock<(reading: AppTransactionReading, reads: Int, finished: Int, gate: PurchaseTestGate?)>

    init(_ reading: AppTransactionReading, gate: PurchaseTestGate? = nil) {
        state = OSAllocatedUnfairLock(initialState: (reading, 0, 0, gate))
    }

    var reads: Int { state.withLock { $0.reads } }
    /// Reads that have answered.
    var finished: Int { state.withLock { $0.finished } }
    func answer(_ reading: AppTransactionReading) { state.withLock { $0.reading = reading } }

    func read() async -> AppTransactionReading {
        let gate = state.withLock { $0.reads += 1; return $0.gate }
        await gate?.wait()
        return state.withLock { $0.finished += 1; return $0.reading }
    }
}

// MARK: - AccessStore

@MainActor
final class AccessStoreTests {
    typealias T = TrialClockTests
    private var suites: [String] = []
    private var stores: [AccessStore] = []

    deinit {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    func purchases(_ script: ScriptedPurchaseClient.Script = .init()) -> PurchaseStore {
        let name = "AccessStoreTests.\(UUID().uuidString)"
        suites.append(name)
        let defaults = UserDefaults(suiteName: name)!
        // Read last launch as not bought, so the week alone decides; tests
        // that need another answer refresh from the script.
        defaults.set(PurchaseEntitlement.notPurchased.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        return PurchaseStore(client: ScriptedPurchaseClient(script), defaults: defaults)
    }

    func makeStore(purchases: PurchaseStore? = nil, storage: MemoryTrialClockStorage = .init(),
                   source: ScriptedAppTransactionSource = .init(.unavailable), clock: TestDeviceClock,
                   owner: Bool = false, override: EntitlementOverride? = nil,
                   readDeadline: Duration = .seconds(10)) -> AccessStore {
        let store = AccessStore(purchases: purchases ?? self.purchases(), storage: storage, appTransactions: source,
                                now: { clock.now }, calendar: T.calendar(), ownerBuild: owner, override: override,
                                readDeadline: readDeadline)
        stores.append(store)
        return store
    }

    /// First launch, offline: the week starts now and is written at once.
    @Test func firstLaunchStartsTheWeekAndWritesIt() async {
        let storage = MemoryTrialClockStorage()
        let clock = TestDeviceClock(T.date(2026, 12, 1, 9))
        let store = makeStore(storage: storage, clock: clock)
        #expect(storage.record == TrialClockRecord(start: clock.now, latestSeen: clock.now))
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 7))
        #expect(store.state == .trial(daysLeft: 7, endsAt: T.date(2026, 12, 8, 9)))
    }

    /// AC-13: the first launch was offline; `AppTransaction` arrives on
    /// `start()` with an earlier date, which wins and is kept.
    @Test func appTransactionMovesTheStartEarlier() async {
        let storage = MemoryTrialClockStorage()
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let source = ScriptedAppTransactionSource(T.account)
        let store = makeStore(storage: storage, source: source, clock: clock)
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 10, 15), daysLeft: 7))
        await store.refresh()
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 5))
        #expect(storage.record?.start == T.start)
    }

    /// AC-13: reinstalled with the Keychain kept and no `AppTransaction` —
    /// the same week.
    @Test func reinstallWithKeychainKept() async {
        let storage = MemoryTrialClockStorage(TrialClockRecord(start: T.start, latestSeen: T.date(2026, 12, 2)))
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(storage: storage, clock: clock)
        await store.refresh()
        #expect(store.state == .trial(daysLeft: 5, endsAt: T.date(2026, 12, 8, 9)))
    }

    /// AC-12 through the store: over at 09:01, still over after the device
    /// clock goes back to 12-05 — and after a relaunch, from the Keychain.
    @Test func clockRollbackKeepsTheWeekOver() async {
        let storage = MemoryTrialClockStorage()
        let clock = TestDeviceClock(T.date(2026, 12, 8, 8, 59))
        let source = ScriptedAppTransactionSource(T.account)
        let store = makeStore(storage: storage, source: source, clock: clock)
        await store.refresh()
        #expect(store.trial.isActive)
        clock.set(T.date(2026, 12, 8, 9, 1))
        store.refreshClock()
        #expect(store.state == .locked(.trialEnded))
        clock.set(T.date(2026, 12, 5))
        store.refreshClock()
        #expect(store.state == .locked(.trialEnded))
        // Relaunch, offline, clock still wound back.
        let relaunched = makeStore(storage: storage, clock: clock)
        #expect(relaunched.state == .locked(.trialEnded))
    }

    /// No `AppTransaction` at launch (offline, or a Mac build with no
    /// receipt): every refresh asks again until a verified one comes, then
    /// stops asking.
    @Test func noAppTransactionIsAskedAgainUntilVerified() async {
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let source = ScriptedAppTransactionSource(.unavailable)
        let store = makeStore(source: source, clock: clock)
        await store.refresh()
        await store.refresh()
        #expect(source.reads == 2)
        #expect(store.appTransaction == .unavailable)
        source.answer(.unverified)
        await store.refresh()
        #expect(store.appTransaction == .unverified)
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 10, 15), daysLeft: 7), "unverified moves nothing")
        // Unverified a moment ago: not asked again within a minute.
        source.answer(.unavailable)
        await store.refresh()
        #expect(source.reads == 3)
        #expect(store.appTransaction == .unverified, "a failed read does not replace unverified")
        clock.set(T.date(2026, 12, 3, 15, 2))
        await store.refresh()
        #expect(source.reads == 4)
        #expect(store.appTransaction == .unverified, "a failed read does not replace unverified")
        source.answer(T.account)
        clock.set(T.date(2026, 12, 3, 15, 4))
        await store.refresh()
        await store.refresh()
        #expect(source.reads == 5, "verified: no more reads")
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 5))
    }

    /// A gate's refresh while the launch read is out joins it: one read.
    @Test func concurrentRefreshesShareOneRead() async {
        let gate = PurchaseTestGate()
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let source = ScriptedAppTransactionSource(T.account, gate: gate)
        let store = makeStore(source: source, clock: clock)
        store.start()
        #expect(await eventually { source.reads == 1 })
        let second = Task { await store.refresh() }
        #expect(await eventually { store.joinedReads == 1 }, "the second refresh waits on the first read")
        gate.open()
        await second.value
        #expect(source.reads == 1)
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 5))
        store.stop()
    }

    /// A read whose launch was stopped is not applied.
    @Test func stopMidReadDoesNotApplyTheReading() async {
        let gate = PurchaseTestGate()
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let source = ScriptedAppTransactionSource(T.account, gate: gate)
        let store = makeStore(source: source, clock: clock)
        store.start()
        #expect(await eventually { source.reads == 1 })
        store.stop()
        gate.open()
        #expect(await eventually { source.finished == 1 })
        try? await Task.sleep(for: .milliseconds(50))   // the main-actor hop after the read
        #expect(store.appTransaction == .unavailable)
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 10, 15), daysLeft: 7))
        // A later refresh reads again.
        await store.refresh()
        #expect(source.reads == 2)
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 5))
    }

    /// Short visits add up: `flush()` (app to the background) writes the
    /// latest time seen even under `saveStep`, so winding the clock back
    /// before the next launch gives nothing back.
    @Test func flushKeepsAShortVisitAcrossLaunches() async {
        let storage = MemoryTrialClockStorage()
        let clock = TestDeviceClock(T.date(2026, 12, 8, 8, 58))
        let first = makeStore(storage: storage, clock: clock)
        let visitEnd = T.date(2026, 12, 8, 8, 59).addingTimeInterval(30)
        clock.set(visitEnd)
        first.refreshClock()
        #expect(storage.record?.latestSeen == T.date(2026, 12, 8, 8, 58), "under saveStep: not written yet")
        first.flush()
        #expect(storage.record?.latestSeen == visitEnd)
        // Next launch with the clock wound back: the stored time holds and
        // is not written back over.
        clock.set(T.date(2026, 12, 8, 8, 58))
        let savesBefore = storage.saves
        let second = makeStore(storage: storage, clock: clock)
        second.flush()
        #expect(storage.record?.latestSeen == visitEnd)
        #expect(storage.saves == savesBefore, "nothing new to write")
    }

    /// Before first unlock the Keychain cannot be read: nothing is written
    /// over the real record, and the record is used once it reads.
    @Test func unreadableKeychainIsNeverOverwritten() async {
        let real = TrialClockRecord(start: T.start, latestSeen: T.date(2026, 12, 2))
        let storage = MemoryTrialClockStorage(real, unreadable: true)
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(storage: storage, clock: clock)
        #expect(storage.record == real)
        #expect(storage.saves == 0)
        store.flush()
        #expect(storage.saves == 0, "no write while unreadable")
        storage.setUnreadable(false)
        store.refreshClock()
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 5), "the real start, not this launch")
    }

    /// A failed write is tried again after `saveStep` or on `flush()` — not
    /// on every read — and small steps meanwhile add up.
    @Test func failedWriteIsRetried() async {
        let storage = MemoryTrialClockStorage(failsWrites: true)
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(storage: storage, clock: clock)
        #expect(storage.record == nil)
        storage.setFailsWrites(false)
        clock.set(T.date(2026, 12, 3, 15, 1))
        store.refreshClock()
        #expect(storage.saves == 0, "not retried at once")
        clock.set(T.date(2026, 12, 3, 15, 5))
        store.refreshClock()
        #expect(storage.record == TrialClockRecord(start: T.date(2026, 12, 3, 15), latestSeen: T.date(2026, 12, 3, 15, 5)))
        #expect(storage.saves == 1)
        // A failure again, then flush writes at once.
        storage.setFailsWrites(true)
        clock.set(T.date(2026, 12, 3, 15, 10))
        store.refreshClock()
        storage.setFailsWrites(false)
        clock.set(T.date(2026, 12, 3, 15, 11))
        store.flush()
        #expect(storage.record?.latestSeen == T.date(2026, 12, 3, 15, 11))
    }

    /// The Keychain unreadable at launch, then empty: the launch's start is
    /// written once it answers.
    @Test func unreadableThenMissingWritesTheLaunch() async {
        let storage = MemoryTrialClockStorage(unreadable: true)
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(storage: storage, clock: clock)
        #expect(storage.saves == 0)
        storage.setUnreadable(false)
        clock.set(T.date(2026, 12, 3, 15, 1))
        store.refreshClock()
        #expect(storage.record == TrialClockRecord(start: T.date(2026, 12, 3, 15), latestSeen: T.date(2026, 12, 3, 15, 1)))
    }

    /// StoreKit that never answers: `refresh()` decides on what is known
    /// after the deadline, and the late answer still lands.
    @Test func refreshDoesNotHangOnStoreKit() async {
        let gate = PurchaseTestGate()
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let source = ScriptedAppTransactionSource(T.account, gate: gate)
        let store = makeStore(source: source, clock: clock, readDeadline: .milliseconds(50))
        await store.refresh()
        #expect(store.appTransaction == .unavailable)
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 10, 15), daysLeft: 7))
        gate.open()
        #expect(await eventually { store.appTransaction == T.account })
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 5))
        store.stop()
    }

    /// A refund during the week: still the week; once it ends, locked as
    /// refunded.
    @Test func revokedPurchaseDuringTheWeek() async {
        var script = ScriptedPurchaseClient.Script()
        script.history = [PurchaseEntitlementRulesTests.record(revoked: T.date(2026, 12, 2))]
        let purchaseStore = self.purchases(script)
        await purchaseStore.refreshEntitlement()
        #expect(purchaseStore.entitlement == .revoked)
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(purchases: purchaseStore, source: .init(T.account), clock: clock)
        await store.refresh()
        #expect(store.state == .trial(daysLeft: 5, endsAt: T.date(2026, 12, 8, 9)))
        clock.set(T.date(2026, 12, 9))
        store.refreshClock()
        #expect(store.state == .locked(.refunded))
    }

    /// A refund arriving while the app runs: back to the week while it
    /// lasts, `refunded` after.
    @Test func refundWhileRunning() async {
        var script = ScriptedPurchaseClient.Script()
        script.current = [PurchaseEntitlementRulesTests.record()]
        script.history = [PurchaseEntitlementRulesTests.record()]
        let client = ScriptedPurchaseClient(script)
        let name = "AccessStoreTests.\(UUID().uuidString)"
        suites.append(name)
        let purchaseStore = PurchaseStore(client: client, defaults: UserDefaults(suiteName: name)!)
        await purchaseStore.refreshEntitlement()
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(purchases: purchaseStore, source: .init(T.account), clock: clock)
        await store.refresh()
        #expect(store.state == .unlocked(.purchased))
        let refunded = PurchaseEntitlementRulesTests.record(revoked: T.date(2026, 12, 3))
        client.edit { $0.current = []; $0.history = [refunded] }
        await purchaseStore.refreshEntitlement()
        #expect(store.state == .trial(daysLeft: 5, endsAt: T.date(2026, 12, 8, 9)))
        clock.set(T.date(2026, 12, 9))
        store.refreshClock()
        #expect(store.state == .locked(.refunded))
        let owner = makeStore(purchases: purchaseStore, clock: clock, owner: true)
        #expect(owner.state == .unlocked(.ownerBuild), "the hand-installed build stays unlocked")
    }

    /// The state follows the purchase store: buying after the week unlocks.
    @Test func purchaseAfterTheWeekUnlocks() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.completed(PurchaseEntitlementRulesTests.record()))]
        let purchaseStore = self.purchases(script)
        await purchaseStore.refreshEntitlement()
        let clock = TestDeviceClock(T.date(2026, 12, 9))
        let store = makeStore(purchases: purchaseStore, source: .init(T.account), clock: clock)
        await store.refresh()
        #expect(store.state == .locked(.trialEnded))
        #expect(await purchaseStore.purchase())
        #expect(store.state == .unlocked(.purchased))
    }

    @Test func ownerBuildAndOverrideThroughTheStore() async {
        let clock = TestDeviceClock(T.date(2026, 12, 9))
        let handInstalled = makeStore(source: .init(.unavailable), clock: clock, owner: true)
        await handInstalled.refresh()
        #expect(handInstalled.state == .unlocked(.ownerBuild))
        let appStore = makeStore(source: .init(T.account), clock: clock, owner: true)
        await appStore.refresh()
        #expect(appStore.state == .locked(.trialEnded), "an App Store-signed build ignores the flag")
        let debugExpired = makeStore(source: .init(.unavailable), clock: clock, owner: true, override: .expired)
        #expect(debugExpired.state == .locked(.trialEnded))
    }

    /// A Keychain that refuses (an unsigned build) still runs the clock for
    /// this launch.
    @Test func keychainWriteFailureRunsFromMemory() async {
        let storage = MemoryTrialClockStorage(failsWrites: true)
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(storage: storage, source: .init(T.account), clock: clock)
        await store.refresh()
        #expect(storage.record == nil)
        #expect(store.trial == .active(endsAt: T.date(2026, 12, 8, 9), daysLeft: 5))
        clock.set(T.date(2026, 12, 9))
        store.refreshClock()
        clock.set(T.date(2026, 12, 4))
        store.refreshClock()
        #expect(store.state == .locked(.trialEnded), "the latest time seen holds in memory")
    }

    /// Reads between saves do not hit the Keychain each time.
    @Test func smallStepsAreNotWritten() async {
        let storage = MemoryTrialClockStorage()
        let clock = TestDeviceClock(T.date(2026, 12, 3, 15))
        let store = makeStore(storage: storage, clock: clock)
        #expect(storage.saves == 1)
        clock.set(T.date(2026, 12, 3, 15, 1))
        store.refreshClock()
        #expect(storage.saves == 1)
        clock.set(T.date(2026, 12, 3, 15, 6))
        store.refreshClock()
        #expect(storage.saves == 2)
    }
}

/// The live Keychain storage on the simulator: write, read back, replace.
struct KeychainTrialClockStorageTests {
    @Test func roundTripsAndReplaces() {
        let storage = KeychainTrialClockStorage(service: "com.hoangtuan.shotdex.trial.tests.\(UUID().uuidString)")
        defer { storage.remove() }
        #expect(storage.load() == .missing)
        let first = TrialClockRecord(start: TrialClockTests.start, latestSeen: TrialClockTests.date(2026, 12, 2))
        #expect(storage.save(first))
        #expect(storage.load() == .found(first))
        var second = first
        second.latestSeen = TrialClockTests.date(2026, 12, 4)
        #expect(storage.save(second), "an existing item is updated, not added twice")
        #expect(storage.load() == .found(second))
    }

    /// An item that does not decode never will: it reads as none and is
    /// written over.
    @Test func corruptItemReadsAsMissingAndIsReplaced() {
        let storage = KeychainTrialClockStorage(service: "com.hoangtuan.shotdex.trial.tests.\(UUID().uuidString)")
        defer { storage.remove() }
        storage.storeRaw(Data("not json".utf8))
        #expect(storage.load() == .missing)
        let record = TrialClockRecord(start: TrialClockTests.start, latestSeen: TrialClockTests.start)
        #expect(storage.save(record))
        #expect(storage.load() == .found(record))
    }
}
