import Foundation
import Photos
import WidgetKit

/// Renders the photo (or the album's photos) behind one photo widget.
///
/// Same rule as every other widget payload: the extension never touches
/// PhotoKit, so whatever it shows has to be sitting in the App Group before it
/// asks. A single-photo source writes one file; an album writes up to
/// `PhotoWidgetSnapshot.maxFrames`, and the widget picks one by the clock.
@MainActor
struct PhotoWidgetSnapshotWriter {
    let photoLibrary: PhotoLibraryService

    /// How a render went, for the one line Settings shows under Source.
    enum Outcome: Equatable {
        case ready
        /// ShotDex may not read the photo library at all.
        case noAccess
        /// The photo or album is gone, or outside what a limited grant shares.
        case notFound
        case emptyAlbum
        /// Some pictures could not be downloaded from iCloud.
        case notDownloaded
        /// A newer choice took over; there is nothing to report.
        case superseded
    }

    @discardableResult
    func write(designId: String, settings: PhotoWidgetSettings) async -> Outcome {
        guard let container = WidgetSharedContainer.url else { return .superseded }
        let directory = PhotoWidgetSnapshot.directoryURL(
            named: PhotoWidgetDesign.directoryName(id: designId), in: container
        )
        let outcome = await write(source: settings.source, to: directory)
        if outcome != .superseded {
            WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
        }
        return outcome
    }

    /// Tries again for the pictures one design has only a small copy of. The
    /// same photos as before: retrying must not walk the album on.
    func sharpen(designId: String) async -> Outcome {
        guard let container = WidgetSharedContainer.url else { return .superseded }
        let name = PhotoWidgetDesign.directoryName(id: designId)
        let outcome = await sharpen(
            PhotoWidgetSnapshot.read(designId: designId),
            in: PhotoWidgetSnapshot.directoryURL(named: name, in: container)
        )
        if outcome == .ready {
            WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
        }
        return outcome
    }

    @discardableResult
    private func sharpen(_ snapshot: PhotoWidgetSnapshot, in directory: URL) async -> Outcome {
        let assets = Self.assets(inOrderOf: snapshot.frames)
        guard !assets.isEmpty else { return .notFound }
        return await write(
            assets: assets, to: directory, sourceId: snapshot.sourceId,
            cursor: snapshot.cursorAssetId, rendersAll: false, generatedAt: snapshot.generatedAt
        )
    }

