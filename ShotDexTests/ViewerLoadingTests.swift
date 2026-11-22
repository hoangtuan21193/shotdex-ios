import Photos
import Testing
import UIKit
@testable import ShotDex

/// FS-02 §8 — the viewer's loading rules that need no PhotoKit asset.
struct ViewerLoadingTests {

    /// AC-12: two pages each side, nearest first, clipped to the list.
    @Test func preheatsTwoEachSideNearestFirst() {
        #expect(ViewerPreheat.indices(around: 5, count: 20) == [5, 6, 4, 7, 3])
        #expect(ViewerPreheat.indices(around: 0, count: 20) == [0, 1, 2])
        #expect(ViewerPreheat.indices(around: 19, count: 20) == [19, 18, 17])
        #expect(ViewerPreheat.indices(around: 0, count: 1) == [0])
        #expect(ViewerPreheat.indices(around: 3, count: 0).isEmpty)
        #expect(ViewerPreheat.indices(around: 9, count: 4).isEmpty)
    }

    /// AC-11: a zoom's full-original request never joins the decoded cache.
    @Test func maximumSizeIsNotACacheableDisplaySize() {
        #expect(!PhotoLibraryService.isCacheableDetailSize(PHImageManagerMaximumSize))
        #expect(!PhotoLibraryService.isCacheableDetailSize(.zero))
        #expect(!PhotoLibraryService.isCacheableDetailSize(CGSize(width: CGFloat.infinity, height: 10)))
        #expect(PhotoLibraryService.isCacheableDetailSize(CGSize(width: 1320, height: 2868)))
    }
}

/// FS-02 §8 A3/A4 against the simulator's own library: the decoded caches a
/// page reopens from, and the memory warning that empties them. Needs one
/// local photo and Photos access, as the app on the simulator has.
private enum SimulatorLibrary {
    static var hasAPhoto: Bool {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return false }
        return PHAsset.fetchAssets(with: .image, options: nil).count > 0
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SimulatorLibrary.hasAPhoto, "needs Photos access and one photo"))
struct ViewerDecodedCacheTests {
    private static let displaySize = CGSize(width: 600, height: 600)
    private static let tileWidth: CGFloat = 120

    private static func firstPhoto() throws -> PHAsset {
        let options = PHFetchOptions()
        options.fetchLimit = 1
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return try #require(PHAsset.fetchAssets(with: .image, options: options).firstObject,
                            "the simulator library needs a photo and Photos access")
    }

    /// Final screen image of `asset`, plus the request id `requestDetailImage` returned.
    private static func detailImage(_ service: PhotoLibraryService, _ asset: PHAsset) async -> (UIImage?, PHImageRequestID) {
        var id = PHInvalidImageRequestID
        let image: UIImage? = await withCheckedContinuation { done in
            var finished = false
            id = service.requestDetailImage(for: asset, targetSize: displaySize, allowNetwork: false, progress: { _ in }) { image, degraded in
                guard !degraded, !finished else { return }
                finished = true
                done.resume(returning: image)
            }
        }
        return (image, id)
    }

    /// One album-cover request; the id is PHInvalidImageRequestID on a cache hit.
    private static func albumCover(_ service: PhotoLibraryService, _ asset: PHAsset) async -> PHImageRequestID {
        var id = PHInvalidImageRequestID
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var finished = false
            id = service.requestAlbumCover(for: asset, targetSize: displaySize, allowNetwork: false) { _ in
                guard !finished else { return }
                finished = true
                done.resume()
            }
        }
        return id
    }

    /// Asks until the cover is served from its cache (opportunistic delivery
    /// caches the final a moment after the first callback), up to 5 s.
    private static func coverIsCached(_ service: PhotoLibraryService, _ asset: PHAsset) async -> Bool {
        for _ in 0..<50 {
            let id = await albumCover(service, asset)
            if id == PHInvalidImageRequestID { return true }
            service.cancelThumbnailRequest(id)
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    private static func gridTile(_ service: PhotoLibraryService, _ asset: PHAsset) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var finished = false
            _ = service.requestThumbnail(
                for: asset, targetSize: CGSize(width: tileWidth, height: tileWidth), allowNetwork: false
            ) { _, delivery in
                guard !delivery.isDegraded, !finished else { return }
                finished = true
                done.resume()
            }
        }
    }

    /// AC-13: a page's final image stays decoded after the page cancels its
    /// request (what a swipe away does), so swiping back paints from the cache
    /// without starting a request.
    @Test func cancelledPageReopensFromTheCacheWithoutARequest() async throws {
        let service = PhotoLibraryService()
        let asset = try Self.firstPhoto()
        let (first, firstId) = await Self.detailImage(service, asset)
        #expect(firstId != PHInvalidImageRequestID, "the first open asks PhotoKit")
        let image = try #require(first)
        service.cancelThumbnailRequest(firstId)

        let (again, againId) = await Self.detailImage(service, asset)
        #expect(againId == PHInvalidImageRequestID, "reopened from the decoded cache: no new request")
        #expect(again === image)
    }

    /// AC-14: a memory warning empties the viewer, grid and album-cover caches.
    @Test func memoryWarningEmptiesTheThreeDecodedCaches() async throws {
        let service = PhotoLibraryService()
        let asset = try Self.firstPhoto()
        _ = await Self.detailImage(service, asset)
        await Self.gridTile(service, asset)

        // Filled: each lookup is a cache hit.
        #expect(await Self.coverIsCached(service, asset))
        #expect(await Self.detailImage(service, asset).1 == PHInvalidImageRequestID)
        #expect(service.cachedThumbnail(for: asset.localIdentifier, width: Self.tileWidth) != nil)

        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        // The observer runs on the main queue: wait for it, up to 2 s.
        for _ in 0..<40 where service.cachedThumbnail(for: asset.localIdentifier, width: Self.tileWidth) != nil {
            try? await Task.sleep(for: .milliseconds(50))
        }

        #expect(service.cachedThumbnail(for: asset.localIdentifier, width: Self.tileWidth) == nil)
        let (_, detailId) = await Self.detailImage(service, asset)
        #expect(detailId != PHInvalidImageRequestID, "viewer cache emptied: PhotoKit is asked again")
        service.cancelThumbnailRequest(detailId)
        let coverId = await Self.albumCover(service, asset)
        #expect(coverId != PHInvalidImageRequestID, "album-cover cache emptied")
        service.cancelThumbnailRequest(coverId)
    }
}
