import Foundation
import Observation

extension AccessStore: PaidWorkGating {
    /// The gate of work that starts on its own (FS-27 §5): the same decision
    /// as a tap, without the sheet.
    func allowsWork(_ action: PaidAction) async -> Bool {
        await decide(action) == .proceed
    }

    /// The screens show paid work as held now (`Paused`, `Not Syncing`).
    var holdsPaidWork: Bool { state.holdsPaidWork }

    /// The gate of a tap (FS-27 §5 "Chỗ chặn"): runs `work`, or hands
    /// `present` an Unlock request whose resume is `work` (AC-2: no second
    /// tap after the purchase).
    @discardableResult
    func runPaid(_ action: PaidAction, subject: String? = nil,
                 present: @MainActor (UnlockRequest) -> Void,
                 work: @escaping @MainActor () async -> Void) async -> Bool {
        // While the purchase is read (up to `readDeadline`) the button looks
        // the same; a second tap must not run the work twice.
        guard askingForTap.insert(action).inserted else { return false }
        let decision = await decide(action)
        askingForTap.remove(action)
        // The screen went away while the purchase was read: start nothing.
        if Task.isCancelled { return false }
        return await PaidActionGate.run(action, subject: subject, decide: { _ in decision },
                                        present: { prompt, resume in present(UnlockRequest(prompt: prompt, resume: resume)) },
                                        work: work)
    }

    /// The gate of an output of an editor session (FS-27 §5 "Chặn ở lúc bắt
    /// đầu", AC-8, AC-27): a session that could save at some point since it
    /// opened saves without asking; otherwise the tap gate above. The
    /// in-flight guard covers both paths.
    @discardableResult
    func runPaid(_ action: PaidAction, session: GateSession?, subject: String? = nil,
                 present: @MainActor (UnlockRequest) -> Void,
                 work: @escaping @MainActor () async -> Void) async -> Bool {
        if session?.startedAllowed == true {
            guard askingForTap.insert(action).inserted else { return false }
            defer { askingForTap.remove(action) }
            await work()
            return true
        }
        return await runPaid(action, subject: subject, present: present, work: work)
    }
}

/// Tells the work that waits for ShotDex Unlock when it may run again
/// (FS-27 §5: "Mua → job chạy tiếp từ chỗ dừng", "index bắt đầu, không phải
/// thêm lại"), and when it stops — Backup passes, source reads, the
/// On-Server Check, Common Photos gathering, the Photos upload extension.
/// Built once by each composition root (the app, the Mac app, the Mac
/// helper); `start()` arms it.
@MainActor
final class PaidWorkLock {
    private let access: AccessStore
    /// Called with whether paid work may run, whenever that or
    /// `holdsPaidWork` changes — never for the first reading.
    private var handlers: [@MainActor (_ allowed: Bool) -> Void] = []
    private var last: Reading?
    private struct Reading: Equatable { var allows: Bool; var holds: Bool }
    private var isStarted = false

    init(access: AccessStore) {
        self.access = access
    }

    /// Paid work may run now — `true` while the purchase is still being read
    /// counts as not yet (`.checking` holds; the change to `.unlocked`
    /// resumes it).
    var allowsPaidWork: Bool { access.state.allowsPaidActions }

    func onChange(_ handler: @escaping @MainActor (_ allowed: Bool) -> Void) {
        handlers.append(handler)
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        last = reading
        observe()
    }

    private func observe() {
        withObservationTracking {
            _ = access.state
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.check()
                self.observe()
            }
        }
    }

    /// Reads the state now — also what tests call after changing it.
    func check() {
        let now = reading
        guard now != last else { return }
        last = now
        for handler in handlers { handler(now.allows) }
    }

    private var reading: Reading {
        let state = access.state
        return Reading(allows: state.allowsPaidActions, holds: state.holdsPaidWork)
    }
}