    private static func assets(inOrderOf frames: [PhotoWidgetSnapshot.Frame]) -> [PHAsset] {
        let fetched = PhotoLibraryService.fetchAssets(ids: frames.map(\.assetId))
        let byId = Dictionary(fetched.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        return frames.compactMap { byId[$0.assetId] }
    }

    /// Redoes the album and single-photo folders that were rendered at the old
    /// size, so a widget pointed at an album from the Home Screen gets the
    /// same sharpness as one set up in the app — and brings those albums up to
    /// date on the same clock as a design's (`refreshAlbums`), which nothing
    /// did: once copied, an album chosen on the Home Screen never changed.
    func refreshStaleFolders() async {
        guard let container = WidgetSharedContainer.url else { return }
        let target = Int(WidgetImageRenderer.maxPixels)
        let manager = FileManager.default
        guard let entries = try? manager.contentsOfDirectory(
            at: container, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return }

        for folder in entries {
            let name = folder.lastPathComponent
            guard PhotoWidgetSnapshot.isSharedDirectory(named: name) else { continue }
            let snapshot = PhotoWidgetSnapshot.read(directoryName: name)
            guard !snapshot.frames.isEmpty else { continue }
            guard snapshot.isBelow(pixels: target, rendererVersion: WidgetImageRenderer.version) else {
                let isDue = Date.now.timeIntervalSince(snapshot.generatedAt)
                    >= PhotoWidgetSettingsStore.albumRefreshInterval
                if name.hasPrefix("photo-widget-album-"), isDue, let albumId = snapshot.sourceId {
                    await write(source: .album(collectionId: albumId, title: ""), to: folder)
                } else if snapshot.hasSoftFrames {
                    await sharpen(snapshot, in: folder)
                }
                continue
            }
            // The identifier is not recoverable from the folder name (it was
            // slugged), so the assets are found from the frames themselves.
            let assets = Self.assets(inOrderOf: snapshot.frames)
            guard !assets.isEmpty else { continue }
            await write(assets: assets, to: folder, sourceId: snapshot.sourceId, cursor: snapshot.cursorAssetId, rendersAll: true)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
    }

    /// Renders the albums that widgets asked for from the Home Screen.
    ///
    /// The widget can point itself at an album but cannot copy its photos, so
    /// it leaves the ask in the App Group and shows "Open ShotDex" until this
    /// runs. Each album's frames live in a folder of their own, keyed by the
    /// album, so two widgets on the same album share one copy.
    @discardableResult
    func fulfilRequests(now: Date = .now) async -> Int {
        guard let container = WidgetSharedContainer.url else { return 0 }
        Self.pruneAbandonedFolders(in: container, now: now)
        let requests = PhotoWidgetFrameRequests.read().requests
        guard !requests.isEmpty else { return 0 }

        var fulfilled: Set<String> = []
        for request in requests {
            let directoryName = request.frameDirectoryName
            let directory = PhotoWidgetSnapshot.directoryURL(named: directoryName, in: container)
            let source: PhotoWidgetSettings.Source = switch request.source {
            case .album: .album(collectionId: request.albumId, title: request.title)
            case .photo: .photo(assetId: request.albumId)
            }
            // An album that no longer exists still counts as answered: leaving
            // the ask queued would have the widget re-request it for ever.
            await write(source: source, to: directory)
            fulfilled.insert(request.albumId)
        }

        PhotoWidgetFrameRequests.clear(albumIds: fulfilled)
        WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
        return fulfilled.count
    }

    /// Renders a source into one folder. An album keeps what it already has
    /// and swaps in at most `maxNewFramesPerRefresh` photos it has not shown
    /// (`PhotoWidgetSnapshot.albumSelection`), so a refresh renders a handful
    /// of files, not 48. A source with no photos left keeps the folder as it
    /// is: the widget goes on showing the copies until the user picks again.
    /// Only choosing no photo at all clears it.
    @discardableResult
    private func write(source: PhotoWidgetSettings.Source, to directory: URL) async -> Outcome {
        if source == .none {
            try? FileManager.default.removeItem(at: directory)
            return .ready
        }
        guard photoLibrary.authorizationState.canReadLibrary else { return .noAccess }
        let sourceId = Self.sourceId(of: source)
        guard case .album(let collectionId, _) = source else {
            let assets = Self.assets(for: source)
            guard !assets.isEmpty else { return .notFound }
            return await write(assets: assets, to: directory, sourceId: sourceId, cursor: nil, rendersAll: true)
        }
        guard Self.albumFetch(collectionId: collectionId) != nil else { return .notFound }
        let previous = PhotoWidgetSnapshot.read(directoryName: directory.lastPathComponent)
        let sameSource = previous.sourceId == sourceId
        let seenURL = directory.appendingPathComponent(PhotoWidgetSnapshot.seenFileName)
        // A big album is thousands of identifiers to walk, compare and write
        // down; none of that belongs on the main thread.
        let kept = sameSource ? previous.frames.map(\.assetId) : []
        let cursor = sameSource ? previous.cursorAssetId : nil
        let scan = await Task.detached(priority: .utility) {
            () -> (selection: PhotoWidgetSnapshot.AlbumSelection?, seen: Data?) in
            let (album, recent, seen) = Self.scanAlbum(
                collectionId: collectionId, seenURL: seenURL, comparesWithSeen: sameSource
            )
            guard !album.isEmpty else { return (nil, seen) }
            return (PhotoWidgetSnapshot.albumSelection(kept: kept, album: album, cursor: cursor, recent: recent), seen)
        }.value
        guard !Task.isCancelled else { return .superseded }
        // Written here and not in the scan, which cancelling does not stop:
        // it would bring a deleted design's folder back.
        if let seen = scan.seen {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? seen.write(to: seenURL, options: .atomic)
        }
        guard let selection = scan.selection else { return .emptyAlbum }
        let assets = PhotoLibraryService.fetchAssets(ids: selection.assetIds)
        let byId = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        return await write(
            assets: selection.assetIds.compactMap { byId[$0] },
            to: directory,
            sourceId: sourceId,
            cursor: selection.cursor,
            rendersAll: !sameSource
        )
    }

    /// The album's photos, and which of them were put in it since the list
    /// saved last time; and today's list, to be saved for the next refresh. An
    /// emptied album saves an empty list, so photos put back later count as new.
    private nonisolated static func scanAlbum(
        collectionId: String,
        seenURL: URL,
        comparesWithSeen: Bool
    ) -> (album: [String], recent: Set<String>, seen: Data?) {
        // No album, or only the photos a limited grant lets through: what
        // comes back is not the album, and saving it as "seen" would make
        // every photo look new once full access or the album returns.
        guard let album = albumAssetIds(collectionId: collectionId) else { return ([], [], nil) }
        let isPartial = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
        let seen: Set<String>? = comparesWithSeen
            ? (try? String(contentsOf: seenURL, encoding: .utf8)).map {
                Set($0.split(separator: "\n").map(String.init))
            }
            : nil
        let recent = PhotoWidgetSnapshot.recentlyAdded(album: album, seen: isPartial ? nil : seen)
        return (album, recent, isPartial ? nil : Data(album.joined(separator: "\n").utf8))
    }

    /// The album's stills, newest first, as identifiers only.
    private nonisolated static func albumAssetIds(collectionId: String) -> [String]? {
        guard let fetch = albumFetch(collectionId: collectionId) else { return nil }
        var ids: [String] = []
        ids.reserveCapacity(fetch.count)
        fetch.enumerateObjects { asset, _, _ in ids.append(asset.localIdentifier) }
        return ids
    }

    /// Renders a set of assets into one folder and writes its snapshot. Each
    /// frame is named after its asset, so a photo kept from the last refresh
    /// reuses its file instead of being rendered again.
    ///
    /// A picture that will not render keeps the file it had, marked for
    /// another try, and with nothing at all to show the folder is left alone:
    /// a refresh offline must not cost a widget the photo it was drawing.
    @discardableResult
    private func write(
        assets: [PHAsset],
        to directory: URL,
        sourceId: String?,
        cursor: String?,
        rendersAll: Bool,
        generatedAt: Date = .now
    ) async -> Outcome {
        let renderer = WidgetImageRenderer(photoLibrary: photoLibrary)
        let manager = FileManager.default
        let soft = Set(
            PhotoWidgetSnapshot.read(directoryName: directory.lastPathComponent).frames
                .filter { $0.isSoft == true }.map(\.assetId)
        )
        var frames: [PhotoWidgetSnapshot.Frame] = []
        for asset in assets {
            let fileName = Self.frameFileName(assetId: asset.localIdentifier)
            let url = directory.appendingPathComponent(fileName)
            var isSoft = false
            if rendersAll || soft.contains(asset.localIdentifier) || !manager.fileExists(atPath: url.path) {
                let outcome = await renderer.writeFrame(asset: asset, to: url)
                // Checked after every wait: from here to the prune nothing
                // suspends, so a superseded render never writes.
                guard !Task.isCancelled else { return .superseded }
                if outcome == .failed, !manager.fileExists(atPath: url.path) { continue }
                isSoft = outcome != .sharp
            }
            frames.append(
                PhotoWidgetSnapshot.Frame(
                    assetId: asset.localIdentifier, fileName: fileName, isSoft: isSoft ? true : nil
                )
            )
        }
        guard !Task.isCancelled else { return .superseded }
        guard !frames.isEmpty else { return .notDownloaded }
        var snapshot = PhotoWidgetSnapshot(
            frames: frames,
            generatedAt: generatedAt,
            renderedPixels: Int(WidgetImageRenderer.maxPixels),
            rendererVersion: WidgetImageRenderer.version,
            sourceId: sourceId
        )
        snapshot.cursorAssetId = cursor
        try? WidgetSharedContainer.encode(
            snapshot,
            to: directory.appendingPathComponent(PhotoWidgetSnapshot.fileName)
        )
        // A folder no widget has read yet counts from now, once.
        let stamp = directory.appendingPathComponent(PhotoWidgetSnapshot.usageFileName)
        if PhotoWidgetSnapshot.isSharedDirectory(named: directory.lastPathComponent),
           !manager.fileExists(atPath: stamp.path) {
            try? Data().write(to: stamp, options: .atomic)
        }
        WidgetImageRenderer.prune(
            directory: directory,
            keeping: Set(frames.map(\.fileName) + [
                PhotoWidgetSnapshot.fileName, PhotoWidgetSnapshot.seenFileName, PhotoWidgetSnapshot.usageFileName,
            ])
        )
        return snapshot.hasSoftFrames || frames.count < assets.count ? .notDownloaded : .ready
    }

    /// `frame-<asset slug>.jpg`: stable across refreshes, unlike an index.
    static func frameFileName(assetId: String) -> String {
        let slug = assetId.map { character -> Character in
            character.isLetter || character.isNumber || character == "-" ? character : "-"
        }
        return "frame-" + String(slug).prefix(80) + ".jpg"
    }

    /// Album and photo folders belong to no design, so nothing removes them
    /// when a widget is deleted. The ones no widget has read for two weeks go
    /// (`PhotoWidgetSnapshot.markInUse`). It used to be all but the newest
    /// few, which on a Home Screen with six such widgets deleted pictures the
    /// other widgets were still drawing.
    private static func pruneAbandonedFolders(in container: URL, now: Date) {
        let manager = FileManager.default
        guard let entries = try? manager.contentsOfDirectory(
            at: container,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for folder in entries where PhotoWidgetSnapshot.isSharedDirectory(named: folder.lastPathComponent) {
            // The stamp's own date: the folder's moves with every refresh the
            // app does, and would keep a removed widget's album for ever.
            let stamp = folder.appendingPathComponent(PhotoWidgetSnapshot.usageFileName)
            let dated = manager.fileExists(atPath: stamp.path) ? stamp : folder
            guard let lastUsed = try? dated.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate,
                PhotoWidgetSnapshot.isAbandoned(lastUsed: lastUsed, now: now)
            else { continue }
            try? manager.removeItem(at: folder)
        }
    }

    /// What a source is, as the one identifier a snapshot records.
    static func sourceId(of source: PhotoWidgetSettings.Source) -> String? {
        switch source {
        case .none: nil
        case .photo(let assetId): assetId
        case .album(let collectionId, _): collectionId
        }
    }

    /// The assets a source resolves to, newest first, capped at the number of
    /// frames kept on disk.
    static func assets(for source: PhotoWidgetSettings.Source) -> [PHAsset] {
        switch source {
        case .none:
            return []
        case .photo(let assetId):
            return PhotoLibraryService.fetchAssets(ids: [assetId])
        case .album(let collectionId, _):
            guard let fetch = albumFetch(collectionId: collectionId) else { return [] }
            let upperBound = min(fetch.count, PhotoWidgetSnapshot.maxFrames)
            return (0..<upperBound).map { fetch.object(at: $0) }
        }
    }

    /// An album's stills, newest first. Stills only: a widget cannot play a
    /// video, and a poster frame of one is a picture the user did not choose.
    nonisolated static func albumFetch(collectionId: String) -> PHFetchResult<PHAsset>? {
        let collections = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [collectionId], options: nil
        )
        guard let collection = collections.firstObject else { return nil }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return PHAsset.fetchAssets(in: collection, options: options)
    }
}
