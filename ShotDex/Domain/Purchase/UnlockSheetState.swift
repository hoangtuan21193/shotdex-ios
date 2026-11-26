import Foundation

/// Why the Unlock sheet is open (FS-27 §5, §6).
enum UnlockPrompt: Sendable, Equatable {
    /// The Settings row: the week, the end of it, or the purchase.
    case settings
    /// The one `offer` after the week ends (row 29h).
    case reminder
    /// A paid action after the week. `subject` names what the follow-up line
    /// speaks of — the backup job, the server, the source — when there is
    /// one ("Backup to NAS Home is paused…").
    case gate(PaidAction, subject: String? = nil)

    var gateAction: PaidAction? {
        if case .gate(let action, _) = self { return action }
        return nil
    }
}

/// The nine states the boards draw (`PH_Unlock`, `IP_Unlock`, `DI_Unlock`,
/// `MAC_Unlock` tweak `state`).
enum UnlockBoardState: String, CaseIterable, Sendable, Hashable {
    case offer, trial, gateSave, gateBackup, gateDownload, gateSync, pending, offline, unlocked

    init(_ kind: GateKind) {
        switch kind {
        case .save: self = .gateSave
        case .backup: self = .gateBackup
        case .download: self = .gateDownload
        case .sync: self = .gateSync
        }
    }
}

/// Everything the Unlock sheet draws, as cases — `UnlockCopy` turns them into
/// words, each platform's view into a layout. Pure, so every state has a test.
struct UnlockSheetContent: Sendable, Equatable {
    /// The context card under the title.
    enum Card: Sendable, Equatable {
        /// `Free Trial Ended` — and the day it ended, when known.
        case trialEnded(endedAt: Date?)
        /// `Free Trial · 5 Days Left` · `Ends Dec 8`, with the share of the
        /// week used as a bar.
        case trial(daysLeft: Int, endsAt: Date, fractionUsed: Double)
        /// Bought, then refunded (AC-8).
        case refunded
        /// The gate that opened the sheet: its sentence and what is intact.
        case gate(GateReason, GateFollowUp, subject: String?)
    }

    enum Primary: Sendable, Equatable {
        /// `Unlock for $9.99`.
        case unlock(price: String)
        /// The purchase is out: the same words, a spinner, not tappable.
        case purchasing(price: String)
        /// Ask to Buy (AC-4): `Waiting for Approval`, spinner, not tappable.
        case waitingForApproval
        /// No price known (AC-17): `Unlock`, not tappable.
        case unavailable
        /// After a failed purchase (AC-5).
        case tryAgain
        /// Unlocked: closes the sheet.
        case done
    }

    /// The line under the buttons (on the Mac: above the separator).
    enum Footer: Sendable, Equatable {
        /// `Works on iPhone, iPad and Mac with the same Apple Account.`
        case worksEverywhere
        case askToBuy
        /// `Can't reach the App Store. Check your connection.` (AC-17)
        case offline
        /// The App Store does not list the product.
        case productUnavailable
        /// Screen Time (AC-16).
        case paymentsOff
        /// AC-5 for `.network`; a plainer line otherwise.
        case purchaseFailed(PurchaseFailure)
        /// AC-6.
        case nothingToRestore
        case restoreFailed(PurchaseFailure)
    }

    var board: UnlockBoardState
    var card: Card?
    /// `With Unlock` and `Always Free`.
    var showsLists: Bool
    /// `ShotDex Is Unlocked` and the thank-you block instead of the lists.
    var isUnlocked: Bool
    var primary: Primary
    var isPrimaryEnabled: Bool
    var showsRestore: Bool
    var isRestoring: Bool
    var footer: Footer?
}

/// What the sheet's content is made from.
struct UnlockSheetInput: Sendable, Equatable {
    var prompt: UnlockPrompt
    var access: AccessState
    /// The week's own status, for the day it ended.
    var trial: TrialStatus?
    var flow: PurchaseFlowState
    var product: PurchaseProductState
    var canMakePayments: Bool
    var isRestoring: Bool
    /// The last Restore Purchases answer this sheet got, nil until one.
    var restoreOutcome: PurchaseRestoreOutcome?
}

