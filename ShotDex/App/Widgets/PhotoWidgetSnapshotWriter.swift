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

    func write(designId: String, settings: PhotoWidgetSettings) async {
        guard let container = WidgetSharedContainer.url else { return }
        let directory = PhotoWidgetSnapshot.directoryURL(
            named: PhotoWidgetDesign.directoryName(id: designId), in: container
        )
        await write(source: settings.source, to: directory)
        WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
    }

    /// Redoes the album and single-photo folders that were rendered at the old
    /// size, so a widget pointed at an album from the Home Screen gets the
    /// same sharpness as one set up in the app.
    func refreshStaleFolders() async {
        guard let container = WidgetSharedContainer.url else { return }
        let target = Int(WidgetImageRenderer.maxPixels)
        let manager = FileManager.default
        guard let entries = try? manager.contentsOfDirectory(
            at: container, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return }

        for folder in entries {
            let name = folder.lastPathComponent
            let isAlbum = name.hasPrefix("photo-widget-album-")
            let isAsset = name.hasPrefix("photo-widget-asset-")
            guard isAlbum || isAsset else { continue }
            let snapshot = PhotoWidgetSnapshot.read(directoryName: name)
            guard !snapshot.frames.isEmpty,
                  snapshot.isBelow(pixels: target, rendererVersion: WidgetImageRenderer.version)
            else { continue }
            // The identifier is not recoverable from the folder name (it was
            // slugged), so the assets are found from the frames themselves.
            let assets = PhotoLibraryService.fetchAssets(ids: snapshot.frames.map(\.assetId))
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
        Self.pruneAlbumFolders(in: container, keeping: fulfilled)
        WidgetCenter.shared.reloadTimelines(ofKind: PhotoWidgetIdentity.widgetKind)
        return fulfilled.count
    }

    /// Renders a source into one folder. An album keeps what it already has
    /// and swaps in at most `maxNewFramesPerRefresh` photos it has not shown
    /// (`PhotoWidgetSnapshot.albumSelection`), so a refresh renders a handful
    /// of files, not 48. A source with no photos left keeps the folder as it
    /// is: the widget goes on showing the copies until the user picks again.
    private func write(source: PhotoWidgetSettings.Source, to directory: URL) async {
        let sourceId = Self.sourceId(of: source)
        guard case .album(let collectionId, _) = source else {
            let assets = Self.assets(for: source)
            guard !assets.isEmpty else { return }
            await write(assets: assets, to: directory, sourceId: sourceId, cursor: nil, rendersAll: true)
            return
        }
        let previous = PhotoWidgetSnapshot.read(directoryName: directory.lastPathComponent)
        let sameSource = previous.sourceId == sourceId
        let seenURL = directory.appendingPathComponent(PhotoWidgetSnapshot.seenFileName)
        // A big album is thousands of identifiers to walk, compare and write
        // down; none of that belongs on the main thread.
        let kept = sameSource ? previous.frames.map(\.assetId) : []
        let cursor = sameSource ? previous.cursorAssetId : nil
        let selection = await Task.detached(priority: .utility) { () -> PhotoWidgetSnapshot.AlbumSelection? in
            let (album, recent) = Self.scanAlbum(
                collectionId: collectionId, seenURL: seenURL, comparesWithSeen: sameSource
            )
            guard !album.isEmpty else { return nil }
            return PhotoWidgetSnapshot.albumSelection(kept: kept, album: album, cursor: cursor, recent: recent)
        }.value
        guard let selection else { return }
        let assets = PhotoLibraryService.fetchAssets(ids: selection.assetIds)
        let byId = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        await write(
            assets: selection.assetIds.compactMap { byId[$0] },
            to: directory,
            sourceId: sourceId,
            cursor: selection.cursor,
            rendersAll: !sameSource
        )
    }

    /// The album's photos, and which of them were put in it since the list
    /// saved last time; then saves today's list for the next refresh. An
    /// emptied album saves an empty list, so photos put back later count as new.
    private nonisolated static func scanAlbum(
        collectionId: String,
        seenURL: URL,
        comparesWithSeen: Bool
    ) -> (album: [String], recent: Set<String>) {
        // No album, or only the photos a limited grant lets through: what
        // comes back is not the album, and saving it as "seen" would make
        // every photo look new once full access or the album returns.
        guard let album = albumAssetIds(collectionId: collectionId) else { return ([], []) }
        let isPartial = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
        let seen: Set<String>? = comparesWithSeen
            ? (try? String(contentsOf: seenURL, encoding: .utf8)).map {
                Set($0.split(separator: "\n").map(String.init))
            }
            : nil
        let recent = PhotoWidgetSnapshot.recentlyAdded(album: album, seen: isPartial ? nil : seen)
        if !isPartial {
            try? FileManager.default.createDirectory(
                at: seenURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try? album.joined(separator: "\n").write(to: seenURL, atomically: true, encoding: .utf8)
        }
        return (album, recent)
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
    private func write(
        assets: [PHAsset],
        to directory: URL,
        sourceId: String?,
        cursor: String?,
        rendersAll: Bool
    ) async {
        let renderer = WidgetImageRenderer(photoLibrary: photoLibrary)
        let manager = FileManager.default
        var frames: [PhotoWidgetSnapshot.Frame] = []
        for asset in assets {
            let fileName = Self.frameFileName(assetId: asset.localIdentifier)
            let url = directory.appendingPathComponent(fileName)
            if rendersAll || !manager.fileExists(atPath: url.path) {
                guard await renderer.write(asset: asset, to: url, allowNetwork: true) else { continue }
            }
            frames.append(
                PhotoWidgetSnapshot.Frame(assetId: asset.localIdentifier, fileName: fileName)
            )
        }
        var snapshot = PhotoWidgetSnapshot(
            frames: frames,
            generatedAt: .now,
            renderedPixels: Int(WidgetImageRenderer.maxPixels),
            rendererVersion: WidgetImageRenderer.version,
            sourceId: sourceId
        )
        snapshot.cursorAssetId = cursor
        try? WidgetSharedContainer.encode(
            snapshot,
            to: directory.appendingPathComponent(PhotoWidgetSnapshot.fileName)
        )
        WidgetImageRenderer.prune(
            directory: directory,
            keeping: Set(frames.map(\.fileName) + [PhotoWidgetSnapshot.fileName, PhotoWidgetSnapshot.seenFileName])
        )
    }

    /// `frame-<asset slug>.jpg`: stable across refreshes, unlike an index.
    static func frameFileName(assetId: String) -> String {
        let slug = assetId.map { character -> Character in
            character.isLetter || character.isNumber || character == "-" ? character : "-"
        }
        return "frame-" + String(slug).prefix(80) + ".jpg"
    }

    /// Album folders are per album, not per widget, so nothing removes them
    /// when a widget is deleted. Keep the ones just rendered and the few most
    /// recently written; the rest were pointed at by widgets that are gone.
    private static func pruneAlbumFolders(in container: URL, keeping albumIds: Set<String>) {
        let manager = FileManager.default
        let keep = Set(
            albumIds.flatMap {
                [
                    PhotoWidgetSnapshot.albumDirectoryName(albumId: $0),
                    PhotoWidgetSnapshot.assetDirectoryName(assetId: $0),
                ]
            }
        )
        guard let entries = try? manager.contentsOfDirectory(
            at: container,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let albumFolders = entries
            .filter {
                $0.lastPathComponent.hasPrefix("photo-widget-album-")
                    || $0.lastPathComponent.hasPrefix("photo-widget-asset-")
            }
            .filter { !keep.contains($0.lastPathComponent) }
            .sorted { lhs, rhs in
                let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                return left > right
            }
        // An album folder holds up to 48 frames of about 450 KB, so three
        // spare ones are already 60 MB; past that the oldest go.
        for folder in albumFolders.dropFirst(3) {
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
