import Photos
import UIKit

/// The question Collage and Video Studio ask before taking in RAWs this iOS
/// build can't read (FS-03.04b §4): Convert to JPEG · Skip These N · Cancel.
enum UnsupportedRAWBatchPrompt {
    /// The photos to add, in order — all of them after Convert, the rest
    /// after Skip — or nil after Cancel. Asks nothing when every photo reads.
    @MainActor
    static func resolve(_ assets: [PHAsset], unreadable: Set<String>) async -> [PHAsset]? {
        let ids = assets.map(\.localIdentifier)
        guard ids.contains(where: unreadable.contains) else { return assets }
        let raws = assets.filter { unreadable.contains($0.localIdentifier) }
        let gate = UnsupportedRAWGate(
            ids: ids, unreadableSet: unreadable, smallestPreview: await EmbeddedRAWPreview.smallestSize(of: raws)
        )
        let answer = await ask(gate)
        guard let kept = gate.ids(after: answer) else { return nil }
        let byID = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        return kept.compactMap { byID[$0] }
    }

    @MainActor
    static func ask(_ gate: UnsupportedRAWGate) async -> UnsupportedRAWGate.Answer {
        guard let presenter = PhotoShareSheet.topPresenter() else { return .cancel }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController.accented(title: gate.title, message: gate.message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: gate.convertTitle, style: .default) { _ in
                continuation.resume(returning: .convertToJPEG)
            })
            alert.addAction(UIAlertAction(title: gate.skipTitle, style: .default) { _ in
                continuation.resume(returning: .skip)
            })
            alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
                continuation.resume(returning: .cancel)
            })
            presenter.present(alert, animated: true)
        }
    }
}

/// Create Collage / Create Video from a selection (row 22i9): never a silent
/// no-op. Too few Photos Library photos: it says why. Otherwise the RAW
/// question above first, then one question with the final count when picks
/// from folders, drives or servers are left out — the number confirmed is
/// the number that opens (22i9 R1).
enum SelectionCreatePrompt {
    /// `pickedIds`: what the user picked that the command counts. `assets`:
    /// those of them in Photos Library, in pick order. Nil: nothing opens
    /// (the user cancelled or was told why).
    @MainActor
    static func resolve(
        _ kind: SelectionCreateGate.Kind,
        pickedIds: [String],
        assets: [PHAsset],
        unreadable: Set<String>
    ) async -> [PHAsset]? {
        let fromOtherSources = SelectionCreateGate.otherSourceCount(
            pickedIds: pickedIds, usableIds: Set(assets.map(\.localIdentifier))
        )
        // Too few before anything is asked: say so now, not after the RAW question.
        if assets.count < SelectionCreateGate.range(of: kind).lowerBound,
           let notice = SelectionCreateGate.notice(kind, picked: assets.count + fromOtherSources, usable: assets.count) {
            _ = await show(notice)
            return nil
        }
        guard let kept = await UnsupportedRAWBatchPrompt.resolve(assets, unreadable: unreadable) else { return nil }
        if let notice = SelectionCreateGate.notice(
            kind, picked: kept.count + fromOtherSources, usable: kept.count, skippedUnreadable: assets.count - kept.count
        ) {
            guard notice.continueTitle != nil else {
                _ = await show(notice)
                return nil
            }
            guard await show(notice) else { return nil }
        }
        // The alerts can sit open while Photos changes: open what is still there.
        let fresh = PhotoLibraryService.fetchAssets(ids: kept.map(\.localIdentifier))
        if fresh.count < kept.count, let notice = SelectionCreateGate.notice(kind, picked: fresh.count, usable: fresh.count) {
            _ = await show(notice)
            return nil
        }
        return fresh.isEmpty ? nil : fresh
    }

    /// True when the user chose to go on. A refusal shows with OK only.
    @MainActor
    private static func show(_ notice: SelectionCreateGate.Notice) async -> Bool {
        // The menu that was just tapped may still be on its way out.
        var presenter = PhotoShareSheet.topPresenter()
        if presenter == nil || presenter?.isBeingDismissed == true {
            try? await Task.sleep(for: .milliseconds(400))
            presenter = PhotoShareSheet.topPresenter()
        }
        guard let presenter else { return false }
        return await withCheckedContinuation { continuation in
            let answer = ResumeOnce(continuation)
            let alert = UIAlertController.accented(title: notice.title, message: notice.message, preferredStyle: .alert)
            if let continueTitle = notice.continueTitle {
                alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in answer.resume(false) })
                let go = UIAlertAction(title: continueTitle, style: .default) { _ in answer.resume(true) }
                alert.addAction(go)
                alert.preferredAction = go
            } else {
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .cancel) { _ in answer.resume(false) })
            }
            presenter.present(alert, animated: true)
            // Refused (something else is presenting): never leave the task waiting.
            if alert.presentingViewController == nil { answer.resume(false) }
        }
    }
}

/// Resumes a continuation once, whichever path answers first. Only touched
/// on the main thread (UIKit calls alert actions there).
private final class ResumeOnce: @unchecked Sendable {
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: Bool) {
        continuation?.resume(returning: value)
        continuation = nil
    }

    /// The alert went away with no action (its presenter torn down): the
    /// task goes on as a Cancel rather than waiting for ever (R2).
    deinit {
        continuation?.resume(returning: false)
    }
}
