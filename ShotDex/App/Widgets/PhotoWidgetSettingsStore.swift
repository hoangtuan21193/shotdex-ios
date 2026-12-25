import Foundation
import Observation
import WidgetKit

/// The photo widgets' settings as the app edits them: one observable value
/// backed by the App Group file the widgets read.
///
/// `UserDefaults` is not an option here — a widget is a second process, and
/// the app's own defaults are not in its container — so this is a small JSON
/// file beside the pictures it describes, like every other widget payload.
@MainActor
@Observable
final class PhotoWidgetSettingsStore {
    private(set) var file: PhotoWidgetSettingsFile

    /// The designs whose pictures are being rendered, so Settings can say so
    /// rather than looking as if nothing happened. Several at a time: each
    /// keeps its own spinner, and its preview reloads when *it* is done.
    private(set) var renderingDesignIds: Set<String> = []
    /// How each design's last render went, for the line under Source.
    private(set) var renderOutcomes: [String: PhotoWidgetSnapshotWriter.Outcome] = [:]

    private let photoLibrary: PhotoLibraryService
    /// Coalesces the writes a slider produces: a drag publishes on every
    /// frame, and each save is a file write plus a widget reload.
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    /// What each picture in Edit Widget was last drawn from.
    @ObservationIgnored private var thumbnailSettings: [String: PhotoWidgetSettings] = [:]
    @ObservationIgnored private var renderTasks: [String: Task<Void, Never>] = [:]

    init(photoLibrary: PhotoLibraryService) {
        self.photoLibrary = photoLibrary
        self.file = PhotoWidgetSettingsFile.read()
        adoptLegacyFilesIfNeeded()
    }

    /// Writes the migrated settings out and clears what the earlier versions
    /// left in the container: the clock-only settings file this one grew out
    /// of, and the Gear widget's digest and cover, which nothing reads now
    /// that the widget is gone.
    private func adoptLegacyFilesIfNeeded() {
        guard let container = WidgetSharedContainer.url else { return }
        let manager = FileManager.default
        let current = container.appendingPathComponent(PhotoWidgetSettingsFile.fileName)
        if !manager.fileExists(atPath: current.path) {
            saveNow()
        }
        for name in ["clock-settings.json", "gear-snapshot.json", "gear-cover.jpg"] {
            try? manager.removeItem(at: container.appendingPathComponent(name))
        }
        // The clock's pictures moved to a per-widget folder.
        try? manager.removeItem(at: container.appendingPathComponent("clock", isDirectory: true))
        // Edit Widget used to choose photos and albums itself (until
        // 2026-12-25), through these lists and folders shared by source.
        for name in ["album-catalog.json", "widget-photo-catalog", "photo-widget-requests.json"] {
            try? manager.removeItem(at: container.appendingPathComponent(name))
        }
        let folders = (try? manager.contentsOfDirectory(atPath: container.path)) ?? []
        for name in folders where name.hasPrefix("photo-widget-album-") || name.hasPrefix("photo-widget-asset-") {
            try? manager.removeItem(at: container.appendingPathComponent(name, isDirectory: true))
        }
        // The four fixed kinds rendered into four folders. Designs render into
        // their own, and the loop below brings the pictures back.
        for name in PhotoWidgetSettingsFile.legacyDirectoryNames {
            try? manager.removeItem(at: container.appendingPathComponent(name, isDirectory: true))
        }

        // Anything with a source but no pictures — a migrated clock, or a
        // widget whose files were cleared — is rendered again rather than
        // showing black until the user happens to open its settings. So is
        // anything rendered at the old, softer size.
        let target = Int(WidgetImageRenderer.maxPixels)
        for design in file.designs where design.settings.source != .none {
            let snapshot = PhotoWidgetSnapshot.read(designId: design.id)
            if snapshot.frames.isEmpty
                || snapshot.isBelow(pixels: target, rendererVersion: WidgetImageRenderer.version) {
                renderPhotos(for: design.id)
            }
        }
    }

    var designs: [PhotoWidgetDesign] { file.designs }

