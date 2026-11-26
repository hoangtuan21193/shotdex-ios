import Foundation
import Observation
import os

/// The free week plus ShotDex Unlock plus the owner flag, as one
/// `AccessState` (FS-27 §5) — what the gate table (row 29e), the Settings row
/// and the reminders read. Built by the composition root next to
/// `PurchaseStore`; `start()` at launch, `refreshClock()` when the app comes
/// forward, `flush()` when it goes away.
///
/// The rules are pure (`TrialClock`, `AccessRules` in Domain); this keeps the
/// Keychain record, reads `AppTransaction` once it can, and re-reads the
/// clock when asked.
///
/// Keychain calls run on the main actor: one small item, read once at launch
/// (the first frame needs it) and written at most every
/// `TrialClock.saveStep`, when the week ends and when the app goes away.
@MainActor
@Observable
final class AccessStore {
    @ObservationIgnored let purchases: PurchaseStore
    private(set) var trial: TrialStatus
    private(set) var appTransaction: AppTransactionReading = .unavailable

    /// The clock as this launch knows it.
    @ObservationIgnored private var record: TrialClockRecord
    /// What the Keychain holds, as far as this launch knows: nil until a read
    /// or a write succeeded. Saves are measured against it, so a failed write
    /// is retried and small steps add up.
    @ObservationIgnored private var persisted: TrialClockRecord?
    /// The Keychain answered (`found` or `missing`). Until then nothing is
    /// written — an unreadable item may be a real, earlier week.
    @ObservationIgnored private var hasReadStorage = false
    @ObservationIgnored private let storage: any TrialClockStorage
    @ObservationIgnored private let appTransactions: any AppTransactionSource
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let ownerBuild: Bool
    @ObservationIgnored private let override: EntitlementOverride?
    /// DEBUG `-ShotDexTrialReminders`: reminders run under `override` too.
    @ObservationIgnored private let remindsUnderOverride: Bool
    /// The read of `AppTransaction` in flight. It applies its own answer
    /// when it lands, so a refresh that stopped waiting still gets it.
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var readGeneration = 0
    /// When an unverified answer last came in: asking again cannot change
    /// it soon (an Xcode build), so it is asked at most once a minute.
    @ObservationIgnored private var lastUnverifiedRead: Date?
    /// When a Keychain write last failed: retried after `saveStep`, or on
    /// `flush()`, not on every read.
    @ObservationIgnored private var lastFailedSave: Date?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    /// Re-reads the clock at the next midnight or the end of the week, while
    /// the app is open (Settings row, reminders).
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private let wakesAtDayChanges: Bool
    /// How long `refresh()` waits for `AppTransaction` before deciding on
    /// what is known — a gate never hangs on StoreKit.
    @ObservationIgnored private let readDeadline: Duration
    /// The actions whose tap gate is out (`runPaid`): a second tap on the
    /// same action meanwhile does nothing, so one import, keep or upload
    /// never starts twice; other actions are not held up (row 29g).
    @ObservationIgnored var askingForTap: Set<PaidAction> = []
    /// Tests only: how many refreshes joined a read already out.
    @ObservationIgnored private(set) var joinedReads = 0

    init(purchases: PurchaseStore, storage: any TrialClockStorage, appTransactions: any AppTransactionSource,
         now: @escaping @Sendable () -> Date = { Date() }, calendar: Calendar = .autoupdatingCurrent,
         ownerBuild: Bool, override: EntitlementOverride? = nil, remindsUnderOverride: Bool = false,
         readDeadline: Duration = .seconds(3), wakesAtDayChanges: Bool = false) {
        self.remindsUnderOverride = remindsUnderOverride
        self.purchases = purchases
        self.readDeadline = readDeadline
        self.wakesAtDayChanges = wakesAtDayChanges
        self.storage = storage
        self.appTransactions = appTransactions
        self.now = now
        self.calendar = calendar
        self.ownerBuild = ownerBuild
        self.override = override
        let deviceNow = now()
        record = TrialClockRecord(start: deviceNow, latestSeen: deviceNow)
        trial = TrialClock.status(of: record, calendar: calendar)
        // The first frame: the Keychain alone (or this launch as the start).
        refreshClock()
    }

    /// `override`: DEBUG `-ShotDexEntitlement`; the Mac helper, which
    /// launchd starts with no such argument, passes the app's.
    static func live(purchases: PurchaseStore,
                     override: EntitlementOverride? = OwnerBuild.entitlementOverride()) -> AccessStore {
        let remindsUnderOverride = OwnerBuild.remindsUnderOverride()
        if remindsUnderOverride { clearReminderLog() }
        return AccessStore(purchases: purchases, storage: KeychainTrialClockStorage(),
                           appTransactions: StoreKitAppTransactionSource(),
                           ownerBuild: OwnerBuild.isOwnerBuild, override: override,
                           remindsUnderOverride: remindsUnderOverride, wakesAtDayChanges: true)
    }

