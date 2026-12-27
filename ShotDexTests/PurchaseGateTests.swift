import Foundation
import Testing
@testable import ShotDex

/// FS-27 row 29e: the gate table (AC-14, AC-15), the start-gate rule behind
/// AC-8, resuming the action after a purchase (AC-2) and the refund banner.
@MainActor
final class PurchaseGateTests {
    typealias T = TrialClockTests
    private var suites: [String] = []
    private var stores: [AccessStore] = []

    deinit {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    func defaults() -> UserDefaults {
        let name = "PurchaseGateTests.\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    /// A store whose free week began 2026-12-01 09:00 and a device clock at
    /// `now` (12-10: over; 12-03: day 3).
    func makeStore(_ script: ScriptedPurchaseClient.Script = .init(), now: Date = T.date(2026, 12, 10, 12),
                   override: EntitlementOverride? = nil, owner: Bool = false) -> (AccessStore, ScriptedPurchaseClient) {
        let client = ScriptedPurchaseClient(script)
        let defaults = defaults()
        defaults.set(PurchaseEntitlement.notPurchased.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        let purchases = PurchaseStore(client: client, defaults: defaults)
        let start = T.date(2026, 12, 1, 9)
        let storage = MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start))
        let clock = TestDeviceClock(now)
        let store = AccessStore(purchases: purchases, storage: storage,
                                appTransactions: ScriptedAppTransactionSource(.unavailable),
                                now: { clock.now }, calendar: T.calendar(), ownerBuild: owner, override: override,
                                readDeadline: .seconds(5))
        stores.append(store)
        return (store, client)
    }

    static let locked: [AccessState] = [.locked(.trialEnded), .locked(.refunded)]
    static let open: [AccessState] = [
        .trial(daysLeft: 5, endsAt: T.date(2026, 12, 8, 9)), .unlocked(.purchased), .unlocked(.ownerBuild),
        .unlocked(.debugOverride),
    ]

    // MARK: AC-14 — every paid action is gated, by the table

    @Test func everyPaidActionIsGated() {
        for action in PaidAction.allCases {
            for state in Self.locked {
                #expect(PurchaseGate.decide(action, state: state) == .needsUnlock(action), "\(action) \(state)")
            }
            for state in Self.open {
                #expect(PurchaseGate.decide(action, state: state) == .proceed, "\(action) \(state)")
            }
            #expect(PurchaseGate.decide(action, state: .checking) == .checkPurchase)
            // Still unread after the check: the sheet, not a wait for ever.
            #expect(PurchaseGate.decideAfterCheck(action, state: .checking) == .needsUnlock(action))
            #expect(PurchaseGate.decideAfterCheck(action, state: .unlocked(.purchased)) == .proceed)
        }
    }

    /// FS-27 §3.2 row by row: each entry's sentence and board state.
    @Test func gateTableMatchesTheSpec() {
        let expected: [PaidAction: (GateReason, GateKind)] = [
            .editorSave: (.savingEdits, .save), .editorSaveAsCopy: (.savingEdits, .save),
            .photoExport: (.exportingEditedPhotos, .save), .editorShare: (.savingEdits, .save),
            .pasteEdits: (.savingEdits, .save), .batchEdit: (.savingEdits, .save),
            .viewerRotate: (.savingRotatedPhotos, .save), .viewerTrim: (.savingTrimmedVideos, .save),
            .serverEditSave: (.savingEdits, .save),
            .videoStudioExport: (.exportingVideo, .save), .videoStudioShare: (.exportingVideo, .save),
            .collageSave: (.savingCollages, .save), .markupSave: (.savingMarkup, .save),
            .combineSave: (.savingCombinedPhotos, .save),
            .resizeSave: (.savingResizedCopies, .save), .compressVideos: (.compressingVideos, .save),
            .backupCreateJob: (.backingUp, .backup), .backupNow: (.backingUp, .backup),
            .backupContinue: (.backingUp, .backup), .uploadToServer: (.backingUp, .backup),
            .commonPhotosTransfer: (.backingUp, .backup),
            .importFromServer: (.downloadingFromServers, .download), .keepServerPhoto: (.downloadingFromServers, .download),
            .saveServerPhotoToPhotos: (.downloadingFromServers, .download),
            .copyFromDrive: (.copyingToDevice, .download), .copyFromCard: (.copyingToDevice, .download),
            .copyFromFiles: (.copyingToDevice, .download),
            .sourceSync: (.syncingSources, .sync), .onServerCheck: (.syncingSources, .sync),
            .sharedIndex: (.syncingSources, .sync),
        ]
        #expect(Set(expected.keys) == Set(PaidAction.allCases))
        for action in PaidAction.allCases {
            let (reason, kind) = expected[action]!
            #expect(action.reason == reason, "\(action)")
            #expect(action.reason.kind == kind, "\(action)")
        }
        // Every sentence and every board gate state is reached by some action.
        #expect(Set(PaidAction.allCases.map(\.reason)) == Set(GateReason.allCases))
        #expect(Set(PaidAction.allCases.map(\.reason.kind)) == Set(GateKind.allCases))
        #expect(Set(PaidAction.allCases.map(\.followUp)) == Set(GateFollowUp.allCases))
    }

    /// What the sheet and Onboarding sell: nothing about an editor or making
    /// videos, which the app no longer offers.
    @Test func offerPromisesOnlyWhatTheAppDoes() {
        #expect(UnlockCopy.paidRows.map(\.text) == [
            "Save Markup, rotations and trims",
            "Save collages and combined photos",
            "Resize photos and compress videos",
            "Back up to your NAS or server",
            "Server downloads and source syncing",
        ])
        #expect(UnlockCopy.alwaysFreeLine == "Browse your library, see every detail and organize your photos.")
        let words = UnlockCopy.paidRows.map(\.text)
            + [UnlockCopy.alwaysFreeLine, UnlockCopy.onboarding(.noPrice), UnlockCopy.onboarding(.price("$9.99"))]
        for text in words {
            #expect(!text.localizedCaseInsensitiveContains("edit"), "\(text)")
            #expect(!text.localizedCaseInsensitiveContains("video export"), "\(text)")
        }
    }

    /// One sentence per reason and device, each the spec's, none empty.
    @Test func everyReasonHasItsSentence() {
        #expect(UnlockCopy.sentence(.savingEdits, device: .iPhone) == "Saving edits needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.savingRotatedPhotos, device: .iPhone) == "Saving rotated photos needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.savingTrimmedVideos, device: .iPhone) == "Saving trimmed videos needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.exportingEditedPhotos, device: .mac) == "Exporting edited photos needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.savingMarkup, device: .iPhone) == "Saving Markup needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.backingUp, device: .iPad) == "Backing up needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.copyingToDevice, device: .iPhone) == "Copying photos to this iPhone needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.copyingToDevice, device: .mac) == "Copying photos to this Mac needs ShotDex Unlock.")
        for device in [UnlockCopy.Device.iPhone, .iPad, .mac] {
            let sentences = GateReason.allCases.map { UnlockCopy.sentence($0, device: device) }
            #expect(Set(sentences).count == GateReason.allCases.count)
            #expect(sentences.allSatisfy { $0.hasSuffix("needs ShotDex Unlock.") })
        }
        for followUp in GateFollowUp.allCases {
            #expect(!UnlockCopy.followUp(followUp, subject: nil).isEmpty)
            #expect(!UnlockCopy.followUp(followUp, subject: "NAS Home").isEmpty)
        }
        #expect(UnlockCopy.followUp(.backupPaused, subject: "NAS Home") == "Backup to NAS Home is paused. Nothing on NAS Home was removed.")
        #expect(UnlockCopy.followUp(.sourceAdded, subject: "Client Shoots") == "Client Shoots was added. It syncs as soon as you unlock.")
    }

    /// AC-14 through the store, as every device calls it: expired → each row
    /// asks for the sheet; unlocked → none does.
    @Test func everyPaidActionIsGatedThroughTheStore() async {
        let (expired, _) = makeStore(override: .expired)
        let (unlocked, _) = makeStore(override: .unlocked)
        let (inWeek, _) = makeStore(now: T.date(2026, 12, 3, 12))
        for action in PaidAction.allCases {
            #expect(await expired.decide(action) == .needsUnlock(action))
            #expect(await unlocked.decide(action) == .proceed)
            #expect(await inWeek.decide(action) == .proceed)
        }
    }

    /// The purchase unread at the gate is read before deciding: an owner is
    /// never shown the sheet.
    @Test func uncheckedPurchaseIsReadBeforeTheSheet() async {
        var script = ScriptedPurchaseClient.Script()
        script.current = [PurchaseEntitlementRulesTests.record()]
        let client = ScriptedPurchaseClient(script)
        let purchases = PurchaseStore(client: client, defaults: defaults())   // nothing remembered: .unknown
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 10))
        let store = AccessStore(purchases: purchases,
                                storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                                appTransactions: ScriptedAppTransactionSource(.unavailable),
                                now: { clock.now }, calendar: T.calendar(), ownerBuild: false)
        stores.append(store)
        #expect(store.state == .checking)
        #expect(await store.decide(.editorSave) == .proceed)
        #expect(client.read { $0.entitlementCalls } == 1)
    }

    // MARK: AC-15 — what stays free never reaches the gate

    @Test func neverGated() {
        let paid = Set(PaidAction.allCases.map(\.rawValue))
        let free = Set(FreeAction.allCases.map(\.rawValue))
        #expect(paid.isDisjoint(with: free))
        // The free list holds no case the table could mistake for a paid one.
        for action in FreeAction.allCases {
            #expect(PaidAction(rawValue: action.rawValue) == nil, "\(action)")
        }
        // FS-27 §3.1: browsing, every editing tool, originals, organising,
        // adding a source and the purchase itself.
        for name in ["browseLibrary", "useEditingTools", "revertToOriginal", "shareOriginal", "delete", "rate",
                     "addSource", "indexPhotosLibrary", "openServerPhoto", "restorePurchases", "unlockSheet"] {
            #expect(FreeAction(rawValue: name) != nil, "\(name)")
        }
    }

    // MARK: AC-8, AC-27 — gate at the start, not at the end

    @Test func revocationLocksNextStartOnly() {
        // Opened while bought; refunded before Save: this session still saves.
        let open = GateSession(startedWith: .unlocked(.purchased))
        #expect(open.decide(.editorSave, now: .locked(.refunded)) == .proceed)
        // Opened in the last day of the week, saved after it ended.
        let lastDay = GateSession(startedWith: .trial(daysLeft: 0, endsAt: T.date(2026, 12, 8, 9)))
        #expect(lastDay.decide(.videoStudioExport, now: .locked(.trialEnded)) == .proceed)
        // The next session asks again.
        let next = GateSession(startedWith: .locked(.refunded))
        #expect(next.decide(.editorSave, now: .locked(.refunded)) == .needsUnlock(.editorSave))
        // …and is let through if ShotDex was bought meanwhile.
        #expect(next.decide(.editorSave, now: .unlocked(.purchased)) == .proceed)
    }

    /// The banner says it once per refund; a new purchase arms it again.
    @Test func refundBannerShowsOnce() async {
        let refunded = PurchaseEntitlementRulesTests.record(revoked: T.date(2026, 12, 9))
        var script = ScriptedPurchaseClient.Script()
        script.history = [refunded]
        let (store, client) = makeStore(script)
        let defaults = defaults()
        #expect(store.takeRefundNotice(defaults: defaults) == false)   // not read yet: not bought
        await store.purchases.refreshEntitlement()
        #expect(store.state == .locked(.refunded))
        #expect(store.takeRefundNotice(defaults: defaults))
        #expect(store.takeRefundNotice(defaults: defaults) == false)
        // Bought again, then refunded again: a second banner.
        client.edit { $0.current = [PurchaseEntitlementRulesTests.record(id: 2)] }
        await store.purchases.refreshEntitlement()
        #expect(store.takeRefundNotice(defaults: defaults) == false)
        client.edit {
            $0.current = []
            $0.history = [refunded, PurchaseEntitlementRulesTests.record(id: 2, revoked: T.date(2026, 12, 10))]
        }
        await store.purchases.refreshEntitlement()
        #expect(store.takeRefundNotice(defaults: defaults))
    }

    /// DEBUG `-ShotDexEntitlement refunded` (row 29i screenshots): locked
    /// as refunded, and the notice once — after this launch's read.
    @Test func refundedOverrideGivesTheNoticeOnce() async {
        let (store, _) = makeStore(override: .refunded)
        let defaults = defaults()
        #expect(store.state == .locked(.refunded))
        #expect(store.takeRefundNotice(defaults: defaults) == false, "not read from StoreKit yet")
        await store.purchases.refreshEntitlement()
        #expect(store.takeRefundNotice(defaults: defaults))
        #expect(store.takeRefundNotice(defaults: defaults) == false)
    }

    @Test func refundNoticeRules() {
        #expect(RefundNotice.shouldShow(.locked(.refunded), alreadyShown: false))
        #expect(!RefundNotice.shouldShow(.locked(.refunded), alreadyShown: true))
        #expect(!RefundNotice.shouldShow(.locked(.trialEnded), alreadyShown: false))
        // A refund inside the week keeps the week: no banner until it ends.
        #expect(!RefundNotice.shouldShow(.trial(daysLeft: 3, endsAt: T.date(2026, 12, 8)), alreadyShown: false))
        #expect(RefundNotice.shownFlag(after: .unlocked(.purchased), alreadyShown: true) == false)
        #expect(RefundNotice.shownFlag(after: .checking, alreadyShown: true))
    }

    // MARK: AC-2 — the action runs on after the purchase

    @Test func purchaseResumesTheAction() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.completed(PurchaseEntitlementRulesTests.record()))]
        let (store, client) = makeStore(script)
        await store.purchases.refreshEntitlement()
        #expect(await store.decide(.editorSave) == .needsUnlock(.editorSave))
        var saves = 0
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .gate(.editorSave)) { saves += 1 }, access: store)
        #expect(model.content.board == .gateSave)
        await model.primaryTapped()
        #expect(model.isFinished)          // the sheet closes itself
        #expect(saves == 0)                // …and the action waits for it to be gone
        model.closed()
        #expect(await eventually { saves == 1 })
        model.closed()                     // onDisappear and onDismiss both
        try? await Task.sleep(for: .milliseconds(50))
        #expect(saves == 1)
        #expect(store.state == .unlocked(.purchased))
        #expect(client.read { $0.purchaseCalls } == 1)
        // A late approval or a second unlock never saves twice.
        model.accessChanged()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(saves == 1)
        #expect(await store.decide(.editorSave) == .proceed)
    }

    /// Restore Purchases from a gate's sheet resumes the same way.
    @Test func restoreResumesTheAction() async {
        var script = ScriptedPurchaseClient.Script()
        script.syncFinds = [PurchaseEntitlementRulesTests.record()]
        let (store, _) = makeStore(script)
        await store.purchases.refreshEntitlement()
        var downloads = 0
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .gate(.importFromServer, subject: "NAS Home")) {
            downloads += 1
        }, access: store)
        await model.restoreTapped()
        #expect(model.isFinished)
        model.closed()
        #expect(await eventually { downloads == 1 })
    }

    /// Closing the sheet, cancelling, or finding nothing to restore: the
    /// action never runs (AC-3, AC-6) and nothing is lost.
    @Test func closingWithoutBuyingDoesNotResume() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.cancelled)]
        let (store, _) = makeStore(script)
        await store.purchases.refreshEntitlement()
        var saves = 0
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .gate(.editorSave)) { saves += 1 }, access: store)
        await model.primaryTapped()
        #expect(!model.isFinished)
        await model.restoreTapped()
        #expect(model.restoreOutcome == .nothingToRestore)
        #expect(model.content.footer == .nothingToRestore)
        model.closed()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(saves == 0)
    }

    /// Ask to Buy approved while the sheet waits (AC-4): the gate's action
    /// runs then, once.
    @Test func askToBuyApprovalResumesTheAction() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.pending)]
        let (store, client) = makeStore(script)
        store.purchases.start()
        defer { store.purchases.stop() }
        await store.purchases.refreshEntitlement()
        var backups = 0
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .gate(.backupNow)) { backups += 1 }, access: store)
        await model.primaryTapped()
        #expect(model.content.board == .pending)
        #expect(model.content.primary == .waitingForApproval)
        client.send(PurchaseEntitlementRulesTests.record())
        #expect(await eventually { model.isUnlocked })
        model.accessChanged()
        #expect(model.isFinished)
        model.closed()
        #expect(await eventually { backups == 1 })
    }

    /// From Settings the sheet stays and says it is unlocked; nothing to resume.
    @Test func settingsSheetShowsUnlockedAfterBuying() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.completed(PurchaseEntitlementRulesTests.record()))]
        let (store, _) = makeStore(script)
        await store.purchases.refreshEntitlement()
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .settings), access: store)
        #expect(model.content.board == .offer)
        await model.primaryTapped()
        #expect(!model.isFinished)
        #expect(model.content.board == .unlocked)
        #expect(model.content.primary == .done)
        await model.primaryTapped()   // Done
        #expect(model.isFinished)
    }

    #if DEBUG
    @Test func demoArgumentParses() {
        #expect(UnlockDemo.parse(["-ShotDexUnlockSheet", "gateSync"])?.state == .gateSync)
        #expect(UnlockDemo.parse(["-ShotDexUnlockSheet", "nonsense"]) == nil)
        #expect(UnlockDemo.parse(["-ShotDexUnlockSheet"]) == nil)
        #expect(UnlockDemo(state: .gateBackup).prompt == .gate(.backupNow, subject: "NAS Home"))
        var input = UnlockSheetMappingTests.input()
        input.product = .loading
        UnlockDemo(state: .offline).apply(to: &input)
        #expect(input.product == .unavailable(.network))
        input.product = .unavailable(.productUnavailable)
        UnlockDemo(state: .pending).apply(to: &input)
        #expect(input.flow == .waitingForApproval)
        #expect(input.product.info == UnlockDemo.configuredProduct)
    }
    #endif
}

