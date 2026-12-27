import Foundation
import Testing
@testable import ShotDex

/// FS-27 row 29f: the output gates — the editor keeps its edits behind the
/// Unlock sheet (AC-22), every tool's output asks while drafts stay free
/// (AC-23), the start gate (AC-27) — and every row of the gate table has a
/// tap or a pass that asks it, on iOS and the Mac (AC-14).
@MainActor
final class OutputGateTests {
    private let gates = PurchaseGateTests()

    /// The free week over (12-10), nothing bought, the purchase read.
    private func lockedStore() async -> AccessStore {
        let (store, _) = gates.makeStore()
        await store.purchases.refreshEntitlement()
        #expect(store.state == .locked(.trialEnded))
        return store
    }

    /// Runs `action` through the store's tap gate; what ran and what the
    /// Unlock sheet was handed.
    private func tap(_ action: PaidAction, on store: AccessStore,
                     session: GateSession? = nil) async -> (ran: Bool, request: UnlockRequest?) {
        var ran = false
        var request: UnlockRequest?
        await store.runPaid(action, session: session, present: { request = $0 }) { ran = true }
        return (ran, request)
    }

    // MARK: AC-22 — the editor after the week

    @Test func editorKeepsEditsWhenGated() async {
        let store = await lockedStore()
        var session = GateSession(startedWith: store.state)
        // The lock dot, a held file-photo autosave, and the pill once.
        #expect(session.savingNeedsUnlock(now: store.state))
        #expect(EditorUnlockPill.shows(session: session, state: store.state, alreadyShown: false))
        #expect(!EditorUnlockPill.shows(session: session, state: store.state, alreadyShown: true))
        #expect(EditorUnlockPill.duration == .seconds(4))
        #expect(UnlockCopy.editorPill == "Editing is free. Saving needs ShotDex Unlock.")
        #expect(UnlockCopy.editedNotSaved == "Edited · Not Saved")
        // Save, Save as Copy, a server photo's Export…: the sheet
        // with `gateSave` and "your edits stay open"; nothing written.
        for action in [PaidAction.editorSave, .editorSaveAsCopy, .serverEditSave] {
            var saved = 0
            var request: UnlockRequest?
            await store.runPaid(action, session: session, present: { request = $0 }) { saved += 1 }
            #expect(saved == 0, "\(action)")
            #expect(request?.prompt == .gate(action, subject: nil), "\(action)")
            #expect(action.reason.kind == .save && action.followUp == .editsStayOpen, "\(action)")
            // Closing the sheet runs nothing: the edit and its Undo stay put.
            let model = UnlockSheetModel(request: request!, access: store)
            #expect(model.content.board == .gateSave)
            model.closed()
            #expect(!(await eventually(within: .milliseconds(100)) { saved > 0 }), "\(action)")
        }
        // Editing itself never asks: no editing tool is a row of the table.
        for free in [FreeAction.openEditor, .useEditingTools, .beforeAfter, .undo, .editDrafts, .revertToOriginal] {
            #expect(PaidAction(rawValue: free.rawValue) == nil, "\(free)")
        }
        // Still being read: no dot, no pill, no held autosave.
        session = GateSession(startedWith: .checking)
        #expect(!session.savingNeedsUnlock(now: .checking))
        #expect(!EditorUnlockPill.shows(session: session, state: .checking, alreadyShown: false))
        // Owned: none of it.
        #expect(!GateSession(startedWith: .unlocked(.purchased)).savingNeedsUnlock(now: .locked(.refunded)))
    }

    /// AC-2 through the editor's own call: Save → sheet → buy → the save
    /// sheet opens by itself, once.
    @Test func editorSaveResumesAfterPurchase() async {
        var script = ScriptedPurchaseClient.Script()
        script.purchases = [.success(.completed(PurchaseEntitlementRulesTests.record()))]
        let (store, _) = gates.makeStore(script)
        await store.purchases.refreshEntitlement()
        let session = GateSession(startedWith: store.state)
        var opened = 0
        var request: UnlockRequest?
        await store.runPaid(.editorSave, session: session, present: { request = $0 }) { opened += 1 }
        #expect(opened == 0)
        let model = UnlockSheetModel(request: request!, access: store)
        await model.primaryTapped()
        model.closed()
        #expect(await eventually { opened == 1 })
        #expect(store.state == .unlocked(.purchased))
    }

