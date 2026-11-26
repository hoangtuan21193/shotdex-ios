import Foundation

/// How a purchase call came back, when it did not throw.
enum PurchaseAttempt: Sendable, Equatable {
    /// The App Store finished it; the record says whether it verified.
    case completed(PurchaseTransactionRecord)
    /// Ask to Buy: a parent has to approve. The approved transaction arrives
    /// later through `transactionUpdates()` (FS-27 AC-4).
    case pending
    /// The person closed the App Store sheet (AC-3).
    case cancelled
}

/// What a client call threw, already sorted into the cases the store tells
/// apart. `cancelled` is a person closing a sheet, never an error to show.
enum PurchaseClientError: Error, Sendable, Equatable {
    case cancelled
    case failure(PurchaseFailure)
}

/// The App Store, as `PurchaseStore` uses it. `StoreKitPurchaseClient` is the
/// real one (StoreKit 2); tests drive the store with a scripted one, and the
/// live client itself against `ShotDex.storekit` in a StoreKitTest session.
protocol PurchaseClient: Sendable {
    /// The product with its App Store price, or nil when the App Store does
    /// not list it.
    func product(id: String) async throws(PurchaseClientError) -> PurchaseProductInfo?
    func purchase(productID: String) async throws(PurchaseClientError) -> PurchaseAttempt
    /// `Transaction.currentEntitlements`: signed transactions kept on the
    /// device, readable with no network (AC-7).
    func currentEntitlements() async -> [PurchaseTransactionRecord]
    /// Every transaction of the product, refunded ones included.
    func history(productID: String) async -> [PurchaseTransactionRecord]
    /// `Transaction.updates`: Ask to Buy approvals, refunds, purchases made
    /// on another device. One stream per call.
    func transactionUpdates() -> AsyncStream<PurchaseTransactionRecord>
    /// `AppStore.sync()` — Restore Purchases.
    func sync() async throws(PurchaseClientError)
    /// False when Screen Time turned In-App Purchases off (AC-16).
    func canMakePayments() -> Bool
}
