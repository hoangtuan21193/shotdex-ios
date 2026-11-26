import Foundation
import StoreKit

/// The App Store over StoreKit 2 (FS-27). Talks to nothing else: no server of
/// ours checks receipts — StoreKit's signed transactions are the proof, and
/// they are kept on the device, so an owner stays unlocked offline (AC-7).
///
/// An actor only for the product cache: `purchase` needs the `Product` value
/// that `product(id:)` loaded.
actor StoreKitPurchaseClient: PurchaseClient {
    private var products: [String: Product] = [:]

    /// Always asks StoreKit (which caches on its own), so a storefront or
    /// price change shows; the value is kept for `purchase`.
    func product(id: String) async throws(PurchaseClientError) -> PurchaseProductInfo? {
        guard let product = try await loadProduct(id: id, reusingCache: false) else { return nil }
        return PurchaseProductInfo(id: product.id, displayName: product.displayName,
                                   displayPrice: product.displayPrice, price: product.price)
    }

    func purchase(productID: String) async throws(PurchaseClientError) -> PurchaseAttempt {
        guard let product = try await loadProduct(id: productID, reusingCache: true) else {
            throw .failure(.productUnavailable)
        }
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch {
            throw Self.clientError(error)
        }
        switch result {
        case .success(let verification):
            return .completed(await Self.recordFinishing(verification))
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            // Not silent: a new result must not read as a closed sheet.
            throw .failure(.other)
        }
    }

    func currentEntitlements() async -> [PurchaseTransactionRecord] {
        var records: [PurchaseTransactionRecord] = []
        for await result in Transaction.currentEntitlements {
            records.append(Self.record(result))
        }
        return records
    }

    func history(productID: String) async -> [PurchaseTransactionRecord] {
        var records: [PurchaseTransactionRecord] = []
        for await result in Transaction.all where result.unsafePayloadValue.productID == productID {
            records.append(Self.record(result))
        }
        return records
    }

    nonisolated func transactionUpdates() -> AsyncStream<PurchaseTransactionRecord> {
        AsyncStream { continuation in
            let listener = Task {
                for await result in Transaction.updates {
                    continuation.yield(await Self.recordFinishing(result))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in listener.cancel() }
        }
    }

    func sync() async throws(PurchaseClientError) {
        do {
            try await AppStore.sync()
        } catch {
            throw Self.clientError(error)
        }
    }

    nonisolated func canMakePayments() -> Bool {
        AppStore.canMakePayments
    }

    // MARK: - Mapping

    private func loadProduct(id: String, reusingCache: Bool) async throws(PurchaseClientError) -> Product? {
        if reusingCache, let cached = products[id] { return cached }
        let loaded: [Product]
        do {
            loaded = try await Product.products(for: [id])
        } catch {
            throw Self.clientError(error)
        }
        // An empty answer does not throw away a product already loaded.
        guard let product = loaded.first(where: { $0.id == id }) else { return nil }
        products[id] = product
        return product
    }

    /// A verified transaction is finished once read: for a non-consumable,
    /// "delivering" is reading `currentEntitlements` again, which still lists
    /// a finished transaction. An unverified one is left alone — it unlocks
    /// nothing (AC-9).
    private static func recordFinishing(_ result: VerificationResult<Transaction>) async -> PurchaseTransactionRecord {
        if case .verified(let transaction) = result {
            await transaction.finish()
        }
        return record(result)
    }

    static func record(_ result: VerificationResult<Transaction>) -> PurchaseTransactionRecord {
        switch result {
        case .verified(let transaction):
            record(transaction, isVerified: true)
        case .unverified(let transaction, _):
            record(transaction, isVerified: false)
        }
    }

    private static func record(_ transaction: Transaction, isVerified: Bool) -> PurchaseTransactionRecord {
        record(id: transaction.id, productID: transaction.productID, isVerified: isVerified,
               isFamilyShared: transaction.ownershipType == .familyShared,
               revocationDate: transaction.revocationDate)
    }

    /// The mapping itself, apart from `Transaction` (which tests cannot make).
    static func record(id: UInt64, productID: String, isVerified: Bool, isFamilyShared: Bool,
                       revocationDate: Date?) -> PurchaseTransactionRecord {
        PurchaseTransactionRecord(id: id, productID: productID, isVerified: isVerified,
                                  ownership: isFamilyShared ? .familyShared : .purchased,
                                  revocationDate: revocationDate)
    }

    static func clientError(_ error: any Error) -> PurchaseClientError {
        // The calling task was cancelled (the sheet closed): nobody to tell.
        if error is CancellationError { return .cancelled }
        if let error = error as? StoreKitError {
            switch error {
            case .userCancelled: return .cancelled
            case .networkError: return .failure(.network)
            case .notAvailableInStorefront: return .failure(.productUnavailable)
            default: return .failure(.other)
            }
        }
        if let error = error as? Product.PurchaseError {
            switch error {
            case .purchaseNotAllowed: return .failure(.notAllowed)
            case .productUnavailable: return .failure(.productUnavailable)
            default: return .failure(.other)
            }
        }
        if error is URLError { return .failure(.network) }
        return .failure(.other)
    }
}
