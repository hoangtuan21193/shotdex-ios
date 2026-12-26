import AppKit
import GRDB
import Photos
import ShotDexKit

/// The quarter turns each photo's edit carries, for the pictures the grid,
/// the list and the viewer draw before any edit is rendered (FS-18.01b §2,
/// AC-20): without it a Rotate from the grid would change nothing on screen.
/// Only photos whose edit is a recipe here — a Photos asset's thumbnail is
/// Photos' own render, already turned.
@MainActor
@Observable
final class MacRotations {
    private(set) var turns: [String: Int] = [:]
    /// Bumped on every change: the grid redraws the tiles on screen.
    private(set) var generation = 0
    @ObservationIgnored private var hasLoaded = false
    /// Photos set since launch: the first full read never writes over them.
    @ObservationIgnored private var touched: Set<String> = []

    func turns(of id: String) -> Int { turns[id] ?? 0 }

    /// Times each photo's picture was replaced since launch (`pictureChanged`).
    private var pictures: [String: Int] = [:]

    /// Changes whenever the photo must be drawn again: turned, or its picture replaced.
    func drawKey(of id: String) -> String { "\(turns(of: id)).\(pictures[id] ?? 0)" }

    /// Photos holds another picture for `id` now: draw it again.
    func pictureChanged(_ id: String) {
        pictures[id, default: 0] += 1
        generation &+= 1
    }

    /// Every turned recipe, read once off the main actor (edited photos are few).
    func loadIfNeeded(_ database: AppDatabase) {
        guard !hasLoaded else { return }
        hasLoaded = true
        Task {
            let read = await Task.detached(priority: .utility) { Self.read(database) }.value
            // A turn made while this read ran wins over it.
            for (id, value) in read where !touched.contains(id) { turns[id] = value }
            generation &+= 1
        }
    }

    /// A recipe saved (Rotate, the editor): its turns from now on.
    func set(_ id: String, recipe: PhotoEditRecipe?) {
        let value = PhotoRotation.displayTurns(recipe)
        touched.insert(id)
        guard turns(of: id) != value else { return }
        turns[id] = value == 0 ? nil : value
        generation &+= 1
    }

    /// One photo's recipe saved elsewhere (the editor): read it again.
    func refresh(_ id: String, database: AppDatabase) {
        touched.insert(id)
        Task {
            let read = await Task.detached(priority: .utility) { Self.read(database, only: id) }.value
            let value = read[id] ?? 0
            guard turns(of: id) != value else { return }
            turns[id] = value == 0 ? nil : value
            generation &+= 1
        }
    }

    nonisolated private static func read(_ database: AppDatabase, only id: String? = nil) -> [String: Int] {
        (try? database.reader.read { db -> [String: Int] in
            // Recipes of photos that are not Photos-only (a Photos asset's draft is Photos' business).
            let rows = try Row.fetchAll(db, sql: """
                SELECT r.photoId, r.recipe FROM photo_recipes r
                WHERE (? IS NULL OR r.photoId = ?)
                  AND (NOT EXISTS (SELECT 1 FROM photo_copies c WHERE c.photoId = r.photoId AND c.missingSince IS NULL)
                   OR EXISTS (SELECT 1 FROM photo_copies c WHERE c.photoId = r.photoId AND c.missingSince IS NULL AND c.kind != 'photos'))
                """, arguments: [id, id])
            var turns: [String: Int] = [:]
            for row in rows {
                let data: Data? = row["recipe"]
                guard let id: String = row["photoId"], let data,
                      let recipe = try? JSONDecoder().decode(PhotoEditRecipe.self, from: data) else { continue }
                let value = PhotoRotation.displayTurns(recipe)
                if value != 0 { turns[id] = value }
            }
            return turns
        }) ?? [:]
    }
}

/// A picture turned by quarter turns, clockwise — what the grid and the
/// viewer draw for a photo whose recipe turns it.
enum MacQuarterTurn {
    nonisolated static func image(_ image: CGImage, turns: Int) -> CGImage {
        let turns = ((turns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let width = image.width, height = image.height
        let (outWidth, outHeight) = turns == 2 ? (width, height) : (height, width)
        guard let context = CGContext(data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return image }
        context.interpolationQuality = .high
        // Core Graphics is y-up: a clockwise turn on screen is a negative angle.
        context.translateBy(x: CGFloat(outWidth) / 2, y: CGFloat(outHeight) / 2)
        context.rotate(by: -CGFloat(turns) * .pi / 2)
        context.draw(image, in: CGRect(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2, width: CGFloat(width), height: CGFloat(height)))
        return context.makeImage() ?? image
    }
}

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
        var done = PhotoRotation.Plan(skippedVideos: plan.skippedVideos)
        if !plan.recipeIds.isEmpty {
            let store = PhotoRecipeStore(database: dependencies.database), ids = plan.recipeIds
            let saved = await Task.detached(priority: .userInitiated) { () -> [(String, PhotoEditRecipe)] in
                ids.compactMap { id in
                    // A recipe that does not read is not turned: saving over it would lose the edit.
                    guard let current = try? store.recipe(photoId: id) ?? .identity else { return nil }
                    let next = PhotoRotation.rotated(current, direction)
                    return (try? store.save(next, photoId: id)) != nil ? (id, next) : nil
                }
            }.value
            for (id, recipe) in saved { dependencies.rotations.set(id, recipe: recipe) }
            done.recipeIds = saved.map(\.0)
            // The sidecars carry the turn on to the folder, as an editor save does (FS-19).
            if !saved.isEmpty { await dependencies.sidecarQueue.schedule(done.recipeIds) }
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
                // An edit made in Photos or another app has no recipe here: a bare turn would
                // replace it, so that photo is left (and counted as not rotated).
                if opened.committed == nil, await Self.hasForeignEdit(id) { throw PhotoEditingError.unavailable }
                let next = PhotoRotation.rotated(opened.committed ?? .identity, direction)
                _ = try await editor.done(id, recipe: next)
                editor.close(id)
                done.photoKitIds.append(id)
                dependencies.pictureChanged(id)
                #if DEBUG
                // The demo's Photos stand-in has no PhotoKit render to redraw from: draw the turn.
                if MacDemoLibrary.isOn { dependencies.rotations.set(id, recipe: next) }
                #endif
            } catch {
                editor.close(id)
            }
        }
        let failed = plan.recipeIds.count + photoKitIds.count - done.recipeIds.count - done.photoKitIds.count
        if failed > 0 {
            report(failed == 1
                   ? String(localized: "1 photo couldn’t be rotated. Open it in the editor to try again.",
                            comment: "Mac: Image › Rotate failed for one photo")
                   : String(localized: "\(failed) photos couldn’t be rotated. Open them in the editor to try again.",
                            comment: "Mac: Image › Rotate failed for several photos (more than 1)"))
        } else if plan.skippedVideos > 0, !(done.recipeIds.isEmpty && done.photoKitIds.isEmpty) {
            // A mixed selection: say the videos stayed as they were.
            report(plan.skippedVideos == 1
                   ? String(localized: "1 video wasn’t rotated. Only photos turn with Rotate.",
                            comment: "Mac: Image › Rotate on photos and one video")
                   : String(localized: "\(plan.skippedVideos) videos weren’t rotated. Only photos turn with Rotate.",
                            comment: "Mac: Image › Rotate on photos and several videos (more than 1)"))
        }
        return done
    }

    private func makePhotosEditor() -> any MacPhotosEditing {
        #if DEBUG
        if MacDemoLibrary.isOn { return MacDemoPhotosEditor() }
        #endif
        return MacPhotosLibraryEditor(renderer: PhotoRenderService())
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