/// The Unlock sheet's state, case by case — what each board state draws
/// (FS-27 §6), and the Settings value (AC-18).
struct UnlockSheetMappingTests {
    typealias T = TrialClockTests
    static let product = PurchaseProductInfo(id: PurchaseProduct.unlockID, displayName: "ShotDex Unlock",
                                             displayPrice: "$9.99", price: 9.99)
    static let endsAt = T.date(2026, 12, 8, 9)

    static func input(_ prompt: UnlockPrompt = .settings, access: AccessState = .locked(.trialEnded),
                      trial: TrialStatus? = .ended(endedAt: T.date(2026, 12, 8, 9)),
                      flow: PurchaseFlowState = .idle, product: PurchaseProductState = .available(product),
                      canMakePayments: Bool = true, isRestoring: Bool = false,
                      restore: PurchaseRestoreOutcome? = nil) -> UnlockSheetInput {
        UnlockSheetInput(prompt: prompt, access: access, trial: trial, flow: flow, product: product,
                         canMakePayments: canMakePayments, isRestoring: isRestoring, restoreOutcome: restore)
    }

    static func content(_ input: UnlockSheetInput) -> UnlockSheetContent { UnlockSheetRules.content(input) }

    /// One input per board state; every one of the nine is reachable.
    static func input(for state: UnlockBoardState) -> UnlockSheetInput {
        switch state {
        case .offer: input()
        case .trial: input(access: .trial(daysLeft: 5, endsAt: endsAt), trial: .active(endsAt: endsAt, daysLeft: 5))
        case .gateSave: input(.gate(.markupSave))
        case .gateBackup: input(.gate(.backupNow, subject: "NAS Home"))
        case .gateDownload: input(.gate(.importFromServer, subject: "NAS Home"))
        case .gateSync: input(.gate(.sourceSync, subject: "Client Shoots"))
        case .pending: input(flow: .waitingForApproval)
        case .offline: input(product: .unavailable(.network))
        case .unlocked: input(access: .unlocked(.purchased))
        }
    }

