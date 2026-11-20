import AppKit
import Foundation
import GRDB
import Photos

/// Which project the Video Studio window shows, and how one gets there
/// (FS-18.04 §5a). One window, one project at a time: opening another
/// writes the open one's draft first. The model is iOS's own
/// `VideoStudioModel` — one model for every device (MAC_LOOP row 49).
@MainActor
@Observable
final class MacVideoStudioController {
    /// The open project, nil while nothing is open.
    private(set) var model: VideoStudioModel?
    /// Resolving a project's photos before the model exists.
    private(set) var isOpening = false
    /// The project's name: the day it was made, "Oct 3, 2026 at 2:10 PM"
    /// (FS-12.18 §4 names projects by date).
    private(set) var title = ""
    /// The studio's window while it is on screen (to close it when its
    /// project is deleted).
    @ObservationIgnored weak var window: NSWindow?
    /// "2 items left out — …": a banner under the top bar, not an alert.
    var notice: String?
    /// Said once, then cleared by the window's alert.
    var failure: Failure?

    struct Failure: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let message: String
    }

    @ObservationIgnored private unowned let dependencies: MacDependencies
    /// Which open request is current: a slow resolve that an Open of another
    /// project overtook is dropped, never shown.
    @ObservationIgnored private var generation = 0
    /// The open in flight: cancelled when overtaken or when the window closes.
    @ObservationIgnored private var opening: Task<Void, Never>?

    /// Media for the studio: Photos pictures and videos through PhotoKit,
    /// folder photos through their files. Export (row 52) adds to Photos.
    @ObservationIgnored private(set) lazy var service: VideoStudioService = {
        let photoLibrary = dependencies.photoLibrary
        let indexPipeline = dependencies.indexPipeline
        return VideoStudioService(
            importFile: { url, isVideo in try await photoLibrary.importFile(at: url, isVideo: isVideo) },
            indexNewAsset: { assetID in _ = await indexPipeline.indexSingle(assetId: assetID) },
            publishCreatedAsset: { photoLibrary.publishAppCreatedAsset() }
        )
    }()

    @ObservationIgnored private lazy var fontRecents = OverlayFontRecentsStore()

    /// What the Look shelves list and their tiles' pictures (FS-12.06c),
    /// made when a studio window first shows.
    struct Looks {
        let presets: LookPresetStore
        let luts: ImportedLUTStore
        let thumbnails: VideoLookThumbnails
    }
    private(set) var looks: Looks?

    func prepareLooks() {
        guard looks == nil else { return }
        var presets = LookPresetStore()
        #if DEBUG
        // The demo never shows or touches the user's own looks.
        if MacDemoLibrary.isOn {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexDemoVideoLooks", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            presets = LookPresetStore(directory: folder, defaults: UserDefaults(suiteName: "ShotDexDemoVideoLooks") ?? .standard)
        }
        #endif
        looks = Looks(presets: presets, luts: ImportedLUTStore(), thumbnails: VideoLookThumbnails())
    }

    init(dependencies: MacDependencies) {
        self.dependencies = dependencies
        Self.active = self
    }

    /// The app's one studio, for Quit to ask about a running export.
    static weak var active: MacVideoStudioController?

    /// Quit with an export running: asks first (FS-18.04 §5j). True to go on quitting.
    static func confirmQuitDuringExport() -> Bool {
        guard let model = active?.model, model.isExportBusy else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "A video is still exporting", comment: "Mac quit: an export is running")
        alert.informativeText = String(localized: "Quit now and the export stops; nothing is saved. Keep Exporting to let it finish.", comment: "Mac quit: what quitting does to the export")
        alert.addButton(withTitle: String(localized: "Keep Exporting", comment: "Mac quit: don't quit"))
        alert.addButton(withTitle: String(localized: "Stop and Quit", comment: "Mac quit: stop the export and quit"))
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        model.cancelExport()
        return true
    }

    private var store: CreationStore { CreationStore(database: dependencies.database) }

    // MARK: Opening

    /// What an open request found, before any model exists.
    private enum Outcome {
        case open(photos: [PhotoEditOrigin], restoring: Creation?, leftOut: Int)
        case fail(Failure)
        /// The row is gone or unreadable now: nothing to show, nothing to say here.
        case none
    }

    /// A saved project (Video Projects: Open, double-click, Return).
    /// Returns false when nothing will show — an unreadable recipe.
    /// The row is read again first: the page's copy may predate edits made
    /// in the studio since, and restoring it would write over them.
    @discardableResult
    func open(_ creation: Creation) -> Bool {
        guard creation.videoRecipe != nil else { return false }
        if model?.creationID == creation.id { return true }
        let store = store
        begin { [self] in
            let fresh = await Task.detached(priority: .userInitiated) { try? store.fetch(id: creation.id) }.value
            guard let fresh, let recipe = fresh.videoRecipe else { return .none }
            let origins = await resolve(ids: recipe.clips.map(\.assetID))
            return .open(photos: origins.photos, restoring: fresh, leftOut: 0)
        }
        return true
    }

    /// A new project from library items, in the order given (File › New
    /// Video Project). Videos from folders are left out and said.
    func newProject(ids: [String], present: @escaping () -> Void) {
        begin(present: present) { [self] in
            let origins = await resolve(ids: ids)
            guard !origins.photos.isEmpty else {
                return .fail(Failure(
                    title: String(localized: "None of these can go in a video", comment: "Mac Video Studio: New Video Project found nothing usable"),
                    message: Self.whatCanGoIn
                ))
            }
            return .open(photos: origins.photos, restoring: nil, leftOut: origins.leftOut)
        }
    }

    private static var whatCanGoIn: String {
        String(localized: "A video project is made from photos and Photos videos whose originals are on this Mac or in Photos. Videos in folders and items still in the cloud are left out.",
               comment: "Mac Video Studio: which items can go in")
    }

    /// The most recently edited draft, for Window › Video Studio with no
    /// project open. Read off the main actor.
    func mostRecentDraft() async -> Creation? {
        let store = store
        return await Task.detached(priority: .userInitiated) {
            (try? store.fetchOrdered(kind: .video))?.first { $0.isDraft }
        }.value
    }

    private func begin(present: (() -> Void)? = nil, _ resolve: @escaping @MainActor () async -> Outcome) {
        generation &+= 1
        let mine = generation
        opening?.cancel()
        isOpening = true
        opening = Task { [self] in
            defer { if mine == generation { isOpening = false } }
            let outcome = await resolve()
            // Overtaken by another request, or the window closed meanwhile.
            guard mine == generation, !Task.isCancelled else { return }
            switch outcome {
            case .none:
                return
            case .fail(let said):
                // Asked from the Library: said there, no empty studio window.
                if present == nil { failure = said } else { MacVideoStudioRequest.say(said) }
                return
            case let .open(photos, restoring, leftOut):
                closeCurrent()
                let made = restoring.map { Date(timeIntervalSince1970: TimeInterval($0.createdAt)) } ?? Date()
                title = made.formatted(date: .abbreviated, time: .shortened)
                let model = VideoStudioModel(
                    photos: photos,
                    mode: .multiClip,
                    service: service,
                    photoLibrary: dependencies.photoLibrary,
                    overlayFontRecents: fontRecents,
                    overlayImages: MacEditorModel.overlayImages,
                    creationStore: store,
                    restoring: restoring
                )
                // The demo library never writes to the user's Photos (export goes to a file).
                #if DEBUG
                model.allowsPhotosExport = !MacDemoLibrary.isOn
                #endif
                self.model = model
                // Open from here on: the media load below is the model's own state.
                isOpening = false
                notice = leftOut > 0
                    ? MacInflect.string("^[\(leftOut) item](inflect: true) left out — videos in folders and items still in the cloud can’t go in yet.",
                                        comment: "Mac Video Studio: banner when some selected items could not go in")
                    : nil
                present?()
                await model.load()
            }
        }
    }

    /// The window closed: an open still resolving is dropped, so no model
    /// lives on with no window to show it.
    func windowClosed() {
        // The Look tiles stop drawing for a window that is gone.
        looks?.thumbnails.cancel()
        cancelOpening()
        closeCurrent()
    }

    private func cancelOpening() {
        generation &+= 1
        opening?.cancel()
        opening = nil
        isOpening = false
    }

    /// A project was deleted from Video Projects. If it is the open one it
    /// closes **without** writing — a write would bring the draft back.
    func projectRemoved(id: String) {
        // An open still resolving may be this project, read before the delete.
        if isOpening { cancelOpening() }
        guard let model, model.creationID == id else { return }
        model.drafts?.retire()
        model.drafts = nil
        model.close()
        self.model = nil
        // Its window goes with it: an empty studio would not say why.
        window?.close()
    }

    /// Writes the open project's draft before returning, then lets the model
    /// go — the window closing, or another project opening in it.
    func closeCurrent() {
        guard let model else { return }
        notice = nil
        // Only a project the user changed is written: opening one whose
        // photos are gone drops those clips in memory, and writing that
        // untouched would make the loss permanent (FS-12.04 §7).
        if model.hasEdits || model.drafts?.isSavePending == true { model.saveDraftBeforeQuit() }
        model.close()
        self.model = nil
    }

    // MARK: Adding from the media browser

    /// Library items onto the end of the open project (FS-18.04 §5c): photos
    /// and Photos videos; folder videos are left out and said in the banner.
    func append(ids: [String], kinds: [String: VideoClipKind], durations: [String: Double]) {
        add(ids: ids, atBoundary: nil)
    }

    /// Library items dropped at seam `boundary` (FS-18.04 §5f), or appended
    /// when nil. The first new clip is picked and the playhead goes to it.
    func add(ids: [String], atBoundary boundary: Int?) {
        guard let model, !ids.isEmpty else { return }
        // The seam, kept as the clip after it: the project may change while
        // the items resolve (an undo, a reorder, a second drop).
        let anchor = boundary.flatMap { $0 < model.recipe.clips.count ? model.recipe.clips[$0].id : nil }
        Task { [self] in
            let found = await resolve(ids: ids)
            guard self.model === model else { return }
            let boundary = boundary.map { _ in anchor.flatMap { id in model.recipe.clips.firstIndex { $0.id == id } } ?? model.recipe.clips.count }
            model.addFileSources(Dictionary(found.photos.compactMap { photo in photo.localFileURL.map { (photo.id, $0) } },
                                            uniquingKeysWith: { first, _ in first }))
            let picks = found.photos.map { photo in
                VideoMediaPick(assetID: photo.id,
                               // A file is always a still here: folder videos are left out by `resolve`.
                               kind: photo.asset.map { $0.mediaType == .video ? .video : .photo } ?? .photo,
                               duration: photo.asset.flatMap { $0.mediaType == .video ? $0.duration : nil })
            }
            let firstNew = boundary.map { min(max(0, $0), model.recipe.clips.count) } ?? model.recipe.clips.count
            let before = model.recipe.clips.count
            if let boundary { model.insertMedia(picks, atBoundary: boundary) } else { model.appendMedia(picks) }
            // The new clip is picked and the playhead stands at its start,
            // so the lanes bring it into view and Space plays it.
            if model.recipe.clips.count > before, firstNew < model.recipe.clips.count {
                model.selectClip(model.recipe.clips[firstNew].id)
                if firstNew < model.clipPlacements.count { model.seek(to: model.clipPlacements[firstNew].start) }
            }
            if found.leftOut > 0 {
                notice = MacInflect.string("^[\(found.leftOut) item](inflect: true) left out — videos in folders can’t go in yet.",
                                           comment: "Mac Video Studio: banner when some selected items could not go in")
            }
        }
    }

    // MARK: Resolving library ids

    struct Resolved {
        var photos: [PhotoEditOrigin] = []
        /// Items that could not go in (folder videos, missing files).
        var leftOut = 0
    }

    /// Library ids → what the model opens: a Photos item as its `PHAsset`
    /// (photo or video), a folder photo as its file. The demo's pictures are
    /// files in the temporary folder.
    private func resolve(ids: [String]) async -> Resolved {
        #if DEBUG
        if MacDemoLibrary.isOn {
            let urls = await Task.detached(priority: .userInitiated) { MacDemoLibrary.pictureFiles(for: ids) }.value
            return Resolved(photos: zip(ids, urls).map { .fileCopy(FileCopyPhoto(photoId: $0.0, url: $0.1)) },
                            leftOut: ids.count - urls.count)
        }
        #endif
        let database = dependencies.database
        // One read for every id (media type, which copies it has) and one
        // PhotoKit fetch for the Photos-only ones — not a hop per item.
        let found = await Task.detached(priority: .userInitiated) { () -> MacVideoStudioLookup in
            guard !ids.isEmpty else { return MacVideoStudioLookup() }
            let marks = ids.map { _ in "?" }.joined(separator: ",")
            let (types, kinds) = (try? database.reader.read { db -> ([String: Bool], [String: [String]]) in
                let media = try Row.fetchAll(db, sql: "SELECT assetId, mediaType FROM photo_metadata WHERE assetId IN (\(marks))",
                                             arguments: StatementArguments(ids))
                let copies = try Row.fetchAll(db, sql: "SELECT photoId, kind FROM photo_copies WHERE photoId IN (\(marks)) AND missingSince IS NULL",
                                              arguments: StatementArguments(ids))
                return (Dictionary(media.map { ($0["assetId"] as String, ($0["mediaType"] as Int?) == PHAssetMediaType.image.rawValue) },
                                   uniquingKeysWith: { first, _ in first }),
                        Dictionary(grouping: copies, by: { $0["photoId"] as String }).mapValues { $0.map { $0["kind"] as String } })
            }) ?? ([:], [:])
            let photosOnly = ids.filter { kinds[$0].map { !$0.isEmpty && $0.allSatisfy { $0 == "photos" } } ?? false }
            var assets: [String: PHAsset] = [:]
            if !photosOnly.isEmpty, !Task.isCancelled {
                PHAsset.fetchAssets(withLocalIdentifiers: photosOnly, options: nil).enumerateObjects { asset, _, _ in
                    assets[asset.localIdentifier] = asset
                }
            }
            return MacVideoStudioLookup(isImage: types, photosOnly: Set(photosOnly), assets: assets)
        }.value
        var resolved = Resolved()
        for id in ids {
            guard !Task.isCancelled else { break }
            guard let isImage = found.isImage[id] else { resolved.leftOut += 1; continue }
            if found.photosOnly.contains(id) {
                if let asset = found.assets[id] { resolved.photos.append(.asset(asset)) } else { resolved.leftOut += 1 }
            } else if isImage, let file = await MacPhotoFiles.resolve(id, dependencies: dependencies), !file.isPlaceholder {
                resolved.photos.append(.fileCopy(FileCopyPhoto(photoId: id, url: file.url)))
            } else {
                // A folder video: the studio reads videos through PhotoKit only (FS-18.04 §5a).
                resolved.leftOut += 1
            }
        }
        return resolved
    }
}

/// What one read found for a batch of ids, carried out of the detached
/// read; PHAsset is immutable once fetched.
private struct MacVideoStudioLookup: @unchecked Sendable {
    var isImage: [String: Bool] = [:]
    var photosOnly: Set<String> = []
    var assets: [String: PHAsset] = [:]
}
