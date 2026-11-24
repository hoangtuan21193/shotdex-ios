import Foundation
import GRDB

/// What Rotate needs to know of each photo (FS-18.01b §2, FS-21.01b §5):
/// the kinds of its copies still there and whether it is a video — the
/// input of `PhotoRotation.plan`. Shared by the Mac's Image › Rotate and the
/// iPhone/iPad viewer's ⋯.
struct PhotoRotationQueries: Sendable {
    let database: AppDatabase

    /// The photos' copies and kind, one read per 900 ids, in the order given;
    /// an id the index does not know is left out.
    func items(_ ids: [String]) async -> [PhotoRotation.Item] {
        let database = database
        return await Task.detached(priority: .userInitiated) {
            var items: [String: PhotoRotation.Item] = [:]
            try? database.reader.read { db in
                for start in stride(from: 0, to: ids.count, by: 900) {
                    let chunk = Array(ids[start..<min(ids.count, start + 900)])
                    let marks = databaseQuestionMarks(count: chunk.count)
                    let rows = try Row.fetchAll(db, sql: """
                        SELECT m.assetId, m.mediaType,
                               (SELECT group_concat(c.kind) FROM photo_copies c WHERE c.photoId = m.assetId AND c.missingSince IS NULL) AS kinds
                        FROM photo_metadata m WHERE m.assetId IN (\(marks))
                        """, arguments: StatementArguments(chunk))
                    for row in rows {
                        guard let id: String = row["assetId"] else { continue }
                        let kinds: String? = row["kinds"]
                        let mediaType: Int? = row["mediaType"]
                        items[id] = PhotoRotation.Item(id: id, copyKinds: kinds.map { $0.split(separator: ",").map(String.init) } ?? [],
                                                       isVideo: MediaKind(storedValue: mediaType ?? 1) == .video)
                    }
                }
            }
            return ids.compactMap { items[$0] }
        }.value
    }
}