    @Test func everyBoardStateIsReachable() {
        for state in UnlockBoardState.allCases {
            #expect(Self.content(Self.input(for: state)).board == state, "\(state)")
        }
    }

    /// What the boards draw per state: card, lists, buttons, footer.
    @Test func boardStates() {
        let offer = Self.content(Self.input(for: .offer))
        #expect(offer.card == .trialEnded(endedAt: Self.endsAt))
        #expect(offer.showsLists && !offer.isUnlocked)
        #expect(offer.primary == .unlock(price: "$9.99") && offer.isPrimaryEnabled)
        #expect(offer.showsRestore && offer.footer == .worksEverywhere)

        let trial = Self.content(Self.input(for: .trial))
        #expect(trial.card == .trial(daysLeft: 5, endsAt: Self.endsAt, fractionUsed: 2.0 / 7.0))

        let save = Self.content(Self.input(for: .gateSave))
        #expect(save.card == .gate(.savingMarkup, .workStaysOpen, subject: nil))
        let backup = Self.content(Self.input(for: .gateBackup))
        #expect(backup.card == .gate(.backingUp, .backupPaused, subject: "NAS Home"))
        let download = Self.content(Self.input(for: .gateDownload))
        #expect(download.card == .gate(.downloadingFromServers, .canStillBrowse, subject: "NAS Home"))
        let sync = Self.content(Self.input(for: .gateSync))
        #expect(sync.card == .gate(.syncingSources, .sourceAdded, subject: "Client Shoots"))

        let pending = Self.content(Self.input(for: .pending))
        #expect(pending.card == nil && pending.showsLists)
        #expect(pending.primary == .waitingForApproval && !pending.isPrimaryEnabled)
        #expect(!pending.showsRestore && pending.footer == .askToBuy)

        let offline = Self.content(Self.input(for: .offline))
        #expect(offline.card == nil)
        #expect(offline.primary == .unavailable && !offline.isPrimaryEnabled)
        #expect(offline.showsRestore && offline.footer == .offline)

        let unlocked = Self.content(Self.input(for: .unlocked))
        #expect(unlocked.isUnlocked && !unlocked.showsLists && unlocked.card == nil)
        #expect(unlocked.primary == .done && unlocked.isPrimaryEnabled)
        #expect(!unlocked.showsRestore && unlocked.footer == nil)
    }

