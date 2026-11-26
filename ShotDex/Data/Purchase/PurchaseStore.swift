import Foundation
import Observation

/// ShotDex Unlock on this Apple Account (FS-27 §5): the product and its price,
/// buying, Ask to Buy, Restore Purchases, refunds — the state the Unlock sheet,
/// the Settings row and the gate table read. Built once by the composition
/// root (`AppDependencies`, `MacDependencies`); `start()` at launch.
///
/// It knows nothing of the free week or which actions need the purchase:
/// those combine with `entitlement` elsewhere (rows 29d, 29e).
@MainActor
@Observable
final class PurchaseStore {
    /// `.unknown` until the first check, unless the last launch's verified
    /// answer is remembered — that only draws the first frame; `start()`
    /// always checks again, and nothing is decided on it (FS-27 §7).
    private(set) var entitlement: PurchaseEntitlement
    private(set) var product: PurchaseProductState = .loading
    private(set) var flow: PurchaseFlowState = .idle
    private(set) var isRestoring = false
    /// Screen Time can turn In-App Purchases off (AC-16). The sheet reads it
    /// for the dimmed button and its line; `purchase()` does nothing then,
    /// and Restore still works.
    private(set) var canMakePayments = true

    @ObservationIgnored private let client: any PurchaseClient
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var launchTask: Task<Void, Never>?
    /// Reads of StoreKit's entitlements run one after another, so the last
    /// one started is the last one written.
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    /// Bumped when a granted transaction (purchase, listener) is written
    /// directly: a read that started before it is older and is dropped.
    @ObservationIgnored private var directWrites = 0
    /// `entitlement` came from StoreKit this launch, not from the remembered
    /// answer. Observed: the refund banner waits for it.
    private var isChecked = false
    @ObservationIgnored private var isPurchaseInFlight = false

    /// `entitlement` came from StoreKit this launch — not only the answer
    /// remembered from the last one, which a gate must not decide on.
    var hasCheckedEntitlement: Bool { isChecked }

    nonisolated static let lastEntitlementKey = "purchase.lastVerifiedEntitlement"

    init(client: any PurchaseClient, defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        let remembered = defaults.string(forKey: Self.lastEntitlementKey).flatMap(PurchaseEntitlement.init(rawValue:))
        entitlement = remembered ?? .unknown
    }

    static func live() -> PurchaseStore {
        PurchaseStore(client: StoreKitPurchaseClient())
    }

    /// Listens to `Transaction.updates` for the life of the app, then checks
    /// the entitlement and loads the product. Apple asks for the listener at
    /// launch: an Ask to Buy approval or a refund that came while the app was
    /// closed arrives there (AC-4, AC-8). Calling it again does nothing.
    func start() {
        guard updatesTask == nil else { return }
        let updates = client.transactionUpdates()
        updatesTask = Task { [weak self] in
            for await record in updates {
                guard let self else { return }
                await self.transactionUpdated(record)
            }
        }
        launchTask = Task { [weak self] in
            await self?.refreshEntitlement()
            guard !Task.isCancelled else { return }
            await self?.loadProduct()
        }
    }

    /// Stops listening. The app never calls it; tests do, so one test's
    /// listener does not outlive it.
    func stop() {
        updatesTask?.cancel()
        updatesTask = nil
        launchTask?.cancel()
        launchTask = nil
        refreshTask?.cancel()
        refreshTask = nil
    }

    // MARK: - Entitlement

    /// Reads the signed transactions StoreKit keeps on the device — no
    /// network needed (AC-7). When it returns, `entitlement` holds an answer
    /// read after the call began (or a newer grant).
    func refreshEntitlement() async {
        let previous = refreshTask
        let task = Task { [client] in
            await previous?.value
            let writes = self.directWrites
            let current = await client.currentEntitlements()
            let history = await client.history(productID: PurchaseProduct.unlockID)
            // A grant written while this read was out is newer than it.
            guard writes == self.directWrites, !Task.isCancelled else { return }
            self.setEntitlement(PurchaseEntitlementRules.entitlement(current: current, history: history))
        }
        refreshTask = task
        await task.value
    }

    private func setEntitlement(_ value: PurchaseEntitlement) {
        isChecked = true
        entitlement = value
        defaults.set(value.rawValue, forKey: Self.lastEntitlementKey)
    }

    private func grant() {
        directWrites += 1
        setEntitlement(.purchased)
    }

