import Foundation
import GRDB

/// What the index already knows about one asset — input to the incremental
/// diff (`IndexPipeline.needsReindex`).
struct IndexedAssetState: Equatable, Sendable {
    var modificationDate: Int?
    var exifStatus: String
    /// Build that wrote the row; a value below `currentIndexerVersion` marks
    /// the row stale so it is re-read even when unchanged. Defaults to current
    /// so tests and callers that don't care about staleness stay terse.
    var indexerVersion: Int = PhotoMetadata.currentIndexerVersion
    /// The favorite and Photos rating the row holds — what the full walk
    /// compares against the asset to catch a change that moved no date
    /// (FS-01.12 AC-11). Nil where the query did not load them.
    var isFavorite: Bool? = nil
    var rating: Int? = nil
}

/// Writes indexed metadata and manages the index cursor.
struct MetadataStore: Sendable {
    let database: AppDatabase

    /// Shared EXIF already supplies the camera fields. A current filename and
    /// byte count let that path skip the PhotoKit resource lookup altogether.
    struct ResourceFacts: Sendable {
        let name: String
        let size: Int
    }

    func resourceFacts(for keys: [SharedIndexKey]) throws -> [String: ResourceFacts] {
        guard !keys.isEmpty else { return [:] }
        return try database.reader.read { db in
            var facts: [String: ResourceFacts] = [:]
            for start in stride(from: 0, to: keys.count, by: 500) {
                let chunk = keys[start..<min(start + 500, keys.count)]
                let versions = Set(chunk)
                let rows = try Row.fetchCursor(db, sql: """
                    SELECT assetId, modificationDate, originalFilename, fileSize FROM photo_metadata
                    WHERE assetId IN (\(databaseQuestionMarks(count: chunk.count)))
                      AND modificationDate IS NOT NULL AND fileSize > 0 AND originalFilename <> ''
                    """, arguments: StatementArguments(chunk.map(\.assetId)))
                while let row = try rows.next() {
                    let key = SharedIndexKey(assetId: row["assetId"], modificationDate: row["modificationDate"])
                    if versions.contains(key) {
                        facts[key.assetId] = ResourceFacts(name: row["originalFilename"], size: row["fileSize"])
                    }
                }
            }
            return facts
        }
    }

    // MARK: Batch writes

    /// Upserts one indexing batch and advances the resume cursor atomically.
    ///
    /// `unreadAssetIds` names the records whose EXIF read **failed to obtain any
    /// bytes** (`pendingICloud`, or `error` before the give-up cap). Those rows
    /// are written *without* their EXIF columns: the run learned nothing new
    /// about the photo, so writing the composed row — which carries empty EXIF —
    /// would erase camera/lens/exposure data an earlier run had read. Measured
    /// on device: one full reindex while iCloud served zero bytes blanked 49_828
    /// already-indexed rows. `indexSingle` has always refused to clobber on this
    /// outcome; the batch path must match it. Assets with no row yet still get
    /// the full insert, so a new photo appears with its PHAsset facts.
    func saveBatch(
        _ records: [PhotoMetadata],
        unreadAssetIds: Set<String> = [],
        cursorAssetId: String?
    ) throws {
        try database.writer.write { db in
            let now = Int(Date().timeIntervalSince1970)
            for record in records {
                if unreadAssetIds.contains(record.assetId) {
                    try Self.updateFactsAndStatus(db, record)
                    if db.changesCount > 0 { continue }
                }
                try record.upsert(db)
            }
            try Self.keepPhotoLibraryCopies(db, ids: records.map(\.assetId), now: now)
            var state = try IndexState.fetchOne(db, key: IndexState.singletonId) ?? .initial
            state.cursorAssetId = cursorAssetId
            state.lastIndexedAt = Int(Date().timeIntervalSince1970)
            try state.upsert(db)
        }
    }

