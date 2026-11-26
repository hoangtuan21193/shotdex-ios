import Foundation
import StoreKit
import Testing
@testable import ShotDex

/// `StoreKitPurchaseClient`'s mapping from StoreKit to the store's cases —
/// the one place that decides whether an error is a silent cancel, a
/// connection problem or a refusal. Needs no StoreKit session.
struct PurchaseClientMappingTests {
    static let cases: [(error: any Error, expected: PurchaseClientError, name: String)] = [
        (StoreKitError.userCancelled, .cancelled, "StoreKitError.userCancelled"),
        (CancellationError(), .cancelled, "CancellationError"),
        (StoreKitError.networkError(URLError(.notConnectedToInternet)), .failure(.network), "StoreKitError.networkError"),
        (StoreKitError.notAvailableInStorefront, .failure(.productUnavailable), "StoreKitError.notAvailableInStorefront"),
        (StoreKitError.notEntitled, .failure(.other), "StoreKitError.notEntitled"),
        (StoreKitError.unknown, .failure(.other), "StoreKitError.unknown"),
        (StoreKitError.systemError(URLError(.unknown)), .failure(.other), "StoreKitError.systemError"),
        (Product.PurchaseError.purchaseNotAllowed, .failure(.notAllowed), "PurchaseError.purchaseNotAllowed"),
        (Product.PurchaseError.productUnavailable, .failure(.productUnavailable), "PurchaseError.productUnavailable"),
        (Product.PurchaseError.invalidQuantity, .failure(.other), "PurchaseError.invalidQuantity"),
        (URLError(.timedOut), .failure(.network), "URLError.timedOut"),
        (CocoaError(.fileReadUnknown), .failure(.other), "another error"),
    ]

    @Test func errorsMapToTheStoresCases() {
        for item in Self.cases {
            #expect(StoreKitPurchaseClient.clientError(item.error) == item.expected, "\(item.name)")
        }
    }

    /// AC-9, AC-10: verification and ownership carry over as they are.
    @Test func transactionFieldsMapToTheRecord() {
        let refunded = Date(timeIntervalSince1970: 1_800_000_000)
        let own = StoreKitPurchaseClient.record(id: 7, productID: PurchaseProduct.unlockID, isVerified: true,
                                                isFamilyShared: false, revocationDate: nil)
        #expect(own == PurchaseTransactionRecord(id: 7, productID: PurchaseProduct.unlockID, isVerified: true,
                                                 ownership: .purchased, revocationDate: nil))
        let shared = StoreKitPurchaseClient.record(id: 8, productID: PurchaseProduct.unlockID, isVerified: false,
                                                   isFamilyShared: true, revocationDate: refunded)
        #expect(shared.ownership == .familyShared)
        #expect(!shared.isVerified)
        #expect(shared.revocationDate == refunded)
    }
}