    // MARK: AC-23 — tool outputs ask, drafts are free

    @Test func outputsAreGatedDraftsAreKept() async {
        let store = await lockedStore()
        let outputs: [(PaidAction, GateReason, GateFollowUp)] = [
            (.videoStudioExport, .exportingVideo, .draftKept),
            (.collageSave, .savingCollages, .workStaysOpen),
            (.markupSave, .savingMarkup, .workStaysOpen),
            (.combineSave, .savingCombinedPhotos, .workStaysOpen),
            (.resizeSave, .savingResizedCopies, .workStaysOpen),
            (.compressVideos, .compressingVideos, .originalsKept),
            (.photoExport, .exportingEditedPhotos, .photosUnchanged),
            (.pasteEdits, .savingEdits, .photosUnchanged),
            (.viewerRotate, .savingRotatedPhotos, .photosUnchanged),
            (.viewerTrim, .savingTrimmedVideos, .originalsKept),
        ]
        for (action, reason, followUp) in outputs {
            let (ran, request) = await tap(action, on: store)
            #expect(!ran, "\(action) wrote while locked")
            #expect(request?.prompt == .gate(action, subject: nil), "\(action)")
            #expect(action.reason == reason && reason.kind == .save && action.followUp == followUp, "\(action)")
        }
        // The words each sheet opens with (FS-27 §3.2).
        #expect(UnlockCopy.sentence(.exportingVideo, device: .iPhone) == "Exporting video needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.savingCollages, device: .iPhone) == "Saving collages needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.savingCombinedPhotos, device: .iPhone) == "Saving combined photos needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.savingResizedCopies, device: .iPhone) == "Saving resized copies needs ShotDex Unlock.")
        #expect(UnlockCopy.sentence(.compressingVideos, device: .iPhone) == "Compressing videos needs ShotDex Unlock.")
        // A project's own autosave is the workspace, not an output.
        #expect(PaidAction(rawValue: FreeAction.editDrafts.rawValue) == nil)
        #expect(FreeAction.allCases.contains(.editDrafts))
    }

    // MARK: AC-27 — gate at the start, not at the end

    @Test func startGateNotEndGate() async {
        var script = ScriptedPurchaseClient.Script()
        script.current = [PurchaseEntitlementRulesTests.record()]
        let (store, client) = gates.makeStore(script)
        await store.purchases.refreshEntitlement()
        // An export started while owned runs its whole length: nothing asks
        // again once `work` is under way, even if the purchase goes mid-run.
        var exported = false
        await store.runPaid(.videoStudioExport, present: { _ in Issue.record("asked") }) {
            client.edit {
                $0.current = []
                $0.history = [PurchaseEntitlementRulesTests.record(revoked: T.date(2026, 12, 9))]
            }
            await store.purchases.refreshEntitlement()
            exported = true
        }
        #expect(exported)
        #expect(store.state == .locked(.refunded))
        // The editor session that was open before: still saves.
        let older = GateSession(startedWith: .unlocked(.purchased))  // opened while owned, before the refund above
        let (ran, _) = await tap(.editorSave, on: store, session: older)
        #expect(ran)
        // One opened after: the sheet.
        let newer = GateSession(startedWith: store.state)
        let (ranNewer, request) = await tap(.editorSave, on: store, session: newer)
        #expect(!ranNewer && request != nil)
        // Opened on day 7 while the purchase was still read: allowed from the
        // moment the week was seen, kept after it ends.
        var day7 = GateSession(startedWith: .checking)
        #expect(!day7.startedAllowed)
        day7.observe(.trial(daysLeft: 0, endsAt: T.date(2026, 12, 8, 9)))
        day7.observe(.locked(.trialEnded))
        #expect(day7.startedAllowed)
        #expect(day7.decide(.editorSave, now: .locked(.trialEnded)) == .proceed)
        #expect(!day7.savingNeedsUnlock(now: .locked(.trialEnded)))
        // A locked state seen first changes nothing until one allows.
        var locked = GateSession(startedWith: .locked(.trialEnded))
        locked.observe(.checking)
        #expect(!locked.startedAllowed)
    }

