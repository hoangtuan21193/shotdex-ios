import Foundation
@testable import ShotDex
import Testing

/// FS-27 §5 (row 29i): the free week's clock in the Mac's data-protection
/// Keychain. The test host is the signed ShotDexMac app — team-signed, with
/// `com.apple.application-identifier` and no `keychain-access-groups` — so a
/// write and a read back here prove the shipping entitlements are enough.
/// Its own service name: never the app's real clock. Signed hosts only: an
/// unsigned run (`CODE_SIGNING_ALLOWED=NO`) has no access group and fails
/// here by design — that build is the `.unreadable` case of FS-27 §4b.
struct MacKeychainTrialClockTests {
    private let storage = KeychainTrialClockStorage(service: "com.hoangtuan.shotdex.trial.mac-tests.\(UUID().uuidString)")

    private static let record = TrialClockRecord(start: Date(timeIntervalSince1970: 1_796_115_600),
                                                 latestSeen: Date(timeIntervalSince1970: 1_796_288_400))

    @Test func roundTripsWithoutAKeychainAccessGroup() {
        defer { storage.remove() }
        #expect(storage.load() == .missing, "nothing stored yet reads as a first launch, not as unreadable")
        #expect(storage.save(Self.record), "a signed build writes the data-protection Keychain")
        #expect(storage.load() == .found(Self.record))
        // The update path, not only the add.
        var later = Self.record
        later.latestSeen = later.latestSeen.addingTimeInterval(3600)
        #expect(storage.save(later))
        #expect(storage.load() == .found(later))
    }
}
