import Foundation
import StoreKit

/// `AppTransaction`, as the free week reads it (FS-27 §5). Tests use a fake.
protocol AppTransactionSource: Sendable {
    func read() async -> AppTransactionReading
}

/// StoreKit 2's `AppTransaction.shared`: the App Store's signed record of
/// this Apple Account getting ShotDex, cached on the device and readable
/// offline once fetched.
///
/// Never `AppTransaction.refresh()`: it asks the person to sign in to the
/// App Store, and a free-week clock is no reason to.
///
/// - iOS App Store: verified, `production`; `originalPurchaseDate` is the
///   account's first download. TestFlight is `sandbox` and gives each test
///   install its own date, so only the shipped app proves AC-13.
/// - Xcode builds: an Xcode-signed record (`xcode`), normally unverified →
///   the Keychain's first-seen date runs the week.
/// - Mac, hand-installed (`Release-Local`) or run from Xcode: no App Store
///   receipt → `.unavailable` (or unverified). Only a Mac App Store copy has
///   one; whether it shares the iOS `originalPurchaseDate` under universal
///   purchase is checked on TestFlight (REAL_DEVICE_CHECKS).
struct StoreKitAppTransactionSource: AppTransactionSource {
    func read() async -> AppTransactionReading {
        let result: VerificationResult<AppTransaction>
        do {
            result = try await AppTransaction.shared
        } catch {
            return .unavailable
        }
        switch result {
        case .verified(let transaction):
            return .verified(AppTransactionSnapshot(originalPurchaseDate: transaction.originalPurchaseDate,
                                                    signedDate: transaction.signedDate,
                                                    environment: Self.environment(transaction.environment)))
        case .unverified:
            return .unverified
        }
    }

    static func environment(_ environment: AppStore.Environment) -> AppTransactionSnapshot.Environment {
        switch environment {
        case .production: .production
        case .sandbox: .sandbox
        case .xcode: .xcode
        default: .other
        }
    }
}