    /// The same outputs run straight away while owned or in the week, and
    /// a missing session behaves like a plain tap.
    @Test func outputsRunWhenAllowed() async {
        var owned = ScriptedPurchaseClient.Script()
        owned.current = [PurchaseEntitlementRulesTests.record()]
        let (bought, _) = gates.makeStore(owned)
        let (inWeek, _) = gates.makeStore(now: T.date(2026, 12, 3, 12))
        for store in [bought, inWeek] {
            await store.purchases.refreshEntitlement()
            #expect(store.state.allowsPaidActions, "\(store.state)")
            for action in PaidAction.allCases where action.reason.kind == .save {
                let (ran, request) = await tap(action, on: store)
                #expect(ran && request == nil, "\(action) \(store.state)")
            }
        }
        let locked = await lockedStore()
        let (ran, request) = await tap(.editorSave, on: locked, session: nil)
        #expect(!ran && request?.prompt == .gate(.editorSave, subject: nil))
    }

    /// The session path keeps the tap path's guard: a second tap while the
    /// first output is still starting does not run it twice.
    @Test func sessionPathRunsOnce() async {
        let store = await lockedStore()
        let session = GateSession(startedWith: .unlocked(.purchased))
        var runs = 0
        async let first: Bool = store.runPaid(.editorSaveAsCopy, session: session, present: { _ in }) {
            runs += 1
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(20))
        let second = await store.runPaid(.editorSaveAsCopy, session: session, present: { _ in }) { runs += 1 }
        #expect(await first)
        #expect(!second)
        #expect(runs == 1)
        // Free again once it finished.
        #expect(await store.runPaid(.editorSaveAsCopy, session: session, present: { _ in }) { runs += 1 })
        #expect(runs == 2)
    }

    /// The screen went while the purchase was read: nothing starts and no
    /// sheet opens.
    @Test func cancelledGateStartsNothing() async {
        var owned = ScriptedPurchaseClient.Script()
        owned.current = [PurchaseEntitlementRulesTests.record()]
        let (store, _) = gates.makeStore(owned)
        var ran = false
        var presented = false
        let task = Task { @MainActor in
            await store.runPaid(.collageSave, present: { _ in presented = true }) { ran = true }
        }
        task.cancel()
        #expect(await task.value == false)
        #expect(!ran && !presented)
        let locked = await lockedStore()
        let lockedTask = Task { @MainActor in
            await locked.runPaid(.collageSave, present: { _ in presented = true }) { ran = true }
        }
        lockedTask.cancel()
        #expect(await lockedTask.value == false)
        #expect(!ran && !presented)
    }

    /// Closing the sheet without buying never saves, however long one waits.
    @Test func closingTheSheetSavesNothing() async {
        let store = await lockedStore()
        var saved = 0
        var request: UnlockRequest?
        await store.runPaid(.editorSave, session: GateSession(startedWith: store.state),
                            present: { request = $0 }) { saved += 1 }
        let model = UnlockSheetModel(request: request!, access: store)
        model.closed()
        model.closed()
        #expect(!(await eventually(within: .milliseconds(300)) { saved > 0 }))
    }

    /// `observe` over every state, in both orders: allowed once, allowed
    /// for the rest of the session; locked or unread changes nothing.
    @Test func sessionObserveTable() {
        let allowed: [AccessState] = [.trial(daysLeft: 2, endsAt: T.date(2026, 12, 8, 9)), .unlocked(.purchased),
                                      .unlocked(.ownerBuild), .unlocked(.debugOverride)]
        let notAllowed: [AccessState] = [.checking, .locked(.trialEnded), .locked(.refunded)]
        for start in notAllowed {
            for later in notAllowed {
                var session = GateSession(startedWith: start)
                session.observe(later)
                #expect(!session.startedAllowed, "\(start) → \(later)")
                #expect(session.holdsWrites(now: later))
                #expect(session.savingNeedsUnlock(now: later) == later.holdsPaidWork)
            }
            for later in allowed {
                var session = GateSession(startedWith: start)
                session.observe(later)
                session.observe(.locked(.refunded))
                #expect(session.startedAllowed, "\(start) → \(later)")
                #expect(!session.holdsWrites(now: .locked(.refunded)))
                #expect(!session.savingNeedsUnlock(now: .locked(.refunded)))
            }
        }
        for start in allowed {
            var session = GateSession(startedWith: start)
            session.observe(.locked(.trialEnded))
            #expect(session.startedAllowed && !session.holdsWrites(now: .checking))
        }
        // The dot and the pill: only once locked, never while unread.
        #expect(GateSession(startedWith: .checking).holdsWrites(now: .checking))
        #expect(!GateSession(startedWith: .checking).savingNeedsUnlock(now: .checking))
        #expect(UnlockCopy.requiresUnlock == "Requires ShotDex Unlock")
    }

