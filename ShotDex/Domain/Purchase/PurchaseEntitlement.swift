import Foundation

/// The one product FS-27 sells: `ShotDex Unlock`, a non-consumable that is
/// not family-shareable (FS-27 §4). Its price is never written here — it comes
/// from the App Store (`ShotDex.storekit` while testing).
enum PurchaseProduct {
    static let unlockID = "com.hoangtuan.shotdex.unlock"
}

/// A StoreKit transaction reduced to what the entitlement rules read. The
/// client builds it from a `VerificationResult<Transaction>`, so the rules are
/// tested without StoreKit (FS-27 AC-9, AC-10).
struct PurchaseTransactionRecord: Sendable, Equatable {
    enum Ownership: Sendable, Equatable {
        /// Bought on this Apple Account.
        case purchased
        /// Shared by a family member. FS-27 has Family Sharing off, so the
        /// App Store should never send one; if it does, it unlocks nothing.
        case familyShared
    }

    var id: UInt64
    var productID: String
    /// The App Store's signature checked out (`VerificationResult.verified`).
    var isVerified: Bool
    var ownership: Ownership
    /// Set once the purchase is refunded or revoked.
    var revocationDate: Date?
}

/// Whether ShotDex Unlock is owned by this Apple Account — the purchase half
/// of FS-27. The free week and the gate table read it; they live elsewhere.
enum PurchaseEntitlement: String, Sendable, Equatable {
    /// Not checked yet this launch and nothing remembered from the last one.
    case unknown
    case notPurchased
    case purchased
    /// Bought once, then refunded or revoked (FS-27 §5, AC-8): locked like
    /// `notPurchased`; the refund banner reads the difference.
    case revoked

    var isUnlocked: Bool { self == .purchased }
}

/// The rules that turn signed transactions into an entitlement (FS-27 §5).
enum PurchaseEntitlementRules {
    /// A transaction unlocks ShotDex only when it is the Unlock product, its
    /// signature verifies, it was bought on this account (not family-shared)
    /// and it has not been revoked.
    static func grants(_ record: PurchaseTransactionRecord) -> Bool {
        record.productID == PurchaseProduct.unlockID
            && record.isVerified
            && record.ownership == .purchased
            && record.revocationDate == nil
    }

    /// `current` is `Transaction.currentEntitlements` (revoked transactions
    /// are already left out of it); `history` is every transaction of the
    /// product (`Transaction.all`), where a refund still shows with its
    /// revocation date. An unverified record never counts either way.
    static func entitlement(current: [PurchaseTransactionRecord],
                            history: [PurchaseTransactionRecord]) -> PurchaseEntitlement {
        if current.contains(where: grants) { return .purchased }
        let wasRevoked = history.contains {
            $0.productID == PurchaseProduct.unlockID && $0.isVerified
                && $0.ownership == .purchased && $0.revocationDate != nil
        }
        return wasRevoked ? .revoked : .notPurchased
    }
}

/// How the last purchase attempt ended, for the Unlock sheet (FS-27 §5).
/// Words are the sheet's job (row 29e); this says only which case it is.
enum PurchaseFlowState: Sendable, Equatable {
    case idle
    case purchasing
    /// Ask to Buy: `Waiting for Approval` (AC-4).
    case waitingForApproval
    /// `Try Again` retries (AC-5).
    case failed(PurchaseFailure)
}

/// Why a purchase, a restore or loading the product did not work.
enum PurchaseFailure: Sendable, Equatable {
    /// No connection, or the App Store did not answer (AC-5, AC-17).
    case network
    /// Screen Time turned purchases off, or the App Store refused this one
    /// (AC-16).
    case notAllowed
    /// The App Store does not list the product (wrong id, not on sale).
    case productUnavailable
    /// The App Store's signature did not check out (AC-9).
    case unverified
    case other
}

/// The product as the Unlock sheet shows it — the price string is the App
/// Store's own, localized for the storefront (AC-1).
struct PurchaseProductInfo: Sendable, Equatable {
    var id: String
    var displayName: String
    var displayPrice: String
    var price: Decimal
}

/// Whether the product's price is known (AC-17).
enum PurchaseProductState: Sendable, Equatable {
    case loading
    case available(PurchaseProductInfo)
    case unavailable(PurchaseFailure)

    var info: PurchaseProductInfo? {
        if case .available(let info) = self { return info }
        return nil
    }
}

/// What Restore Purchases found (AC-6).
enum PurchaseRestoreOutcome: Sendable, Equatable {
    case restored
    /// `No purchases to restore for this Apple Account.`
    case nothingToRestore
    /// The person closed the App Store sign-in: say nothing.
    case cancelled
    case failed(PurchaseFailure)
}
