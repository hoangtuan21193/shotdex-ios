import AppKit
import ShotDexKit
import SwiftUI

// MARK: - Done (FS-18.03 §2, board `MAC_EditPhotos`)

extension MacEditorModel {
    enum DoneState: Equatable {
        case idle
        case writing
        /// Written a moment ago: "✓ Saved to Photos" for a few seconds — the
        /// file photo's "Saved", which a Photos picture otherwise lacks.
        case saved
        case failed(String)
    }

    /// The photo open is a Photos library picture with an edit Photos does
    /// not have yet: Done is lit, and leaving writes it first.
    var needsDone: Bool {
        isPhotosLibrary && load == .ready && recipe != (committedRecipe ?? .identity)
    }

    /// Done (⌘↩): the edit into Photos. Stays in the editor and says why
    /// when Photos refuses; the edit is kept either way. True when there was
    /// nothing to write or it was written. A second call while one writes
    /// waits for that one instead of starting another (⌘Q, ◀ during a Done).
    /// Edits made while it wrote are written too before the user is taken
    /// where they asked to go.
    @discardableResult
    func done() async -> Bool {
        if let doneTask { return await doneTask.value }
        // After the free week Done is the save (FS-27 §3.2): the Unlock
        // sheet, and Done itself once bought. The edit stays on screen and
        // in the draft row either way.
        // Locked, or the purchase not read yet: through the gate, which reads
        // StoreKit before it decides (the dot and the pill wait for `.locked`).
        if needsDone, sessionHoldsWrites {
            flushSave()
            // Bought with another photo on screen by then: that photo is not
            // written, and no banner says so — this one's draft row keeps the
            // edit, and Done lights when it is opened again.
            let id = currentId
            runPaid(.editorSave) { [weak self] in
                guard let self, self.currentId == id else { return }
                _ = await self.done()
            }
            return false
        }
        var wrote = true
        var wroteSomething = false
        var passes = 0
        let id = currentId
        while needsDone, currentId == id, passes < 3 {
            passes += 1
            guard await writeOnce() else { wrote = false; break }
            wroteSomething = true
        }
        if wrote, wroteSomething, currentId == id {
            doneState = .saved
            Task {
                try? await Task.sleep(for: .seconds(3))
                if doneState == .saved { doneState = .idle }
            }
        }
        runPendingTarget(wrote: wrote)
        return wrote
    }

    private func writeOnce() async -> Bool {
        let id = currentId
        let recipe = recipe
        let generation = generationForDone
        flushSave()
        doneState = .writing
        let task = Task { () -> Bool in
            do {
                let url = try await photosEditor.done(id, recipe: recipe, renderRecipe: recipe)
                guard currentId == id else { return true }
                committedRecipe = recipe
                doneState = .idle
                if let url, let info = try? await doneRenderer.inspectSource(at: url), generationForDone == generation {
                    replaceSource(info)
                }
                return true
            } catch {
                if currentId == id { doneState = .failed(Self.doneFailure(error)) }
                return false
            }
        }
        doneTask = task
        let wrote = await task.value
        doneTask = nil
        return wrote
    }

    /// Where the user asked to go while it wrote: there now. A refusal keeps
    /// them here, and says why at once rather than behind a click.
    private func runPendingTarget(wrote: Bool) {
        let target = pendingTarget
        pendingTarget = nil
        guard let target else { return }
        guard wrote else {
            showsDoneFailure = true
            NSSound.beep()
            return
        }
        switch target {
        case .photo(let index): openWithoutDone(at: index)
        case .leave(let leave): leave()
        }
    }

    /// ◀, Esc: a Photos picture is written first (FS-18.03 §2 "leaving is
    /// Done"); `leave` runs only once that went, or there was nothing to write.
    func leaveAfterDone(_ leave: @escaping () -> Void) {
        guard donesOnLeave || doneTask != nil else {
            flushSave()
            // A file photo's edits held for ShotDex Unlock are not saved:
            // asked before they go (FS-27 §5 "rời Editor → hỏi Discard").
            if !heldDrafts.isEmpty {
                pendingHeldLeave = leave
                asksDiscardHeld = true
                return
            }
            leave()
            return
        }
        pendingTarget = .leave(leave)
        if doneTask == nil { Task { await done() } }
    }