    /// Two statements per chunk. Keep first-seen dates, hidden marks,
    /// hashes and any copy that was reassigned to a merged photo.
    private static func keepPhotoLibraryCopies(_ db: Database, ids: [String], now: Int) throws {
        for start in stride(from: 0, to: ids.count, by: 500) {
            let chunk = ids[start..<min(start + 500, ids.count)]
            let values = Array(repeating: "(?)", count: chunk.count).joined(separator: ",")
            let arguments = StatementArguments(chunk)
            // WHERE true disambiguates SQLite's SELECT ... ON CONFLICT grammar.
            try db.execute(sql: """
                WITH incoming(id) AS (VALUES \(values))
                INSERT INTO photos (id, createdAt)
                SELECT id, ? FROM incoming WHERE true
                ON CONFLICT(id) DO UPDATE SET orphanedAt = NULL WHERE photos.orphanedAt IS NOT NULL
                """, arguments: arguments + [now])
            try db.execute(sql: """
                WITH incoming(id) AS (VALUES \(values))
                INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, lastSeenAt)
                SELECT 'photos:' || id, id, ?, 'photos', id, ? FROM incoming WHERE true
                ON CONFLICT(id) DO UPDATE SET lastSeenAt = excluded.lastSeenAt
                """, arguments: arguments + [PhotoLibrarySource.id, now])
        }
    }

    /// Writes only what a failed read genuinely knows: the PHAsset facts (read
    /// off the asset, never from the file) plus the new status/attempt counter.
    ///
    /// `isPanorama` is the one column here that is only *half* an asset fact:
    /// the system flag is, ShotDex's tag in the file is not, and this path did
    /// not read the file. So a yes is never taken back — a failed read can turn
    /// the flag on from the subtype mask, never off.
    /// Every EXIF-derived column keeps its current value, and `modificationDate`
    /// deliberately stays stale — advancing it would let an edit be forgotten
    /// before its metadata was ever read.
    private static func updateFactsAndStatus(_ db: Database, _ record: PhotoMetadata) throws {
        let update = try db.cachedStatement(sql: """
            UPDATE photo_metadata SET
                exifStatus = ?, readAttempts = ?, indexedAt = ?,
                creationDate = ?, mediaType = ?, mediaSubtypes = ?,
                isPanorama = MAX(?, COALESCE(isPanorama, 0)),
                width = ?, height = ?, fileSize = ?,
                originalFilename = COALESCE(?, originalFilename),
                latitude = ?, longitude = ?, isFavorite = ?,
                rating = COALESCE(?, rating),
                hasAdjustments = COALESCE(?, hasAdjustments),
                isBurst = COALESCE(?, isBurst)
            WHERE assetId = ?
            """)
        try update.execute(arguments: [
            record.exifStatus, record.readAttempts, record.indexedAt,
            record.creationDate, record.mediaType, record.mediaSubtypes,
            record.isPanorama,
            record.width, record.height, record.fileSize,
            record.originalFilename,
            record.latitude, record.longitude, record.isFavorite,
            record.rating, record.hasAdjustments, record.isBurst,
            record.assetId,
        ])
    }

    /// Upserts a single row **without touching the resume cursor** — used by
    /// the detail viewer to fill in an incomplete row after an iCloud download,
    /// so it must not disturb the batch pipeline's cursor/last-indexed state.
    /// One Photos asset's row, with its Photos copy (FS-19.05 §1).
    func upsert(_ record: PhotoMetadata) throws {
        try database.writer.write { db in
            try record.upsert(db)
            try Self.keepPhotoLibraryCopies(db, ids: [record.assetId], now: Int(Date().timeIntervalSince1970))
        }
    }

