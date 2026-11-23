import Foundation
import GRDB

/// Reads a selection for Keep on This Mac: one statement per 900 ids over
/// the copies, their sources and the index.
struct KeepSelectionQueries: Sendable {
    let database: AppDatabase

    func read(_ ids: [String]) throws -> KeepSelection {
        guard !ids.isEmpty else { return KeepSelection() }
        return try database.reader.read { db in
            var kinds: [String: [String]] = [:]
            var names: [String: Set<String>] = [:]
            var videos: Set<String> = []
            for start in stride(from: 0, to: ids.count, by: 900) {
                let chunk = Array(ids[start..<min(ids.count, start + 900)])
                let marks = databaseQuestionMarks(count: chunk.count)
                let rows = try Row.fetchAll(db, sql: """
                    SELECT c.photoId, s.kind, s.name FROM photo_copies c JOIN sources s ON s.id = c.sourceId
                    WHERE c.photoId IN (\(marks)) AND c.isHidden = 0 AND c.missingSince IS NULL
                    """, arguments: StatementArguments(chunk))
                for row in rows {
                    let id: String = row[0]
                    let kind: String = row[1]
                    kinds[id, default: []].append(kind)
                    if kind == "drive" || kind == "server", let name: String = row[2] { names[id, default: []].insert(name) }
                }
                videos.formUnion(try String.fetchAll(db, sql: "SELECT assetId FROM photo_metadata WHERE mediaType = 2 AND assetId IN (\(marks))",
                                                     arguments: StatementArguments(chunk)))
            }
            let kept = Set(try String.fetchAll(db, sql: "SELECT id FROM kept_items"))
            var selection = KeepSelection()
            var seen: Set<String> = []
            for id in ids where seen.insert(id).inserted {
                guard KeepEligibility.isKeepableOnMac(sourceKinds: kinds[id] ?? []) else {
                    // No copy row at all (not indexed yet) is not "on this Mac": it is just not counted.
                    if kinds[id] != nil { selection.alreadyLocal += 1 }
                    continue
                }
                if kept.contains(id) { selection.alreadyKept += 1; continue }
                selection.keepable.append(id)
                if videos.contains(id) { selection.videoIds.insert(id) }
            }
            let sourceSets = selection.keepable.compactMap { names[$0] }
            if let first = sourceSets.first, first.count == 1, sourceSets.allSatisfy({ $0 == first }) {
                selection.sourceName = first.first
            }
            return selection
        }
    }
}