    var state: AccessState {
        AccessRules.state(entitlement: purchases.entitlement, trial: trial, ownerBuild: ownerBuild,
                          appTransaction: appTransaction, override: override,
                          now: record.latestSeen, calendar: calendar)
    }

    /// The gate every paid action asks (FS-27 §5, AC-14): reads the clock,
    /// and when the purchase is still unread this launch, reads it before
    /// deciding — the sheet never opens for someone who may own ShotDex
    /// Unlock. The gate table itself is `PaidAction` / `PurchaseGate`.
    func decide(_ action: PaidAction) async -> GateDecision {
        await refresh()
        // Not read from StoreKit yet this launch: the remembered answer is
        // not proof either way — bought on another device since, or refunded
        // while the app was closed. Read it, waiting at most `readDeadline`.
        if !purchases.hasCheckedEntitlement {
            let purchases = self.purchases
            await Self.wait(for: Task { await purchases.refreshEntitlement() }, atMost: readDeadline)
        }
        // Still `.checking` (the read did not answer in time): the sheet,
        // not a gate that never answers.
        return PurchaseGate.decideAfterCheck(action, state: state)
    }

    nonisolated static let refundNoticeShownKey = "purchase.refundNoticeShown"

    /// True once per refund (AC-8): the caller shows `UnlockCopy.refunded`.
    /// A purchase afterwards arms it again.
    func takeRefundNotice(defaults: UserDefaults = .standard) -> Bool {
        // A remembered `revoked` is not proof: wait for this launch's read.
        guard purchases.hasCheckedEntitlement else { return false }
        let shown = defaults.bool(forKey: Self.refundNoticeShownKey)
        let current = state
        let updated = RefundNotice.shownFlag(after: current, alreadyShown: shown)
        if updated != shown { defaults.set(updated, forKey: Self.refundNoticeShownKey) }
        return RefundNotice.shouldShow(current, alreadyShown: shown)
    }

    // MARK: Reminders (row 29h, AC-29)

    nonisolated static let reminderEndsTomorrowKey = "purchase.reminder.endsTomorrowShown"
    nonisolated static let reminderWeekEndedKey = "purchase.reminder.weekEndedShown"

    /// The reminder due now (FS-27 §5), not yet marked shown: the caller
    /// waits until the person is not in the middle of something, then calls
    /// `markReminderShown` as it shows it — so a reminder is never used up
    /// unseen. Nil under the DEBUG override unless `-ShotDexTrialReminders`.
    func dueReminder(defaults: UserDefaults = .standard) -> TrialReminder? {
        if override != nil, !remindsUnderOverride { return nil }
        return TrialReminderRules.due(state, isChecked: purchases.hasCheckedEntitlement,
                                      log: Self.reminderLog(defaults))
    }

    /// Never shown again on this device.
    func markReminderShown(_ reminder: TrialReminder, defaults: UserDefaults = .standard) {
        let log = Self.reminderLog(defaults).marking(reminder)
        defaults.set(log.hasShownEndsTomorrow, forKey: Self.reminderEndsTomorrowKey)
        defaults.set(log.hasShownWeekEnded, forKey: Self.reminderWeekEndedKey)
    }

    /// An Unlock sheet is on screen: after the week it already says what the
    /// offer sheet would, so the offer is used up (no second sheet once a
    /// gate's sheet closes).
    func unlockSheetShown(defaults: UserDefaults = .standard) {
        if state == .locked(.trialEnded) { markReminderShown(.weekEnded, defaults: defaults) }
    }

    nonisolated static func reminderLog(_ defaults: UserDefaults) -> TrialReminderLog {
        TrialReminderLog(hasShownEndsTomorrow: defaults.bool(forKey: reminderEndsTomorrowKey),
                         hasShownWeekEnded: defaults.bool(forKey: reminderWeekEndedKey))
    }

