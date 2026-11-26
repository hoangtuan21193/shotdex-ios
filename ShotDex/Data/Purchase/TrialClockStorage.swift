import Foundation
import Security

/// What a read of the stored clock found.
enum TrialClockLoad: Sendable, Equatable {
    case found(TrialClockRecord)
    /// Nothing stored: a first launch on this device (or the item is gone).
    case missing
    /// Something may be there but could not be read — the device not
    /// unlocked since boot, a missing entitlement. Never treated as a first
    /// launch, never written over; read again on the next refresh.
    case unreadable
}

/// Where the free week's clock is kept between launches (FS-27 §7).
protocol TrialClockStorage: Sendable {
    func load() -> TrialClockLoad
    /// False when it could not be written; the clock still runs from memory
    /// for this launch.
    @discardableResult
    func save(_ record: TrialClockRecord) -> Bool
}

/// The Keychain: unlike the app's container it survives deleting the app on
/// today's iOS (Apple does not promise it), so a reinstall keeps the week
/// even before `AppTransaction` can be read (AC-13).
///
/// `AfterFirstUnlock` (not `ThisDeviceOnly`): the item moves with an
/// encrypted backup to a new device, and background runs can read it. Not
/// synchronizable — `AppTransaction` already follows the Apple Account.
///
/// Mac: the data-protection Keychain (the iOS-style one, no access prompt),
/// which needs a signed app. An unsigned build cannot write it and runs the
/// clock from memory only — it is never one that ships.
struct KeychainTrialClockStorage: TrialClockStorage {
    var service = "com.hoangtuan.shotdex.trial"
    var account = "clock"

    private var query: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    func load() -> TrialClockLoad {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = result as? Data else { return .unreadable }
        // An item that does not decode never will: written over like none,
        // or the clock would run from memory on every launch for good.
        guard let record = try? JSONDecoder().decode(TrialClockRecord.self, from: data) else { return .missing }
        return .found(record)
    }

    @discardableResult
    func save(_ record: TrialClockRecord) -> Bool {
        guard let data = try? JSONEncoder().encode(record) else { return false }
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Tests only: removes the item.
    func remove() {
        SecItemDelete(query as CFDictionary)
    }

    /// Tests only: stores raw bytes, to prove a corrupt item reads as
    /// `.missing`.
    func storeRaw(_ data: Data) {
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
