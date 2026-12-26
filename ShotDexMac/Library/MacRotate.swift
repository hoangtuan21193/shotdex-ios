import AppKit
import os
import Photos
import ShotDexKit

/// Image › Rotate Counterclockwise ⌘R / Rotate Clockwise ⌥⌘R on the grid's
/// selection or the photo in the viewer, and Edit › Undo Rotate (FS-18.01b
/// §2, AC-20). One rotate at a time, in the order asked; Undo turns back
/// exactly the photos that turned.
@MainActor
final class MacPhotoRotator {
    private let dependencies: MacDependencies
    /// Says why nothing (or not everything) turned.
    var report: (String) -> Void = { _ in }
    private var chain: Task<Void, Never>?
    /// The Photos editor, made on the first Photos-only photo — never in the
    /// demo, whose photos are recipes and which never writes to Photos.
    private var photosEditor: (any MacPhotosEditing)?
    /// Counts the rotates and reverts, to tell which came first.
    private var step = 0
    /// When each photo was last reverted: a Rotate from before it has nothing left to undo.
    private var revertedAt: [String: Int] = [:]

    init(dependencies: MacDependencies) {
        self.dependencies = dependencies
    }

    func rotate(_ ids: [String], _ direction: PhotoRotationDirection, undoManager: UndoManager?) {
        guard !ids.isEmpty else { NSSound.beep(); return }
        let previous = chain
        chain = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            let plan = PhotoRotation.plan(await PhotoRotationQueries(database: self.dependencies.database).items(ids))
            guard !plan.isEmpty else {
                NSSound.beep()
                self.report(String(localized: "Videos can’t be rotated. Only photos turn with Rotate.",
                                   comment: "Mac: Image › Rotate on a selection of videos only"))
                return
            }
            // Registered before the write, so ⌘Z right after ⌘R is this Rotate even while
            // Photos still writes; it turns back only what turned, once that is known.
            let record = MacRotationUndo(direction: direction, step: self.nextStep())
            Self.registerUndo(undoManager, rotator: self, record: record)
            record.plan = await self.apply(plan, direction)
        }
    }

    /// Revert to Original in the viewer: after the rotates asked so far, and
    /// before those asked while it runs.
    func revert(_ id: String) async -> PhotoReverter.Outcome {
        let previous = chain
        let work = Task { () -> PhotoReverter.Outcome in
            await previous?.value
            let outcome = await dependencies.photoReverter.revert(id)
            guard outcome == .reverted else { return outcome }
            // An open Photos session still holds the edit just dropped: the next Rotate would write it back.
            photosEditor?.releaseAll()
            revertedAt[id] = nextStep()
            dependencies.rotations.set(id, recipe: nil)
            dependencies.pictureChanged(id)
            return outcome
        }
        chain = Task { _ = await work.value }
        return await work.value
    }

    private func nextStep() -> Int {
        step += 1
        return step
    }

    /// Waits for the rotates asked so far (the probe, tests).
    func settle() async { await chain?.value }

    /// Turns the photos; returns the plan of those that did turn.
    private func apply(_ plan: PhotoRotation.Plan, _ direction: PhotoRotationDirection) async -> PhotoRotation.Plan {
        var done = PhotoRotation.Plan(skippedVideos: plan.skippedVideos), skipped = PhotoRotation.Skipped()
        if !plan.recipeIds.isEmpty {
            let store = PhotoRecipeStore(database: dependencies.database), ids = plan.recipeIds
            let (saved, unreadable) = await Task.detached(priority: .userInitiated) { () -> ([(String, PhotoEditRecipe)], Int) in
                var saved: [(String, PhotoEditRecipe)] = [], unreadable = 0
                for id in ids {
                    do {
                        saved.append((id, try store.turn(photoId: id, direction)))
                    } catch is PhotoRecipeStore.UnreadableRecipe {
                        unreadable += 1
                    } catch {
                        Self.log.error("rotate: recipe write failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
                return (saved, unreadable)
            }.value
            skipped.unreadable = unreadable
            for (id, recipe) in saved { dependencies.rotations.set(id, recipe: recipe) }
            done.recipeIds = saved.map(\.0)
            // The sidecars carry the turn on to the folder, as an editor save does (FS-19).
            // A turn back to the original leaves no edit.
            if !saved.isEmpty {
                await dependencies.sidecarQueue.schedule(saved.filter(\.1.isIdentity).map(\.0), dropsEdit: true)
                await dependencies.sidecarQueue.schedule(done.recipeIds)
            }
        }
        var photoKitIds = plan.photoKitIds
        if !photoKitIds.isEmpty, !Self.canEditPhotos {
            photoKitIds = []
            report(String(localized: "ShotDex can’t change photos in Photos. Allow access in System Settings › Privacy & Security › Photos, then rotate again.",
                          comment: "Mac: Image › Rotate on Photos photos without write access to the Photos library"))
        }
        for id in photoKitIds {
            let editor = photosEditor ?? makePhotosEditor()
            photosEditor = editor
            do {
                let opened = try await editor.open(id)
                guard opened.isWhole else {
                    skipped.unreadable += 1
                    editor.close(id)
                    continue
                }
                // An edit made in Photos or another app has no recipe here: a bare turn would
                // replace it, so that photo is left.
                if opened.committed == nil, await Self.hasForeignEdit(id) {
                    skipped.editedElsewhere += 1
                    editor.close(id)
                    continue
                }
                let next = PhotoRotation.rotated(opened.committed ?? .identity, direction)
                let queries = LibraryQueries(database: dependencies.database)
                let metadata = await Task.detached(priority: .userInitiated) { try? queries.metadata(assetId: id) }.value
                _ = try await editor.done(id, recipe: next, renderRecipe: next.expandingTokens(OverlayTokenValues(metadata: metadata)))
                editor.close(id)
                done.photoKitIds.append(id)
                dependencies.pictureChanged(id)
                #if DEBUG
                // The demo's Photos stand-in has no PhotoKit render to redraw from: draw the turn.
                if MacDemoLibrary.isOn { dependencies.rotations.set(id, recipe: next) }
                #endif
            } catch {
                Self.log.error("rotate: Photos edit failed: \(error.localizedDescription, privacy: .public)")
                editor.close(id)
            }
        }
        let turned = done.recipeIds.count + done.photoKitIds.count
        skipped.failed = plan.recipeIds.count + photoKitIds.count - turned - skipped.unreadable - skipped.editedElsewhere
        // A mixed selection: say the videos stayed as they were.
        if turned > 0 { skipped.videos = plan.skippedVideos }
        if let message = skipped.message { report(message) }
        return done
    }

    private nonisolated static let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "rotate")

    private func makePhotosEditor() -> any MacPhotosEditing {
        #if DEBUG
        if MacDemoLibrary.isOn { return MacDemoPhotosEditor() }
        #endif
        return MacPhotosLibraryEditor(renderer: PhotoRenderService(), prefersJPEG: { MacEditingDefaults.editsJPEG })
    }

    /// Photos holds an edit of the asset (`PHAsset.hasAdjustments`). Never in the demo.
    private static func hasForeignEdit(_ id: String) async -> Bool {
        #if DEBUG
        if MacDemoLibrary.isOn { return false }
        #endif
        return await Task.detached(priority: .userInitiated) {
            PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject?.hasAdjustments ?? false
        }.value
    }

    /// Photos lets the app change its assets (the demo never asks it).
    private static var canEditPhotos: Bool {
        #if DEBUG
        if MacDemoLibrary.isOn { return true }
        #endif
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    /// Edit › Undo Rotate / Redo Rotate: what `record` turned, the other way,
    /// after the rotates before it have finished.
    private static func registerUndo(_ undoManager: UndoManager?, rotator: MacPhotoRotator, record: MacRotationUndo) {
        guard let undoManager else { return }
        // The rotator is the target (it lives as long as the window's menu); the
        // undo manager does not keep its target alive, so a record cannot be one.
        undoManager.registerUndo(withTarget: rotator) { rotator in
            // AppKit runs Edit › Undo / Redo on the main thread.
            MainActor.assumeIsolated {
                let back = MacRotationUndo(direction: record.direction.inverse, step: rotator.nextStep())
                let previous = rotator.chain
                rotator.chain = Task { [weak rotator] in
                    await previous?.value
                    // Redo turns again only what this Undo turned back.
                    // The videos were reported by the Rotate itself, not again by its Undo.
                    var plan = record.plan
                    plan.skippedVideos = 0
                    // A photo reverted since has no turn left to take back.
                    if let reverted = rotator?.revertedAt {
                        plan.recipeIds.removeAll { reverted[$0, default: 0] > record.step }
                        plan.photoKitIds.removeAll { reverted[$0, default: 0] > record.step }
                    }
                    back.plan = await rotator?.apply(plan, record.direction.inverse) ?? PhotoRotation.Plan()
                }
                // Registered while Undo runs, so it lands on the Redo stack.
                registerUndo(undoManager, rotator: rotator, record: back)
            }
        }
        undoManager.setActionName(String(localized: "Rotate", comment: "Mac: Edit › Undo Rotate (Image › Rotate Clockwise / Counterclockwise)"))
    }
}

/// One Rotate's Undo: which way it turned and the photos that did turn,
/// known once the write is done (Undo waits for it).
@MainActor
final class MacRotationUndo {
    let direction: PhotoRotationDirection
    var plan = PhotoRotation.Plan()
    /// Its place among the rotates and reverts.
    let step: Int

    init(direction: PhotoRotationDirection, step: Int) {
        self.direction = direction
        self.step = step
    }
}