    /// The states between the boards: loading, purchasing, failure, Screen
    /// Time, a missing product, a restore that found nothing.
    @Test func flowStates() {
        let loading = Self.content(Self.input(product: .loading))
        #expect(loading.board == .offer && loading.primary == .unavailable && !loading.isPrimaryEnabled)

        let buying = Self.content(Self.input(.gate(.collageSave), flow: .purchasing))
        #expect(buying.board == .gateSave && buying.primary == .purchasing(price: "$9.99") && !buying.isPrimaryEnabled)

        let failed = Self.content(Self.input(flow: .failed(.network)))
        #expect(failed.primary == .tryAgain && failed.isPrimaryEnabled)
        #expect(failed.footer == .purchaseFailed(.network))
        #expect(UnlockCopy.footer(failed.footer!) == "Couldn't complete the purchase. Check your connection and try again.")

        // AC-16: dimmed button, the Screen Time line, Restore still there.
        let off = Self.content(Self.input(canMakePayments: false))
        #expect(off.primary == .unlock(price: "$9.99") && !off.isPrimaryEnabled)
        #expect(off.footer == .paymentsOff && off.showsRestore)
        #expect(UnlockCopy.footer(.paymentsOff) == "Purchases are turned off on this device.")

        let missing = Self.content(Self.input(product: .unavailable(.productUnavailable)))
        #expect(missing.board == .offline && missing.footer == .productUnavailable)

        let nothing = Self.content(Self.input(restore: .nothingToRestore))
        #expect(nothing.footer == .nothingToRestore)
        #expect(UnlockCopy.footer(.nothingToRestore) == "No purchases to restore for this Apple Account.")
        let restoring = Self.content(Self.input(isRestoring: true))
        #expect(restoring.isRestoring)

        // Refunded after the week: its own card.
        let refunded = Self.content(Self.input(access: .locked(.refunded)))
        #expect(refunded.card == .refunded)
        // The DEBUG `expired` override with the real week still running: no date.
        let expired = Self.content(Self.input(trial: .active(endsAt: Self.endsAt, daysLeft: 3)))
        #expect(expired.card == .trialEnded(endedAt: nil))
    }

