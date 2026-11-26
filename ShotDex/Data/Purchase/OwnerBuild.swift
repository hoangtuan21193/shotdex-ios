import Foundation

// The owner build flag (FS-27 §4, AC-21).
//
// `SHOTDEX_OWNER_UNLOCK` unlocks ShotDex without a purchase. It exists only in:
// - Debug — every Debug build counts as an owner build (the `DEBUG` condition
//   the project already sets), so the flag needs no Debug build setting;
// - the local Release build of the hand-installed `/Applications/ShotDex.app`,
//   which adds it with `-xcconfig Tools/ReleaseLocal.xcconfig` on the
//   `xcodebuild` command line. That file also sets `SHOTDEX_RELEASE_LOCAL`.
//
// The `Release` configuration — the one Product › Archive uses for TestFlight
// and the App Store — never has it: the project's build settings do not name
// it anywhere, `Tools/owner-flag-check` fails if one ever does, and the guard
// below stops the compile if the flag turns up outside Debug without the
// local-build marker. At run time `AccessRules.ownerFlagHolds` ignores the
// flag in any build the App Store signed.
#if SHOTDEX_OWNER_UNLOCK && !(DEBUG || SHOTDEX_RELEASE_LOCAL)
#error("SHOTDEX_OWNER_UNLOCK is set in a configuration that can be archived. It belongs only in Debug or a build made with -xcconfig Tools/ReleaseLocal.xcconfig (FS-27 §4).")
#endif

enum OwnerBuild {
    /// True in Debug and in the local Release build; false in `Release`.
    static let isOwnerBuild: Bool = {
        #if DEBUG || SHOTDEX_OWNER_UNLOCK
        return true
        #else
        return false
        #endif
    }()

    /// DEBUG `-ShotDexEntitlement trial|endsTomorrow|expired|unlocked|refunded`; always nil
    /// outside DEBUG.
    static func entitlementOverride(arguments: [String] = ProcessInfo.processInfo.arguments) -> EntitlementOverride? {
        #if DEBUG
        return EntitlementOverride.parse(arguments)
        #else
        return nil
        #endif
    }

    static let trialRemindersArgument = "-ShotDexTrialReminders"

    /// DEBUG `-ShotDexTrialReminders`: the free week's reminders (row 29h)
    /// also run under `-ShotDexEntitlement` — they never do otherwise, so a
    /// UI script that locks the app is not met by the offer sheet — and
    /// their once-only marks start cleared, so every run shows them again.
    /// Always false outside DEBUG.
    static func remindsUnderOverride(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        return arguments.contains(trialRemindersArgument)
        #else
        return false
        #endif
    }
}