    /// The window closes under the editor: Done runs on its own, then the
    /// temporary originals go. A failure has no editor left to show it in;
    /// the draft stays in the database.
    func doneOnClose() {
        // Edits held for ShotDex Unlock outlive the window for this run of the app (Quit asks).
        parkHeld()
        // An opening still under way stores nothing after this.
        cancelOpening()
        Task {
            // Done needs the purchase: nothing goes to Photos; the draft row keeps the edit.
            if donesOnLeave { await done() }
            photosEditor.releaseAll()
        }
    }

    nonisolated static func doneFailure(_ error: Error) -> String {
        if (error as? CocoaError)?.code == .fileWriteOutOfSpace {
            return String(localized: "The disk is full, so Photos couldn't take the edit. Free some space, then click Done again.",
                          comment: "Mac editor: Done failed, no space")
        }
        return String(localized: "Photos didn't take the edit. Your changes are still here — click Done to try again.",
                      comment: "Mac editor: Done failed; the edit is kept")
    }
}

// MARK: - Toolbar

/// Revert to Original… and Done for a Photos library picture (board
/// `MAC_EditPhotos`): no "Edited · Saved" — nothing is in Photos until Done.
struct MacEditorDoneButton: View {
    @Bindable var model: MacEditorModel

    var body: some View {
        Button {
            Task { await model.done() }
        } label: {
            // One width whether or not it is writing: Revert does not move.
            HStack(spacing: 6) {
                if model.doneState == .writing { ProgressView().controlSize(.mini) }
                Text(MacEditorCommand.done.title)
            }
        }
        // ⌘↩ is Image › Editor › Done's (`MacImageCommands`, `EditorShortcut.done`).
        // The board's commit pill: black on the accent fill, a 36 capsule.
        .buttonStyle(MacPushButtonStyle(isDefault: true, isToolbarCommand: true))
        // FS-27 §5 "Nói trước khi bấm": a small lock at the corner, never dimmed.
        .overlay(alignment: .topTrailing) {
            if model.needsDone, model.savingNeedsUnlock { MacUnlockDot().offset(x: 3, y: -3) }
        }
        .accessibilityValue(model.doneState == .writing
                            ? String(localized: "Saving to Photos", comment: "VoiceOver: Done is writing the edit into Photos")
                            : model.needsDone && model.savingNeedsUnlock ? UnlockCopy.requiresUnlock : "")
        .disabled(!model.needsDone || model.doneState == .writing)
        .help(model.needsDone
              ? String(localized: "Save the edit to the Photos library (\(VideoShortcut.label(EditorShortcut.done.key)))", comment: "Mac editor toolbar: Done (its key)")
              : String(localized: "Photos has this edit — nothing new to save", comment: "Mac editor toolbar: Done is off"))
        .accessibilityIdentifier("editor.done")
    }
}

/// Why Done did not go, beside it.
struct MacEditorDoneFailure: View {
    @Bindable var model: MacEditorModel

    var body: some View {
        if model.doneState == .saved {
            Label(String(localized: "Saved to Photos", comment: "Mac editor toolbar: Done wrote the edit a moment ago"), systemImage: "checkmark")
                .labelStyle(.titleAndIcon)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("editor.doneSaved")
        } else if case .failed(let words) = model.doneState, model.needsDone {
            Button { model.showsDoneFailure = true } label: {
                Label(String(localized: "Not Saved to Photos", comment: "Mac editor toolbar: Done failed; a click says why"),
                      systemImage: "exclamationmark.triangle")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 12))
                    .foregroundStyle(MacTheme.redText)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("editor.doneFailed")
            .popover(isPresented: $model.showsDoneFailure, arrowEdge: .bottom) {
                Text(words)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 260, alignment: .leading)
                    .padding(12)
            }
        }
    }
}

/// The lock dot on a paid button after the free week (FS-27 §5): 14pt,
/// a white lock on black with a hairline ring, at the button's corner.
struct MacUnlockDot: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 14, height: 14)
            .background(Circle().fill(.black))
            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
