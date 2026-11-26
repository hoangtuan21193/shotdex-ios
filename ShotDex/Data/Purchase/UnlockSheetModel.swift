import Foundation
import Observation

/// A request to open the Unlock sheet (FS-27 §5): why, and what to run once
/// ShotDex is unlocked — the Save, the backup, the download the gate stopped
/// (AC-2: no second tap). A host presents it with its own `.sheet(item:)`.
struct UnlockRequest: Identifiable {
    let id = UUID()
    let prompt: UnlockPrompt
    /// Runs after a purchase or a restore unlocks ShotDex from this sheet,
    /// once; never when the sheet is closed without it.
    let resume: (@MainActor () async -> Void)?

    init(prompt: UnlockPrompt, resume: (@MainActor () async -> Void)? = nil) {
        self.prompt = prompt
        self.resume = resume
    }
}

/// The Unlock sheet's state on every device: reads `AccessStore` and its
/// `PurchaseStore`, buys, restores, and resumes the gated action. The words
/// and the layout are the views'; what they show is `content`.
@MainActor
@Observable
final class UnlockSheetModel {
    let prompt: UnlockPrompt
    /// The last Restore Purchases answer, shown until the next tap.
    private(set) var restoreOutcome: PurchaseRestoreOutcome?
    /// A gate's sheet closes itself once ShotDex is unlocked: its view
    /// dismisses when this turns true.
    private(set) var isFinished = false

    @ObservationIgnored private let access: AccessStore
    @ObservationIgnored private var resume: (@MainActor () async -> Void)?
    #if DEBUG
    /// `-ShotDexUnlockSheet <state>`: the board state a UI script asked for.
    @ObservationIgnored let demo: UnlockDemo?
    #endif

    init(request: UnlockRequest, access: AccessStore) {
        prompt = request.prompt
        resume = request.resume
        self.access = access
        #if DEBUG
        demo = UnlockDemo.current
        #endif
    }

    private var purchases: PurchaseStore { access.purchases }

    var input: UnlockSheetInput {
        var input = UnlockSheetInput(prompt: prompt, access: access.state, trial: access.trial, flow: purchases.flow,
                                     product: purchases.product, canMakePayments: purchases.canMakePayments,
                                     isRestoring: purchases.isRestoring, restoreOutcome: restoreOutcome)
        #if DEBUG
        demo?.apply(to: &input)
        input.product = UnlockDemo.product(input.product)
        #endif
        return input
    }

    var content: UnlockSheetContent { UnlockSheetRules.content(input) }

    /// A purchase or a restore is out: the sheet cannot be swiped away or
    /// closed, so the action it unlocks is never dropped mid-purchase. Ask to
    /// Buy can wait for hours and is not busy — closing then keeps the
    /// approval (it unlocks through the listener) but not the action.
    var isBusy: Bool { purchases.flow == .purchasing || purchases.isRestoring }

    /// True once ShotDex is unlocked by a purchase (not the free week) —
    /// the moment a gate's sheet resumes its action.
    var isUnlocked: Bool {
        if case .unlocked = access.state { return true }
        return false
    }

    /// The primary button: buy, retry, or close when unlocked.
    func primaryTapped() async {
        restoreOutcome = nil
        if content.primary == .done {
            isFinished = true
            return
        }
        if await purchases.purchase() { unlockedHere() }
    }

    func restoreTapped() async {
        restoreOutcome = nil
        let outcome = await purchases.restore()
        switch outcome {
        case .restored: unlockedHere()
        case .cancelled: break
        case .nothingToRestore, .failed: restoreOutcome = outcome
        }
    }

    /// ShotDex became unlocked while the sheet was open — an Ask to Buy
    /// approval, a purchase on another device (AC-4). The view calls it on
    /// `isUnlocked` changing.
    func accessChanged() {
        if isUnlocked { unlockedHere() }
    }

