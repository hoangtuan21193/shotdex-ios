#if os(iOS)
import os
import Photos
import ShotDexKit
import SwiftUI

/// Rotate Counterclockwise / Clockwise from the viewer's ⋯ and the iPad menu
/// bar (FS-21.01b §5, plan task 41; the Mac's Image › Rotate, FS-18.01b §2):
/// a quarter turn of the photo's edit, never of its file.
///
/// Where each photo's turn is written is `PhotoRotation.plan`'s: a file copy
/// keeps its recipe in `photo_recipes` (and its sidecar), a photo whose only
/// copy is in Photos gets a PhotoKit edit — the editor's own save, with the
/// recipe it already holds turned — and a video is left as it is. One Rotate
/// at a time, in the order asked; turning the other way puts it back.
@MainActor
@Observable
final class PhotoRotator {
    @ObservationIgnored private let database: AppDatabase
    @ObservationIgnored private let sidecarQueue: SidecarWriteQueue
    @ObservationIgnored private let photoEditing: PhotoEditingService
    @ObservationIgnored private let photoLibrary: PhotoLibraryService
    @ObservationIgnored private let banner: AppBannerModel
    @ObservationIgnored private var chain: Task<Void, Never>?
    /// Turns are being written: the Rotate rows wait, so taps do not stack
    /// into 180° the user never saw coming (iphone-ux R1).
    private(set) var isBusy = false
    @ObservationIgnored private var pending = 0

    init(database: AppDatabase, sidecarQueue: SidecarWriteQueue, photoEditing: PhotoEditingService,
         photoLibrary: PhotoLibraryService, banner: AppBannerModel) {
        self.database = database
        self.sidecarQueue = sidecarQueue
        self.photoEditing = photoEditing
        self.photoLibrary = photoLibrary
        self.banner = banner
    }

    func rotate(_ ids: [String], _ direction: PhotoRotationDirection) {
        guard !ids.isEmpty else { return }
        let previous = chain
        pending += 1
        isBusy = true
        chain = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            defer {
                self.pending -= 1
                if self.pending == 0 { self.isBusy = false }
            }
            let plan = PhotoRotation.plan(await PhotoRotationQueries(database: self.database).items(ids))
            guard !plan.isEmpty else {
                self.report(String(localized: "Videos can’t be rotated. Only photos turn with Rotate.",
                                   comment: "Mac: Image › Rotate on a selection of videos only"))
                return
            }
            await self.apply(plan, direction)
        }
    }

    /// Waits for the rotates asked so far (tests, probes).
    func settle() async { await chain?.value }

    private func apply(_ plan: PhotoRotation.Plan, _ direction: PhotoRotationDirection) async {
        var turned = 0, skipped = PhotoRotation.Skipped()
        if !plan.recipeIds.isEmpty {
            let store = PhotoRecipeStore(database: database), ids = plan.recipeIds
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
            turned += saved.count
            skipped.unreadable = unreadable
            // The grid, the viewer and every way out draw the turn from here on.
            for (id, recipe) in saved { photoLibrary.turns.set(id, recipe: recipe) }
            // The sidecars carry the turn on to the folder, as an editor save does (FS-19).
            // A turn back to the original leaves no edit.
            if !saved.isEmpty {
                await sidecarQueue.schedule(saved.filter(\.1.isIdentity).map(\.0), dropsEdit: true)
                await sidecarQueue.schedule(saved.map(\.0))
            }
        }
        var photoKitIds = plan.photoKitIds
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if !photoKitIds.isEmpty, status != .authorized, status != .limited {
            photoKitIds = []
            report(String(localized: "ShotDex can’t change photos in Photos. Allow access in Settings › Privacy & Security › Photos, then rotate again.",
                          comment: "iPhone/iPad: Rotate on Photos photos without access to change the Photos library"))
        }
        // Each Photos edit is Photos' own write, which can wait on iCloud:
        // a run of them says it has started.
        if photoKitIds.count > 1 {
            report(String(localized: "Rotating \(photoKitIds.count) photos…", comment: "Rotate on several photos in Photos: shown while they are written (plural)"))
        } else if !photoKitIds.isEmpty {
            report(String(localized: "Rotating…", comment: "Rotate on one photo in Photos: shown while Photos writes it"))
        }
        for id in photoKitIds {
            guard !Task.isCancelled else { break }
            switch await turnInPhotos(id, direction) {
            case .turned:
                turned += 1
                photoLibrary.pictureChanged(id)
                NotificationCenter.default.post(name: .photoPictureChanged, object: id)
            case .editedElsewhere: skipped.editedElsewhere += 1
            case .unreadable: skipped.unreadable += 1
            case .failed: break
            }
        }
        skipped.failed = plan.recipeIds.count + photoKitIds.count - turned - skipped.unreadable - skipped.editedElsewhere
        // A selection of videos only was already answered.
        if turned > 0 { skipped.videos = plan.skippedVideos }
        if let message = skipped.message { report(message) }
    }

    private enum Outcome { case turned, editedElsewhere, unreadable, failed }

    /// The editor's save of the recipe Photos holds, turned. An edit made in
    /// Photos or another app has no recipe here — a bare turn would replace
    /// it — so it is left, and said so. What is saved keeps the text
    /// fields as typed; the picture shows them filled in.
    private func turnInPhotos(_ id: String, _ direction: PhotoRotationDirection) async -> Outcome {
        guard let asset = PhotoLibraryService.fetchAssets(ids: [id]).first else { return .failed }
        let service = photoEditing
        var session: PhotoEditingSession?
        defer { if let session { service.endSession(session) } }
        do {
            // Not the editor's recent-session cache: a run of turns would
            // push the editor's own photos out of it.
            let opened = try await service.preloadSession(for: .asset(asset), keeps: false)
            session = opened
            if opened.recalledRecipe == nil, asset.hasAdjustments { return .editedElsewhere }
            guard opened.recallsWholeEdit else { return .unreadable }
            let current = opened.recalledRecipe ?? .identity
            let next = PhotoRotation.rotated(current, direction)
            guard let option = opened.preferredSource(for: next) else { return .failed }
            // A RAW this iOS cannot read turns on its JPEG twin (FS-03.04b §4).
            let source = try await ReadableSource.load(preferred: option, among: opened.sourceOptions, isRAW: \.isRAW) {
                try await service.loadSource($0, in: opened)
            }
            let queries = LibraryQueries(database: database)
            let metadata = await Task.detached(priority: .userInitiated) { try? queries.metadata(assetId: id) }.value
            _ = try await service.saveChanges(session: opened, source: source, recipe: next,
                                              renderRecipe: next.expandingTokens(OverlayTokenValues(metadata: metadata)),
                                              requestedFormat: .preserve)
            return .turned
        } catch {
            Self.log.error("rotate: Photos edit failed: \(error.localizedDescription, privacy: .public)")
            return .failed
        }
    }

    private nonisolated static let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "rotate")

    private func report(_ text: String) {
        banner.show(text, readingTime: AddToCollectionSheet.toastReadingTime)
    }
}
#endif