    /// How long an album's copies stand before a refresh may swap some of
    /// them: often enough that a big album is walked through in a few weeks,
    /// rarely enough that a photo is not gone before its turn came round.
    static let albumRefreshInterval: TimeInterval = 12 * 3600

    /// Brings album widgets up to date when the app comes back: deleted photos
    /// leave, new ones come in, and a big album moves on by up to 12 photos.
    func refreshAlbums(now: Date = .now) {
        for design in file.designs {
            // Already being rendered, at launch or by the user: a second pass
            // would only cancel the first.
            guard design.settings.source != .none, renderTasks[design.id] == nil else { continue }
            let snapshot = PhotoWidgetSnapshot.read(designId: design.id)
            if case .album = design.settings.source,
               now.timeIntervalSince(snapshot.generatedAt) >= Self.albumRefreshInterval {
                renderPhotos(for: design.id)
            } else if snapshot.sourceId != design.settings.source.id {
                // Chosen while photo access was off, or offline: the folder is
                // empty, or still holds the picture from before.
                renderPhotos(for: design.id)
            } else if snapshot.hasSoftFrames {
                sharpenPhotos(for: design.id)
            }
        }
    }

    func settings(for designId: String) -> PhotoWidgetSettings { file[designId] }

    func design(id: String) -> PhotoWidgetDesign { file.design(id: id) }

    func isRendering(_ designId: String) -> Bool { renderingDesignIds.contains(designId) }

    /// Applies a change and schedules the write. `rendersPhotos` is for the
    /// edits that change *which* picture is shown, not how it is labelled.
    func update(
        _ designId: String,
        rendersPhotos: Bool = false,
        _ change: (inout PhotoWidgetSettings) -> Void
    ) {
        var updated = file[designId]
        change(&updated)
        updated.timeFormat = PhotoWidgetFormat.sanitized(pattern: updated.timeFormat)
        updated.dateFormat = PhotoWidgetFormat.sanitized(pattern: updated.dateFormat)
        updated.timeSize = updated.timeSize.clamped(to: PhotoWidgetSettings.timeSizeRange)
        updated.dateSize = updated.dateSize.clamped(to: PhotoWidgetSettings.dateSizeRange)
        updated.calendarDays = PhotoWidgetSettings.nearestCalendarDays(updated.calendarDays)
        if !WidgetTextColor.isStorable(hex: updated.textColorHex) {
            updated.textColorHex = WidgetTextColor.fallbackHex
        }
        guard updated != file[designId] else { return }
        let sourceChanged = updated.source != file[designId].source
        file[designId] = updated
        scheduleSave()
        if rendersPhotos || sourceChanged { renderPhotos(for: designId) }
    }

    /// Re-renders one widget's pictures — after its source changed, and from
    /// the Settings row that offers it when an album has new photos in it.
    func renderPhotos(for designId: String) {
        renderTasks[designId]?.cancel()
        renderingDesignIds.insert(designId)
        renderOutcomes[designId] = nil
        let settings = file[designId]
        let writer = PhotoWidgetSnapshotWriter(photoLibrary: photoLibrary)
        renderTasks[designId] = Task { [weak self] in
            let outcome = await writer.write(designId: designId, settings: settings)
            // Cancelled means another render of this design has taken over,
            // or the design is gone; either way the state is not ours.
            guard !Task.isCancelled, let self else { return }
            renderOutcomes[designId] = outcome
            renderingDesignIds.remove(designId)
            renderTasks[designId] = nil
            refreshThumbnails()
        }
    }

    /// Another try for pictures that would not download, in the background
    /// and without a spinner: nobody asked for it just now.
    private func sharpenPhotos(for designId: String) {
        let writer = PhotoWidgetSnapshotWriter(photoLibrary: photoLibrary)
        renderTasks[designId] = Task { [weak self] in
            let outcome = await writer.sharpen(designId: designId)
            guard !Task.isCancelled, let self else { return }
            // Good news replaces "didn't download"; bad news is not news.
            if outcome == .ready { renderOutcomes[designId] = .ready }
            renderTasks[designId] = nil
        }
    }

    // MARK: Designs

