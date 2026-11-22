import Foundation
import os
import Photos

/// The PhotoKit side of Event Albums, behind a protocol so the writing rules
/// can be tested without a photo library (FS-25.02).
protocol EventAlbumPhotos: Sendable {
    func collectionExists(_ id: String) async -> Bool
    func title(of id: String) async -> String?
    func assetIds(in albumId: String) async -> Set<String>
    /// Albums directly inside a folder: id and title.
    func albums(inFolder folderId: String) async -> [(id: String, title: String)]
    /// Top-level folders with this exact title, for a second device to adopt.
    func folders(named title: String) async -> [String]
    /// Every photo in a regular album the person made, except the albums listed.
    func assetIdsInUserAlbums(excluding albumIds: Set<String>) async -> Set<String>
    func createFolder(named title: String) async throws -> String
    func createAlbum(named title: String, inFolder folderId: String) async throws -> String
    func rename(_ id: String, to title: String) async throws
    func add(_ assetIds: [String], to albumId: String) async throws
    func remove(_ assetIds: [String], from albumId: String) async throws
    /// One change, so the system asks once: the albums and, if given, the folder.
    func delete(albums: [String], folder: String?) async throws
}

/// Writes events to Photos and keeps them current (FS-25.02). Never deletes,
/// moves or edits a photo; only touches albums and the folder ShotDex made.
struct EventAlbumWriter: Sendable {
    let store: EventAlbumStore
    let photos: EventAlbumPhotos

    static let folderTitle = "ShotDex Events"
    static let unprocessedTitle = String(localized: "Unprocessed", comment: "Event Albums: the album holding every photo not in an event")
    static let batchSize = 500

    struct Progress: Equatable, Sendable {
        var albumsDone = 0
        var albumsTotal = 0
        var photosDone = 0
        var photosTotal = 0
    }

    // MARK: Known events

    /// Gives each event the key of the event ShotDex already knows it as.
    /// The key holds the town's name, and a name can change after the album
    /// is made (a lookup finishes, the geocoder words it differently), so an
    /// event is matched by its photos: one that holds at least half the
    /// photos ShotDex recorded for a known event is that event.
    func matchKnown(_ events: [EventCandidate]) throws -> [EventCandidate] {
        let records = try store.records()
        let recorded = try store.addedAssets()
        var taken = Set(events.map(\.key)).intersection(records.keys)
        return events.map { event in
            guard records[event.key] == nil else { return event }
            let ids = Set(event.assetIds)
            let best = recorded
                .filter { !taken.contains($0.key) && records[$0.key] != nil }
                .map { (key: $0.key, overlap: $0.value.intersection(ids).count, total: $0.value.count) }
                .filter { $0.overlap > 0 && $0.overlap * 2 >= $0.total }
                .max { $0.overlap < $1.overlap }
            guard let best else { return event }
            taken.insert(best.key)
            var matched = event
            matched.key = best.key
            return matched
        }
    }

    // MARK: Adopt (FS-25.02 §6)

    /// A second device adopts albums it finds in the folder under the exact
    /// title it would give an event, so it does not make them twice.
    func adopt(_ events: [EventCandidate]) async throws {
        var settings = try store.settings()
        if settings.folderLocalId == nil, let folder = await photos.folders(named: Self.folderTitle).first {
            settings.folderLocalId = folder
            try store.save(settings)
        }
        guard let folder = settings.folderLocalId, await photos.collectionExists(folder) else { return }
        let existing = await photos.albums(inFolder: folder)
        let records = try store.records()
        if settings.unprocessedLocalId == nil, let unprocessed = existing.first(where: { $0.title == Self.unprocessedTitle }) {
            settings.unprocessedLocalId = unprocessed.id
            try store.save(settings)
        }
        let byTitle = Dictionary(existing.map { ($0.title, $0.id) }, uniquingKeysWith: { first, _ in first })
        for event in events where records[event.key] == nil {
            let title = EventAlbumNaming.title(for: event)
            guard let id = byTitle[title] else { continue }
            try store.save(.init(key: event.key, collectionLocalId: id, lastTitle: title, state: .created, startDay: event.startDay))
        }
    }

    // MARK: Create (FS-25.02 §2)

