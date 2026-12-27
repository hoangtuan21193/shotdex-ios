import Foundation
import GRDB
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Grid thumbnails of photos that are not in Photos (FS-19.01b §5): which
/// cached file stands for each photo, kept in memory so a cell never asks
/// the database while scrolling, and the decoded images in a bounded cache.
final class FileThumbnailIndex: @unchecked Sendable {
    let thumbnails: FolderThumbnails
    private let lock = NSLock()
    private var copyByPhoto: [String: String] = [:]
    /// Photos whose only copies are cloud placeholders (FS-19.01b §4): the
    /// tile draws the cloud glyph and the file's name instead of a picture.
    private var cloudOnly: Set<String> = []
    /// Photos that go by a folder copy's id and are in Photos too: the asset
    /// whose picture, with its edit, the tile draws (FS-05.05 AC-98).
    private var photosCopyByPhoto: [String: String] = [:]
    private let images = NSCache<NSString, PlatformImage>()

    init(thumbnails: FolderThumbnails = .standard) {
        self.thumbnails = thumbnails
        images.countLimit = 600
    }

    /// `reload` off the main actor. It reads every non-Photos copy and checks
    /// each one's thumbnail file on disk — tens of thousands of `fileExists`
    /// on a large share, which on the main actor froze the app each time it
    /// came back and a read finished (iPad 2026-11-14).
    func reloadInBackground(_ database: AppDatabase) async {
        await Task.detached(priority: .userInitiated) { self.reload(database) }.value
    }

    /// Photos with no Photos copy, and the copy whose thumbnail they show —
    /// the first in copy order that has one written.
    func reload(_ database: AppDatabase) {
        let rows = (try? database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT c.photoId, c.id FROM photo_copies c JOIN sources s ON s.id = c.sourceId
                WHERE c.kind != 'photos' AND c.missingSince IS NULL
                  AND NOT EXISTS (SELECT 1 FROM photo_copies p WHERE p.photoId = c.photoId AND p.kind = 'photos' AND p.missingSince IS NULL)
                ORDER BY CASE s.kind WHEN 'folder' THEN 0 WHEN 'drive' THEN 1 ELSE 2 END, c.rowid
                """).map { ($0["photoId"] as String, $0["id"] as String) }
        }) ?? []
        var map: [String: String] = [:]
        for (photo, copy) in rows where map[photo] == nil
            && FileManager.default.fileExists(atPath: thumbnails.url(copyId: copy).path) {
            map[photo] = copy
        }
        let placeholders = (try? database.reader.read { db in
            try String.fetchSet(db, sql: """
                SELECT c.photoId FROM photo_copies c
                WHERE c.isCloudPlaceholder = 1 AND c.missingSince IS NULL
                  AND NOT EXISTS (SELECT 1 FROM photo_copies o WHERE o.photoId = c.photoId AND o.isCloudPlaceholder = 0 AND o.missingSince IS NULL)
                """)
        }) ?? []
        let photosCopies = (try? database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT photoId, photoKitId FROM photo_copies
                WHERE kind = 'photos' AND missingSince IS NULL AND photoKitId IS NOT NULL AND photoKitId != photoId
                ORDER BY id
                """).map { ($0["photoId"] as String, $0["photoKitId"] as String) }
        }) ?? []
        lock.withLock {
            photosCopyByPhoto = Dictionary(photosCopies, uniquingKeysWith: { first, _ in first })
            copyByPhoto = map
            cloudOnly = placeholders
        }
    }

    func isCloudPlaceholder(_ photoId: String) -> Bool {
        lock.withLock { cloudOnly.contains(photoId) }
    }

    /// The Photos asset to draw for a photo no asset answers to by its id;
    /// nil when it is only in folders.
    func photosCopyId(of photoId: String) -> String? {
        lock.withLock { photosCopyByPhoto[photoId] }
    }

    func hasThumbnail(for photoId: String) -> Bool {
        lock.withLock { copyByPhoto[photoId] != nil }
    }

    /// The cached image, decoded once; nil when the photo has none yet.
    func image(for photoId: String) -> PlatformImage? {
        guard let copy = lock.withLock({ copyByPhoto[photoId] }) else { return nil }
        if let cached = images.object(forKey: copy as NSString) { return cached }
        #if canImport(UIKit)
        guard let image = PlatformImage(contentsOfFile: thumbnails.url(copyId: copy).path)?.preparingForDisplay() else { return nil }
        #else
        guard let image = PlatformImage(contentsOfFile: thumbnails.url(copyId: copy).path) else { return nil }
        #endif
        images.setObject(image, forKey: copy as NSString)
        return image
    }
}