    @Test func primaryWords() {
        #expect(UnlockCopy.primary(.unlock(price: "$12.99")) == "Unlock for $12.99")
        #expect(UnlockCopy.primary(.waitingForApproval) == "Waiting for Approval")
        #expect(UnlockCopy.footer(.offline) == "Can't reach the App Store. Check your connection.")
    }

    @Test func weekBar() {
        #expect(UnlockSheetRules.fractionUsed(daysLeft: 7) == 0)
        #expect(UnlockSheetRules.fractionUsed(daysLeft: 0) == 1)
        #expect(UnlockSheetRules.fractionUsed(daysLeft: 9) == 0)
    }

    // MARK: AC-18 — the Settings row

    @Test func settingsValue() {
        #expect(UnlockStatusValue(.trial(daysLeft: 5, endsAt: Self.endsAt)) == .trial(daysLeft: 5))
        #expect(UnlockStatusValue(.unlocked(.purchased)) == .unlocked)
        #expect(UnlockStatusValue(.unlocked(.debugOverride)) == .unlocked)
        #expect(UnlockStatusValue(.unlocked(.ownerBuild)) == .developerBuild)
        #expect(UnlockStatusValue(.locked(.trialEnded)) == .notUnlocked)
        #expect(UnlockStatusValue(.locked(.refunded)) == .notUnlocked)
        #expect(UnlockStatusValue(.checking) == .checking)
        #expect(UnlockCopy.status(.trial(daysLeft: 5)) == "Free Trial · 5 Days Left")
        #expect(UnlockCopy.status(.trial(daysLeft: 1)) == "Free Trial · 1 Day Left")
        #expect(UnlockCopy.status(.trial(daysLeft: 0)) == "Free Trial · Ends Today")
        #expect(UnlockCopy.status(.unlocked) == "Unlocked")
        #expect(UnlockCopy.status(.developerBuild) == "Unlocked · Developer Build")
        #expect(UnlockCopy.status(.notUnlocked) == "Not Unlocked")
    }