    /// Makes an album for each chosen event, marks the left-out ones, then
    /// brings Unprocessed up to date. Safe to run again after an interruption:
    /// an album's id is saved before any photo goes in.
    func create(
        chosen: [EventCandidate],
        leftOut: [EventCandidate],
        grouping: EventGrouping,
        onProgress: @Sendable (Progress) -> Void = { _ in }
    ) async throws {
        var settings = try store.settings()
        let known = try store.records()
        for event in leftOut where known[event.key]?.state != .created {
            try store.save(.init(key: event.key, collectionLocalId: nil, lastTitle: nil, state: .dismissed, startDay: event.startDay))
            // Remembered by its photos too, so a renamed town is still this event.
            try store.recordAdded(event.assetIds, to: event.key)
        }
        let folder = try await ensureFolder(&settings)
        var records = try store.records()
        var added = try store.addedAssets()
        var progress = Progress(albumsTotal: chosen.count, photosTotal: chosen.reduce(0) { $0 + $1.photoCount })
        onProgress(progress)

        for event in chosen {
            try Task.checkCancellation()
            var record = records[event.key]
            let albumExists = await exists(record?.collectionLocalId)
            if record?.state != .created || !albumExists {
                let title = EventAlbumNaming.title(for: event)
                let id = try await photos.createAlbum(named: title, inFolder: folder)
                record = .init(key: event.key, collectionLocalId: id, lastTitle: title, state: .created, startDay: event.startDay)
                try store.save(record!)
                records[event.key] = record
            }
            progress.albumsDone += 1
            onProgress(progress)
            let fresh = event.assetIds.filter { !(added[event.key]?.contains($0) ?? false) }
            progress.photosDone += event.photoCount - fresh.count
            for batch in stride(from: 0, to: fresh.count, by: Self.batchSize).map({ Array(fresh[$0..<min($0 + Self.batchSize, fresh.count)]) }) {
                try Task.checkCancellation()
                try await photos.add(batch, to: record!.collectionLocalId!)
                try store.recordAdded(batch, to: event.key)
                added[event.key, default: []].formUnion(batch)
                progress.photosDone += batch.count
                onProgress(progress)
            }
        }
        settings.lastCreatedAt = Date()
        try store.save(settings)
        try await updateUnprocessed(grouping: grouping)
    }

    // MARK: Keep current (FS-25.02 §4, §5)

    /// After each index: new photos of an event that has an album go in; an
    /// album the person deleted is never made again; titles follow the count
    /// only while the person has not renamed the album. Returns the events
    /// that are new and wait for review.
    @discardableResult
    func refresh(grouping found: EventGrouping) async throws -> [EventCandidate] {
        let grouping = EventGrouping(events: try matchKnown(found.events), unprocessedIds: found.unprocessedIds)
        var records = try store.records()
        let added = try store.addedAssets()
        var waiting: [EventCandidate] = []
        for event in grouping.events {
            guard var record = records[event.key] else { waiting.append(event); continue }
            guard record.state == .created, let id = record.collectionLocalId else { continue }
            guard await photos.collectionExists(id) else {
                record.state = .deletedInPhotos
                try store.save(record)
                records[event.key] = record
                continue
            }
            let fresh = event.assetIds.filter { !(added[event.key]?.contains($0) ?? false) }
            for start in stride(from: 0, to: fresh.count, by: Self.batchSize) {
                let batch = Array(fresh[start..<min(start + Self.batchSize, fresh.count)])
                try await photos.add(batch, to: id)
                try store.recordAdded(batch, to: event.key)
            }
            if let current = await photos.title(of: id), current == record.lastTitle {
                let count = await photos.assetIds(in: id).count
                let title = EventAlbumNaming.title(startDay: event.startDay, placeName: event.placeName, photoCount: count)
                if title != current {
                    try await photos.rename(id, to: title)
                    record.lastTitle = title
                    try store.save(record)
                }
            }
        }
        // Albums whose event no longer groups (threshold raised) are still checked for deletion.
        for (key, var record) in records where record.state == .created && !grouping.events.contains(where: { $0.key == key }) {
            guard let id = record.collectionLocalId else { continue }
            let stillThere = await photos.collectionExists(id)
            if !stillThere {
                record.state = .deletedInPhotos
                try store.save(record)
            }
        }
        try await updateUnprocessed(grouping: grouping)
        return waiting
    }