    /// The stored diff snapshot for one asset (nil when there's no row yet).
    func assetState(assetId: String) throws -> IndexedAssetState? {
        try database.reader.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT modificationDate, exifStatus, indexerVersion FROM photo_metadata WHERE assetId = ?",
                arguments: [assetId]
            ).map {
                IndexedAssetState(
                    modificationDate: $0["modificationDate"],
                    exifStatus: $0["exifStatus"],
                    indexerVersion: $0["indexerVersion"]
                )
            }
        }
    }

    /// Removes rows whose assets no longer exist in the photo library, and
    /// their caption/keyword mirror with them (FS-02.07 §8).
    func deleteAssets(ids: [String]) throws {
        guard !ids.isEmpty else { return }
        _ = try database.writer.write { db in
            // The copy goes; the photo row stays, so its user data is still
            // anchored (the 30-day orphan rule, FS-19.05 §5).
            try CopyFileStore.deletePhotosFiles(db, assetIds: ids)
            try db.execute(
                sql: "DELETE FROM photo_copies WHERE kind = 'photos' AND photoKitId IN (\(databaseQuestionMarks(count: ids.count)))",
                arguments: StatementArguments(ids)
            )
            // The original-on-device answer belongs to the Photos copy that
            // just went (FS-06.10 §5); a PhotoKit id that comes back is
            // checked afresh.
            try db.execute(
                sql: "DELETE FROM original_presence WHERE photoKitId IN (\(databaseQuestionMarks(count: ids.count)))",
                arguments: StatementArguments(ids)
            )
            // A photo with a copy elsewhere — a NAS file it was uploaded to —
            // stays in the library with its row (FS-19.03 §8).
            let kept = Set(try String.fetchAll(db, sql: """
                SELECT DISTINCT photoId FROM photo_copies
                WHERE photoId IN (\(databaseQuestionMarks(count: ids.count))) AND missingSince IS NULL
                """, arguments: StatementArguments(ids)))
            let gone = ids.filter { !kept.contains($0) }
            try PhotoMetadata.deleteAll(db, keys: gone)
            try PhotoKeywordStore.delete(db, ids: gone)
            // A gone photo's Duplicates marks and scores go with it: a mark on
            // a photo that is not there must never be counted or deleted
            // again (FS-06.06b §1).
            if !gone.isEmpty {
                let marks = databaseQuestionMarks(count: gone.count)
                try db.execute(sql: "DELETE FROM duplicate_review WHERE assetId IN (\(marks))", arguments: StatementArguments(gone))
                try db.execute(sql: "DELETE FROM duplicate_quality WHERE assetId IN (\(marks))", arguments: StatementArguments(gone))
            }
        }
    }

    /// Updates the favorite flag mirrored from PhotoKit.
    /// The same for many photos, one transaction (a select-all of 55k).
    func updateFavorites(assetIds: [String], isFavorite: Bool) throws {
        guard !assetIds.isEmpty else { return }
        try database.writer.write { db in
            for id in assetIds {
                try db.execute(sql: "UPDATE photo_metadata SET isFavorite = ? WHERE assetId = ?", arguments: [isFavorite, id])
            }
        }
    }

    func updateFavorite(assetId: String, isFavorite: Bool) throws {
        try database.writer.write { db in
            try db.execute(
                sql: "UPDATE photo_metadata SET isFavorite = ? WHERE assetId = ?",
                arguments: [isFavorite, assetId]
            )
        }
    }

    /// Writes favorite and Photos rating read straight off the assets — the
    /// facts a change can move without moving the modification date, so the
    /// incremental diff never re-reads them (FS-01.12 AC-11). A nil rating
    /// (below iOS 27) leaves the column as it is. One transaction.
    func updateAssetFacts(_ facts: [String: AssetFacts]) throws {
        guard !facts.isEmpty else { return }
        try database.writer.write { db in
            for (assetId, fact) in facts {
                try db.execute(
                    sql: "UPDATE photo_metadata SET isFavorite = ?, rating = COALESCE(?, rating) WHERE assetId = ?",
                    arguments: [fact.isFavorite, fact.rating, assetId]
                )
            }
        }
    }

    /// After the app wrote star ratings into Photos (iOS 27): the filter
    /// column takes the new values and each row's modification date follows
    /// the asset's, in one transaction (FS-01.12 §5).
    func recordRatingWrite(_ ratings: [String: Int], result: PropertyWriteResult) throws {
        guard !ratings.isEmpty else { return }
        try database.writer.write { db in
            for (assetId, rating) in ratings where result.dates[assetId] != nil {
                try db.execute(
                    sql: "UPDATE photo_metadata SET rating = ? WHERE assetId = ?",
                    arguments: [StarRating.clamped(rating), assetId]
                )
            }
            try Self.restampModificationDates(db, after: result)
        }
    }

    /// After the app wrote a caption or keywords into Photos (iOS 27): only
    /// the dates move — the mirror is written by its own pass (FS-02.07 §8).
    func recordPropertyWrite(_ result: PropertyWriteResult) throws {
        guard !result.dates.isEmpty else { return }
        try database.writer.write { db in
            try Self.restampModificationDates(db, after: result)
        }
    }

    /// Moves `modificationDate` to the date Photos gave the asset when the
    /// app wrote one of its properties — but only on rows that still hold
    /// the date from before that write. A row with another date has an edit
    /// the index has not read yet, and must keep looking stale so the next
    /// run reads it. Shared by every property write (stars here, caption and
    /// keywords in FS-02.07).
    static func restampModificationDates(_ db: Database, after result: PropertyWriteResult) throws {
        for (assetId, dates) in result.dates where dates.before != dates.after {
            try db.execute(
                sql: "UPDATE photo_metadata SET modificationDate = ? WHERE assetId = ? AND modificationDate IS ?",
                arguments: [dates.after, assetId, dates.before]
            )
        }
    }

    /// Rows whose Photos rating has never been read — iOS 27's first launch
    /// fills them from memory (`AppDependencies.backfillRatings`).
    func assetIdsMissingRating(limit: Int) throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(
                db, sql: "SELECT assetId FROM photo_metadata WHERE rating IS NULL LIMIT ?", arguments: [limit]
            )
        }
    }

    /// Fills the Photos rating of rows that never had it — never touches
    /// favorite, so an id PhotoKit no longer knows can be closed off with 0.
    func fillRatings(_ ratings: [String: Int]) throws {
        guard !ratings.isEmpty else { return }
        try database.writer.write { db in
            for (assetId, rating) in ratings {
                try db.execute(
                    sql: "UPDATE photo_metadata SET rating = ? WHERE assetId = ? AND rating IS NULL",
                    arguments: [rating, assetId]
                )
            }
        }
    }

    /// Mirrors a capture-date correction made through PhotoKit, so the grid's
    /// sort, the date sections and the statistics follow the new date without
    /// waiting for the next index run.
    func updateCreationDate(assetIds: [String], date: Date) throws {
        guard !assetIds.isEmpty else { return }
        let stamp = Int(date.timeIntervalSince1970)
        try database.writer.write { db in
            for assetId in assetIds {
                try db.execute(
                    sql: "UPDATE photo_metadata SET creationDate = ? WHERE assetId = ?",
                    arguments: [stamp, assetId]
                )
            }
        }
    }

    /// Shifts stored capture dates by a fixed interval — the batch form of
    /// "Adjust Date & Time", which moves a selection as a block.
    func shiftCreationDates(assetIds: [String], by interval: TimeInterval) throws {
        guard !assetIds.isEmpty, interval != 0 else { return }
        let delta = Int(interval.rounded())
        try database.writer.write { db in
            for assetId in assetIds {
                try db.execute(
                    sql: """
                        UPDATE photo_metadata
                        SET creationDate = creationDate + ?
                        WHERE assetId = ? AND creationDate IS NOT NULL
                        """,
                    arguments: [delta, assetId]
                )
            }
        }
    }

    /// Mirrors a GPS correction made through PhotoKit. A `nil` coordinate
    /// clears both columns, which is how "Remove Location" reaches the index.
    func updateLocation(assetIds: [String], latitude: Double?, longitude: Double?) throws {
        guard !assetIds.isEmpty else { return }
        try database.writer.write { db in
            for assetId in assetIds {
                try db.execute(
                    sql: "UPDATE photo_metadata SET latitude = ?, longitude = ? WHERE assetId = ?",
                    arguments: [latitude, longitude, assetId]
                )
            }
        }
    }

    /// Asset ids whose capture kind has never been recorded — rows written
    /// before the `mediaSubtypes` column existed.
    func assetIdsMissingMediaSubtypes(limit: Int) throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT assetId FROM photo_metadata
                    WHERE mediaSubtypes IS NULL
                    LIMIT ?
                    """,
                arguments: [limit]
            )
        }
    }

    /// Fills in capture kinds read straight off `PHAsset`. One statement per
    /// row inside a single transaction: the values come from memory, so the
    /// write is the only cost.
    func fillMediaSubtypes(_ subtypesById: [String: Int]) throws {
        guard !subtypesById.isEmpty else { return }
        try database.writer.write { db in
            for (assetId, subtypes) in subtypesById {
                try db.execute(
                    sql: "UPDATE photo_metadata SET mediaSubtypes = ? WHERE assetId = ?",
                    arguments: [subtypes, assetId]
                )
            }
        }
    }

    /// Asset ids whose *edited* / *burst* facts have never been read — rows
    /// written before those columns existed (FS-06.08 §3c).
    func assetIdsMissingPhotoKindFacts(limit: Int) throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT assetId FROM photo_metadata WHERE hasAdjustments IS NULL OR isBurst IS NULL LIMIT ?",
                arguments: [limit]
            )
        }
    }

    /// Fills both facts read straight off `PHAsset` — memory only, like
    /// `fillMediaSubtypes`.
    func fillPhotoKindFacts(_ factsById: [String: (hasAdjustments: Bool, isBurst: Bool)]) throws {
        guard !factsById.isEmpty else { return }
        try database.writer.write { db in
            for (assetId, facts) in factsById {
                try db.execute(
                    sql: "UPDATE photo_metadata SET hasAdjustments = ?, isBurst = ? WHERE assetId = ?",
                    arguments: [facts.hasAdjustments, facts.isBurst, assetId]
                )
            }
        }
    }

    // MARK: Subject scan

    /// Asset ids the subject scan has never looked at. Videos are excluded:
    /// the reader only handles stills, and leaving them pending would make the
    /// work list never empty.
    func assetIdsMissingSubjectScan() throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT p.assetId FROM photo_metadata p
                    LEFT JOIN subject_scan s ON s.assetId = p.assetId
                    WHERE s.assetId IS NULL AND p.mediaType = 1
                    ORDER BY p.creationDate DESC
                    """
            )
        }
    }

    func applySubjectObservations(_ observations: [SubjectObservation]) throws {
        guard !observations.isEmpty else { return }
        let now = Int(Date().timeIntervalSince1970)
        try database.writer.write { db in
            for observation in observations {
                try db.execute(
                    sql: """
                        INSERT OR REPLACE INTO subject_scan
                            (assetId, faceCount, animalCount, scannedAt)
                        VALUES (?, ?, ?, ?)
                        """,
                    arguments: [
                        observation.assetId,
                        observation.faceCount,
                        observation.animalCount,
                        now,
                    ]
                )
            }
        }
    }

    /// How much of the library the subject scan has covered. Rows whose photo
    /// has since left the library are not counted, so the pair can never read
    /// as more scanned than there are photos.
    func subjectScanCoverage() throws -> (scanned: Int, total: Int) {
        try database.reader.read { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT
                    COUNT(s.assetId) AS scanned,
                    COUNT(*) AS total
                FROM photo_metadata p
                LEFT JOIN subject_scan s ON s.assetId = p.assetId
                WHERE p.mediaType = 1
                """)
            return (row?["scanned"] ?? 0, row?["total"] ?? 0)
        }
    }

    /// Throws away every subject result, so the next scan starts over. Used
    /// when the user turns the feature off.
    func clearSubjectObservations() throws {
        _ = try database.writer.write { db in
            try db.execute(sql: "DELETE FROM subject_scan")
        }
    }

    /// Clears the whole index (Settings → Clear local metadata index).
    func deleteAll() throws {
        try database.writer.write { db in
            // Only what an index run reads back from Photos. A file or server
            // photo's row is written by its source's read, which skips files
            // that did not change — cleared, it would never come back.
            try db.execute(sql: """
                DELETE FROM photo_metadata
                WHERE assetId NOT IN (SELECT photoId FROM photo_copies WHERE kind IN ('file', 'server'))
                """)
            // The caption/keyword mirror is a copy of Photos and is read again;
            // stars and flags (user data) stay.
            try PhotoKeywordStore.deleteAll(db)
            // Duplicates scores are a scan result and are measured again;
            // Duplicates marks (user data) stay.
            try db.execute(sql: "DELETE FROM duplicate_quality")
            var state = try IndexState.fetchOne(db, key: IndexState.singletonId) ?? .initial
            state.cursorAssetId = nil
            state.lastIndexedAt = nil
            state.lastFullIndexAt = nil
            try state.upsert(db)
        }
    }

    // MARK: Index state

    func indexState() throws -> IndexState {
        try database.reader.read { db in
            try IndexState.fetchOne(db, key: IndexState.singletonId) ?? .initial
        }
    }

    func saveIndexState(_ state: IndexState) throws {
        try database.writer.write { db in
            try state.upsert(db)
        }
    }

    /// Every row the index holds, **including** rows whose EXIF read hasn't
    /// happened yet: the fast pass writes a `pendingRead` placeholder for each
    /// new asset, so this equals the library size within seconds of the first
    /// run. It is the *denominator* of indexing progress, never the numerator —
    /// Settings showed it as "Indexed Photos" and so always read as 100 %. Use
    /// `completedCount()` for what has actually been read.
    func rowCount() throws -> Int {
        try database.reader.read { db in
            try PhotoMetadata.fetchCount(db)
        }
    }

    /// Rows with a finished EXIF read (`indexed`/`noExif`) — the baseline for
    /// cumulative index progress, so a run resumes the count from what's
    /// already done instead of restarting at zero each launch.
    func completedCount() throws -> Int {
        try database.reader.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM photo_metadata WHERE exifStatus IN (?, ?)",
                arguments: [ExifStatus.indexed.rawValue, ExifStatus.noExif.rawValue]
            ) ?? 0
        }
    }

    /// Count of rows genuinely waiting on an iCloud/network read
    /// (`pendingICloud` only — **not** `error`). Drives the network-specific
    /// "iCloud not responding" auto-retry + card: local `error` rows are
    /// deterministic non-network failures handled by the give-up cap, so they
    /// must not trigger the iCloud UI.
    func pendingICloudReadCount() throws -> Int {
        try database.reader.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM photo_metadata WHERE exifStatus = ?",
                arguments: [ExifStatus.pendingICloud.rawValue]
            ) ?? 0
        }
    }

    /// Rows whose EXIF read has not finished for **any** reason — the same
    /// predicate as `unfinishedAssetStates`, counted. Wider than
    /// `pendingICloudReadCount`: it also covers `pendingRead` placeholders (a
    /// run that never reached them) and version-bumped rows. Auto-retry and the
    /// background-task "is it finished?" check both key off this, because keying
    /// off the iCloud count alone let a backlog of `pendingRead` rows sit forever
    /// with nothing scheduled to read them.
    func unfinishedCount() throws -> Int {
        try database.reader.read { db in
            try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) FROM photo_metadata
                    WHERE exifStatus NOT IN (?, ?) OR indexerVersion < ?
                    """,
                arguments: [
                    ExifStatus.indexed.rawValue,
                    ExifStatus.noExif.rawValue,
                    PhotoMetadata.currentIndexerVersion,
                ]
            ) ?? 0
        }
    }

    /// Count of what `reindexIncomplete` would actually re-read
    /// (`pendingICloud` + `error`). Compared against `unfinishedCount()` it says
    /// whether the targeted retry can finish the job or a full incremental run
    /// is needed.
    func retryableCount() throws -> Int {
        try database.reader.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM photo_metadata WHERE exifStatus IN (?, ?)",
                arguments: [ExifStatus.pendingICloud.rawValue, ExifStatus.error.rawValue]
            ) ?? 0
        }
    }

    /// Assets whose EXIF read is incomplete (in iCloud or failed), for the
    /// Settings re-index action and its counter.
    func retryableAssetIds() throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT assetId FROM photo_metadata WHERE exifStatus IN (?, ?)",
                arguments: [ExifStatus.pendingICloud.rawValue, ExifStatus.error.rawValue]
            )
        }
    }

    /// Failed-read counter for one asset (0 when there's no row yet). Read by
    /// the pipeline before writing an `error` row so the count climbs across
    /// runs toward `IndexPipeline.maxReadAttempts`.
    func readAttempts(assetId: String) throws -> Int {
        try database.reader.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT readAttempts FROM photo_metadata WHERE assetId = ?",
                arguments: [assetId]
            ) ?? 0
        }
    }

    /// Diff snapshots for rows that are **not** a finished read — any status
    /// other than `indexed`/`noExif`, plus rows written by an older indexer
    /// build (which must be re-read so newly-indexed fields backfill).
    ///
    /// This is the persistent half of an incremental run's work list; the other
    /// half is what Photos' change history reports as inserted/updated. Unlike
    /// `indexedAssetStates()` it stays tiny on a healthy library, which is what
    /// lets a run skip loading all 50k+ rows.
    func unfinishedAssetStates() throws -> [String: IndexedAssetState] {
        try database.reader.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT assetId, modificationDate, exifStatus, indexerVersion
                    FROM photo_metadata
                    WHERE exifStatus NOT IN (?, ?) OR indexerVersion < ?
                    """,
                arguments: [
                    ExifStatus.indexed.rawValue,
                    ExifStatus.noExif.rawValue,
                    PhotoMetadata.currentIndexerVersion,
                ]
            )
            var result: [String: IndexedAssetState] = [:]
            result.reserveCapacity(rows.count)
            for row in rows {
                result[row["assetId"]] = IndexedAssetState(
                    modificationDate: row["modificationDate"],
                    exifStatus: row["exifStatus"],
                    indexerVersion: row["indexerVersion"]
                )
            }
            return result
        }
    }

    /// Diff snapshots for named assets only — the scoped counterpart of
    /// `indexedAssetStates()`, for an incremental run that already knows which
    /// handful of assets changed. A missing key means there is no row yet, so
    /// the asset is genuinely new.
    func assetStates(ids: [String]) throws -> [String: IndexedAssetState] {
        guard !ids.isEmpty else { return [:] }
        return try database.reader.read { db in
            var result: [String: IndexedAssetState] = [:]
            result.reserveCapacity(ids.count)
            // Chunked: SQLite's variable limit (999 by default) caps one IN list.
            for chunk in stride(from: 0, to: ids.count, by: 500) {
                let slice = Array(ids[chunk..<min(chunk + 500, ids.count)])
                let rows = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT assetId, modificationDate, exifStatus, indexerVersion
                        FROM photo_metadata WHERE assetId IN (\(databaseQuestionMarks(count: slice.count)))
                        """,
                    arguments: StatementArguments(slice)
                )
                for row in rows {
                    result[row["assetId"]] = IndexedAssetState(
                        modificationDate: row["modificationDate"],
                        exifStatus: row["exifStatus"],
                        indexerVersion: row["indexerVersion"]
                    )
                }
            }
            return result
        }
    }

    /// Per-asset diff snapshot: modificationDate to detect edits, exifStatus
    /// so incomplete reads can be re-enqueued even when unchanged.
    func indexedAssetStates() throws -> [String: IndexedAssetState] {
        try database.reader.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT assetId, modificationDate, exifStatus, indexerVersion, isFavorite, rating FROM photo_metadata"
            )
            var result: [String: IndexedAssetState] = [:]
            result.reserveCapacity(rows.count)
            for row in rows {
                result[row["assetId"]] = IndexedAssetState(
                    modificationDate: row["modificationDate"],
                    exifStatus: row["exifStatus"],
                    indexerVersion: row["indexerVersion"],
                    isFavorite: row["isFavorite"],
                    rating: row["rating"]
                )
            }
            return result
        }
    }

    /// Camera models whose sensor format could not be resolved.
    func unknownCameraModels() throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT DISTINCT normalizedCameraModel FROM photo_metadata
                    WHERE sensorFormat = ? AND normalizedCameraModel IS NOT NULL
                    ORDER BY normalizedCameraModel COLLATE NOCASE
                    """,
                arguments: [SensorFormat.unknown.rawValue]
            )
        }
    }

    /// Saves a manual mapping and rewrites the already-indexed rows of that
    /// camera: sensor format, crop factor, and equivalent focal lengths.
    func applyCustomMapping(_ mapping: CustomCameraMapping) throws {
        try database.writer.write { db in
            try mapping.upsert(db)
            try Self.rewriteRows(
                db,
                model: mapping.normalizedCameraModel,
                format: mapping.sensorFormat,
                crop: mapping.cropFactor
            )
        }
    }

    /// Rewrites rows whose camera was indexed as Unknown but is covered by
    /// the given lookup — after an app update ships new bundled database
    /// records, already-indexed photos pick them up without a reindex.
    /// Returns the number of camera models that were resolved.
    @discardableResult
    func resolveUnknownCameras(using lookup: SensorLookup) throws -> Int {
        let models = try unknownCameraModels()
        var resolved = 0
        try database.writer.write { db in
            for model in models {
                let info = lookup.lookup(normalizedModel: model)
                guard info.sensorFormat != .unknown else { continue }
                try Self.rewriteRows(db, model: model, format: info.sensorFormat.rawValue, crop: info.cropFactor)
                resolved += 1
            }
        }
        return resolved
    }

    /// Rewrites sensor format, crop factor, and equivalent focal lengths for
    /// every row of one camera model.
    private static func rewriteRows(_ db: Database, model: String, format: String, crop: Double?) throws {
        try db.execute(
            sql: """
                UPDATE photo_metadata SET
                    sensorFormat = :format,
                    cropFactor = :crop,
                    calculatedEquivalentFocalLength =
                        CASE WHEN focalLength IS NOT NULL AND :crop IS NOT NULL
                             THEN focalLength * :crop END,
                    equivalentFocalLength =
                        CASE WHEN focalLengthIn35mm IS NOT NULL AND focalLengthIn35mm BETWEEN 1 AND 3000
                             THEN focalLengthIn35mm
                             WHEN focalLength IS NOT NULL AND :crop IS NOT NULL
                             THEN focalLength * :crop END
                WHERE normalizedCameraModel = :model
                """,
            arguments: ["format": format, "crop": crop, "model": model]
        )
    }

    // MARK: Custom camera mappings

    func customMappings() throws -> [CustomCameraMapping] {
        try database.reader.read { db in
            try CustomCameraMapping.fetchAll(db)
        }
    }

    /// Reset Custom Mappings (Mac Settings › Cameras, FS-18.04 §3 AC-79):
    /// the formats picked by hand are forgotten, and their cameras' photos go
    /// back to what the bundled database says — Unknown with no equivalent
    /// when it knows nothing — in the same write, so no photo keeps a
    /// hand-picked format the list no longer shows.
    func resetCustomMappings(to bundled: SensorLookup) throws {
        try database.writer.write { db in
            let models = try String.fetchAll(db, sql: "SELECT normalizedCameraModel FROM custom_camera_mappings")
            _ = try CustomCameraMapping.deleteAll(db)
            for model in models {
                let info = bundled.lookup(normalizedModel: model)
                try Self.rewriteRows(db, model: model, format: info.sensorFormat.rawValue, crop: info.cropFactor)
            }
        }
    }

    func saveCustomMapping(_ mapping: CustomCameraMapping) throws {
        try database.writer.write { db in
            try mapping.upsert(db)
        }
    }

    func deleteAllCustomMappings() throws {
        _ = try database.writer.write { db in
            try CustomCameraMapping.deleteAll(db)
        }
    }
}
