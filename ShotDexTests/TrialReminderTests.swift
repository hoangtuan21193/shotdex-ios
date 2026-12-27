import Foundation
import Testing
@testable import ShotDex

/// FS-27 row 29h: the free week's two reminders (AC-29) — the day before in
/// the person's own time zone, once each, persisted — and the Onboarding
/// line with the product's price (AC-28).
@MainActor
final class TrialReminderTests {
    typealias T = TrialClockTests
    private var suites: [String] = []
    private var stores: [AccessStore] = []

    deinit {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    static let ends = T.date(2026, 12, 8, 9)
    static let la = TimeZone(identifier: "America/Los_Angeles")!
    static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    static let newYork = TimeZone(identifier: "America/New_York")!

    func defaults() -> UserDefaults {
        let name = "TrialReminderTests.\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    /// A week that began 2026-12-01 09:00 UTC (ends 12-08 09:00 UTC), read
    /// with a device clock at `clock` in `zone`.
    func makeStore(clock: TestDeviceClock, zone: TimeZone = T.utc, purchases: PurchaseStore? = nil,
                   override: EntitlementOverride? = nil, remindsUnderOverride: Bool = false,
                   _ script: ScriptedPurchaseClient.Script = .init()) -> AccessStore {
        let purchases = purchases ?? makePurchases(script)
        let storage = MemoryTrialClockStorage(TrialClockRecord(start: T.start, latestSeen: T.start))
        let store = AccessStore(purchases: purchases, storage: storage,
                                appTransactions: ScriptedAppTransactionSource(.unavailable),
                                now: { clock.now }, calendar: T.calendar(zone), ownerBuild: false,
                                override: override, remindsUnderOverride: remindsUnderOverride,
                                readDeadline: .seconds(5))
        stores.append(store)
        return store
    }

    func makePurchases(_ script: ScriptedPurchaseClient.Script = .init()) -> PurchaseStore {
        let defaults = defaults()
        defaults.set(PurchaseEntitlement.notPurchased.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        return PurchaseStore(client: ScriptedPurchaseClient(script), defaults: defaults)
    }

    /// The week's status at the instant `now`, as a device in `zone` reads it.
    static func status(at now: Date, in zone: TimeZone) -> TrialStatus {
        TrialClock.status(of: TrialClockRecord(start: T.start, latestSeen: now), calendar: T.calendar(zone))
    }

    static func state(at now: Date, in zone: TimeZone) -> AccessState {
        AccessRules.state(entitlement: .notPurchased, trial: status(at: now, in: zone), ownerBuild: false,
                          appTransaction: .unavailable, override: nil, now: now, calendar: T.calendar(zone))
    }

    // MARK: The rules

    @Test func whichStateIsDue() {
        let none = TrialReminderLog()
        #expect(TrialReminderRules.due(.trial(daysLeft: 1, endsAt: Self.ends), isChecked: true, log: none) == .endsTomorrow)
        #expect(TrialReminderRules.due(.locked(.trialEnded), isChecked: true, log: none) == .weekEnded)
        for quiet: AccessState in [.trial(daysLeft: 7, endsAt: Self.ends), .trial(daysLeft: 2, endsAt: Self.ends),
                                   .trial(daysLeft: 0, endsAt: Self.ends), .unlocked(.purchased),
                                   .unlocked(.ownerBuild), .unlocked(.debugOverride), .locked(.refunded), .checking] {
            #expect(TrialReminderRules.due(quiet, isChecked: true, log: none) == nil, "\(quiet)")
        }
    }

    /// A remembered answer may be stale (bought on another device): nothing
    /// until this launch read StoreKit.
    @Test func nothingBeforeThePurchaseIsRead() {
        #expect(TrialReminderRules.due(.trial(daysLeft: 1, endsAt: Self.ends), isChecked: false, log: .init()) == nil)
        #expect(TrialReminderRules.due(.locked(.trialEnded), isChecked: false, log: .init()) == nil)
    }

    @Test func eachIsShownOnce() {
        let banner = TrialReminderLog().marking(.endsTomorrow)
        #expect(TrialReminderRules.due(.trial(daysLeft: 1, endsAt: Self.ends), isChecked: true, log: banner) == nil)
        // The banner does not use up the sheet, nor the sheet the banner.
        #expect(TrialReminderRules.due(.locked(.trialEnded), isChecked: true, log: banner) == .weekEnded)
        let sheet = TrialReminderLog().marking(.weekEnded)
        #expect(TrialReminderRules.due(.locked(.trialEnded), isChecked: true, log: sheet) == nil)
        #expect(TrialReminderRules.due(.trial(daysLeft: 1, endsAt: Self.ends), isChecked: true, log: sheet) == .endsTomorrow)
    }

    // MARK: Time zones

    /// "Tomorrow" is the person's tomorrow: at one instant the week ends
    /// tomorrow in Tokyo and the day after in Los Angeles.
    @Test func dayBeforeIsInThePersonsZone() {
        let instant = T.date(2026, 12, 7, 2)   // LA 12-06 18:00, Tokyo 12-07 11:00
        #expect(Self.state(at: instant, in: Self.la) == .trial(daysLeft: 2, endsAt: Self.ends))
        #expect(Self.state(at: instant, in: Self.tokyo) == .trial(daysLeft: 1, endsAt: Self.ends))
        #expect(Self.state(at: instant, in: T.utc) == .trial(daysLeft: 1, endsAt: Self.ends))
        #expect(TrialReminderRules.due(Self.state(at: instant, in: Self.la), isChecked: true, log: .init()) == nil)
        #expect(TrialReminderRules.due(Self.state(at: instant, in: Self.tokyo), isChecked: true, log: .init())
                == .endsTomorrow)
        // Later the same day: Tokyo is on the last day ("ends today"), LA on
        // the day before.
        let later = T.date(2026, 12, 7, 16)   // LA 12-07 08:00, Tokyo 12-08 01:00
        #expect(Self.state(at: later, in: Self.tokyo) == .trial(daysLeft: 0, endsAt: Self.ends))
        #expect(TrialReminderRules.due(Self.state(at: later, in: Self.la), isChecked: true, log: .init())
                == .endsTomorrow)
        // The end is one instant everywhere.
        let after = Self.ends.addingTimeInterval(60)
        for zone in [Self.la, Self.tokyo, T.utc] {
            #expect(Self.state(at: after, in: zone) == .locked(.trialEnded))
        }
    }

    /// Shown in LA, then the person flies to Tokyo where it is still the day
    /// before: not again.
    @Test func travellingDoesNotRepeatIt() {
        var log = TrialReminderLog()
        let inLA = Self.state(at: T.date(2026, 12, 7, 16), in: Self.la)
        let due = TrialReminderRules.due(inLA, isChecked: true, log: log)
        #expect(due == .endsTomorrow)
        log = log.marking(.endsTomorrow)
        let inTokyo = Self.state(at: T.date(2026, 12, 7, 12), in: Self.tokyo)
        #expect(inTokyo == .trial(daysLeft: 1, endsAt: Self.ends))
        #expect(TrialReminderRules.due(inTokyo, isChecked: true, log: log) == nil)
    }

    /// Flying east past midnight skips the day at 1: no banner then, and
    /// the sheet still comes once the week is over.
    @Test func skippedDayGivesNoBannerButTheSheet() {
        let beforeFlight = Self.state(at: T.date(2026, 12, 7, 2), in: Self.la)   // 2 days
        let landed = Self.state(at: T.date(2026, 12, 7, 18), in: Self.tokyo)     // Tokyo 12-08 03:00 → 0
        #expect(beforeFlight == .trial(daysLeft: 2, endsAt: Self.ends))
        #expect(landed == .trial(daysLeft: 0, endsAt: Self.ends))
        #expect(TrialReminderRules.due(beforeFlight, isChecked: true, log: .init()) == nil)
        #expect(TrialReminderRules.due(landed, isChecked: true, log: .init()) == nil)
        let over = Self.state(at: T.date(2026, 12, 9), in: Self.tokyo)
        #expect(TrialReminderRules.due(over, isChecked: true, log: .init()) == .weekEnded)
    }

    /// A week across the end of daylight saving (New York, 2026-11-01): the
    /// day before is still the calendar day before the end instant.
    @Test func dayBeforeAcrossDaylightSaving() {
        let start = T.date(2026, 10, 29, 12, in: Self.newYork)
        let end = start.addingTimeInterval(TrialClock.length)       // 11-05 11:00 EST, 168 h later
        let calendar = T.calendar(Self.newYork)
        func status(_ now: Date) -> TrialStatus {
            TrialClock.status(of: TrialClockRecord(start: start, latestSeen: now), calendar: calendar)
        }
        #expect(calendar.component(.hour, from: end) == 11)
        #expect(status(T.date(2026, 11, 4, 8, in: Self.newYork)) == .active(endsAt: end, daysLeft: 1))
        #expect(status(T.date(2026, 11, 3, 23, in: Self.newYork)) == .active(endsAt: end, daysLeft: 2))
        #expect(status(T.date(2026, 11, 5, 0, 30, in: Self.newYork)) == .active(endsAt: end, daysLeft: 0))
        let now = T.date(2026, 11, 4, 8, in: Self.newYork)
        let state = AccessRules.state(entitlement: .notPurchased, trial: status(now), ownerBuild: false,
                                      appTransaction: .unavailable, override: nil, now: now, calendar: calendar)
        #expect(TrialReminderRules.due(state, isChecked: true, log: .init()) == .endsTomorrow)
    }

    /// Spring forward (New York, 2026-03-08): a 23-hour day inside the week.
    @Test func dayBeforeAcrossSpringForward() {
        let start = T.date(2026, 3, 5, 12, in: Self.newYork)
        let end = start.addingTimeInterval(TrialClock.length)       // 03-12 13:00 EDT
        let calendar = T.calendar(Self.newYork)
        let now = T.date(2026, 3, 11, 9, in: Self.newYork)
        let status = TrialClock.status(of: TrialClockRecord(start: start, latestSeen: now), calendar: calendar)
        #expect(calendar.component(.hour, from: end) == 13)
        #expect(status == .active(endsAt: end, daysLeft: 1))
    }

    // MARK: Through the store — once, persisted across launches

    @Test func bannerOnceThenSheetOnceAcrossLaunches() async {
        let defaults = defaults()
        let clock = TestDeviceClock(T.date(2026, 12, 7, 12))
        let first = makeStore(clock: clock)
        #expect(first.dueReminder(defaults: defaults) == nil)        // purchase not read yet
        await first.purchases.refreshEntitlement()
        #expect(first.dueReminder(defaults: defaults) == .endsTomorrow)
        first.markReminderShown(.endsTomorrow, defaults: defaults)
        #expect(first.dueReminder(defaults: defaults) == nil)

        // Opened again the same day: nothing.
        let second = makeStore(clock: clock)
        await second.purchases.refreshEntitlement()
        #expect(second.dueReminder(defaults: defaults) == nil)

        // The first open after the week: the sheet, once.
        clock.set(T.date(2026, 12, 8, 10))
        let third = makeStore(clock: clock)
        await third.purchases.refreshEntitlement()
        #expect(third.state == .locked(.trialEnded))
        #expect(third.dueReminder(defaults: defaults) == .weekEnded)
        third.markReminderShown(.weekEnded, defaults: defaults)
        #expect(Self.storedLog(defaults) == TrialReminderLog(hasShownEndsTomorrow: true, hasShownWeekEnded: true))

        let fourth = makeStore(clock: clock)
        await fourth.purchases.refreshEntitlement()
        #expect(fourth.dueReminder(defaults: defaults) == nil)
    }

    /// The day passes while the app is open: the wake-up re-reads the clock
    /// and the reminder is due without a relaunch.
    @Test func dueOnceTheDayTurnsWhileOpen() async {
        let defaults = defaults()
        let clock = TestDeviceClock(T.date(2026, 12, 6, 23))
        let store = makeStore(clock: clock)
        await store.purchases.refreshEntitlement()
        #expect(store.dueReminder(defaults: defaults) == nil)
        clock.set(T.date(2026, 12, 7, 0, 1))
        store.refreshClock()
        #expect(store.dueReminder(defaults: defaults) == .endsTomorrow)
    }

    @Test func noReminderForSomeoneWhoBought() async {
        let defaults = defaults()
        var script = ScriptedPurchaseClient.Script()
        script.current = [PurchaseEntitlementRulesTests.record(id: 1)]
        for now in [T.date(2026, 12, 7, 12), T.date(2026, 12, 9)] {
            let store = makeStore(clock: TestDeviceClock(now), script)
            await store.purchases.refreshEntitlement()
            #expect(store.state == .unlocked(.purchased))
            #expect(store.dueReminder(defaults: defaults) == nil)
        }
    }

    /// Refunded after the week: the refund banner speaks (AC-8), not an offer.
    @Test func noOfferAfterARefund() async {
        let defaults = defaults()
        var script = ScriptedPurchaseClient.Script()
        script.history = [PurchaseEntitlementRulesTests.record(id: 1, revoked: T.date(2026, 12, 5))]
        let store = makeStore(clock: TestDeviceClock(T.date(2026, 12, 9)), script)
        await store.purchases.refreshEntitlement()
        #expect(store.state == .locked(.refunded))
        #expect(store.dueReminder(defaults: defaults) == nil)
    }

    /// DEBUG `-ShotDexEntitlement`: no reminder (UI scripts that lock the app
    /// are not met by the sheet) unless `-ShotDexTrialReminders`.
    @Test func overrideRemindsOnlyWhenAsked() async {
        let defaults = defaults()
        let clock = TestDeviceClock(T.date(2026, 12, 3, 12))
        let quiet = makeStore(clock: clock, override: .expired)
        await quiet.purchases.refreshEntitlement()
        #expect(quiet.dueReminder(defaults: defaults) == nil)
        let asked = makeStore(clock: clock, override: .expired, remindsUnderOverride: true)
        await asked.purchases.refreshEntitlement()
        #expect(asked.dueReminder(defaults: defaults) == .weekEnded)
        let lastDay = makeStore(clock: clock, override: .endsTomorrow, remindsUnderOverride: true)
        await lastDay.purchases.refreshEntitlement()
        #expect(lastDay.dueReminder(defaults: defaults) == .endsTomorrow)
    }

    @Test func clearingTheLogArmsBothAgain() {
        let defaults = defaults()
        defaults.set(true, forKey: AccessStore.reminderEndsTomorrowKey)
        defaults.set(true, forKey: AccessStore.reminderWeekEndedKey)
        AccessStore.clearReminderLog(defaults)
        #expect(Self.storedLog(defaults) == TrialReminderLog())
    }

    /// `endsTomorrow` is the day before in every zone it is read in.
    @Test func endsTomorrowOverride() {
        #expect(EntitlementOverride.parse(["-ShotDexEntitlement", "endsTomorrow"]) == .endsTomorrow)
        for zone in [Self.la, Self.tokyo, T.utc] {
            let calendar = T.calendar(zone)
            for now in [T.date(2026, 12, 3, 0, 5, in: zone), T.date(2026, 12, 3, 23, 55, in: zone)] {
                let state = AccessRules.state(entitlement: .notPurchased, trial: .ended(endedAt: T.start),
                                              ownerBuild: true, appTransaction: .unavailable,
                                              override: .endsTomorrow, now: now, calendar: calendar)
                guard case .trial(let daysLeft, let endsAt) = state else {
                    Issue.record("\(state)")
                    continue
                }
                #expect(daysLeft == 1)
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                   to: calendar.startOfDay(for: endsAt)).day
                #expect(days == 1)
            }
        }
    }

