import Foundation
import os
import Testing
@testable import ShotDex

/// A door a scripted call waits at until the test opens it.
final class PurchaseTestGate: Sendable {
    private let state = OSAllocatedUnfairLock<(open: Bool, waiters: [CheckedContinuation<Void, Never>], arrived: Int)>(
        initialState: (false, [], 0))

    func wait() async {
        await withCheckedContinuation { continuation in
            let resumeNow = state.withLock { state -> Bool in
                state.arrived += 1
                if state.open { return true }
                state.waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    var arrived: Int { state.withLock { $0.arrived } }

    func open() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.open = true
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters { waiter.resume() }
    }
}

/// The App Store as a script: each call answers what the test set up.
final class ScriptedPurchaseClient: PurchaseClient, @unchecked Sendable {
    struct Script {
        var product: Result<PurchaseProductInfo?, PurchaseClientError> = .success(ScriptedPurchaseClient.unlock)
        /// Answered in order; the last one repeats.
        var purchases: [Result<PurchaseAttempt, PurchaseClientError>] = []
        var current: [PurchaseTransactionRecord] = []
        var history: [PurchaseTransactionRecord] = []
        var sync: Result<Void, PurchaseClientError> = .success(())
        /// What `sync()` finds on the account: copied into `current`/`history`.
        var syncFinds: [PurchaseTransactionRecord] = []
        var canMakePayments = true
        /// Held before answering; the answer is read after the gate opens.
        var purchaseGate: PurchaseTestGate?
        var entitlementsGate: PurchaseTestGate?
        var syncGate: PurchaseTestGate?
        var purchaseCalls = 0
        var productCalls = 0
        var entitlementCalls = 0
        var updateStreams = 0
    }

    static let unlock = PurchaseProductInfo(id: PurchaseProduct.unlockID, displayName: "ShotDex Unlock",
                                            displayPrice: "$9.99", price: 9.99)

    let script: OSAllocatedUnfairLock<Script>
    private let updates: AsyncStream<PurchaseTransactionRecord>
    private let continuation: AsyncStream<PurchaseTransactionRecord>.Continuation

    init(_ script: Script = Script()) {
        self.script = OSAllocatedUnfairLock(initialState: script)
        (updates, continuation) = AsyncStream.makeStream(of: PurchaseTransactionRecord.self)
    }

    func edit(_ change: (inout Script) -> Void) { script.withLock { change(&$0) } }
    func read<T: Sendable>(_ value: (Script) -> T) -> T { script.withLock { value($0) } }

    /// A transaction arriving through `Transaction.updates`.
    func send(_ record: PurchaseTransactionRecord) { continuation.yield(record) }

    func product(id: String) async throws(PurchaseClientError) -> PurchaseProductInfo? {
        let result = script.withLock { $0.productCalls += 1; return $0.product }
        return try result.get()
    }

    func purchase(productID: String) async throws(PurchaseClientError) -> PurchaseAttempt {
        let gate = script.withLock { $0.purchaseCalls += 1; return $0.purchaseGate }
        await gate?.wait()
        let result = script.withLock { script -> Result<PurchaseAttempt, PurchaseClientError> in
            script.purchases.count > 1 ? script.purchases.removeFirst() : script.purchases.first ?? .success(.cancelled)
        }
        return try result.get()
    }

    func currentEntitlements() async -> [PurchaseTransactionRecord] {
        let gate = script.withLock { $0.entitlementCalls += 1; return $0.entitlementsGate }
        let snapshot = script.withLock { $0.current }
        await gate?.wait()
        return snapshot
    }

    func history(productID: String) async -> [PurchaseTransactionRecord] { script.withLock { $0.history } }

    func transactionUpdates() -> AsyncStream<PurchaseTransactionRecord> {
        script.withLock { $0.updateStreams += 1 }
        return updates
    }

    func sync() async throws(PurchaseClientError) {
        let gate = script.withLock { $0.syncGate }
        await gate?.wait()
        let result = script.withLock { script -> Result<Void, PurchaseClientError> in
            if case .success = script.sync {
                script.current += script.syncFinds
                script.history += script.syncFinds
            }
            return script.sync
        }
        try result.get()
    }

    func canMakePayments() -> Bool { script.withLock { $0.canMakePayments } }
}

/// Polls the main actor until `condition` holds or `limit` passes.
@MainActor
func eventually(within limit: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + limit
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// FS-27 AC-1…10, 16, 17 against a scripted App Store: the store's state
/// machine. `PurchaseStoreKitSessionTests` runs the real StoreKit client
/// against `ShotDex.storekit`.
@MainActor
final class PurchaseStoreTests {
    private var suites: [String] = []

    deinit {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    func freshDefaults() -> UserDefaults {
        let name = "PurchaseStoreTests.\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    func makeStore(_ script: ScriptedPurchaseClient.Script = .init()) -> (PurchaseStore, ScriptedPurchaseClient) {
        let client = ScriptedPurchaseClient(script)
        return (PurchaseStore(client: client, defaults: freshDefaults()), client)
    }

    static let owned = PurchaseEntitlementRulesTests.record()
    static let ownedAgain = PurchaseEntitlementRulesTests.record(id: 2)

    // MARK: AC-1, AC-17 — the product

    /// AC-1: the price is the product's, whatever it is — nothing written in code.
    @Test func priceComesFromTheProduct() async {
        var raised = ScriptedPurchaseClient.unlock
        raised.displayPrice = "$12.99"
        raised.price = 12.99
        let (store, _) = makeStore(.init(product: .success(raised)))
        #expect(store.product == .loading)
        await store.loadProduct()
        #expect(store.product.info?.displayPrice == "$12.99")
        #expect(store.product.info?.price == 12.99)
    }

    /// AC-17: never reached the App Store → unavailable; the sheet's retry
    /// loop shows the price as soon as the connection is back.
    @Test func noProductsOffline() async {
        let (store, client) = makeStore(.init(product: .failure(.failure(.network))))
        await store.loadProduct()
        #expect(store.product == .unavailable(.network))

        let retrying = Task { await store.keepLoadingProduct(retryEvery: .milliseconds(20)) }
        #expect(await eventually { client.read { $0.productCalls } >= 3 }, "it keeps trying")
        #expect(store.product == .unavailable(.network))
        client.edit { $0.product = .success(ScriptedPurchaseClient.unlock) }
        await retrying.value
        #expect(store.product.info?.displayPrice == "$9.99")
        #expect(PurchaseStore.productRetryInterval < .seconds(3), "AC-17: price back within 3 s")

        // A product the App Store does not list is not "offline".
        let (missing, _) = makeStore(.init(product: .success(nil)))
        await missing.loadProduct()
        #expect(missing.product == .unavailable(.productUnavailable))
    }

    @Test func retryLoopStopsWhenThePriceIsKnownOrTheSheetCloses() async {
        let (known, knownClient) = makeStore()
        await known.keepLoadingProduct(retryEvery: .milliseconds(10))
        #expect(knownClient.read { $0.productCalls } == 1)

        let (offline, offlineClient) = makeStore(.init(product: .failure(.failure(.network))))
        let retrying = Task { await offline.keepLoadingProduct(retryEvery: .milliseconds(10)) }
        #expect(await eventually { offlineClient.read { $0.productCalls } >= 2 }, "the loop is running")
        retrying.cancel()
        await retrying.value
        let calls = offlineClient.read { $0.productCalls }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(offlineClient.read { $0.productCalls } <= calls + 1, "no more tries after the sheet closed")
        #expect(offline.product == .unavailable(.network))
    }

    /// A known price is kept when a later retry fails; a cancelled load
    /// changes nothing.
    @Test func knownPriceSurvivesAFailedOrCancelledReload() async {
        let (store, client) = makeStore()
        await store.loadProduct()
        client.edit { $0.product = .failure(.failure(.network)) }
        await store.loadProduct()
        #expect(store.product.info?.displayPrice == "$9.99")

        let (fresh, freshClient) = makeStore(.init(product: .failure(.cancelled)))
        await fresh.loadProduct()
        #expect(fresh.product == .loading, "a closed sheet is not an error")
        freshClient.edit { $0.product = .failure(.failure(.notAllowed)) }
        await fresh.loadProduct()
        #expect(fresh.product == .unavailable(.notAllowed))
    }

    // MARK: AC-3, AC-5 — buying

    /// AC-3: closing the App Store sheet — returned or thrown — is silent.
    @Test func cancelIsSilent() async {
        let (store, _) = makeStore(.init(purchases: [.success(.cancelled), .failure(.cancelled)]))
        #expect(await store.purchase() == false)
        #expect(store.flow == .idle)
        #expect(await store.purchase() == false)
        #expect(store.flow == .idle, "a thrown cancel is not a failure either")
        #expect(store.entitlement == .notPurchased)
    }

    /// AC-5: a network failure says so and Try Again (another purchase) works.
    @Test func failureShowsRetry() async {
        let (store, _) = makeStore(.init(purchases: [.failure(.failure(.network)), .success(.completed(Self.owned))]))
        #expect(await store.purchase() == false)
        #expect(store.flow == .failed(.network))
        #expect(store.entitlement == .notPurchased)
        #expect(await store.purchase() == true, "Try Again")
        #expect(store.flow == .idle)
        #expect(store.entitlement == .purchased)
    }

    @Test(arguments: [PurchaseFailure.notAllowed, .productUnavailable, .other])
    func everyThrownFailureIsShown(_ failure: PurchaseFailure) async {
        let (store, _) = makeStore(.init(purchases: [.failure(.failure(failure))]))
        #expect(await store.purchase() == false)
        #expect(store.flow == .failed(failure))
    }

    /// The App Store finished a transaction that unlocks nothing (refunded,
    /// shared, wrong product): a failure, then the device's own answer is read.
    @Test(arguments: [
        PurchaseEntitlementRulesTests.record(ownership: .familyShared),
        PurchaseEntitlementRulesTests.record(revoked: .now),
        PurchaseEntitlementRulesTests.record(product: "com.hoangtuan.shotdex.other"),
    ])
    func completedButNotGrantingFails(_ record: PurchaseTransactionRecord) async {
        let (store, _) = makeStore(.init(purchases: [.success(.completed(record))]))
        #expect(await store.purchase() == false)
        #expect(store.flow == .failed(.other))
        #expect(store.entitlement == .notPurchased)

        // The device's own answer wins when it does own the Unlock.
        let gate = PurchaseTestGate()
        let (owner, ownerClient) = makeStore(.init(purchases: [.success(.completed(record))], purchaseGate: gate))
        await owner.refreshEntitlement()
        let buying = Task { await owner.purchase() }
        #expect(await eventually { gate.arrived == 1 })
        ownerClient.edit { $0.current = [Self.owned] }
        gate.open()
        #expect(await buying.value == true)
        #expect(owner.flow == .idle)
    }

    /// Two taps send one purchase; `.purchasing` shows while it is out.
    @Test func doubleTapPurchasesOnce() async {
        let gate = PurchaseTestGate()
        let (store, client) = makeStore(.init(purchases: [.success(.completed(Self.owned))], purchaseGate: gate))
        let first = Task { await store.purchase() }
        #expect(await eventually { gate.arrived == 1 })
        #expect(store.flow == .purchasing)
        #expect(await store.purchase() == false, "the second tap does nothing")
        gate.open()
        #expect(await first.value == true)
        #expect(client.read { $0.purchaseCalls } == 1)
    }

    /// FS-27 §7: a remembered "purchased" is not proof — it is checked
    /// before the App Store sheet is skipped.
    @Test func rememberedPurchaseIsCheckedBeforeSkippingTheSheet() async {
        let defaults = freshDefaults()
        defaults.set("purchased", forKey: PurchaseStore.lastEntitlementKey)
        let client = ScriptedPurchaseClient(.init(purchases: [.success(.cancelled)]))
        let store = PurchaseStore(client: client, defaults: defaults)
        #expect(store.entitlement == .purchased, "first frame")
        #expect(await store.purchase() == false)
        #expect(client.read { $0.purchaseCalls } == 1, "the sheet was shown")
        #expect(store.entitlement == .notPurchased)
    }

    @Test func rememberedPurchaseThatHoldsSkipsTheSheet() async {
        let defaults = freshDefaults()
        defaults.set("purchased", forKey: PurchaseStore.lastEntitlementKey)
        let client = ScriptedPurchaseClient(.init(current: [Self.owned]))
        let store = PurchaseStore(client: client, defaults: defaults)
        #expect(await store.purchase() == true)
        #expect(client.read { $0.purchaseCalls } == 0)
        #expect(client.read { $0.entitlementCalls } == 1, "checked once")
    }

    /// Screen Time turned off after a failure: the old failure is not left on screen.
    @Test func paymentsOffClearsAnOlderFailure() async {
        let (store, client) = makeStore(.init(purchases: [.failure(.failure(.network))]))
        await store.purchase()
        #expect(store.flow == .failed(.network))
        client.edit { $0.canMakePayments = false }
        #expect(await store.purchase() == false)
        #expect(store.flow == .idle)
    }

    // MARK: AC-4 — Ask to Buy

    /// AC-4: Ask to Buy waits; the approval arriving through the listener
    /// unlocks without a tap, and one that came while the app was closed
    /// unlocks at the next launch.
    @Test func askToBuyApprovedLater() async {
        let (store, client) = makeStore(.init(purchases: [.success(.pending)]))
        store.start()
        defer { store.stop() }
        #expect(await store.purchase() == false)
        #expect(store.flow == .waitingForApproval)
        #expect(store.entitlement != .purchased)

        client.edit { $0.current = [Self.owned]; $0.history = [Self.owned] }
        client.send(Self.owned)
        #expect(await eventually { store.entitlement == .purchased }, "unlocked within 2 s, no action")
        #expect(store.flow == .idle)

        let (relaunched, _) = makeStore(.init(current: [Self.owned], history: [Self.owned]))
        relaunched.start()
        defer { relaunched.stop() }
        #expect(await eventually { relaunched.entitlement == .purchased })
    }

    /// Approved (or bought on another device) while the App Store call was
    /// still out: whatever the call returns, the store ends unlocked and idle.
    @Test func grantDuringPurchaseWins() async {
        let gate = PurchaseTestGate()
        let (store, client) = makeStore(.init(purchases: [.success(.pending)], purchaseGate: gate))
        store.start()
        defer { store.stop() }
        #expect(await eventually { client.read { $0.entitlementCalls } >= 1 })
        let buying = Task { await store.purchase() }
        #expect(await eventually { gate.arrived == 1 })
        client.send(Self.owned)
        #expect(await eventually { store.entitlement == .purchased })
        #expect(store.flow == .idle, "no spinner over an unlocked account")
        gate.open()
        #expect(await buying.value == true)
        #expect(store.flow == .idle)
    }

    /// A declined Ask to Buy sends nothing; closing the sheet clears the wait.
    @Test func resetFlowClearsWaitingAndFailures() async {
        let (store, client) = makeStore(.init(purchases: [.success(.pending), .failure(.failure(.other))]))
        await store.purchase()
        #expect(store.flow == .waitingForApproval)
        store.resetFlow()
        #expect(store.flow == .idle)
        await store.purchase()
        #expect(store.flow == .failed(.other))
        store.resetFlow()
        #expect(store.flow == .idle)
        // An approval after the wait was cleared still unlocks.
        store.start()
        defer { store.stop() }
        client.send(Self.owned)
        #expect(await eventually { store.entitlement == .purchased })
        #expect(store.flow == .idle)
    }

    @Test func resetFlowLeavesAPurchaseInFlight() async {
        let gate = PurchaseTestGate()
        let (store, _) = makeStore(.init(purchases: [.success(.cancelled)], purchaseGate: gate))
        let buying = Task { await store.purchase() }
        #expect(await eventually { gate.arrived == 1 })
        store.resetFlow()
        #expect(store.flow == .purchasing)
        gate.open()
        _ = await buying.value
        #expect(store.flow == .idle)
    }

    // MARK: AC-6 — restore

    /// AC-6: Restore finds the purchase, or says there is nothing; a closed
    /// sign-in is silent; failures say so and change nothing.
    @Test func restore() async {
        let (store, _) = makeStore(.init(syncFinds: [Self.owned]))
        await store.refreshEntitlement()
        #expect(store.entitlement == .notPurchased)
        #expect(await store.restore() == .restored)
        #expect(store.entitlement == .purchased)
        #expect(!store.isRestoring)
        #expect(await store.restore() == .restored, "again, already owned")

        let (stranger, _) = makeStore()
        #expect(await stranger.restore() == .nothingToRestore)
        #expect(stranger.entitlement == .notPurchased)

        let (closed, _) = makeStore(.init(sync: .failure(.cancelled)))
        #expect(await closed.restore() == .cancelled)
        for failure in [PurchaseFailure.network, .notAllowed, .other] {
            let (failing, _) = makeStore(.init(sync: .failure(.failure(failure))))
            #expect(await failing.restore() == .failed(failure))
            #expect(failing.entitlement == .unknown, "nothing read, nothing changed")
        }

        // Refunded before: nothing to restore, still `.revoked`.
        let refunded = PurchaseEntitlementRulesTests.record(revoked: .now)
        let (revoked, _) = makeStore(.init(history: [refunded]))
        #expect(await revoked.restore() == .nothingToRestore)
        #expect(revoked.entitlement == .revoked)
    }

    @Test func secondRestoreWhileOneIsOutDoesNothing() async {
        let gate = PurchaseTestGate()
        let (store, _) = makeStore(.init(syncFinds: [Self.owned], syncGate: gate))
        let first = Task { await store.restore() }
        #expect(await eventually { gate.arrived == 1 })
        #expect(store.isRestoring)
        #expect(await store.restore() == .cancelled)
        gate.open()
        #expect(await first.value == .restored)
        #expect(!store.isRestoring)
    }

    /// The race the serialized reads exist for: Restore while the launch
    /// check is still out reads after the sync, not the launch's answer.
    @Test func restoreDuringLaunchCheckReadsAfterTheSync() async {
        let gate = PurchaseTestGate()
        let (store, client) = makeStore(.init(syncFinds: [Self.owned], entitlementsGate: gate))
        store.start()
        defer { store.stop() }
        #expect(await eventually { gate.arrived == 1 })
        let restoring = Task { await store.restore() }
        // The sync has run once the account's purchase is in the script.
        #expect(await eventually { client.read { $0.current.count } == 1 })
        gate.open()
        #expect(await restoring.value == .restored)
        // Launch task done: its stale read was written before the restore's.
        #expect(await eventually { store.product != .loading })
        #expect(store.entitlement == .purchased)
        #expect(client.read { $0.entitlementCalls } == 2)
    }

    // MARK: AC-7, AC-9, AC-10, AC-16 — what counts

    /// AC-7: an owner is unlocked from the signed transaction on the device
    /// even when the App Store cannot be reached for the price.
    @Test func offlineEntitlementFromSignedTransaction() async {
        let (store, client) = makeStore(.init(product: .failure(.failure(.network)), current: [Self.owned], history: [Self.owned]))
        store.start()
        defer { store.stop() }
        #expect(await eventually { store.entitlement == .purchased && store.product != .loading })
        #expect(store.product == .unavailable(.network))
        #expect(await store.purchase() == true, "an owner never reaches the App Store sheet")
        #expect(client.read { $0.purchaseCalls } == 0)
    }

    /// AC-9: an unverified transaction unlocks nothing — on the device, from
    /// a purchase, or through the listener.
    @Test func unverifiedIsNotEntitled() async {
        let forged = PurchaseEntitlementRulesTests.record(verified: false)
        let (store, client) = makeStore(.init(purchases: [.success(.completed(forged))], current: [forged], history: [forged]))
        await store.refreshEntitlement()
        #expect(store.entitlement == .notPurchased)
        #expect(await store.purchase() == false)
        #expect(store.flow == .failed(.unverified))
        #expect(store.entitlement == .notPurchased)

        store.start()
        defer { store.stop() }
        #expect(await eventually { store.product != .loading })
        let refreshes = client.read { $0.entitlementCalls }
        client.send(forged)
        // A later real grant proves the forged one was handled first.
        client.send(Self.ownedAgain)
        #expect(await eventually { store.entitlement == .purchased })
        #expect(client.read { $0.entitlementCalls } == refreshes + 1, "the forged update took the refresh path, not a grant")
    }

    /// AC-10: a family-shared transaction (Family Sharing is off, so the App
    /// Store should never send one) unlocks nothing.
    @Test func familySharedIsNotEntitled() async {
        let shared = PurchaseEntitlementRulesTests.record(ownership: .familyShared)
        let (store, client) = makeStore(.init(current: [shared], history: [shared]))
        store.start()
        defer { store.stop() }
        #expect(await eventually { store.entitlement == .notPurchased })
        let refreshes = client.read { $0.entitlementCalls }
        client.send(shared)
        #expect(await eventually { client.read { $0.entitlementCalls } > refreshes }, "handled")
        #expect(store.entitlement == .notPurchased)
    }

    /// AC-16: Screen Time off → no App Store sheet; Restore still runs; on
    /// again → buying works.
    @Test func paymentsDisabled() async {
        let (store, client) = makeStore(.init(purchases: [.success(.completed(Self.owned))], syncFinds: [], canMakePayments: false))
        await store.loadProduct()
        #expect(!store.canMakePayments)
        #expect(store.product.info != nil, "the price still shows")
        #expect(await store.purchase() == false)
        #expect(client.read { $0.purchaseCalls } == 0)
        #expect(store.flow == .idle)
        #expect(await store.restore() == .nothingToRestore, "Restore still runs")

        client.edit { $0.canMakePayments = true }
        #expect(await store.purchase() == true)
        #expect(store.canMakePayments)
        #expect(client.read { $0.purchaseCalls } == 1)
    }

    // MARK: AC-8 — refunds, and the listener

    /// AC-8 (store half): a refund through the listener turns the purchase
    /// into `.revoked`; nothing else is touched here.
    @Test func refundRevokes() async {
        let defaults = freshDefaults()
        let client = ScriptedPurchaseClient(.init(current: [Self.owned], history: [Self.owned]))
        let store = PurchaseStore(client: client, defaults: defaults)
        store.start()
        defer { store.stop() }
        #expect(await eventually { store.entitlement == .purchased })
        let refunded = PurchaseEntitlementRulesTests.record(revoked: .now)
        client.edit { $0.current = []; $0.history = [refunded] }
        client.send(refunded)
        #expect(await eventually { store.entitlement == .revoked })
        #expect(defaults.string(forKey: PurchaseStore.lastEntitlementKey) == "revoked")
    }

    @Test func otherProductsAreIgnored() async {
        let (store, client) = makeStore()
        store.start()
        defer { store.stop() }
        #expect(await eventually { store.entitlement == .notPurchased })
        let refreshes = client.read { $0.entitlementCalls }
        client.send(PurchaseEntitlementRulesTests.record(product: "com.hoangtuan.shotdex.other"))
        client.send(PurchaseEntitlementRulesTests.record(id: 3, product: "com.hoangtuan.shotdex.other", revoked: .now))
        client.send(Self.ownedAgain)
        #expect(await eventually { store.entitlement == .purchased })
        #expect(client.read { $0.entitlementCalls } == refreshes, "no refresh for another product")
    }

    @Test func stopEndsListening() async {
        let (store, client) = makeStore()
        store.start()
        #expect(await eventually { store.entitlement == .notPurchased })
        store.stop()
        client.send(Self.owned)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(store.entitlement == .notPurchased)
    }

    /// `stop()` during the launch check: the check's answer and the product
    /// load never land.
    @Test func stopCancelsTheLaunchCheck() async {
        let gate = PurchaseTestGate()
        let (store, client) = makeStore(.init(current: [Self.owned], entitlementsGate: gate))
        store.start()
        #expect(await eventually { gate.arrived == 1 })
        store.stop()
        gate.open()
        // A later check on its own proves the cancelled one has come back.
        await store.refreshEntitlement()
        #expect(store.entitlement == .purchased)
        #expect(client.read { $0.productCalls } == 0, "no product load after stop()")
    }

    /// A slow read that began before a grant must not undo it: the launch
    /// check reads "nothing" from before the approval and is dropped.
    @Test func slowReadDoesNotOverwriteANewerGrant() async {
        let gate = PurchaseTestGate()
        let (store, client) = makeStore(.init(entitlementsGate: gate))
        store.start()
        defer { store.stop() }
        #expect(await eventually { gate.arrived == 1 })
        client.send(Self.owned)
        #expect(await eventually { store.entitlement == .purchased })
        gate.open()
        // The launch task loads the product after its read: once the price is
        // there, the stale read has come back.
        #expect(await eventually { store.product != .loading })
        #expect(store.entitlement == .purchased)
        #expect(client.read { $0.entitlementCalls } == 1)
    }

    // MARK: Remembered answer

    /// FS-27 §7: the last verified answer draws the first frame; the check
    /// at launch replaces it; every answer is written back.
    @Test func rememberedAnswerIsOnlyAFirstFrame() async {
        let defaults = freshDefaults()
        defaults.set("purchased", forKey: PurchaseStore.lastEntitlementKey)
        let store = PurchaseStore(client: ScriptedPurchaseClient(), defaults: defaults)
        #expect(store.entitlement == .purchased)
        await store.refreshEntitlement()
        #expect(store.entitlement == .notPurchased)
        #expect(defaults.string(forKey: PurchaseStore.lastEntitlementKey) == "notPurchased")
        #expect(PurchaseStore(client: ScriptedPurchaseClient(), defaults: defaults).entitlement == .notPurchased)

        let owner = PurchaseStore(client: ScriptedPurchaseClient(.init(current: [Self.owned])), defaults: defaults)
        await owner.refreshEntitlement()
        #expect(defaults.string(forKey: PurchaseStore.lastEntitlementKey) == "purchased")

        defaults.set("garbage", forKey: PurchaseStore.lastEntitlementKey)
        #expect(PurchaseStore(client: ScriptedPurchaseClient(), defaults: defaults).entitlement == .unknown)
    }

    /// `start()` twice opens one listener and checks once.
    @Test func startIsIdempotent() async {
        let (store, client) = makeStore()
        store.start()
        store.start()
        defer { store.stop() }
        #expect(await eventually { store.product != .loading })
        #expect(client.read { $0.updateStreams } == 1)
        #expect(client.read { $0.productCalls } == 1)
        #expect(client.read { $0.entitlementCalls } == 1)
    }
}