    /// Unprocessed = every photo not in an event album ShotDex made and not in
    /// any album of the person's own (FS-25.02 §3). The album is ShotDex's, so
    /// it is made exactly equal: missing photos in, extra ones out.
    func updateUnprocessed(grouping: EventGrouping) async throws {
        var settings = try store.settings()
        guard settings.keepsUnprocessed, settings.lastCreatedAt != nil else { return }
        let records = try store.records()
        let inEvents = Set(grouping.events.filter { records[$0.key]?.state == .created }.flatMap(\.assetIds))
        let allIds = grouping.unprocessedIds + grouping.events.flatMap(\.assetIds)
        let ours = Set(records.values.compactMap(\.collectionLocalId) + [settings.unprocessedLocalId].compactMap { $0 })
        let inUserAlbums = await photos.assetIdsInUserAlbums(excluding: ours)
        let target = Set(allIds).subtracting(inEvents).subtracting(inUserAlbums)

        let folder = try await ensureFolder(&settings)
        let hasUnprocessed = await exists(settings.unprocessedLocalId)
        if !hasUnprocessed {
            settings.unprocessedLocalId = try await photos.createAlbum(named: Self.unprocessedTitle, inFolder: folder)
            try store.save(settings)
        }
        guard let id = settings.unprocessedLocalId else { return }
        let current = await photos.assetIds(in: id)
        let missing = Array(target.subtracting(current)).sorted()
        let extra = Array(current.subtracting(target)).sorted()
        for start in stride(from: 0, to: missing.count, by: Self.batchSize) {
            try Task.checkCancellation()
            try await photos.add(Array(missing[start..<min(start + Self.batchSize, missing.count)]), to: id)
        }
        for start in stride(from: 0, to: extra.count, by: Self.batchSize) {
            try await photos.remove(Array(extra[start..<min(start + Self.batchSize, extra.count)]), from: id)
        }
    }

    /// Photos in the Unprocessed album right now, as Photos holds it.
    func unprocessedCount() async -> Int {
        guard let id = try? store.settings().unprocessedLocalId else { return 0 }
        return await photos.assetIds(in: id).count
    }

    // MARK: Remove (FS-25.02 §7)

    /// Deletes every album ShotDex made, Unprocessed and the folder in one
    /// change. Photos stay. Places and knobs stay.
    func removeAll() async throws {
        let settings = try store.settings()
        var albums = try store.records().values.filter { $0.state == .created }.compactMap(\.collectionLocalId)
        if let unprocessed = settings.unprocessedLocalId { albums.append(unprocessed) }
        var existing: [String] = []
        for id in albums { if await photos.collectionExists(id) { existing.append(id) } }
        var folder: String?
        if let id = settings.folderLocalId, await photos.collectionExists(id) {
            let others = await photos.albums(inFolder: id).filter { !existing.contains($0.id) }
            if others.isEmpty { folder = id }
        }
        try await photos.delete(albums: existing, folder: folder)
        try store.forgetAlbums()
    }

    // MARK: Helpers

    private func exists(_ id: String?) async -> Bool {
        guard let id else { return false }
        return await photos.collectionExists(id)
    }

    private func ensureFolder(_ settings: inout EventAlbumStore.Settings) async throws -> String {
        if let id = settings.folderLocalId, await photos.collectionExists(id) { return id }
        let id = try await photos.createFolder(named: Self.folderTitle)
        settings.folderLocalId = id
        try store.save(settings)
        return id
    }
}

/// `EventAlbumPhotos` on the real photo library.
struct LiveEventAlbumPhotos: EventAlbumPhotos {
    /// Shared with Show in Photos App: one change to Photos at a time.
    let writes: PhotoLibraryWriteQueue

    /// `PHPhotoLibrary.performChanges`, in turn with the other album writer.
    private func performChanges(_ block: @escaping @Sendable () -> Void) async throws {
        try await writes.run(.eventAlbums) { try await PHPhotoLibrary.shared().performChanges(block) }
    }