    @Test func markingOneReminderLeavesTheOtherArmed() {
        let defaults = defaults()
        let store = makeStore(clock: TestDeviceClock(T.date(2026, 12, 7, 12)))
        store.markReminderShown(.endsTomorrow, defaults: defaults)
        #expect(Self.storedLog(defaults) == TrialReminderLog(hasShownEndsTomorrow: true, hasShownWeekEnded: false))
        store.markReminderShown(.weekEnded, defaults: defaults)
        store.markReminderShown(.weekEnded, defaults: defaults)
        #expect(Self.storedLog(defaults) == TrialReminderLog(hasShownEndsTomorrow: true, hasShownWeekEnded: true))
    }

    /// Asking is not showing: a reminder waiting for a quiet moment stays due.
    @Test func askingDoesNotUseItUp() async {
        let defaults = defaults()
        let store = makeStore(clock: TestDeviceClock(T.date(2026, 12, 7, 12)))
        await store.purchases.refreshEntitlement()
        for _ in 0..<3 { #expect(store.dueReminder(defaults: defaults) == .endsTomorrow) }
        #expect(Self.storedLog(defaults) == TrialReminderLog())
    }

    /// Winding the device clock back to the day before does not bring the
    /// banner back.
    @Test func clockWoundBackDoesNotRepeatTheBanner() async {
        let defaults = defaults()
        let clock = TestDeviceClock(T.date(2026, 12, 7, 12))
        let first = makeStore(clock: clock)
        await first.purchases.refreshEntitlement()
        first.markReminderShown(.endsTomorrow, defaults: defaults)
        // Back to the small hours of the same last day: still 1 day left,
        // so only the mark keeps it quiet.
        clock.set(T.date(2026, 12, 7, 1))
        let second = makeStore(clock: clock)
        await second.purchases.refreshEntitlement()
        #expect(second.state == .trial(daysLeft: 1, endsAt: Self.ends))
        await second.purchases.refreshEntitlement()
        #expect(second.dueReminder(defaults: defaults) == nil)
    }

    /// A gate's Unlock sheet after the week is the offer: it uses the
    /// reminder up. In the week it does not.
    @Test func gateSheetUsesUpTheOffer() async {
        let defaults = defaults()
        let inWeek = makeStore(clock: TestDeviceClock(T.date(2026, 12, 3)))
        await inWeek.purchases.refreshEntitlement()
        inWeek.unlockSheetShown(defaults: defaults)
        #expect(Self.storedLog(defaults) == TrialReminderLog())
        let over = makeStore(clock: TestDeviceClock(T.date(2026, 12, 9)))
        await over.purchases.refreshEntitlement()
        #expect(over.dueReminder(defaults: defaults) == .weekEnded)
        over.unlockSheetShown(defaults: defaults)
        #expect(over.dueReminder(defaults: defaults) == nil)
    }

    @Test func overrideEndsTomorrowIsQuietUnlessAsked() async {
        let defaults = defaults()
        for override: EntitlementOverride in [.endsTomorrow, .trial, .unlocked] {
            let store = makeStore(clock: TestDeviceClock(T.date(2026, 12, 3, 12)), override: override)
            await store.purchases.refreshEntitlement()
            #expect(store.dueReminder(defaults: defaults) == nil, "\(override)")
        }
        for override: EntitlementOverride in [.trial, .unlocked] {
            let store = makeStore(clock: TestDeviceClock(T.date(2026, 12, 3, 12)), override: override,
                                  remindsUnderOverride: true)
            await store.purchases.refreshEntitlement()
            #expect(store.dueReminder(defaults: defaults) == nil, "\(override)")
        }
        #expect(EntitlementOverride.parse(["-ShotDexEntitlement"]) == nil)
        #expect(EntitlementOverride.parse(["-ShotDexEntitlement", "EndsTomorrow"]) == nil)
    }

    @Test func remindersArgument() {
        #expect(OwnerBuild.remindsUnderOverride(arguments: ["-ShotDexTrialReminders"]))
        #expect(!OwnerBuild.remindsUnderOverride(arguments: []))
    }

    @Test func configuredProductArgument() {
        let args = [UnlockDemo.configuredProductArgument]
        #expect(UnlockDemo.product(.loading, arguments: args) == .available(UnlockDemo.configuredProduct))
        #expect(UnlockDemo.product(.available(Self.price), arguments: args) == .available(Self.price))
        #expect(UnlockDemo.product(.loading, arguments: []) == .loading)
    }

    @Test func reminderWords() {
        #expect(UnlockCopy.endsTomorrow == "Your free trial ends tomorrow.")
        #expect(UnlockCopy.onboarding(.price("$9.99"))
                == "7-day free trial. Then $9.99 once to keep saving, backing up and syncing — browsing and organizing stay free.")
        #expect(UnlockCopy.onboarding(.noPrice)
                == "7-day free trial. Then a one-time purchase to keep saving, backing up and syncing — browsing and organizing stay free.")
    }

    /// Only after the week, and only the offer: a sheet in the week or for
    /// an owner or a refund leaves both marks alone.
    @Test func unlockSheetShownOnlyMarksTheOfferAfterTheWeek() async {
        let defaults = defaults()
        var bought = ScriptedPurchaseClient.Script()
        bought.current = [PurchaseEntitlementRulesTests.record(id: 1)]
        var refunded = ScriptedPurchaseClient.Script()
        refunded.history = [PurchaseEntitlementRulesTests.record(id: 1, revoked: T.date(2026, 12, 5))]
        for (now, script) in [(T.date(2026, 12, 7, 12), ScriptedPurchaseClient.Script()),
                              (T.date(2026, 12, 9), bought), (T.date(2026, 12, 9), refunded)] {
            let store = makeStore(clock: TestDeviceClock(now), script)
            await store.purchases.refreshEntitlement()
            store.unlockSheetShown(defaults: defaults)
            #expect(Self.storedLog(defaults) == TrialReminderLog(), "\(store.state)")
        }
    }

    /// Bought after the banner: nothing more.
    @Test func boughtAfterTheBanner() async {
        let defaults = defaults()
        let clock = TestDeviceClock(T.date(2026, 12, 7, 12))
        let client = ScriptedPurchaseClient(.init())
        let purchases = PurchaseStore(client: client, defaults: self.defaults())
        let store = makeStore(clock: clock, purchases: purchases)
        await store.purchases.refreshEntitlement()
        store.markReminderShown(.endsTomorrow, defaults: defaults)
        client.edit { $0.current = [PurchaseEntitlementRulesTests.record(id: 1)] }
        await store.purchases.refreshEntitlement()
        clock.set(T.date(2026, 12, 9))
        store.refreshClock()
        #expect(store.state == .unlocked(.purchased))
        #expect(store.dueReminder(defaults: defaults) == nil)
    }

    /// Known limit: StoreKit's entitlement read has no error channel, so an
    /// offline read that finds nothing counts as "read, not owned" — the
    /// offer can reach someone who bought on another device and opens
    /// ShotDex offline after the week (FS-27 §5, accepted).
    @Test func emptyReadCountsAsChecked() async {
        let defaults = defaults()
        let store = makeStore(clock: TestDeviceClock(T.date(2026, 12, 9)))
        await store.purchases.refreshEntitlement()
        #expect(store.purchases.hasCheckedEntitlement)
        #expect(store.dueReminder(defaults: defaults) == .weekEnded)
    }

    /// The marks are persisted: renaming a key re-arms every device.
    @Test func persistedKeys() {
        #expect(AccessStore.reminderEndsTomorrowKey == "purchase.reminder.endsTomorrowShown")
        #expect(AccessStore.reminderWeekEndedKey == "purchase.reminder.weekEndedShown")
    }

    @Test func dueOnlyOnTheDayBefore() {
        for (days, expected) in [(-1, nil), (0, nil), (1, TrialReminder.endsTomorrow), (2, nil), (7, nil)] as [(Int, TrialReminder?)] {
            #expect(TrialReminderRules.due(.trial(daysLeft: days, endsAt: Self.ends), isChecked: true, log: .init())
                    == expected, "\(days)")
        }
    }

    static func storedLog(_ defaults: UserDefaults) -> TrialReminderLog {
        AccessStore.reminderLog(defaults)
    }

    // MARK: AC-28 — the Onboarding line

    static let price = PurchaseProductInfo(id: PurchaseProduct.unlockID, displayName: "ShotDex Unlock",
                                           displayPrice: "$12.99", price: 12.99)

    @Test func onboardingLineTakesThePriceFromTheProduct() {
        let trial = AccessState.trial(daysLeft: 7, endsAt: Self.ends)
        #expect(OnboardingPurchaseLine.line(for: trial, product: .available(Self.price)) == .price("$12.99"))
        let words = UnlockCopy.onboarding(.price("$12.99"))
        #expect(words.contains("$12.99"))
        #expect(!words.contains("$9.99"))
        #expect(words.hasPrefix("7-day free trial."))
    }

    @Test func onboardingLineWithoutAPrice() {
        let trial = AccessState.trial(daysLeft: 7, endsAt: Self.ends)
        #expect(OnboardingPurchaseLine.line(for: trial, product: .loading) == .noPrice)
        #expect(OnboardingPurchaseLine.line(for: trial, product: .unavailable(.network)) == .noPrice)
        #expect(OnboardingPurchaseLine.line(for: trial, product: .unavailable(.productUnavailable)) == .noPrice)
        let words = UnlockCopy.onboarding(.noPrice)
        #expect(words.contains("a one-time purchase"))
        #expect(!words.contains("$"))
    }

    /// Only said when true: not to an owner, not after the week, not while
    /// the purchase is unread. The owner build shows what a customer sees.
    @Test func onboardingLineOnlyWhenTrue() {
        let product = PurchaseProductState.available(Self.price)
        for state: AccessState in [.unlocked(.purchased), .locked(.trialEnded), .locked(.refunded), .checking] {
            #expect(OnboardingPurchaseLine.line(for: state, product: product) == nil, "\(state)")
        }
        #expect(OnboardingPurchaseLine.line(for: .unlocked(.ownerBuild), product: product) == .price("$12.99"))
        #expect(OnboardingPurchaseLine.line(for: .unlocked(.debugOverride), product: .loading) == .noPrice)
    }

    /// Mid-week (a reinstall, a second device) "7-day free trial" is untrue.
    @Test func onboardingLineOnlyForAFreshWeek() {
        let product = PurchaseProductState.available(Self.price)
        #expect(OnboardingPurchaseLine.line(for: .trial(daysLeft: 7, endsAt: Self.ends), product: product) == .price("$12.99"))
        #expect(OnboardingPurchaseLine.fullWeekDays == 7)
        for days in [6, 1, 0] {
            #expect(OnboardingPurchaseLine.line(for: .trial(daysLeft: days, endsAt: Self.ends), product: product) == nil, "\(days)")
        }
        let blank = PurchaseProductInfo(id: PurchaseProduct.unlockID, displayName: "x", displayPrice: "", price: 0)
        #expect(OnboardingPurchaseLine.line(for: .trial(daysLeft: 7, endsAt: Self.ends), product: .available(blank)) == .noPrice)
    }

    // MARK: Pacing (row 29k: one wait for iOS and the Mac)

    /// A scripted run: `idle` answers each `isIdle` in turn (the last one
    /// repeats), `shows` each `show`; every sleep is recorded, none waits.
    final class PacingScript {
        var idle: [Bool]
        var shows: [Bool]
        var due: TrialReminder? = .endsTomorrow
        var sleeps: [Duration] = []
        var shown: [TrialReminder] = []
        var idleAsks = 0
        /// Sleeps after which the next one throws, as a cancelled task's does.
        var sleepsBeforeCancel = 50

        init(idle: [Bool], shows: [Bool] = [true]) {
            self.idle = idle
            self.shows = shows
        }

        func isIdle() -> Bool {
            defer { idleAsks += 1 }
            return idle[min(idleAsks, idle.count - 1)]
        }

        func show(_ reminder: TrialReminder) -> Bool {
            shown.append(reminder)
            let stuck = shows[min(shown.count - 1, shows.count - 1)]
            if stuck { due = nil }
            return stuck
        }

        func sleep(_ duration: Duration) throws {
            if sleeps.count >= sleepsBeforeCancel { throw CancellationError() }
            sleeps.append(duration)
        }

        func run() async {
            await TrialReminderPacing.run(due: { self.due }, isIdle: { self.isIdle() },
                                          show: { self.show($0) }, sleep: { try self.sleep($0) })
        }
    }

    /// Quiet, then still quiet after the settle: shown once, then it stops.
    @Test func pacingShowsAfterTheSettleWhenStillQuiet() async {
        let script = PacingScript(idle: [true])
        await script.run()
        #expect(script.shown == [.endsTomorrow])
        #expect(script.sleeps == [TrialReminderPacing.settle])
    }

    /// Busy at first: it looks again every `idleCheck` and never shows
    /// while busy; quiet later → settle → shown.
    @Test func pacingWaitsWhileBusy() async {
        let script = PacingScript(idle: [false, false, true])
        await script.run()
        #expect(script.shown == [.endsTomorrow])
        #expect(script.sleeps == [TrialReminderPacing.idleCheck, TrialReminderPacing.idleCheck,
                                  TrialReminderPacing.settle])
    }

    /// Quiet, then busy again by the end of the settle (a sheet opened, the
    /// window went to the back): not shown that time.
    @Test func pacingDoesNotShowWhenBusyAfterTheSettle() async {
        let script = PacingScript(idle: [true, false, true])
        await script.run()
        #expect(script.shown == [.endsTomorrow])
        #expect(script.sleeps == [TrialReminderPacing.settle, TrialReminderPacing.idleCheck,
                                  TrialReminderPacing.settle])
        #expect(script.idleAsks == 4)
    }

    /// A banner that another replaced did not stick: still due, tried again.
    @Test func pacingRetriesAReminderThatDidNotStick() async {
        let script = PacingScript(idle: [true], shows: [false, true])
        await script.run()
        #expect(script.shown == [.endsTomorrow, .endsTomorrow])
    }

    /// Nothing due: no wait at all, nothing shown.
    @Test func pacingDoesNothingWhenNothingIsDue() async {
        let script = PacingScript(idle: [true])
        script.due = nil
        await script.run()
        #expect(script.shown.isEmpty)
        #expect(script.sleeps.isEmpty)
        #expect(script.idleAsks == 0)
    }

    /// Cancelled (the window went to the back, the state changed): returns
    /// without showing — the reminder stays due for the next run.
    @Test func pacingStopsWhenCancelled() async {
        let script = PacingScript(idle: [false])
        script.sleepsBeforeCancel = 3
        await script.run()
        #expect(script.shown.isEmpty)
        #expect(script.due == .endsTomorrow)
        #expect(script.sleeps.count == 3)
    }

    /// Due no longer by the end of the settle (another window showed it, or
    /// the purchase landed): not shown.
    @Test func pacingDropsAReminderNoLongerDueAfterTheSettle() async {
        let script = PacingScript(idle: [true])
        var asks = 0
        await TrialReminderPacing.run(due: { asks += 1; return asks == 1 ? .weekEnded : nil },
                                      isIdle: { script.isIdle() }, show: { script.show($0) },
                                      sleep: { try script.sleep($0) })
        #expect(script.shown.isEmpty)
    }

    /// Both platforms' timings (FS-27 §5): looks every 2 s, quiet 1.5 s first.
    @Test func pacingTimings() {
        #expect(TrialReminderPacing.idleCheck == .seconds(2))
        #expect(TrialReminderPacing.settle == .milliseconds(1500))
    }

    /// `show` throws (its hold is cancelled mid-wait): the run ends, no
    /// retry, no further wait.
    @Test func pacingStopsWhenShowThrows() async {
        let script = PacingScript(idle: [true])
        await TrialReminderPacing.run(due: { script.due }, isIdle: { script.isIdle() },
                                      show: { reminder in
                                          script.shown.append(reminder)
                                          throw CancellationError()
                                      },
                                      sleep: { try script.sleep($0) })
        #expect(script.shown == [.endsTomorrow])
        #expect(script.sleeps == [TrialReminderPacing.settle])
        #expect(script.due == .endsTomorrow)
    }

    /// Cancelled during the settle itself, though quiet: never shown.
    @Test func pacingStopsWhenCancelledDuringTheSettle() async {
        let script = PacingScript(idle: [true])
        script.sleepsBeforeCancel = 0
        await script.run()
        #expect(script.shown.isEmpty)
        #expect(script.sleeps.isEmpty)
        #expect(script.due == .endsTomorrow)
    }

    /// What is shown is what is due after the settle (the week ended
    /// meanwhile), not what was due when the wait began.
    @Test func pacingShowsWhatIsDueAfterTheSettle() async {
        let script = PacingScript(idle: [true])
        var asks = 0
        await TrialReminderPacing.run(due: {
                                          asks += 1
                                          guard script.shown.isEmpty else { return nil }
                                          return asks == 1 ? .endsTomorrow : .weekEnded
                                      },
                                      isIdle: { script.isIdle() }, show: { script.show($0) },
                                      sleep: { try script.sleep($0) })
        #expect(script.shown == [.weekEnded])
    }

    /// A reminder that did not stick: wait `idleCheck`, settle again, retry.
    @Test func pacingRetryWaitsBeforeTryingAgain() async {
        let script = PacingScript(idle: [true], shows: [false, true])
        await script.run()
        #expect(script.sleeps == [TrialReminderPacing.settle, TrialReminderPacing.idleCheck,
                                  TrialReminderPacing.settle])
    }

    /// The default sleep is the real one: cancelling the task ends the loop.
    @Test(.timeLimit(.minutes(1))) func pacingEndsWhenTheRealTaskIsCancelled() async {
        let task = Task { @MainActor in
            await TrialReminderPacing.run(due: { .endsTomorrow }, isIdle: { false },
                                          show: { _ in Issue.record("shown while busy"); return true })
        }
        task.cancel()
        await task.value
    }
}
