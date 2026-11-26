import Foundation

/// The two reminders of the free week (FS-27 §5 "Nhắc", AC-29): one banner
/// the day before it ends, one `offer` sheet on the first open after it
/// ended. Each at most once, ever; nothing else nags.
enum TrialReminder: Sendable, Equatable {
    /// `Your free trial ends tomorrow.` — the week's last full day ahead.
    case endsTomorrow
    /// The Unlock sheet in its `offer` state (`UnlockPrompt.reminder`).
    case weekEnded
}

/// Which reminders were already shown on this device (kept in
/// `UserDefaults` by `AccessStore`).
struct TrialReminderLog: Sendable, Equatable {
    var hasShownEndsTomorrow = false
    var hasShownWeekEnded = false

    func marking(_ reminder: TrialReminder) -> TrialReminderLog {
        var log = self
        switch reminder {
        case .endsTomorrow: log.hasShownEndsTomorrow = true
        case .weekEnded: log.hasShownWeekEnded = true
        }
        return log
    }
}

enum TrialReminderRules {
    /// The reminder due now, or nil.
    ///
    /// - `isChecked`: the purchase was read from StoreKit this launch. A
    ///   remembered answer may be stale — bought on another device since —
    ///   so nobody who owns ShotDex Unlock is reminded to buy it.
    /// - `endsTomorrow`: `daysLeft` is calendar days in the person's time
    ///   zone (`TrialClock.status`), so "tomorrow" is their tomorrow. Flying
    ///   east across midnight can turn 2 into 0 with no day at 1: then there
    ///   is no banner, only the sheet once the week is over.
    /// - `weekEnded`: only `.locked(.trialEnded)` — a refund has its own
    ///   banner (AC-8) and is not an offer to buy again.
    static func due(_ state: AccessState, isChecked: Bool, log: TrialReminderLog) -> TrialReminder? {
        guard isChecked else { return nil }
        switch state {
        case .trial(let daysLeft, _) where daysLeft == 1:
            return log.hasShownEndsTomorrow ? nil : .endsTomorrow
        case .locked(.trialEnded):
            return log.hasShownWeekEnded ? nil : .weekEnded
        case .trial, .unlocked, .locked(.refunded), .checking:
            return nil
        }
    }
}

/// The line under Onboarding's Continue (FS-27 §6, AC-28): what the free
/// week is and what it costs after, with the price from the product.
enum OnboardingPurchaseLine: Sendable, Equatable {
    /// `7-day free trial. Then $9.99 once to keep saving…`
    case price(String)
    /// The price is not loaded (offline, no product): `… Then a one-time
    /// purchase …`.
    case noPrice

    /// Nil when the line would be untrue: ShotDex Unlock is already owned
    /// (a reinstall that restored it), the week is under way already (a
    /// reinstall or a second device mid-week — Settings says the days left)
    /// or over (the reminder sheet says what is locked), or the purchase is
    /// still being read after the week. The owner build and the DEBUG
    /// override show what a customer sees. Decided from the first frame (the
    /// week comes from the Keychain), so Continue does not move under a thumb
    /// when the StoreKit read lands.
    static func line(for state: AccessState, product: PurchaseProductState) -> OnboardingPurchaseLine? {
        switch state {
        case .trial(let daysLeft, _):
            guard daysLeft >= fullWeekDays else { return nil }
            return line(product)
        case .unlocked(.ownerBuild), .unlocked(.debugOverride):
            return line(product)
        case .unlocked(.purchased), .locked, .checking:
            return nil
        }
    }

    /// 7 — the days of `TrialClock.length`, which the line's words say.
    static let fullWeekDays = Int(TrialClock.length / 86_400)

    private static func line(_ product: PurchaseProductState) -> OnboardingPurchaseLine {
        guard let price = product.info?.displayPrice, !price.isEmpty else { return .noPrice }
        return .price(price)
    }
}

/// How a due reminder waits for a quiet moment (FS-27 §5) — one pacing for
/// iOS and the Mac, each bringing its own "quiet" and its own way to show.
/// Asks every `idleCheck`; once quiet, waits `settle` and asks again, so a
/// reminder never lands the instant the app comes forward or a sheet closes,
/// under a pointer or a finger mid-gesture. `show` returns false when the
/// reminder did not stick (a banner another banner replaced): it is still
/// due and the wait goes on. Returns once shown, once nothing is due, or
/// when cancelled.
enum TrialReminderPacing {
    /// How often a due reminder looks for a quiet moment.
    static let idleCheck: Duration = .seconds(2)
    /// How long it must stay quiet first — and how long a banner must stay
    /// up before it counts as seen.
    static let settle: Duration = .milliseconds(1500)

    @MainActor
    static func run(due: () -> TrialReminder?,
                    isIdle: () -> Bool,
                    show: (TrialReminder) async throws -> Bool,
                    sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) async {
        while due() != nil {
            do {
                if isIdle() {
                    try await sleep(settle)
                    // Still quiet, still due, still this window's turn.
                    if isIdle(), let reminder = due(), try await show(reminder) { return }
                }
                try await sleep(idleCheck)
            } catch {
                return
            }
        }
    }
}