    /// The Mac Settings row's `Unlock…` (row 29i): offered until unlocked,
    /// never beside `Unlocked` or `Unlocked · Developer Build`.
    @Test func macSettingsOffersUnlockUntilUnlocked() {
        #expect(UnlockStatusValue.trial(daysLeft: 5).offersUnlock)
        #expect(UnlockStatusValue.trial(daysLeft: 1).offersUnlock)
        #expect(UnlockStatusValue.trial(daysLeft: 0).offersUnlock)
        #expect(UnlockStatusValue.notUnlocked.offersUnlock)
        #expect(UnlockStatusValue.checking.offersUnlock)
        #expect(!UnlockStatusValue.unlocked.offersUnlock)
        #expect(!UnlockStatusValue.developerBuild.offersUnlock)
        #expect(UnlockCopy.settingsUnlockButton == "Unlock…")
        // The button goes exactly when the status reads Unlocked; a refund offers it again.
        let states: [AccessState] = [.trial(daysLeft: 5, endsAt: Self.endsAt), .locked(.trialEnded), .locked(.refunded),
                                     .checking, .unlocked(.purchased), .unlocked(.ownerBuild), .unlocked(.debugOverride)]
        for state in states {
            let value = UnlockStatusValue(state)
            #expect(value.offersUnlock == !UnlockCopy.status(value).hasPrefix("Unlocked"), "\(state)")
        }
    }
}

extension UnlockSheetMappingTests {
    /// The sidebar's short value (regular width).
    @Test func settingsShortValue() {
        #expect(UnlockCopy.shortStatus(.trial(daysLeft: 5)) == "5 Days Left")
        #expect(UnlockCopy.shortStatus(.trial(daysLeft: 1)) == "1 Day Left")
        #expect(UnlockCopy.shortStatus(.trial(daysLeft: 0)) == "Ends Today")
        #expect(UnlockCopy.shortStatus(.developerBuild) == "Unlocked")
        #expect(UnlockCopy.shortStatus(.notUnlocked) == "Not Unlocked")
    }
}

