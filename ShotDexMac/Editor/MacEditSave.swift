import Foundation
import os
import ShotDexKit

/// One ShotDex edit written down (FS-18.03 §2, AC-43, AC-46): the recipe into
/// the library's row — an identity recipe (Revert to Original) removes it —
/// then the `.xmp` beside every copy of a folder photo is rewritten on the
/// sidecar queue's beat, so the edit travels with the folder (FS-19.02 §5)
/// and a revert cannot come back from the sidecar. The image file itself is
/// never opened for writing. The editor's saves, the viewer's Revert to
/// Original and Paste Edits all go through here.
struct MacEditSave: Sendable {
    let database: AppDatabase
    let sidecars: SidecarWriteQueue
    /// The editor's ⌘Q gate; nil where no quit write races the saves (the viewer).
    var gate: QuitGate? = nil

    /// Closed by the ⌘Q write: every later `write` of the same editor is
    /// older than it and is dropped. The lock is held across the check and
    /// the library write, so none lands after the quit's.
    final class QuitGate: Sendable {
        private let isClosed = OSAllocatedUnfairLock(initialState: false)

        func run(_ body: () -> Bool) -> Bool {
            isClosed.withLock { closed in closed ? false : body() }
        }

        func close(after body: () -> Bool) -> Bool {
            isClosed.withLock { closed in
                closed = true
                return body()
            }
        }
    }

    /// Whether the row was written. Off the main actor; the sidecar follows
    /// only a written row. False too when ⌘Q's write closed the gate first.
    func write(_ recipe: PhotoEditRecipe, photoId: String) async -> Bool {
        let store = PhotoRecipeStore(database: database), gate = gate
        let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
            let save = { (try? store.save(recipe, photoId: photoId)) != nil }
            return gate.map { $0.run(save) } ?? save()
        }.value
        if ok { await sidecars.schedule([photoId]) }
        return ok
    }

    /// ⌘Q: `writeNow`, closing the gate so no queued older write follows it.
    @discardableResult
    func writeNowAndClose(_ recipe: PhotoEditRecipe, photoId: String) -> Bool {
        guard let gate else { return writeNow(recipe, photoId: photoId) }
        return gate.close { writeNow(recipe, photoId: photoId) }
    }

    /// ⌘Q: the row and the sidecar written before this returns — the app
    /// will not run the task or the queue's timer that would write them later.
    /// True means the library row was written; a sidecar that could not be
    /// (a read-only folder, a drive away) waits as a pending mark (FS-19.02 §7).
    @discardableResult
    func writeNow(_ recipe: PhotoEditRecipe, photoId: String) -> Bool {
        guard (try? PhotoRecipeStore(database: database).save(recipe, photoId: photoId)) != nil else { return false }
        sidecars.writeNow([photoId])
        return true
    }

    /// The editor toolbar's word once a write of `written` came back `ok`,
    /// with `current` on screen by then: "Edited · Saved" for an edit,
    /// nothing for a photo back at its original, "Saving…" while a newer
    /// change still waits, "Couldn't Save" for a failed write.
    static func state(ok: Bool, written: PhotoEditRecipe, current: PhotoEditRecipe) -> MacEditorModel.SaveState {
        guard ok else { return .failed }
        guard current == written else { return .saving }
        return written == .identity ? .unchanged : .saved
    }
}
