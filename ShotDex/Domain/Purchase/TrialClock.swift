import Foundation

/// What `AppTransaction.shared` said this launch (FS-27 §5). The client in
/// Data builds it; the clock reads only this, so it is tested without StoreKit.
enum AppTransactionReading: Sendable, Equatable {
    /// Signed by the App Store and the signature checked out.
    case verified(AppTransactionSnapshot)
    /// Came back, but the signature did not check out — an Xcode build, or a
    /// forged receipt. Its dates are not trusted (AC-9's rule, applied to the
    /// clock).
    case unverified
    /// Not read yet, offline on the first launch, or no receipt at all (a
    /// hand-installed Mac build).
    case unavailable

    var snapshot: AppTransactionSnapshot? {
        if case .verified(let snapshot) = self { return snapshot }
        return nil
    }
}

/// The fields of a verified `AppTransaction` the free week reads.
struct AppTransactionSnapshot: Sendable, Equatable {
    enum Environment: Sendable, Equatable {
        /// The shipped app from the App Store.
        case production
        /// TestFlight and sandbox installs.
        case sandbox
        case xcode
        case other
    }

    /// When this Apple Account first got ShotDex from the App Store — the
    /// start of the free week, the same on every device of the account.
    var originalPurchaseDate: Date
    /// When the App Store signed it: a time that has certainly passed, so
    /// "now" is never earlier than this.
    var signedDate: Date
    var environment: Environment
}

/// What the Keychain keeps for the free week (FS-27 §7): the earliest start
/// ever known and the latest time ever seen. Survives deleting the app on
/// today's iOS (not promised by Apple), and moves with an encrypted backup.
struct TrialClockRecord: Sendable, Equatable, Codable {
    /// The earlier of the first launch on this device and the account's
    /// `originalPurchaseDate`.
    var start: Date
    /// The latest of every device time and every `signedDate` ever seen —
    /// "now" for the clock, so winding the device clock back does not give
    /// days back (AC-12).
    var latestSeen: Date
}

/// Where the free week stands (FS-27 §5).
enum TrialStatus: Sendable, Equatable {
    /// `daysLeft` counts calendar days from today to the day the week ends,
    /// in the person's time zone: started 12-01 09:00 → on 12-03 (all day)
    /// `5`, on 12-07 `1` ("ends tomorrow", AC-29), on 12-08 before 09:00 `0`
    /// ("ends today"). Words are the screens' job.
    case active(endsAt: Date, daysLeft: Int)
    case ended(endedAt: Date)

    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

/// The free week's clock (FS-27 §5): pure, so a fake clock, a fake Keychain
/// and a fake `AppTransaction` prove it (AC-12, AC-13).
///
/// - Start: `AppTransaction.originalPurchaseDate` when a verified one is
///   read; until then the first time this device saw the app (Keychain).
///   Both known → the **earlier** one, kept.
/// - Now: the latest of the device clock, every time seen before (Keychain)
///   and the verified `signedDate`. Never earlier than a time already seen.
/// - End: start + 7 × 24 h, the same instant in every time zone.
enum TrialClock {
    /// One week, 168 hours — not "7 calendar days", which DST would stretch.
    static let length: TimeInterval = 7 * 24 * 60 * 60

    /// How far `latestSeen` may move before it is written again: writing
    /// every read would hit the Keychain on every gate tap.
    static let saveStep: TimeInterval = 5 * 60

    /// The record after this reading. `stored` is nil on the very first launch
    /// on this device (or when the Keychain lost it).
    static func advance(_ stored: TrialClockRecord?, appTransaction: AppTransactionReading,
                        deviceNow: Date) -> TrialClockRecord {
        let verified = appTransaction.snapshot
        var start = stored?.start ?? deviceNow
        if let original = verified?.originalPurchaseDate { start = min(start, original) }
        var latest = max(stored?.latestSeen ?? deviceNow, deviceNow)
        if let signed = verified?.signedDate { latest = max(latest, signed) }
        return TrialClockRecord(start: start, latestSeen: latest)
    }

    static func status(of record: TrialClockRecord, calendar: Calendar) -> TrialStatus {
        let end = record.start.addingTimeInterval(length)
        let now = record.latestSeen
        guard now < end else { return .ended(endedAt: end) }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: end)).day ?? 0
        // Never more than the week itself, even with the device clock behind
        // a verified `originalPurchaseDate`.
        return .active(endsAt: end, daysLeft: min(7, max(0, days)))
    }

    /// Whether `new` must be written over `old`: a new or earlier start, the
    /// week ending (so winding back after it ended cannot reopen it), or
    /// `latestSeen` moving by `saveStep` or more.
    static func needsSave(old: TrialClockRecord?, new: TrialClockRecord) -> Bool {
        guard let old else { return true }
        if new.start != old.start { return true }
        let end = new.start.addingTimeInterval(length)
        if old.latestSeen < end, new.latestSeen >= end { return true }
        return new.latestSeen.timeIntervalSince(old.latestSeen) >= saveStep
    }
}