    /// The sheet has gone. A gate's action runs now — after the dismissal,
    /// so whatever it presents (a share sheet, a progress panel) is not
    /// dropped by a sheet still on screen. Closed without unlocking, it never
    /// runs. A shown failure or a declined Ask to Buy is not kept for the
    /// next sheet (row 29c).
    func closed() {
        purchases.resetFlow()
        let pending = isFinished ? resume : nil
        resume = nil
        if let pending { Task { await pending() } }
    }

    /// The sheet is on screen. A purchase that ended after an earlier sheet
    /// closed may have left its failure or Ask to Buy wait behind (row 29c
    /// `resetFlow`) — cleared once here, never in `init`, which SwiftUI may
    /// run again while this sheet shows its own failure.
    func opened() {
        purchases.resetFlow()
    }

    /// Keeps the price coming while the sheet is open (AC-17).
    func keepLoadingProduct() async {
        await purchases.keepLoadingProduct()
    }

    /// A gate's sheet closes; its action runs once the sheet has gone
    /// (`closed()`). Opened from Settings or the reminder, the sheet stays and
    /// says `ShotDex Is Unlocked`.
    private func unlockedHere() {
        guard prompt.gateAction != nil, !isFinished else { return }
        isFinished = true
    }
}

#if DEBUG
/// `-ShotDexUnlockSheet offer|trial|gateSave|gateBackup|gateDownload|gateSync|pending|offline|unlocked`
/// opens the Unlock sheet at launch in that board state, for screenshots
/// (gates are wired in rows 29f/29g). The access state still comes from
/// `-ShotDexEntitlement`; only what StoreKit cannot be made to do on a
/// simulator is staged: Ask to Buy waiting, no connection, and — when the
/// simulator's App Store lists no product — the configuration's price.
struct UnlockDemo: Sendable, Equatable {
    let state: UnlockBoardState

    static let launchArgument = "-ShotDexUnlockSheet"
    /// `ShotDex.storekit`'s product, shown when the App Store answered none.
    static let configuredProduct = PurchaseProductInfo(id: PurchaseProduct.unlockID, displayName: "ShotDex Unlock",
                                                       displayPrice: "$9.99", price: 9.99)

    static let current: UnlockDemo? = parse(ProcessInfo.processInfo.arguments)

    /// DEBUG `-ShotDexConfiguredProduct`: a sim launched outside Xcode has
    /// no StoreKit configuration, so Onboarding and the reminder's sheet show
    /// `configuredProduct` — the price a customer sees — when the App Store
    /// answered none (row 29h screenshots).
    static let configuredProductArgument = "-ShotDexConfiguredProduct"

    static func product(_ product: PurchaseProductState,
                        arguments: [String] = ProcessInfo.processInfo.arguments) -> PurchaseProductState {
        guard product.info == nil, arguments.contains(configuredProductArgument) else { return product }
        return .available(configuredProduct)
    }

    static func parse(_ arguments: [String]) -> UnlockDemo? {
        guard let index = arguments.lastIndex(of: launchArgument), arguments.indices.contains(index + 1),
              let state = UnlockBoardState(rawValue: arguments[index + 1]) else { return nil }
        return UnlockDemo(state: state)
    }

    /// The prompt the board state is drawn for; the boards name `NAS Home`
    /// and `Client Shoots`.
    var prompt: UnlockPrompt {
        switch state {
        case .gateSave: .gate(.editorSave)
        case .gateBackup: .gate(.backupNow, subject: "NAS Home")
        case .gateDownload: .gate(.importFromServer, subject: "NAS Home")
        case .gateSync: .gate(.sourceSync, subject: "Client Shoots")
        case .offer, .trial, .pending, .offline, .unlocked: .settings
        }
    }

    func apply(to input: inout UnlockSheetInput) {
        switch state {
        case .pending:
            input.flow = .waitingForApproval
        case .offline:
            input.product = .unavailable(.network)
        default:
            break
        }
        if state != .offline, input.product.info == nil {
            input.product = .available(Self.configuredProduct)
        }
    }
}
#endif
