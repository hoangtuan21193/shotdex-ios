import Foundation
import Testing
@testable import ShotDex

/// FS-27 §5: which signed transactions unlock ShotDex, without StoreKit.
struct PurchaseEntitlementRulesTests {
    static func record(id: UInt64 = 1, product: String = PurchaseProduct.unlockID, verified: Bool = true,
                       ownership: PurchaseTransactionRecord.Ownership = .purchased,
                       revoked: Date? = nil) -> PurchaseTransactionRecord {
        PurchaseTransactionRecord(id: id, productID: product, isVerified: verified,
                                  ownership: ownership, revocationDate: revoked)
    }

    @Test func onlyAVerifiedOwnUnrevokedUnlockGrants() {
        #expect(PurchaseEntitlementRules.grants(Self.record()))
        #expect(!PurchaseEntitlementRules.grants(Self.record(verified: false)), "AC-9")
        #expect(!PurchaseEntitlementRules.grants(Self.record(ownership: .familyShared)), "AC-10: Family Sharing is off")
        #expect(!PurchaseEntitlementRules.grants(Self.record(revoked: .now)), "AC-8")
        #expect(!PurchaseEntitlementRules.grants(Self.record(product: "com.hoangtuan.shotdex.other")))
    }

    @Test func entitlementFromCurrentAndHistory() {
        typealias Rules = PurchaseEntitlementRules
        #expect(Rules.entitlement(current: [], history: []) == .notPurchased)
        #expect(Rules.entitlement(current: [Self.record()], history: [Self.record()]) == .purchased)
        // Refunded: gone from currentEntitlements, still in Transaction.all.
        #expect(Rules.entitlement(current: [], history: [Self.record(revoked: .now)]) == .revoked)
        // Bought again after a refund.
        #expect(Rules.entitlement(current: [Self.record(id: 2)],
                                  history: [Self.record(revoked: .now), Self.record(id: 2)]) == .purchased)
    }

    /// An unverified or family-shared record says nothing either way — not
    /// unlocked, and not "refunded" (no refund banner on a forged record).
    @Test func unverifiedOrSharedRecordsNeverCount() {
        typealias Rules = PurchaseEntitlementRules
        #expect(Rules.entitlement(current: [Self.record(verified: false)], history: []) == .notPurchased)
        #expect(Rules.entitlement(current: [Self.record(ownership: .familyShared)], history: []) == .notPurchased)
        #expect(Rules.entitlement(current: [], history: [Self.record(verified: false, revoked: .now)]) == .notPurchased)
        #expect(Rules.entitlement(current: [], history: [Self.record(ownership: .familyShared, revoked: .now)]) == .notPurchased)
    }

    /// Only the Unlock product's own records decide, and a refund is not
    /// undone by a record that does not grant.
    @Test func onlyTheUnlocksOwnRecordsDecide() {
        typealias Rules = PurchaseEntitlementRules
        let other = "com.hoangtuan.shotdex.other"
        #expect(Rules.entitlement(current: [Self.record(product: other)], history: []) == .notPurchased)
        #expect(Rules.entitlement(current: [], history: [Self.record(product: other, revoked: .now)]) == .notPurchased,
                "another product's refund is not ours")
        #expect(Rules.entitlement(current: [Self.record(verified: false)], history: [Self.record(revoked: .now)]) == .revoked,
                "a forged current record does not rescue a refund")
        #expect(Rules.entitlement(current: [Self.record(revoked: .now)], history: [Self.record(revoked: .now)]) == .revoked)
    }

    /// The raw values are what `PurchaseStore` remembers in UserDefaults: a
    /// rename would quietly forget the last answer.
    @Test func persistedRawValuesAreStable() {
        #expect(PurchaseEntitlement.unknown.rawValue == "unknown")
        #expect(PurchaseEntitlement.notPurchased.rawValue == "notPurchased")
        #expect(PurchaseEntitlement.purchased.rawValue == "purchased")
        #expect(PurchaseEntitlement.revoked.rawValue == "revoked")
    }

    @Test func onlyPurchasedIsUnlocked() {
        #expect(PurchaseEntitlement.purchased.isUnlocked)
        for entitlement in [PurchaseEntitlement.unknown, .notPurchased, .revoked] {
            #expect(!entitlement.isUnlocked)
        }
    }
}