extension PurchaseGateTests {
    /// Closed first, bought later (another device, a late Ask to Buy): the
    /// action is not run behind the person's back.
    @Test func lateUnlockAfterCloseDoesNotResume() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.completed(PurchaseEntitlementRulesTests.record()))]
        let (store, _) = makeStore(script)
        await store.purchases.refreshEntitlement()
        var saves = 0
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .gate(.editorSave)) { saves += 1 }, access: store)
        model.closed()
        _ = await store.purchases.purchase()
        model.accessChanged()
        model.closed()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(saves == 0)
    }

    /// AC-8 through the store: a session opened while bought keeps saving
    /// after the refund; the next start asks.
    @Test func refundMidSessionKeepsThisSessionOnly() async {
        var script = ScriptedPurchaseClient.Script()
        script.current = [PurchaseEntitlementRulesTests.record()]
        let (store, client) = makeStore(script)
        await store.purchases.refreshEntitlement()
        #expect(store.state == .unlocked(.purchased))
        let session = GateSession(startedWith: store.state)
        client.edit {
            $0.current = []
            $0.history = [PurchaseEntitlementRulesTests.record(revoked: T.date(2026, 12, 9))]
        }
        await store.purchases.refreshEntitlement()
        #expect(store.state == .locked(.refunded))
        #expect(session.decide(.editorSave, now: store.state) == .proceed)
        #expect(await store.decide(.editorSave) == .needsUnlock(.editorSave))
    }

    @Test func refundNoticeFlagKeepsAcrossNeutralStates() async {
        for state in [AccessState.locked(.trialEnded), .checking, .trial(daysLeft: 3, endsAt: T.date(2026, 12, 8)),
                      .unlocked(.ownerBuild)] {
            #expect(RefundNotice.shownFlag(after: state, alreadyShown: true), "\(state)")
            #expect(!RefundNotice.shownFlag(after: state, alreadyShown: false), "\(state)")
        }
        // Stored under its key.
        var script = ScriptedPurchaseClient.Script()
        script.history = [PurchaseEntitlementRulesTests.record(revoked: T.date(2026, 12, 9))]
        let (store, _) = makeStore(script)
        let defaults = defaults()
        await store.purchases.refreshEntitlement()
        #expect(store.takeRefundNotice(defaults: defaults))
        #expect(defaults.bool(forKey: AccessStore.refundNoticeShownKey))
    }

    /// A lock read off last launch's remembered answer is checked against
    /// StoreKit first: bought on another device → no sheet.
    @Test func rememberedLockIsCheckedBeforeTheSheet() async {
        var script = ScriptedPurchaseClient.Script()
        script.current = [PurchaseEntitlementRulesTests.record()]
        let (store, client) = makeStore(script)   // remembers .notPurchased
        #expect(store.state == .locked(.trialEnded))
        #expect(await store.decide(.backupNow) == .proceed)
        #expect(client.read { $0.entitlementCalls } == 1)
        // Checked now: the next gate does not read again.
        _ = await store.decide(.backupNow)
        #expect(client.read { $0.entitlementCalls } == 1)
    }

    /// Unread and nothing bought: the sheet, after one read.
    @Test func unreadPurchaseWithNothingFoundAsksForTheSheet() async {
        let client = ScriptedPurchaseClient(.init())
        let purchases = PurchaseStore(client: client, defaults: defaults())
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 10))
        let store = AccessStore(purchases: purchases,
                                storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                                appTransactions: ScriptedAppTransactionSource(.unavailable),
                                now: { clock.now }, calendar: T.calendar(), ownerBuild: false)
        stores.append(store)
        #expect(await store.decide(.backupNow) == .needsUnlock(.backupNow))
        #expect(client.read { $0.entitlementCalls } == 1)
    }

    /// A banner is never shown from a remembered `revoked` before this
    /// launch's read.
    @Test func refundNoticeWaitsForTheCheck() async {
        var script = ScriptedPurchaseClient.Script()
        script.current = [PurchaseEntitlementRulesTests.record()]
        let defaults = defaults()
        let remembered = self.defaults()
        remembered.set(PurchaseEntitlement.revoked.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        let purchases = PurchaseStore(client: ScriptedPurchaseClient(script), defaults: remembered)
        #expect(purchases.entitlement == .revoked)
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 10))
        let access = AccessStore(purchases: purchases,
                                 storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                                 appTransactions: ScriptedAppTransactionSource(.unavailable),
                                 now: { clock.now }, calendar: T.calendar(), ownerBuild: false)
        stores.append(access)
        #expect(access.state == .locked(.refunded))
        #expect(access.takeRefundNotice(defaults: defaults) == false)
        await purchases.refreshEntitlement()      // re-bought meanwhile
        #expect(access.takeRefundNotice(defaults: defaults) == false)
        #expect(defaults.bool(forKey: AccessStore.refundNoticeShownKey) == false)
    }

    /// A failed purchase: Try Again, the sheet stays, nothing runs.
    @Test func failedPurchaseOffersTryAgain() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.failure(.failure(.network))]
        let (store, _) = makeStore(script)
        await store.purchases.refreshEntitlement()
        await store.purchases.loadProduct()
        var saves = 0
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .gate(.editorSave)) { saves += 1 }, access: store)
        await model.primaryTapped()
        #expect(model.content.primary == .tryAgain)
        #expect(model.content.footer == .purchaseFailed(.network))
        #expect(!model.isFinished)
        // A new sheet starts clean (row 29c resetFlow).
        let next = UnlockSheetModel(request: UnlockRequest(prompt: .settings), access: store)
        next.opened()
        #expect(next.content.primary == .unlock(price: "$9.99"))
        #expect(saves == 0)
    }

    @Test func failedRestoreSaysSo() async {
        var script = ScriptedPurchaseClient.Script()
        script.sync = .failure(.failure(.network))
        let (store, _) = makeStore(script)
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .settings), access: store)
        await model.restoreTapped()
        #expect(model.restoreOutcome == .failed(.network))
        #expect(model.content.footer == .restoreFailed(.network))
        #expect(UnlockCopy.footer(.restoreFailed(.network)) == "Can't reach the App Store. Check your connection.")
    }
}

extension UnlockSheetMappingTests {
    @Test func reminderAndRefundedGate() {
        let reminder = Self.content(Self.input(.reminder))
        #expect(reminder.board == .offer && reminder.card == .trialEnded(endedAt: Self.endsAt))
        // A gate's card wins over the refunded card.
        let gate = Self.content(Self.input(.gate(.backupNow), access: .locked(.refunded)))
        #expect(gate.card == .gate(.backingUp, .backupPaused, subject: nil))
        // Unlocked wins over a stale Ask to Buy wait.
        #expect(Self.content(Self.input(access: .unlocked(.purchased), flow: .waitingForApproval)).board == .unlocked)
        #expect(UnlockCopy.status(.checking) == "Checking…")
        #expect(UnlockCopy.shortStatus(.unlocked) == "Unlocked")
        #expect(UnlockCopy.followUp(.draftKept, subject: nil) == "Your project is saved as a draft.")
        #expect(UnlockCopy.footer(.purchaseFailed(.notAllowed)) == "Purchases are turned off on this device.")
        #expect(PaidAction.onServerCheck.followUp == .resumesAfterUnlock)
    }
}