    /// The scanner itself: a case counts only where a gate asks for it.
    @Test func scannerCountsGateCallsOnly() {
        #expect(GateCallSites.asked(in: "Task { await access.runPaid(.collageSave, present: { r = $0 }) { go() } }") == [.collageSave])
        #expect(GateCallSites.asked(in: """
            let action: PaidAction? = isCopy
                ? .editorSaveAsCopy
                : .photoExport
            runPaid(action) { start() }
            """) == [.editorSaveAsCopy, .photoExport])
        #expect(GateCallSites.asked(in: """
            controller.pasteEdits(from: clip)
            let a = 1
            let b = 2
            let c = 3
            let d = 4
            let e = 5
            runPaid(.resizeSave) { go() }
            """) == [.resizeSave])
        #expect(GateCallSites.asked(in: "// runPaid(.combineSave)\nlet x = 1").isEmpty)
        #expect(GateCallSites.asked(in: "runPaid(.compressVideos) // not .viewerTrim") == [.compressVideos])
        #expect(GateCallSites.asked(in: """
            var paidAction: PaidAction? {
                isServer ? .keepServerPhoto : .copyFromDrive
            }

            let other = .viewerRotate
            """) == [.keepServerPhoto, .copyFromDrive])
        #expect(GateCallSites.asked(in: "case .pasteEdits: run(.pasteEdits, on: photos)").isEmpty)
        #expect(GateCallSites.asked(in: "didNavigated(.collageSave)").isEmpty)
        #expect(GateCallSites.asked(in: "runPaid(.collageSave) { model.pasteEdits(x) }") == [.collageSave])
        #expect(GateCallSites.asked(in: "controller.pasteEdits()\nrunPaid(.resizeSave) { go() }") == [.resizeSave])
    }

    typealias T = TrialClockTests

    // MARK: AC-14 — every row of the table has a call site

    /// Every `PaidAction` is asked by some tap or pass, on iOS or the Mac:
    /// a file outside the purchase code that names the case and calls a
    /// gate. A new case with nothing behind it fails here.
    @Test func everyPaidActionHasACallSite() throws {
        let iOS = try GateCallSites.scan("ShotDex")
        let mac = try GateCallSites.scan("ShotDexMac")
        let missing = Set(PaidAction.allCases.filter { (iOS[$0] ?? []).isEmpty && (mac[$0] ?? []).isEmpty })
        #expect(missing == Set(GateCallSites.noEntryPoint.keys),
                "no gate call for \(missing.subtracting(GateCallSites.noEntryPoint.keys)); listed as absent but found: \(Set(GateCallSites.noEntryPoint.keys).subtracting(missing))")
    }

    /// The outputs of row 29f, platform by platform: each is gated on every
    /// platform that has it, and what one platform lacks is written down.
    @Test func everyOutputIsGatedOnEachPlatform() throws {
        let iOS = try GateCallSites.scan("ShotDex")
        let mac = try GateCallSites.scan("ShotDexMac")
        let outputs = PaidAction.allCases.filter { $0.reason.kind == .save }
        let iOSMissing = Set(outputs.filter { (iOS[$0] ?? []).isEmpty })
        let macMissing = Set(outputs.filter { (mac[$0] ?? []).isEmpty })
        #expect(iOSMissing == Set(GateCallSites.notOnIOS.keys).union(GateCallSites.noEntryPoint.keys.filter { $0.reason.kind == .save }))
        #expect(macMissing == Set(GateCallSites.notOnMac.keys).union(GateCallSites.noEntryPoint.keys.filter { $0.reason.kind == .save }))
    }
}

/// Where the gate is asked, read from the source tree (the pattern of
/// `PhotoKitDeleteCallSites`).
enum GateCallSites {
    /// Rows of the table no screen offers yet, so nothing can ask them.
    static let noEntryPoint: [PaidAction: String] = [
        .editorShare: "no Share of the edited photo in the editor on any device (FS-03)",
        .videoStudioShare: "Video Studio has Export only, no Share",
        .importFromServer: "no Import from Server screen; a server photo comes in through Save to Photos (row 29g)",
    ]
    /// Outputs the iOS app does not have.
    static let notOnIOS: [PaidAction: String] = [
        .photoExport: "Save and Export is the Mac's sheet; iOS writes an edit through Save and Save as Copy",
    ]
    /// Outputs the Mac app does not have.
    static let notOnMac: [PaidAction: String] = [
        .viewerTrim: "no video trim on the Mac",
        .editorSave: "no photo editor on the Mac (FS-18 AC-299); Markup saves through .markupSave",
        .editorSaveAsCopy: "no photo editor on the Mac; Save as Copy is in the Save and Export sheet (.photoExport)",
        .videoStudioExport: "no Video Studio on the Mac (FS-18 AC-299)",
        .serverEditSave: "no editing of server photos on the Mac (FS-17.06 is iOS)",
        .pasteEdits: "no Copy or Paste Edits on the Mac since the photo editor left it (FS-18 AC-299)",
    ]

    /// A gate call: the tap gate, the work gate, or a sheet opened for a
    /// gate row.
    private static let gateCall = try! NSRegularExpression(
        pattern: #"\b(runPaid|allowsWork|allowsSync|gated)\(|\.gate\("#)
    /// A function that hands a gate its action (`KeepEligibility.paidAction`).
    private static let provider = try! NSRegularExpression(pattern: #"->\s*PaidAction\b|:\s*PaidAction\??\s*\{"#)

    static var root: URL { PhotoKitDeleteCallSites.root }

    /// The cases asked by a gate in `code`: named on a gate call's line or in
    /// the four lines before it (a ternary that picks the action), or
    /// returned by a function typed `-> PaidAction`. Comments do not count.
    static func asked(in code: String) -> Set<PaidAction> {
        let lines = code.components(separatedBy: "\n").map { line -> String in
            var text = line
            if let comment = text.range(of: "//") { text = String(text[..<comment.lowerBound]) }
            return text
        }
        func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
            regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
        var windows: [String] = []
        for (n, line) in lines.enumerated() where matches(gateCall, line) {
            windows.append(lines[max(0, n - 4)...n].joined(separator: "\n"))
        }
        if matches(provider, lines.joined(separator: "\n")) {
            // Only the body of such functions: every line naming a case that
            // follows the signature, up to the next blank line.
            var inside = false
            for line in lines {
                if matches(provider, line) { inside = true; continue }
                if inside, line.trimmingCharacters(in: .whitespaces).isEmpty { inside = false }
                if inside { windows.append(line) }
            }
        }
        let text = windows.joined(separator: "\n")
        return Set(PaidAction.allCases.filter { action in
            // `.name` as a value, not `model.name(…)`, a method of the same name.
            let name = try! NSRegularExpression(pattern: "(?:(?<![A-Za-z0-9_])|PaidAction)\\.\(action.rawValue)\\b(?!\\s*\\()")
            return matches(name, text)
        })
    }

    /// For each action, the files under `folder` that ask a gate for it. The
    /// purchase code itself is left out.
    static func scan(_ folder: String) throws -> [PaidAction: [String]] {
        let base = root.appendingPathComponent(folder)
        var out: [PaidAction: [String]] = [:]
        guard let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { return [:] }
        for case let url as URL in files where url.pathExtension == "swift" {
            let relative = String(url.path.dropFirst(base.path.count + 1))
            if relative.hasPrefix("Domain/Purchase/") || relative.hasPrefix("Data/Purchase/") { continue }
            let code = try String(contentsOf: url, encoding: .utf8)
            for action in asked(in: code) {
                out[action, default: []].append("\(folder)/\(relative)")
            }
        }
        return out
    }
}