    private static var everything: PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        return options
    }

    private func assetCollection(_ id: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    private func folder(_ id: String) -> PHCollectionList? {
        PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [id], options: nil).firstObject
    }

    func collectionExists(_ id: String) async -> Bool { assetCollection(id) != nil || folder(id) != nil }

    func title(of id: String) async -> String? { assetCollection(id)?.localizedTitle }

    func assetIds(in albumId: String) async -> Set<String> {
        guard let collection = assetCollection(albumId) else { return [] }
        var ids = Set<String>()
        PHAsset.fetchAssets(in: collection, options: Self.everything).enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        return ids
    }

    func albums(inFolder folderId: String) async -> [(id: String, title: String)] {
        guard let folder = folder(folderId) else { return [] }
        var result: [(String, String)] = []
        PHCollection.fetchCollections(in: folder, options: nil).enumerateObjects { collection, _, _ in
            if let album = collection as? PHAssetCollection { result.append((album.localIdentifier, album.localizedTitle ?? "")) }
        }
        return result
    }

    func folders(named title: String) async -> [String] {
        var ids: [String] = []
        PHCollectionList.fetchTopLevelUserCollections(with: nil).enumerateObjects { collection, _, _ in
            if let list = collection as? PHCollectionList, list.localizedTitle == title { ids.append(list.localIdentifier) }
        }
        return ids
    }

    func assetIdsInUserAlbums(excluding albumIds: Set<String>) async -> Set<String> {
        var ids = Set<String>()
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { album, _, _ in
            guard !albumIds.contains(album.localIdentifier) else { return }
            PHAsset.fetchAssets(in: album, options: Self.everything).enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        }
        return ids
    }

    func createFolder(named title: String) async throws -> String {
        let created = OSAllocatedUnfairLock<String?>(initialState: nil)
        try await performChanges {
            let id = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: title)
                .placeholderForCreatedCollectionList.localIdentifier
            created.withLock { $0 = id }
        }
        guard let id = created.withLock({ $0 }) else { throw PhotoImportError.creationFailed }
        return id
    }

    func createAlbum(named title: String, inFolder folderId: String) async throws -> String {
        let created = OSAllocatedUnfairLock<String?>(initialState: nil)
        try await performChanges {
            let placeholder = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                .placeholderForCreatedAssetCollection
            created.withLock { $0 = placeholder.localIdentifier }
            if let folder = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [folderId], options: nil).firstObject {
                PHCollectionListChangeRequest(for: folder)?.addChildCollections([placeholder] as NSArray)
            }
        }
        guard let id = created.withLock({ $0 }) else { throw PhotoImportError.creationFailed }
        return id
    }

    func rename(_ id: String, to title: String) async throws {
        try await performChanges {
            guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject,
                  collection.canPerform(.rename) else { return }
            PHAssetCollectionChangeRequest(for: collection)?.title = title
        }
    }

    func add(_ assetIds: [String], to albumId: String) async throws {
        try await change(albumId) { request in
            request.addAssets(PHAsset.fetchAssets(withLocalIdentifiers: assetIds, options: Self.everything))
        }
    }

    func remove(_ assetIds: [String], from albumId: String) async throws {
        try await change(albumId) { request in
            request.removeAssets(PHAsset.fetchAssets(withLocalIdentifiers: assetIds, options: Self.everything))
        }
    }

    func delete(albums: [String], folder: String?) async throws {
        guard !albums.isEmpty || folder != nil else { return }
        try await performChanges {
            let collections = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: albums, options: nil)
            if collections.count > 0 { PHAssetCollectionChangeRequest.deleteAssetCollections(collections) }
            if let folder {
                let lists = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [folder], options: nil)
                if lists.count > 0 { PHCollectionListChangeRequest.deleteCollectionLists(lists) }
            }
        }
    }

    /// Collection and assets are fetched inside the block, not captured across
    /// the actor hop (same rule as `LivePhotosAlbumWriter`).
    private func change(_ albumId: String, _ apply: @escaping @Sendable (PHAssetCollectionChangeRequest) -> Void) async throws {
        let refused = OSAllocatedUnfairLock(initialState: false)
        try await performChanges {
            guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil).firstObject,
                  let request = PHAssetCollectionChangeRequest(for: collection)
            else { refused.withLock { $0 = true }; return }
            apply(request)
        }
        if refused.withLock({ $0 }) { throw PhotosAlbumSyncError.albumNotEditable }
    }
}