    private func transactionUpdated(_ record: PurchaseTransactionRecord) async {
        guard record.productID == PurchaseProduct.unlockID else { return }
        if PurchaseEntitlementRules.grants(record) {
            // An Ask to Buy approval, or a purchase from another device. A
            // purchase still in flight returns true when it comes back.
            // (`flow` still goes idle so the sheet shows no spinner over an
            // unlocked account.)
            if flow == .waitingForApproval || flow == .purchasing { flow = .idle }
            grant()
        } else {
            // A refund or revocation: locked from the next start (AC-8).
            await refreshEntitlement()
        }
    }

    // MARK: - Product

    /// Loads the product's App Store price. Not reachable → `.unavailable`,
    /// and the sheet keeps `keepLoadingProduct()` running (AC-17).
    func loadProduct() async {
        canMakePayments = client.canMakePayments()
        do throws(PurchaseClientError) {
            if let info = try await client.product(id: PurchaseProduct.unlockID) {
                product = .available(info)
            } else {
                product = .unavailable(.productUnavailable)
            }
        } catch {
            // Cancelled (the sheet closed): leave what is shown. A price
            // already shown is kept rather than blanked on a flaky retry.
            guard error != .cancelled, product.info == nil else { return }
            product = .unavailable(Self.failure(error))
        }
    }

    /// The `keepLoadingProduct()` interval: AC-17 wants the price back within
    /// 3 s of the connection.
    nonisolated static let productRetryInterval: Duration = .seconds(2)

    /// Tries again every `interval` until the price is known or the task is
    /// cancelled — run by the Unlock sheet while it is open, so a connection
    /// coming back shows the price without reopening it (AC-17).
    func keepLoadingProduct(retryEvery interval: Duration = productRetryInterval) async {
        while !Task.isCancelled {
            await loadProduct()
            if product.info != nil { return }
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
        }
    }

    // MARK: - Purchase and restore

    /// Buys ShotDex Unlock. Returns true when it ends unlocked, so the action
    /// that opened the sheet can run on (AC-2). Cancelling is silent (AC-3);
    /// Ask to Buy leaves `flow` at `.waitingForApproval` (AC-4). A second
    /// call while one is out returns false and does nothing.
    @discardableResult
    func purchase() async -> Bool {
        guard !isPurchaseInFlight else { return false }
        isPurchaseInFlight = true
        defer { isPurchaseInFlight = false }
        // The remembered answer is not proof: check before skipping the sheet.
        if !isChecked { await refreshEntitlement() }
        if entitlement.isUnlocked {
            flow = .idle
            return true
        }
        canMakePayments = client.canMakePayments()
        guard canMakePayments else {
            // The sheet shows the Screen Time line, not an older failure.
            flow = .idle
            return false
        }
        flow = .purchasing
        let outcome: PurchaseFlowState
        do throws(PurchaseClientError) {
            switch try await client.purchase(productID: PurchaseProduct.unlockID) {
            case .completed(let record):
                if PurchaseEntitlementRules.grants(record) {
                    grant()
                    outcome = .idle
                } else {
                    outcome = .failed(record.isVerified ? .other : .unverified)
                    await refreshEntitlement()
                }
            case .pending:
                outcome = .waitingForApproval
            case .cancelled:
                outcome = .idle
            }
        } catch {
            outcome = Self.flow(after: error)
        }
        // An approval or a purchase from another device that landed through
        // the listener meanwhile wins over whatever this call ended with.
        flow = entitlement.isUnlocked ? .idle : outcome
        return entitlement.isUnlocked
    }

    /// Clears a shown failure and a `Waiting for Approval` — called when the
    /// sheet closes. A declined Ask to Buy sends no event, so waiting would
    /// otherwise stay; an approval still unlocks through the listener.
    func resetFlow() {
        switch flow {
        case .failed, .waitingForApproval: flow = .idle
        case .idle, .purchasing: break
        }
    }

    /// Restore Purchases (AC-6): asks the App Store for this account's
    /// transactions, then reads the entitlement again. A second call while
    /// one is out returns `.cancelled`.
    func restore() async -> PurchaseRestoreOutcome {
        guard !isRestoring else { return .cancelled }
        isRestoring = true
        defer { isRestoring = false }
        do throws(PurchaseClientError) {
            try await client.sync()
        } catch {
            if error == .cancelled { return .cancelled }
            return .failed(Self.failure(error))
        }
        await refreshEntitlement()
        return entitlement.isUnlocked ? .restored : .nothingToRestore
    }

    // MARK: - Errors

    private static func failure(_ error: PurchaseClientError) -> PurchaseFailure {
        switch error {
        case .cancelled: .other
        case .failure(let failure): failure
        }
    }

    private static func flow(after error: PurchaseClientError) -> PurchaseFlowState {
        switch error {
        case .cancelled: .idle
        case .failure(let failure): .failed(failure)
        }
    }
}