extension PurchaseGateTests {
    /// A remembered `purchased` is not proof either: read before letting the
    /// action through (refunded while the app was closed).
    @Test func rememberedPurchaseIsReadBeforeProceeding() async {
        var script = ScriptedPurchaseClient.Script()
        script.history = [PurchaseEntitlementRulesTests.record(revoked: T.date(2026, 12, 9))]
        let client = ScriptedPurchaseClient(script)
        let remembered = defaults()
        remembered.set(PurchaseEntitlement.purchased.rawValue, forKey: PurchaseStore.lastEntitlementKey)
        let purchases = PurchaseStore(client: client, defaults: remembered)
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 10))
        let store = AccessStore(purchases: purchases,
                                storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                                appTransactions: ScriptedAppTransactionSource(.unavailable),
                                now: { clock.now }, calendar: T.calendar(), ownerBuild: false)
        stores.append(store)
        #expect(store.state == .unlocked(.purchased))
        #expect(await store.decide(.editorSave) == .needsUnlock(.editorSave))
        #expect(client.read { $0.entitlementCalls } == 1)
    }

    /// A read that never answers: the gate decides on what it knows after the
    /// deadline instead of hanging.
    @Test func stalledReadDoesNotHangTheGate() async {
        let gate = PurchaseTestGate()
        var script = ScriptedPurchaseClient.Script()
        script.entitlementsGate = gate
        let client = ScriptedPurchaseClient(script)
        let purchases = PurchaseStore(client: client, defaults: defaults())
        let start = T.date(2026, 12, 1, 9)
        let clock = TestDeviceClock(T.date(2026, 12, 10))
        let store = AccessStore(purchases: purchases,
                                storage: MemoryTrialClockStorage(TrialClockRecord(start: start, latestSeen: start)),
                                appTransactions: ScriptedAppTransactionSource(.unavailable),
                                now: { clock.now }, calendar: T.calendar(), ownerBuild: false,
                                readDeadline: .milliseconds(200))
        stores.append(store)
        #expect(await store.decide(.backupNow) == .needsUnlock(.backupNow))
        gate.open()
    }

    /// Idle or waiting for a parent, the sheet can be closed; closing during
    /// Ask to Buy keeps the approval but not the action.
    @Test func closingWhileWaitingForApprovalDropsTheActionNotTheApproval() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.pending)]
        let (store, client) = makeStore(script)
        store.purchases.start()
        defer { store.purchases.stop() }
        await store.purchases.refreshEntitlement()
        await store.purchases.loadProduct()
        var backups = 0
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .gate(.backupNow)) { backups += 1 }, access: store)
        #expect(!model.isBusy)
        await model.primaryTapped()
        #expect(model.content.board == .pending)
        #expect(!model.isBusy)
        model.closed()
        #expect(store.purchases.flow == .idle)
        client.send(PurchaseEntitlementRulesTests.record())
        #expect(await eventually { store.state == .unlocked(.purchased) })
        model.accessChanged()
        model.closed()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(backups == 0)
    }

    /// Busy while the purchase is out: the sheet cannot be swiped away.
    @Test func busyWhilePurchasing() async {
        let gate = PurchaseTestGate()
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.cancelled)]
        script.purchaseGate = gate
        let (store, _) = makeStore(script)
        await store.purchases.refreshEntitlement()
        await store.purchases.loadProduct()
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .settings), access: store)
        let buying = Task { await model.primaryTapped() }
        #expect(await eventually { model.isBusy })
        gate.open()
        await buying.value
        #expect(!model.isBusy)
    }

    /// `opened()` clears a failure left by an earlier sheet; making the model
    /// does not.
    @Test func openedClearsAnOldFailureInitDoesNot() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.failure(.failure(.network))]
        let (store, _) = makeStore(script)
        await store.purchases.refreshEntitlement()
        await store.purchases.loadProduct()
        _ = await store.purchases.purchase()
        let model = UnlockSheetModel(request: UnlockRequest(prompt: .settings), access: store)
        #expect(model.content.primary == .tryAgain)
        model.opened()
        #expect(model.content.primary == .unlock(price: "$9.99"))
    }
}

extension UnlockSheetMappingTests {
    @Test func precedence() {
        let c1 = Self.content(Self.input(flow: .failed(.network), restore: .nothingToRestore))
        #expect(c1.footer == .nothingToRestore && c1.primary == .tryAgain)
        let c2 = Self.content(Self.input(flow: .failed(.network), canMakePayments: false))
        #expect(c2.footer == .paymentsOff && !c2.isPrimaryEnabled && c2.primary == .unlock(price: "$9.99"))
        let c3 = Self.content(Self.input(.gate(.backupNow), flow: .waitingForApproval, product: .unavailable(.network)))
        #expect(c3.board == .pending && c3.card == nil)
        let c4 = Self.content(Self.input(.gate(.sourceSync), product: .unavailable(.network), restore: .failed(.network)))
        #expect(c4.board == .offline && c4.footer == .restoreFailed(.network) && c4.showsRestore)
        for outcome in [PurchaseRestoreOutcome.restored, .cancelled] {
            #expect(Self.content(Self.input(restore: outcome)).footer == .worksEverywhere, "\(outcome)")
        }
        #expect(UnlockCopy.footer(.worksEverywhere) == "Works on iPhone, iPad and Mac with the same Apple Account.")
        #expect(UnlockCopy.footer(.askToBuy).hasPrefix("Someone in your family needs to approve"))
    }
}
