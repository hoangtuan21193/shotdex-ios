import Foundation
import Testing
@testable import ShotDex

/// FS-27 §5: the free week's clock — start, "now", end, days left — with a
/// fake clock and a fake `AppTransaction` (AC-12, AC-13).
struct TrialClockTests {
    static let utc = TimeZone(identifier: "UTC")!

    /// A wall-clock time in `zone` (UTC by default).
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0,
                     in zone: TimeZone = utc) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func calendar(_ zone: TimeZone = utc) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    static func verified(original: Date, signed: Date,
                         environment: AppTransactionSnapshot.Environment = .production) -> AppTransactionReading {
        .verified(AppTransactionSnapshot(originalPurchaseDate: original, signedDate: signed, environment: environment))
    }

    static let start = date(2026, 12, 1, 9)
    static let account = verified(original: start, signed: start)

    /// Reads the clock as a launch would: stored record in, record out.
    static func read(_ stored: TrialClockRecord?, _ reading: AppTransactionReading, at now: Date,
                     zone: TimeZone = utc) -> (TrialClockRecord, TrialStatus) {
        let record = TrialClock.advance(stored, appTransaction: reading, deviceNow: now)
        return (record, TrialClock.status(of: record, calendar: calendar(zone)))
    }

    // MARK: AC-12 — the end, and winding the clock back

    @Test func weekEndsAfter168HoursAndWindingBackDoesNotReopenIt() {
        let (before, open) = Self.read(nil, Self.account, at: Self.date(2026, 12, 8, 8, 59))
        #expect(open.isActive, "08:59 on 12-08: still the free week")
        let (after, ended) = Self.read(before, Self.account, at: Self.date(2026, 12, 8, 9, 1))
        #expect(ended == .ended(endedAt: Self.date(2026, 12, 8, 9)))
        // The person winds the device clock back to 12-05.
        let (_, wound) = Self.read(after, Self.account, at: Self.date(2026, 12, 5, 9))
        #expect(wound == .ended(endedAt: Self.date(2026, 12, 8, 9)), "the latest time ever seen is now")
    }

    @Test func theEndInstantItselfIsOver() {
        let (_, status) = Self.read(nil, Self.account, at: Self.start.addingTimeInterval(TrialClock.length))
        #expect(!status.isActive)
        let (_, justBefore) = Self.read(nil, Self.account, at: Self.start.addingTimeInterval(TrialClock.length - 1))
        #expect(justBefore.isActive)
    }

    /// Winding back before the end is reached still gives nothing back: the
    /// days left count from the latest time seen.
    @Test func windingBackDuringTheWeekKeepsTheLaterNow() {
        let (seen, _) = Self.read(nil, Self.account, at: Self.date(2026, 12, 6, 12))
        let (_, wound) = Self.read(seen, Self.account, at: Self.date(2026, 12, 2, 12))
        #expect(wound == .active(endsAt: Self.date(2026, 12, 8, 9), daysLeft: 2))
    }

    /// The App Store's `signedDate` is a time that has passed: a device clock
    /// set back before the first launch cannot hide it.
    @Test func signedDateIsAFloorForNow() {
        let reading = Self.verified(original: Self.start, signed: Self.date(2026, 12, 9))
        let (record, status) = Self.read(nil, reading, at: Self.date(2026, 12, 2))
        #expect(record.latestSeen == Self.date(2026, 12, 9))
        #expect(!status.isActive)
    }

    // MARK: AC-13 — the account, reinstalling, the Keychain fallback

    /// Same account on a reinstall (Keychain gone or kept) and on an iPad:
    /// the start is `originalPurchaseDate`, so all show 5 days on 12-03.
    @Test func trialFollowsTheAccount() {
        let today = Self.date(2026, 12, 3, 15)
        let firstPhone = Self.read(nil, Self.account, at: Self.date(2026, 12, 1, 9, 5)).0
        let reinstallKeychainKept = Self.read(firstPhone, Self.account, at: today).1
        let reinstallKeychainGone = Self.read(nil, Self.account, at: today).1
        let iPad = Self.read(nil, Self.account, at: today).1
        let expected = TrialStatus.active(endsAt: Self.date(2026, 12, 8, 9), daysLeft: 5)
        #expect(reinstallKeychainKept == expected)
        #expect(reinstallKeychainGone == expected)
        #expect(iPad == expected)
    }

    /// Reinstalled offline: no `AppTransaction`, the Keychain still has the
    /// week.
    @Test func reinstallWithKeychainKeptAndNoAppTransaction() {
        let kept = TrialClockRecord(start: Self.start, latestSeen: Self.date(2026, 12, 2))
        let (record, status) = Self.read(kept, .unavailable, at: Self.date(2026, 12, 3, 15))
        #expect(record.start == Self.start)
        #expect(status == .active(endsAt: Self.date(2026, 12, 8, 9), daysLeft: 5))
    }

    /// First launch offline → the first-seen date; `AppTransaction` read
    /// later → the earlier of the two, and it stays.
    @Test func keychainFallbackTakesTheEarlierDate() {
        let offlineFirstLaunch = Self.read(nil, .unavailable, at: Self.date(2026, 12, 2, 10)).0
        #expect(offlineFirstLaunch.start == Self.date(2026, 12, 2, 10))
        let online = Self.read(offlineFirstLaunch, Self.account, at: Self.date(2026, 12, 2, 11)).0
        #expect(online.start == Self.start, "the account's date is earlier")
        let offlineAgain = Self.read(online, .unavailable, at: Self.date(2026, 12, 3)).0
        #expect(offlineAgain.start == Self.start, "kept once known")
        // A later originalPurchaseDate does not push the start forward.
        let later = Self.verified(original: Self.date(2026, 12, 5), signed: Self.date(2026, 12, 5))
        #expect(Self.read(offlineFirstLaunch, later, at: Self.date(2026, 12, 5, 1)).0.start == Self.date(2026, 12, 2, 10))
    }

    /// An unverified `AppTransaction` (Xcode build, forged receipt) says
    /// nothing: its dates are never read, so it acts like none at all.
    @Test func unverifiedAppTransactionIsLikeNone() {
        let stored = TrialClockRecord(start: Self.date(2026, 12, 2), latestSeen: Self.date(2026, 12, 2))
        let now = Self.date(2026, 12, 3)
        #expect(TrialClock.advance(stored, appTransaction: .unverified, deviceNow: now)
                == TrialClock.advance(stored, appTransaction: .unavailable, deviceNow: now))
        #expect(TrialClock.advance(nil, appTransaction: .unverified, deviceNow: now)
                == TrialClockRecord(start: now, latestSeen: now))
    }

    // MARK: Day boundaries and time zones

    @Test func daysLeftCountCalendarDays() {
        func daysLeft(_ now: Date) -> Int? {
            if case .active(_, let days) = Self.read(nil, Self.account, at: now).1 { return days }
            return nil
        }
        #expect(daysLeft(Self.date(2026, 12, 1, 9)) == 7, "launch day")
        #expect(daysLeft(Self.date(2026, 12, 3, 0, 1)) == 5, "12-03 all day")
        #expect(daysLeft(Self.date(2026, 12, 3, 23, 59)) == 5)
        #expect(daysLeft(Self.date(2026, 12, 7, 12)) == 1, "ends tomorrow (AC-29)")
        #expect(daysLeft(Self.date(2026, 12, 8, 8)) == 0, "ends today")
        #expect(daysLeft(Self.date(2026, 12, 8, 9)) == nil, "over")
    }

    /// The end is one instant everywhere; only the day count follows the
    /// person's time zone.
    @Test func endIsOneInstantDaysFollowTheTimeZone() {
        let instant = Self.date(2026, 12, 3, 20)   // 12-04 05:00 in Tokyo, 12-03 12:00 in Los Angeles
        let tokyo = Self.read(nil, Self.account, at: instant, zone: TimeZone(identifier: "Asia/Tokyo")!).1
        let losAngeles = Self.read(nil, Self.account, at: instant, zone: TimeZone(identifier: "America/Los_Angeles")!).1
        let end = Self.date(2026, 12, 8, 9)   // 12-08 18:00 Tokyo, 12-08 01:00 Los Angeles
        #expect(tokyo == .active(endsAt: end, daysLeft: 4))
        #expect(losAngeles == .active(endsAt: end, daysLeft: 5))
    }

    /// Across a daylight-saving change the week is still 168 hours, not 7
    /// wall-clock days.
    @Test func daylightSavingDoesNotStretchTheWeek() {
        let zone = TimeZone(identifier: "America/Los_Angeles")!
        let start = Self.date(2027, 3, 10, 9, in: zone)   // DST starts 2027-03-14
        let reading = Self.verified(original: start, signed: start)
        let (_, status) = Self.read(nil, reading, at: Self.date(2027, 3, 12, 9, in: zone), zone: zone)
        guard case .active(let endsAt, let days) = status else {
            Issue.record("expected the free week, got \(status)")
            return
        }
        #expect(endsAt == start.addingTimeInterval(168 * 3600))
        #expect(endsAt == Self.date(2027, 3, 17, 10, in: zone), "one hour later on the wall clock")
        #expect(days == 5)
    }

    /// Midnight is where the count changes, not 09:00.
    @Test func daysLeftChangeAtMidnight() {
        func daysLeft(_ now: Date, start: Date = Self.start, zone: TimeZone = Self.utc) -> Int? {
            let reading = Self.verified(original: start, signed: start)
            if case .active(_, let days) = Self.read(nil, reading, at: now, zone: zone).1 { return days }
            return nil
        }
        #expect(daysLeft(Self.date(2026, 12, 7, 23, 59).addingTimeInterval(59)) == 1)
        #expect(daysLeft(Self.date(2026, 12, 8)) == 0)
        #expect(daysLeft(Self.date(2026, 12, 2)) == 6)
        // Started late in the evening: 40 minutes later is already the next day.
        #expect(daysLeft(Self.date(2026, 12, 2, 0, 10), start: Self.date(2026, 12, 1, 23, 30)) == 6)
        // Someone who flies Tokyo → Los Angeles mid-week: same record, the
        // count follows where they are.
        let record = TrialClockRecord(start: Self.start, latestSeen: Self.date(2026, 12, 5, 15))
        #expect(TrialClock.status(of: record, calendar: Self.calendar(TimeZone(identifier: "Asia/Tokyo")!))
                == .active(endsAt: Self.date(2026, 12, 8, 9), daysLeft: 2))
        #expect(TrialClock.status(of: record, calendar: Self.calendar(TimeZone(identifier: "America/Los_Angeles")!))
                == .active(endsAt: Self.date(2026, 12, 8, 9), daysLeft: 3))
    }

    /// Reads after the clocks change, spring and autumn.
    @Test func daysLeftAcrossDaylightSavingChanges() {
        let zone = TimeZone(identifier: "America/Los_Angeles")!
        let spring = Self.date(2027, 3, 10, 9, in: zone)
        let afterSpring = Self.read(nil, Self.verified(original: spring, signed: spring),
                                    at: Self.date(2027, 3, 15, 12, in: zone), zone: zone).1
        #expect(afterSpring == .active(endsAt: Self.date(2027, 3, 17, 10, in: zone), daysLeft: 2))
        let autumn = Self.date(2026, 10, 30, 9, in: zone)   // DST ends 2026-11-01
        let afterAutumn = Self.read(nil, Self.verified(original: autumn, signed: autumn),
                                    at: Self.date(2026, 11, 2, 12, in: zone), zone: zone).1
        #expect(afterAutumn == .active(endsAt: Self.date(2026, 11, 6, 8, in: zone), daysLeft: 4),
                "one hour earlier on the wall clock")
    }

    /// First launch with the device clock behind a verified
    /// `originalPurchaseDate`: the earlier date (this launch) starts the week,
    /// and "now" is the App Store's `signedDate` — never more than 7 days.
    @Test func clockBehindTheAccountDate() {
        let reading = Self.verified(original: Self.date(2026, 12, 3, 9), signed: Self.date(2026, 12, 1))
        let (record, status) = Self.read(nil, reading, at: Self.date(2026, 11, 30))
        #expect(record == TrialClockRecord(start: Self.date(2026, 11, 30), latestSeen: Self.date(2026, 12, 1)))
        #expect(status == .active(endsAt: Self.date(2026, 12, 7), daysLeft: 6))
    }

    /// An old `signedDate` (a cached AppTransaction) never lowers "now".
    @Test func signedDateInThePastDoesNotLowerNow() {
        let stored = TrialClockRecord(start: Self.start, latestSeen: Self.date(2026, 12, 5))
        let reading = Self.verified(original: Self.start, signed: Self.start)
        #expect(TrialClock.advance(stored, appTransaction: reading, deviceNow: Self.date(2026, 12, 4)).latestSeen
                == Self.date(2026, 12, 5))
    }

    /// Accepted cost of the rollback guard (FS-27 §5): a device clock set
    /// forward once — by mistake too — ends the week for good; nothing pulls
    /// "now" back.
    @Test func aForwardJumpIsKept() {
        let jumped = TrialClockRecord(start: Self.start, latestSeen: Self.date(2030, 1, 1))
        let (record, status) = Self.read(jumped, Self.account, at: Self.date(2026, 12, 3))
        #expect(record.latestSeen == Self.date(2030, 1, 1))
        #expect(!status.isActive)
    }

    // MARK: Writing the Keychain

    @Test func whenTheRecordIsWritten() {
        let base = TrialClockRecord(start: Self.start, latestSeen: Self.date(2026, 12, 2))
        var moved = base
        #expect(TrialClock.needsSave(old: nil, new: base), "first launch")
        #expect(!TrialClock.needsSave(old: base, new: base))
        moved.latestSeen = base.latestSeen.addingTimeInterval(TrialClock.saveStep - 1)
        #expect(!TrialClock.needsSave(old: base, new: moved), "not on every gate tap")
        moved.latestSeen = base.latestSeen.addingTimeInterval(TrialClock.saveStep)
        #expect(TrialClock.needsSave(old: base, new: moved))
        var earlier = base
        earlier.start = Self.date(2026, 11, 30)
        #expect(TrialClock.needsSave(old: base, new: earlier), "a new start")
        // Crossing the end is written at once, however small the step, so
        // winding back right after cannot reopen the week.
        let end = Self.start.addingTimeInterval(TrialClock.length)
        let nearEnd = TrialClockRecord(start: Self.start, latestSeen: end.addingTimeInterval(-1))
        #expect(TrialClock.needsSave(old: nearEnd, new: TrialClockRecord(start: Self.start, latestSeen: end)))
    }

    @Test func recordRoundTripsThroughCoding() throws {
        let record = TrialClockRecord(start: Self.start, latestSeen: Self.date(2026, 12, 4, 7, 30))
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(TrialClockRecord.self, from: data) == record)
    }
}
