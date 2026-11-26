import Foundation

/// Whether the paid half of ShotDex is open right now (FS-27 §3.2, §5) — the
/// one value the gate table (row 29e), the Settings row and the reminders
/// read. It joins the free week, the purchase and the owner build flag.
enum AccessState: Sendable, Equatable {
    /// The first week: everything open.
    case trial(daysLeft: Int, endsAt: Date)
    case unlocked(UnlockReason)
    /// The week is over and ShotDex Unlock is not owned: browsing and editing
    /// stay free, the gated actions open the Unlock sheet.
    case locked(LockReason)
    /// The week is over and the purchase has not been read yet this launch
    /// (only possible on a first launch with nothing remembered). A gate
    /// waits for `PurchaseStore.refreshEntitlement()` rather than showing the
    /// sheet to someone who may own it.
    case checking

    /// A gated action may run without the Unlock sheet.
    var allowsPaidActions: Bool {
        switch self {
        case .trial, .unlocked: true
        case .locked, .checking: false
        }
    }
}

enum UnlockReason: Sendable, Equatable {
    /// ShotDex Unlock owned on this Apple Account — Settings `Unlocked`.
    case purchased
    /// `SHOTDEX_OWNER_UNLOCK` (Debug and the local Release build) —
    /// Settings `Unlocked · Developer Build` (AC-21).
    case ownerBuild
    /// DEBUG `-ShotDexEntitlement unlocked`.
    case debugOverride
}

enum LockReason: Sendable, Equatable {
    /// The free week ended and nothing was bought.
    case trialEnded
    /// Bought, then refunded or revoked (AC-8): the refund banner reads it.
    case refunded
}

/// DEBUG launch argument `-ShotDexEntitlement trial|endsTomorrow|expired|unlocked|refunded`
/// (FS-27 §4): tries the lock on a build that the owner flag unlocks. It wins
/// over the flag and the real purchase. Parsed here, applied only under
/// `#if DEBUG` by the composition root.
enum EntitlementOverride: String, Sendable, Equatable {
    /// The free week, from the real clock; if that week is over, a fresh one
    /// from now.
    case trial
    /// The week's last day ahead: it ends tomorrow at noon (the reminder
    /// banner's state, row 29h).
    case endsTomorrow
    /// Week over, not bought — locked like a real person.
    case expired
    case unlocked
    /// Bought, then refunded after the week: locked, with the refund banner
    /// once (row 29i screenshots of the Mac toast and the iOS banner).
    case refunded

    static let launchArgument = "-ShotDexEntitlement"

    /// The value after `-ShotDexEntitlement`, or nil when it is missing or
    /// not one of the cases.
    static func parse(_ arguments: [String]) -> EntitlementOverride? {
        guard let index = arguments.lastIndex(of: launchArgument),
              arguments.indices.contains(index + 1) else { return nil }
        return EntitlementOverride(rawValue: arguments[index + 1])
    }
}

enum AccessRules {
    /// The owner flag is a compile-time switch; this is its runtime fence. A
    /// build the App Store signed — `production` (the shipped app) or
    /// `sandbox` (TestFlight, sandbox installs) — ignores the flag, so a
    /// flagged build that slipped into an archive still sells (FS-27 §4). The
    /// flag holds only with no verified `AppTransaction` (a hand-installed
    /// build has no receipt) or an Xcode-signed one.
    static func ownerFlagHolds(ownerBuild: Bool, appTransaction: AppTransactionReading) -> Bool {
        guard ownerBuild else { return false }
        guard let snapshot = appTransaction.snapshot else { return true }
        return snapshot.environment == .xcode
    }

    /// The access state. Order: the DEBUG override, the owner flag, a
    /// purchase, the free week — a refund during the week keeps the week
    /// (the person still has their free days); after it, `refunded`.
    static func state(entitlement: PurchaseEntitlement, trial: TrialStatus,
                      ownerBuild: Bool, appTransaction: AppTransactionReading,
                      override: EntitlementOverride?, now: Date, calendar: Calendar) -> AccessState {
        if let override {
            switch override {
            case .unlocked:
                return .unlocked(.debugOverride)
            case .expired:
                return .locked(.trialEnded)
            case .refunded:
                return .locked(.refunded)
            case .endsTomorrow:
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
                return .trial(daysLeft: 1, endsAt: tomorrow.addingTimeInterval(12 * 60 * 60))
            case .trial:
                if case .active(let endsAt, let daysLeft) = trial { return .trial(daysLeft: daysLeft, endsAt: endsAt) }
                // A fresh week from now: always 7 days left.
                return .trial(daysLeft: 7, endsAt: now.addingTimeInterval(TrialClock.length))
            }
        }
        if ownerFlagHolds(ownerBuild: ownerBuild, appTransaction: appTransaction) { return .unlocked(.ownerBuild) }
        if entitlement == .purchased { return .unlocked(.purchased) }
        if case .active(let endsAt, let daysLeft) = trial { return .trial(daysLeft: daysLeft, endsAt: endsAt) }
        switch entitlement {
        case .unknown: return .checking
        case .revoked: return .locked(.refunded)
        case .notPurchased, .purchased: return .locked(.trialEnded)
        }
    }
}