    nonisolated static func clearReminderLog(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: reminderEndsTomorrowKey)
        defaults.removeObject(forKey: reminderWeekEndedKey)
    }

    /// Reads `AppTransaction` and moves the clock with it. Calling it again
    /// does nothing.
    func start() {
        guard startTask == nil else { return }
        startTask = Task { [weak self] in
            await self?.refresh()
        }
    }

    /// Tests only: drops the read in flight (StoreKit still finishes it; its
    /// answer is not applied) and the wake-up.
    func stop() {
        startTask?.cancel()
        startTask = nil
        readTask?.cancel()
        readTask = nil
        readGeneration += 1
        wakeTask?.cancel()
        wakeTask = nil
    }

    /// Re-reads `AppTransaction` while no verified one is known (offline at
    /// launch, AC-13), waiting at most `readDeadline`, then the clock. Gates
    /// call it before deciding.
    func refresh() async {
        if let task = readOrJoin() {
            await Self.wait(for: task, atMost: readDeadline)
        }
        refreshClock()
    }

    /// Returns when `task` ends or `deadline` passes, whichever is first. Not
    /// a task group: a group waits for every child, and StoreKit's read does
    /// not stop when cancelled. The read goes on and applies itself.
    private static func wait(for task: Task<Void, Never>, atMost deadline: Duration) async {
        let resumed = OSAllocatedUnfairLock(initialState: false)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let finish: @Sendable () -> Void = {
                if resumed.withLock({ done in defer { done = true }; return !done }) { continuation.resume() }
            }
            Task {
                await task.value
                finish()
            }
            Task {
                try? await Task.sleep(for: deadline)
                finish()
            }
        }
    }

    /// The read to wait on: the one in flight, a new one, or nil when there
    /// is nothing to ask (verified already, or unverified a moment ago).
    private func readOrJoin() -> Task<Void, Never>? {
        guard appTransaction.snapshot == nil else { return nil }
        if let readTask {
            joinedReads += 1
            return readTask
        }
        if appTransaction == .unverified, let last = lastUnverifiedRead,
           now().timeIntervalSince(last) < 60, now() >= last { return nil }
        readGeneration += 1
        let generation = readGeneration
        let source = appTransactions
        let task = Task { [weak self] in
            let reading = await source.read()
            self?.apply(reading, generation: generation)
        }
        readTask = task
        return task
    }

    private func apply(_ reading: AppTransactionReading, generation: Int) {
        // `stop()` dropped this read, or a newer one is out.
        guard generation == readGeneration else { return }
        readTask = nil
        if reading == .unverified { lastUnverifiedRead = now() }
        // A verified answer already in wins; an unverified one is not
        // replaced by a failed read.
        let downgrades = reading == .unavailable && appTransaction == .unverified
        if appTransaction.snapshot == nil, !downgrades, reading != appTransaction {
            appTransaction = reading
            refreshClock()
        }
    }

    /// Moves the clock to the device's time (never back) and writes the
    /// Keychain when that matters.
    func refreshClock() {
        if !hasReadStorage {
            switch storage.load() {
            case .found(let stored):
                hasReadStorage = true
                persisted = stored
                // The start in memory was only this launch's placeholder; the
                // latest time it saw still counts.
                record = TrialClockRecord(start: stored.start, latestSeen: max(stored.latestSeen, record.latestSeen))
            case .missing:
                hasReadStorage = true
            case .unreadable:
                break
            }
        }
        let advanced = TrialClock.advance(record, appTransaction: appTransaction, deviceNow: now())
        record = advanced
        let retryWaits = lastFailedSave.map { abs(now().timeIntervalSince($0)) < TrialClock.saveStep } ?? false
        if hasReadStorage, !retryWaits, TrialClock.needsSave(old: persisted, new: advanced) {
            save(advanced)
        }
        let status = TrialClock.status(of: advanced, calendar: calendar)
        if status != trial { trial = status }
        scheduleWake()
    }

    /// Sleeps until the next midnight or the end of the week, whichever is
    /// first, then reads the clock again (which schedules the next one).
    private func scheduleWake() {
        guard wakesAtDayChanges else { return }
        wakeTask?.cancel()
        guard case .active(let endsAt, _) = trial else { wakeTask = nil; return }
        let deviceNow = now()
        let midnight = calendar.nextDate(after: deviceNow, matching: DateComponents(hour: 0, minute: 0),
                                         matchingPolicy: .nextTime) ?? endsAt
        let wake = min(midnight, endsAt)
        let delay = max(1, wake.timeIntervalSince(deviceNow) + 1)
        wakeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.refreshClock()
        }
    }

    /// Writes what this launch saw, however small the step — called when the
    /// app goes to the background, so a session shorter than `saveStep` still
    /// counts after the device clock is wound back.
    func flush() {
        refreshClock()
        if hasReadStorage, persisted != record { save(record) }
    }

    private func save(_ value: TrialClockRecord) {
        if storage.save(value) {
            persisted = value
            lastFailedSave = nil
        } else {
            lastFailedSave = now()
        }
    }

}