    /// Saves a new widget of exactly these parts and returns it, so the caller
    /// can open its editor.
    @discardableResult
    func addDesign(parts: Set<PhotoWidgetPart>) -> PhotoWidgetDesign {
        let design = PhotoWidgetDesign.make(parts: parts, taken: Set(file.designs.map(\.name)))
        file.designs.append(design)
        saveNow()
        return design
    }

    /// Copies a design, pictures and all — the copy points at the same source,
    /// so it renders its own frames rather than sharing a folder.
    @discardableResult
    func duplicateDesign(id: String) -> PhotoWidgetDesign? {
        guard let index = file.designs.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = file.designs[index]
        copy.id = UUID().uuidString
        copy.name = copiedName(of: copy.name)
        file.designs.insert(copy, at: index + 1)
        scheduleSave()
        if copy.settings.source != .none { renderPhotos(for: copy.id) }
        return copy
    }

    func renameDesign(id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = file.designs.firstIndex(where: { $0.id == id }),
              file.designs[index].name != trimmed
        else { return }
        // Edit Widget lists designs by name, so two of one name could not be
        // told apart there.
        let taken = Set(file.designs.lazy.filter { $0.id != id }.map(\.name))
        file.designs[index].name = PhotoWidgetDesign.uniqueName(trimmed, taken: taken)
        scheduleSave()
    }

    /// Removes a design and the pictures rendered for it. Refused for the last
    /// one: a placed widget has to have something to read, and an empty list
    /// would leave every widget on the Home Screen blank.
    func removeDesign(id: String) {
        guard file.designs.count > 1,
              let index = file.designs.firstIndex(where: { $0.id == id })
        else { return }
        let design = file.designs.remove(at: index)
        renderTasks[design.id]?.cancel()
        renderTasks[design.id] = nil
        renderingDesignIds.remove(design.id)
        renderOutcomes[design.id] = nil
        if let container = WidgetSharedContainer.url { Self.removeFiles(of: design.id, in: container) }
        // At once: the Home Screen still names this one until it is told.
        saveNow()
    }

    /// The pictures copied for one widget, and the small one Edit Widget shows.
    nonisolated static func removeFiles(of id: String, in container: URL) {
        try? FileManager.default.removeItem(
            at: container.appendingPathComponent(PhotoWidgetDesign.directoryName(id: id), isDirectory: true)
        )
        try? FileManager.default.removeItem(at: PhotoWidgetThumbnail.url(id: id, in: container))
    }

    func moveDesigns(fromOffsets source: IndexSet, toOffset destination: Int) {
        file.designs.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    private func copiedName(of name: String) -> String {
        PhotoWidgetDesign.uniqueName("\(name) Copy", taken: Set(file.designs.map(\.name)))
    }

    /// Writes the file the widgets read. Called on a debounce by `update`, and
    /// directly when a settings screen is left.
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard let container = WidgetSharedContainer.url else { return }
        try? WidgetSharedContainer.encode(
            file,
            to: container.appendingPathComponent(PhotoWidgetSettingsFile.fileName)
        )
        WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
        refreshThumbnails(onlyChanged: true)
    }

    /// Redraws the small pictures Edit Widget shows, one after another; asking
    /// again starts over with what is saved now. `onlyChanged` leaves out the
    /// widgets whose settings are the ones their picture was drawn from.
    func refreshThumbnails(onlyChanged: Bool = false) {
        if !onlyChanged { thumbnailSettings = [:] }
        thumbnailTask?.cancel()
        thumbnailTask = Task { [weak self] in
            guard let container = WidgetSharedContainer.url, let designs = self?.file.designs else { return }
            for design in designs where self?.thumbnailSettings[design.id] != design.settings {
                let content = await WidgetFaceContent.load(for: design)
                guard !Task.isCancelled, let data = WidgetFaceThumbnail.jpegData(for: design, content: content)
                else { continue }
                // Deleted while its picture was loading: do not bring it back.
                guard self?.file.designs.contains(where: { $0.id == design.id }) == true else { continue }
                let url = PhotoWidgetThumbnail.url(id: design.id, in: container)
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
                self?.thumbnailSettings[design.id] = design.settings
            }
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