enum UnlockSheetRules {
    /// One content for every device (FS-27 §6). Order: unlocked wins, then
    /// Ask to Buy, then a price that is not there, then the prompt's own
    /// state with the purchase's flow on its buttons.
    static func content(_ input: UnlockSheetInput) -> UnlockSheetContent {
        if case .unlocked = input.access {
            return UnlockSheetContent(board: .unlocked, card: nil, showsLists: false, isUnlocked: true,
                                      primary: .done, isPrimaryEnabled: true, showsRestore: false,
                                      isRestoring: false, footer: nil)
        }
        if input.flow == .waitingForApproval {
            return UnlockSheetContent(board: .pending, card: nil, showsLists: true, isUnlocked: false,
                                      primary: .waitingForApproval, isPrimaryEnabled: false, showsRestore: false,
                                      isRestoring: false, footer: .askToBuy)
        }
        var content = UnlockSheetContent(board: board(for: input), card: card(for: input), showsLists: true,
                                         isUnlocked: false, primary: .unavailable, isPrimaryEnabled: false,
                                         showsRestore: true, isRestoring: input.isRestoring, footer: .worksEverywhere)
        switch input.product {
        case .loading:
            // Still asking: the prompt's state with the button waiting.
            break
        case .unavailable(let failure):
            content.board = .offline
            content.card = nil
            content.footer = failure == .network ? .offline : .productUnavailable
        case .available(let info):
            if !input.canMakePayments {
                content.primary = .unlock(price: info.displayPrice)
                content.footer = .paymentsOff
            } else {
                switch input.flow {
                case .purchasing:
                    content.primary = .purchasing(price: info.displayPrice)
                case .failed(let failure):
                    content.primary = .tryAgain
                    content.isPrimaryEnabled = true
                    content.footer = .purchaseFailed(failure)
                case .idle, .waitingForApproval:
                    content.primary = .unlock(price: info.displayPrice)
                    content.isPrimaryEnabled = true
                }
            }
        }
        // A restore answer is the newest thing the person asked for.
        switch input.restoreOutcome {
        case .nothingToRestore: content.footer = .nothingToRestore
        case .failed(let failure): content.footer = .restoreFailed(failure)
        case .restored, .cancelled, nil: break
        }
        return content
    }

    private static func board(for input: UnlockSheetInput) -> UnlockBoardState {
        if let action = input.prompt.gateAction { return UnlockBoardState(action.reason.kind) }
        if case .trial = input.access { return .trial }
        return .offer
    }

    private static func card(for input: UnlockSheetInput) -> UnlockSheetContent.Card? {
        if case .gate(let action, let subject) = input.prompt {
            return .gate(action.reason, action.followUp, subject: subject)
        }
        switch input.access {
        case .trial(let daysLeft, let endsAt):
            return .trial(daysLeft: daysLeft, endsAt: endsAt, fractionUsed: fractionUsed(daysLeft: daysLeft))
        case .locked(.refunded):
            return .refunded
        case .locked(.trialEnded):
            if case .ended(let endedAt) = input.trial { return .trialEnded(endedAt: endedAt) }
            return .trialEnded(endedAt: nil)
        case .checking, .unlocked:
            return nil
        }
    }

    /// The bar: days of the week used, 7 left = empty (board: 5 left = 29%).
    static func fractionUsed(daysLeft: Int) -> Double {
        let days = Double(TrialClock.length / 86_400)
        return min(1, max(0, (days - Double(daysLeft)) / days))
    }
}

/// The value on the Settings row `ShotDex Unlock` (FS-27 §6, AC-18).
enum UnlockStatusValue: Sendable, Equatable {
    /// `Free Trial · 5 Days Left`.
    case trial(daysLeft: Int)
    case unlocked
    /// `Unlocked · Developer Build` (AC-21).
    case developerBuild
    case notUnlocked
    /// The purchase has not been read yet this launch.
    case checking

    init(_ state: AccessState) {
        switch state {
        case .trial(let daysLeft, _): self = .trial(daysLeft: daysLeft)
        case .unlocked(.purchased), .unlocked(.debugOverride): self = .unlocked
        case .unlocked(.ownerBuild): self = .developerBuild
        case .locked: self = .notUnlocked
        case .checking: self = .checking
        }
    }

    /// The Mac Settings row's `Unlock…` button (row 29i): there until
    /// ShotDex is unlocked — during the week too, as the iOS row always
    /// opens the sheet. A purchase or the owner build leaves the status alone.
    var offersUnlock: Bool {
        switch self {
        case .trial, .notUnlocked, .checking: true
        case .unlocked, .developerBuild: false
        }
    }
}

/// The banner `ShotDex Unlock was refunded.` — once per refund (FS-27 §5,
/// AC-8). A purchase after it arms it again.
enum RefundNotice {
    static func shouldShow(_ state: AccessState, alreadyShown: Bool) -> Bool {
        state == .locked(.refunded) && !alreadyShown
    }

    /// The new value of "already shown" once `state` is seen.
    static func shownFlag(after state: AccessState, alreadyShown: Bool) -> Bool {
        switch state {
        case .locked(.refunded): true
        case .unlocked(.purchased): false
        default: alreadyShown
        }
    }
}
