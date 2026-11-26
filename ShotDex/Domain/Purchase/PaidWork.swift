import Foundation

/// Work that starts without a tap — the next pass of a backup, a source
/// read, the On-Server Check, the shared index, a Common Photos gathering
/// pass — asks this at its start, never at its end (FS-27 §5 "Chặn ở lúc bắt
/// đầu"): a pass already going finishes. It opens no sheet; the screen says
/// `Paused` or `Not Syncing` and a tap there opens the Unlock sheet.
///
/// `AccessStore` is the live answer; nil gates (tests, previews) let
/// everything run.
@MainActor
protocol PaidWorkGating: AnyObject {
    func allowsWork(_ action: PaidAction) async -> Bool
}

extension AccessState {
    /// The screens show paid work as held: Backup `Paused — Backing up needs
    /// ShotDex Unlock.`, sources `Not Syncing` (FS-27 §5). Only once the week
    /// is over and nothing was bought — never while the purchase is still
    /// being read, which would flash the words at someone who owns it.
    var holdsPaidWork: Bool {
        if case .locked = self { return true }
        return false
    }
}

/// The gate for a tap (FS-27 §5 "Chỗ chặn"): run the action, or open the
/// Unlock sheet for it with the action as what runs after a purchase. One
/// rule for every button of rows 29f/29g, on iOS and the Mac; the host only
/// says how it presents the sheet.
enum PaidActionGate {
    /// Runs `work` when `decide` allows `action`; otherwise hands `present`
    /// the request for the Unlock sheet (sentence of `action`, `subject` in
    /// its follow-up line) whose resume is `work`. Returns whether `work`
    /// ran now.
    @MainActor
    @discardableResult
    static func run(_ action: PaidAction, subject: String? = nil,
                    decide: @MainActor (PaidAction) async -> GateDecision,
                    present: @MainActor (UnlockPrompt, @escaping @MainActor () async -> Void) -> Void,
                    work: @escaping @MainActor () async -> Void) async -> Bool {
        switch await decide(action) {
        case .proceed:
            await work()
            return true
        case .needsUnlock, .checkPurchase:
            present(.gate(action, subject: subject), work)
            return false
        }
    }
}
