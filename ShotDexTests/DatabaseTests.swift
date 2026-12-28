import Foundation
import GRDB
import Testing
@testable import ShotDex

struct DatabaseTests {

    private func makeRecord(
        assetId: String,
        camera: String? = nil,
        brand: String? = nil,
        lens: String? = nil,
        filename: String? = nil,
        iso: Int? = nil,
        aperture: Double? = nil,
        shutter: Double? = nil,
        focal: Double? = nil,
        equivalent: Double? = nil,
        format: String? = nil,
        creation: Int? = 1_700_000_000,
        favorite: Bool = false,
        kind: MediaKind = .photo,
        status: ExifStatus = .indexed
    ) -> PhotoMetadata {
        PhotoMetadata(
            assetId: assetId,
            creationDate: creation,
            modificationDate: creation,
            mediaType: kind.storedValue,
            cameraManufacturer: brand,
            cameraModel: camera,
            normalizedCameraModel: camera,
            normalizedCameraManufacturer: brand,
            lensManufacturer: nil,
            lensModel: lens,
            normalizedLensModel: lens,
            originalFilename: filename,
            iso: iso,
            aperture: aperture,
            shutterSpeedSeconds: shutter,
            shutterSpeedDisplay: shutter.flatMap(MetadataFormatter.shutterSpeed),
            focalLength: focal,
            focalLengthIn35mm: nil,
            calculatedEquivalentFocalLength: equivalent,
            equivalentFocalLength: equivalent,
            sensorFormat: format,
            cropFactor: nil,
            width: 6000,
            height: 4000,
            fileSize: 10_000_000,
            latitude: nil,
            longitude: nil,
            isFavorite: favorite,
            indexedAt: 1_700_000_000,
            exifStatus: status.rawValue
        )
    }

    @Test func migrationCreatesSchema() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        #expect(try store.rowCount() == 0)
        #expect(try store.indexState() == .initial)
    }

    // FS-14 — the panorama flag. Two sources answer into one column, so the
    // viewer, the capture-kind filter and the Panoramas collection cannot
    // disagree about what a panorama is.

    @Test func panoramaFlagRoundTrips() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        var pano = makeRecord(assetId: "pano")
        pano.isPanorama = true
        var plain = makeRecord(assetId: "plain")
        plain.isPanorama = false
        try store.saveBatch([pano, plain], cursorAssetId: nil)

        let rows = try database.reader.read { try PhotoMetadata.fetchAll($0) }
        #expect(rows.first { $0.assetId == "pano" }?.isPanorama == true)
        #expect(rows.first { $0.assetId == "plain" }?.isPanorama == false)
    }

    /// The v18 migration has to answer for photos indexed by an older build:
    /// Camera's own panoramas already carry the system bit in `mediaSubtypes`,
    /// so the flag is derivable in SQL and no reindex is owed.
    @Test func v18BackfillsThePanoramaFlagFromTheSubtypeMask() throws {
        let queue = try DatabaseQueue()
        var migrator = AppDatabase.migrator
        // The debug erase-on-change guard would wipe the rows this test writes
        // between the two migrate calls, which is the whole experiment.
        migrator.eraseDatabaseOnSchemaChange = false
        try migrator.migrate(queue, upTo: "v17-creations")

        try queue.write { db in
            for (id, subtypes) in [("camera-pano", 4), ("portrait", 8), ("unindexed", nil as Int?)] {
                try db.execute(
                    sql: """
                        INSERT INTO photo_metadata (assetId, mediaType, mediaSubtypes, isFavorite, indexedAt, exifStatus)
                        VALUES (?, ?, ?, 0, 0, 'indexed')
                        """,
                    arguments: [id, MediaKind.photo.storedValue, subtypes]
                )
            }
        }

        try migrator.migrate(queue)

        let flags = try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT assetId, isPanorama FROM photo_metadata")
                .reduce(into: [String: Bool?]()) { $0[$1["assetId"]] = $1["isPanorama"] }
        }
        #expect(flags["camera-pano"] == true)
        #expect(flags["portrait"] == false)
        // Never indexed, so the app has not been told what it is — not "no".
        #expect(flags["unindexed"] == Bool?.none)
    }

    /// Movies moved to the Movik app (2026-10-16): a database that ran the
    /// movie migrations loses those tables and nothing else. Migrated with
    /// the app's own migrator, erase-on-change and all — an unknown or edited
    /// migration would make GRDB wipe the database, photo rows included.
    @Test func v39DropsTheMovieTablesAndKeepsEverythingElse() throws {
        let queue = try DatabaseQueue()
        var old = AppDatabase.migrator
        old.eraseDatabaseOnSchemaChange = false
        try old.migrate(queue, upTo: "v38-movies-art")

        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus)
                VALUES ('kept-photo', ?, 0, 0, 'indexed')
                """, arguments: [MediaKind.photo.storedValue])
            try db.execute(sql: """
                INSERT INTO ai_providers (id, kind, name, address, model, createdAt)
                VALUES ('h1', 'homeServer', 'Mac Studio', 'http://10.0.0.2:11434', 'qwen3', 0)
                """)
            try db.execute(sql: """
                INSERT INTO movie_sources (id, kind, name, folder, plexLibraries, createdAt)
                VALUES ('s1', 'folder', 'NAS', 'Films', '[]', 0)
                """)
            try db.execute(sql: """
                INSERT INTO movies (id, sourceId, title, originalFileName, byteCount, state, addedAt)
                VALUES ('m1', 's1', 'Dune', 'Dune.mkv', 1, 'stream', 0)
                """)
        }

        try AppDatabase.migrator.migrate(queue)

        let movieTables = ["movie_sources", "movies", "movie_subtitles", "movie_subtitle_choices", "movie_translation_jobs"]
        let left = try queue.read { db in try movieTables.filter { try db.tableExists($0) } }
        let photos = try queue.read { db in try String.fetchAll(db, sql: "SELECT assetId FROM photo_metadata") }
        let providers = try queue.read { db in try String.fetchAll(db, sql: "SELECT id FROM ai_providers") }
        let completed = try queue.read { db in try AppDatabase.migrator.completedMigrations(db) }
        #expect(left.isEmpty)
        #expect(photos == ["kept-photo"])
        #expect(providers == ["h1"])
        // v39 ran, and every migration after it (v40+, Duplicates v3) too.
        #expect(completed.contains("v39-dropMovies"))
        #expect(completed.last == AppDatabase.migrator.migrations.last)
    }

    /// FS-15 AC-46: the SMB share folds into every path of that connection;
    /// other protocols keep theirs.
    @Test func v23FoldsShareIntoFolder() throws {
        let queue = try DatabaseQueue()
        var migrator = AppDatabase.migrator
        migrator.eraseDatabaseOnSchemaChange = false
        try migrator.migrate(queue, upTo: "v22-moreFileProtocols")

        try queue.write { db in
            let servers: [[DatabaseValueConvertible?]] = [
                ["nas", "smb", "photos", "RAW", "RAW/Trip"],
                ["bare", "smb", "photos", "", nil],
                ["mac", "sftp", "", "Pics", nil],
                ["dav", "webdav", "remote.php/dav", "Pics", "Pics/x"],
            ]
            for row in servers {
                try db.execute(
                    sql: """
                        INSERT INTO file_servers (id, name, transferProtocol, host, port, username, share, folder, uploadFolder, createdAt)
                        VALUES (?, ?, ?, 'h', 1, 'u', ?, ?, ?, 0)
                        """,
                    arguments: [row[0], row[0], row[1], row[2], row[3], row[4]]
                )
            }
            try db.execute(sql: """
                INSERT INTO server_uploads (assetId, fileKey, serverId, serverName, remotePath, byteCount, sha256, uploadedAt)
                VALUES ('a', 'k', 'nas', 'nas', 'RAW/a.CR3', 1, 's', 0), ('b', 'k', 'mac', 'mac', 'Pics/b.CR3', 1, 's', 0),
                       ('c', 'k', NULL, 'gone', 'x/c.CR3', 1, 's', 0)
                """)
            try db.execute(sql: """
                INSERT INTO server_downloads (assetId, serverId, serverName, remotePath, byteCount, sha256, downloadedAt)
                VALUES ('d', 'nas', 'nas', 'RAW/b.JPG', 1, 's', 0)
                """)
        }

        try migrator.migrate(queue)

        try queue.read { db in
            let servers = try Row.fetchAll(db, sql: "SELECT id, share, folder, uploadFolder FROM file_servers")
                .reduce(into: [String: Row]()) { $0[$1["id"]] = $1 }
            #expect(servers["nas"]?["share"] == "")
            #expect(servers["nas"]?["folder"] == "photos/RAW")
            #expect(servers["nas"]?["uploadFolder"] == "photos/RAW/Trip")
            #expect(servers["bare"]?["folder"] == "photos")
            #expect(servers["bare"]?["uploadFolder"] == String?.none)
            #expect(servers["mac"]?["folder"] == "Pics")
            #expect(servers["dav"]?["share"] == "remote.php/dav")
            #expect(servers["dav"]?["uploadFolder"] == "Pics/x")

            let uploads = try Row.fetchAll(db, sql: "SELECT assetId, remotePath FROM server_uploads")
                .reduce(into: [String: String]()) { $0[$1["assetId"]] = $1["remotePath"] }
            #expect(uploads == ["a": "photos/RAW/a.CR3", "b": "Pics/b.CR3", "c": "x/c.CR3"])
            let download: String? = try String.fetchOne(db, sql: "SELECT remotePath FROM server_downloads")
            #expect(download == "photos/RAW/b.JPG")
        }
    }

    /// AC-21: a panorama ShotDex stitched has no system flag, so the filter
    /// has to find it by the indexed column instead — and the one Camera made
    /// has to keep working.
    @Test func panoramasFilterFindsBothKinds() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)

        var cameraPano = makeRecord(assetId: "camera-pano")
        cameraPano.mediaSubtypes = PhotoMediaSubtype.panorama.bit
        cameraPano.isPanorama = true
        var stitched = makeRecord(assetId: "stitched")
        stitched.mediaSubtypes = 0
        stitched.isPanorama = true
        var ordinary = makeRecord(assetId: "ordinary")
        ordinary.mediaSubtypes = 0
        ordinary.isPanorama = false
        var screenshot = makeRecord(assetId: "screenshot")
        screenshot.mediaSubtypes = PhotoMediaSubtype.screenshot.bit
        screenshot.isPanorama = false
        try metadataStore.saveBatch([cameraPano, stitched, ordinary, screenshot], cursorAssetId: nil)

        var criteria = FilterCriteria()
        criteria.mediaSubtypes = [.panorama]
        let panoramas = try await libraryQueries.gridItems(matching: criteria, sort: .default)
        #expect(Set(panoramas.map(\.assetId)) == ["camera-pano", "stitched"])

        // The other kinds still answer off the mask alone.
        criteria.mediaSubtypes = [.screenshot]
        let screenshots = try await libraryQueries.gridItems(matching: criteria, sort: .default)
        #expect(screenshots.map(\.assetId) == ["screenshot"])
    }

    @Test func batchSaveAndCursor() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        let records = (1...5).map { makeRecord(assetId: "a\($0)") }
        try store.saveBatch(records, cursorAssetId: "a5")
        #expect(try store.rowCount() == 5)
        #expect(try store.indexState().cursorAssetId == "a5")

        // Upsert same batch — no duplicates.
        try store.saveBatch(records, cursorAssetId: "a5")
        #expect(try store.rowCount() == 5)
    }

    @Test func cancelledCloudQueueDoesNotMoveCursorPastFirstGap() {
        let first = makeRecord(assetId: "a")
        let last = makeRecord(assetId: "c")
        #expect(IndexPipeline.completedPrefixCursor([nil, last]) == nil)
        #expect(IndexPipeline.completedPrefixCursor([first, nil, last]) == "a")
        #expect(IndexPipeline.completedPrefixCursor([first, last]) == "c")
    }

    @Test func resourceFactsRequireMatchingVersionAndCompleteFileInfo() throws {
        let store = MetadataStore(database: try AppDatabase.makeEmpty())
        var photo = makeRecord(assetId: "a", filename: "A.HEIC", creation: 123)
        photo.fileSize = 456
        try store.saveBatch([photo, makeRecord(assetId: "b", creation: 123)], cursorAssetId: nil)
        let facts = try store.resourceFacts(for: ["a", "b"].map { SharedIndexKey(assetId: $0, modificationDate: 123) })
        #expect(facts["a"]?.name == "A.HEIC")
        #expect(facts["a"]?.size == 456)
        #expect(facts["b"] == nil)
        let edited = try store.resourceFacts(for: [SharedIndexKey(assetId: "a", modificationDate: 124)])
        #expect(edited.isEmpty)
    }

    @Test func bulkPhotosCopiesPreserveMarksAndReviveOrphansAcrossChunks() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        let records = (0...500).map { makeRecord(assetId: "p\($0)", camera: "X-T5") }
        try store.saveBatch(records, cursorAssetId: "p500")
        try database.writer.write { db in
            try db.execute(sql: "UPDATE photos SET createdAt = 1, orphanedAt = 2 WHERE id = 'p500'")
            try db.execute(sql: "UPDATE photo_copies SET isHidden = 1, lastSeenAt = 1 WHERE id = 'photos:p500'")
        }
        try store.saveBatch(records + [makeRecord(assetId: "new", status: .pendingICloud)],
                            unreadAssetIds: ["new"], cursorAssetId: "new")
        try database.reader.read { db in
            let copyCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_copies WHERE kind = 'photos'")
            #expect(copyCount == 502)
            let createdAt = try Int.fetchOne(db, sql: "SELECT createdAt FROM photos WHERE id = 'p500' AND orphanedAt IS NULL")
            #expect(createdAt == 1)
            let isHidden = try Int.fetchOne(db, sql: "SELECT isHidden FROM photo_copies WHERE id = 'photos:p500' AND lastSeenAt > 1")
            #expect(isHidden == 1)
        }
        #expect(try store.indexState().cursorAssetId == "new")
        #expect(try store.pendingICloudReadCount() == 1)
    }

    @Test func deleteAssetsAndClearAll() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        try store.saveBatch((1...3).map { makeRecord(assetId: "a\($0)") }, cursorAssetId: nil)
        try store.deleteAssets(ids: ["a1", "a2"])
        #expect(try store.rowCount() == 1)
        try store.deleteAll()
        #expect(try store.rowCount() == 0)
        #expect(try store.indexState().cursorAssetId == nil)
    }

    @Test func filterByCameraAndISORange() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6", brand: "Canon", iso: 100),
            makeRecord(assetId: "a2", camera: "EOS R6", brand: "Canon", iso: 3200),
            makeRecord(assetId: "a3", camera: "A6700", brand: "Sony", iso: 3200),
        ], cursorAssetId: nil)

        var criteria = FilterCriteria()
        criteria.cameraBodies = ["EOS R6"]
        #expect(try libraryQueries.count(matching: criteria) == 2)

        criteria.isoRange = NumericRangeFilter(lowerBound: 1601, upperBound: 6400)
        let matches = try await libraryQueries.gridItems(matching: criteria, sort: .default)
        #expect(matches.map(\.assetId) == ["a2"])
    }

    @Test func filterByMediaKind() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", kind: .photo),
            makeRecord(assetId: "a2", kind: .video),
        ], cursorAssetId: nil)

        var criteria = FilterCriteria()
        criteria.mediaKinds = [.video]
        let videos = try await libraryQueries.gridItems(matching: criteria, sort: .default)
        #expect(videos.map(\.assetId) == ["a2"])

        criteria.mediaKinds = [.photo]
        #expect(try libraryQueries.count(matching: criteria) == 1)

        // Every kind selected constrains nothing, same as none selected.
        criteria.mediaKinds = Set(MediaKind.allCases)
        #expect(try libraryQueries.count(matching: criteria) == 2)
        criteria.mediaKinds = []
        #expect(try libraryQueries.count(matching: criteria) == 2)
    }

    @Test func smartAlbumMediaTypeRuleFiltersVideos() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", kind: .photo),
            makeRecord(assetId: "a2", kind: .video),
        ], cursorAssetId: nil)

        let isVideo = SmartAlbumQuery(matchMode: .all, rules: [
            SmartAlbumRule(field: .mediaType, op: .isExactly, text: MediaKind.video.rawValue),
        ])
        #expect(try await libraryQueries.count(matching: isVideo) == 1)

        let isNotVideo = SmartAlbumQuery(matchMode: .all, rules: [
            SmartAlbumRule(field: .mediaType, op: .isNot, text: MediaKind.video.rawValue),
        ])
        #expect(try await libraryQueries.count(matching: isNotVideo) == 1)
    }

    @Test func searchTextMatchesCameraAndLens() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6", lens: "RF 100-500mm F4.5-7.1 L IS USM"),
            makeRecord(assetId: "a2", camera: "A6700", lens: "FE 24-70mm F2.8 GM"),
        ], cursorAssetId: nil)

        var criteria = FilterCriteria()
        criteria.searchText = "100-500"
        #expect(try libraryQueries.count(matching: criteria) == 1)

        criteria.searchText = "r6"
        #expect(try libraryQueries.count(matching: criteria) == 1)
    }

    /// FS-02.07 §7: plain text also matches the Photos caption and keywords
    /// (contains, without regard to case or diacritics).
    @Test func searchTextMatchesCaption() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6"),
            makeRecord(assetId: "a2", camera: "A6700"),
            makeRecord(assetId: "a3", camera: "X-T5"),
        ], cursorAssetId: nil)
        try PhotoKeywordStore(database: database).replace([
            "a1": CaptionKeywords(caption: "Đám cưới — Wedding at Hội An"),
            "a2": CaptionKeywords(keywords: ["Hoi An", "golden hour"]),
        ])

        var criteria = FilterCriteria()
        criteria.searchText = "wedding"
        #expect(try libraryQueries.count(matching: criteria) == 1)
        criteria.searchText = "hoi"
        #expect(try libraryQueries.count(matching: criteria) == 2)
        criteria.searchText = "golden"
        #expect(try libraryQueries.count(matching: criteria) == 1)
    }

    @Test func searchTextMatchesFilename() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6", filename: "IMG_1234.HEIC"),
            makeRecord(assetId: "a2", camera: "A6700", filename: "DSC05000.ARW"),
            makeRecord(assetId: "a3", camera: "X-T5", filename: nil),
        ], cursorAssetId: nil)

        var criteria = FilterCriteria()
        // Free-text term (has letters) matches filename case-insensitively.
        criteria.searchText = "img_1234"
        #expect(try libraryQueries.count(matching: criteria) == 1)

        criteria.searchText = "DSC0"
        #expect(try libraryQueries.count(matching: criteria) == 1)

        // Bare numeric fragment also matches a filename.
        criteria.searchText = "5000"
        #expect(try libraryQueries.count(matching: criteria) == 1)

        // Row with nil filename is never matched by a filename query.
        criteria.searchText = "nonexistent"
        #expect(try libraryQueries.count(matching: criteria) == 0)
    }

    @Test func sortOrders() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", iso: 100, creation: 100),
            makeRecord(assetId: "a2", iso: 3200, creation: 200),
            makeRecord(assetId: "a3", iso: nil, creation: 300),
        ], cursorAssetId: nil)

        let newest = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: .dateTakenNewest)
        #expect(newest.map(\.assetId) == ["a3", "a2", "a1"])

        let isoHigh = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: .isoDescending)
        #expect(isoHigh.map(\.assetId) == ["a2", "a1", "a3"])
    }

    @Test func distinctValueLists() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6", brand: "Canon", lens: "RF 50mm F1.8 STM"),
            makeRecord(assetId: "a2", camera: "EOS R6", brand: "Canon", lens: "RF 50mm F1.8 STM"),
            makeRecord(assetId: "a3", camera: "A6700", brand: "Sony"),
        ], cursorAssetId: nil)

        #expect(try libraryQueries.distinctCameraBrands() == ["Canon", "Sony"])
        #expect(try libraryQueries.distinctCameraBodies() == ["A6700", "EOS R6"])
        #expect(try libraryQueries.distinctLenses() == ["RF 50mm F1.8 STM"])
    }

    @Test func statsAggregates() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let statisticsQueries = StatisticsQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6", lens: "RF 50mm", focal: 50, equivalent: 50, format: "Full Frame"),
            makeRecord(assetId: "a2", camera: "EOS R6", lens: "RF 50mm", focal: 50, equivalent: 50, format: "Full Frame"),
            makeRecord(assetId: "a3", camera: "OM-1", lens: "12-40mm", focal: 25, equivalent: 50, format: "Micro Four Thirds"),
        ], cursorAssetId: nil)

        #expect(try statisticsQueries.totalPhotos(scope: .allTime) == 3)

        let cameras = try statisticsQueries.cameraUsage(scope: .allTime)
        #expect(cameras.first?.name == "EOS R6")
        #expect(cameras.first?.count == 2)
        #expect(cameras.first.map { abs($0.percentage - 66.66) < 1 } == true)

        let summary = try statisticsQueries.summary(scope: .allTime)
        #expect(summary.totalPhotos == 3)
        #expect(summary.mostUsedCamera == "EOS R6")
        #expect(summary.mostUsedFocalLength == 50)
        #expect(summary.mostUsedSensorFormat == .fullFrame)

        let histogram = try statisticsQueries.focalLengthHistogram(equivalent: true, scope: .allTime)
        let bucket50 = histogram.first { $0.label == "50–69" }
        #expect(bucket50?.count == 3)
    }

    @Test func indexedAssetStatesAndRetryableIds() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        try store.saveBatch([
            makeRecord(assetId: "a1", status: .indexed),
            makeRecord(assetId: "a2", status: .pendingICloud),
            makeRecord(assetId: "a3", status: .error),
            makeRecord(assetId: "a4", status: .noExif),
        ], cursorAssetId: nil)

        let states = try store.indexedAssetStates()
        #expect(states.count == 4)
        #expect(states["a2"] == IndexedAssetState(
            modificationDate: 1_700_000_000,
            exifStatus: ExifStatus.pendingICloud.rawValue,
            isFavorite: false,
            rating: nil
        ))
        #expect(Set(try store.retryableAssetIds()) == ["a2", "a3"])
    }

    /// The four counts must not be confused for one another: Settings showed the
    /// row count as "Indexed Photos" and so always read as complete, and
    /// auto-retry keyed off the iCloud count and so ignored `pendingRead` rows
    /// entirely.
    @Test func countsSeparateReadRowsFromUnreadOnes() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        try store.saveBatch([
            makeRecord(assetId: "a1", status: .indexed),
            makeRecord(assetId: "a2", status: .noExif),
            makeRecord(assetId: "a3", status: .pendingICloud),
            makeRecord(assetId: "a4", status: .error),
            makeRecord(assetId: "a5", status: .pendingRead),
        ], cursorAssetId: nil)

        #expect(try store.rowCount() == 5)
        #expect(try store.completedCount() == 2)
        // Everything not read: the iCloud tail, the failures, and the
        // placeholders a stopped run never reached.
        #expect(try store.unfinishedCount() == 3)
        // What the targeted retry can actually re-read — short of
        // `unfinishedCount`, which is what tells the model to run a full
        // incremental pass instead.
        #expect(try store.retryableCount() == 2)
    }

    @Test func unfinishedCountIncludesRowsFromAnOlderIndexerBuild() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        var stale = makeRecord(assetId: "old", status: .indexed)
        stale.indexerVersion = PhotoMetadata.currentIndexerVersion - 1
        try store.saveBatch([stale, makeRecord(assetId: "fresh", status: .indexed)], cursorAssetId: nil)

        #expect(try store.completedCount() == 2)
        // Read, but missing fields a later build records — still work to do,
        // and `unfinishedAssetStates` already treats it that way.
        #expect(try store.unfinishedCount() == 1)
        #expect(try store.retryableCount() == 0)
    }

    @Test func usageIncludesUnknownBucketWithFullScopePercentages() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let statisticsQueries = StatisticsQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6"),
            makeRecord(assetId: "a2", camera: "EOS R6"),
            makeRecord(assetId: "a3", camera: nil, status: .pendingICloud),
            makeRecord(assetId: "a4", camera: ""),
        ], cursorAssetId: nil)

        let cameras = try statisticsQueries.cameraUsage(scope: .allTime)
        // NULL and empty-string cameras fold into one Unknown bucket.
        let unknown = cameras.first { $0.isUnknown }
        #expect(unknown?.name == "Unknown")
        #expect(unknown?.count == 2)
        // Buckets cover the whole library and percentages sum to ~100.
        #expect(cameras.reduce(0) { $0 + $1.count } == 4)
        #expect(abs(cameras.reduce(0.0) { $0 + $1.percentage } - 100) < 0.01)
        // Percentages are shares of ALL photos even with a LIMIT.
        let top = try statisticsQueries.usage(groupedBy: "normalizedCameraModel", scope: .allTime, limit: 1)
        #expect(top.first?.percentage == 50)
        // Most Used Camera never reports the Unknown bucket.
        let summary = try statisticsQueries.summary(scope: .allTime)
        #expect(summary.mostUsedCamera == "EOS R6")
    }

    @Test func sensorFormatUsageMergesNullIntoUnknown() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let statisticsQueries = StatisticsQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", format: "Full Frame"),
            makeRecord(assetId: "a2", format: SensorFormat.unknown.rawValue),
            makeRecord(assetId: "a3", format: nil, status: .pendingICloud),
        ], cursorAssetId: nil)

        let formats = try statisticsQueries.sensorFormatUsage(scope: .allTime)
        #expect(formats.count == 2)
        let unknown = formats.first { $0.isUnknown }
        #expect(unknown?.name == SensorFormat.unknown.rawValue)
        #expect(unknown?.count == 2)
        #expect(formats.reduce(0) { $0 + $1.count } == 3)
    }

    @Test func undatedPhotosCountedAndExcludedFromScopedStats() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let statisticsQueries = StatisticsQueries(database: database)
        let now = Int(Date().timeIntervalSince1970)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", creation: now - 60),
            makeRecord(assetId: "a2", creation: nil),
            makeRecord(assetId: "a3", creation: nil),
        ], cursorAssetId: nil)

        #expect(try statisticsQueries.undatedCount() == 2)
        #expect(try statisticsQueries.totalPhotos(scope: .allTime) == 3)
        // NULL creationDate never matches a BETWEEN scope.
        #expect(try statisticsQueries.totalPhotos(scope: .custom((now - 3600)...now)) == 1)
    }

    @Test func gridItemsCompleteAndDeterministicWithTiedAndNullDates() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        // 10 rows sharing one creationDate + 3 rows without a date: ties
        // would make the display order nondeterministic without the
        // assetId tiebreaker.
        var records = (1...10).map { makeRecord(assetId: "tied\($0)", creation: 500) }
        records += (1...3).map { makeRecord(assetId: "null\($0)", creation: nil) }
        try metadataStore.saveBatch(records, cursorAssetId: nil)

        for sort in SortOption.allCases {
            let rows = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: sort)
            let seen = rows.map(\.assetId)
            #expect(seen.count == 13, "sort \(sort) dropped rows")
            #expect(Set(seen).count == 13, "sort \(sort) returned duplicates")
            // Deterministic: same query, same order.
            let again = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: sort)
            #expect(again.map(\.assetId) == seen, "sort \(sort) order unstable")
        }
        // NULLS LAST: undated rows always trail on date sorts.
        let newest = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: .dateTakenNewest)
        #expect(Set(newest.suffix(3).map(\.assetId)) == ["null1", "null2", "null3"])
    }

    @Test func gridItemsProjectionRoundTrip() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", iso: 3200, aperture: 2.8, shutter: 0.002, focal: 85, equivalent: 85, creation: 1_700_000_000),
        ], cursorAssetId: nil)

        let rows = try await libraryQueries.gridItems(matching: FilterCriteria.empty, sort: .default)
        let item = try #require(rows.first)
        #expect(item.assetId == "a1")
        #expect(item.creationDate == 1_700_000_000)
        #expect(item.iso == 3200)
        #expect(item.aperture == 2.8)
        #expect(item.shutterSpeedDisplay == MetadataFormatter.shutterSpeed(0.002))
        #expect(item.focalLength == 85)
        #expect(item.equivalentFocalLength == 85)
        let total = try libraryQueries.count(matching: FilterCriteria.empty)
        #expect(rows.count == total)
    }

    @Test func metadataByIdAndBatch() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6"),
            makeRecord(assetId: "a2", camera: "A6700"),
        ], cursorAssetId: nil)

        #expect(try libraryQueries.metadata(assetId: "a1")?.normalizedCameraModel == "EOS R6")
        #expect(try libraryQueries.metadata(assetId: "missing") == nil)

        let batch = try libraryQueries.metadata(assetIds: ["a1", "a2", "missing"])
        #expect(Set(batch.keys) == ["a1", "a2"])
        #expect(try libraryQueries.metadata(assetIds: []).isEmpty)
    }

    /// The lazy badge fill re-reads a tile's row on display: a fast-pass
    /// `pendingRead` row must come back non-final (no caching), and the
    /// upsert to `indexed` must be what the next read sees.
    @Test func metadataByIdSeesPendingToIndexedUpgrade() throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)

        try metadataStore.saveBatch(
            [makeRecord(assetId: "a1", status: .pendingRead)], cursorAssetId: nil
        )
        let pending = try libraryQueries.metadata(assetId: "a1")
        #expect(pending?.resolvedExifStatus == .pendingRead)
        #expect(GridBadgeCache.entry(for: pending) == nil)

        try metadataStore.saveBatch(
            [makeRecord(assetId: "a1", iso: 800, status: .indexed)], cursorAssetId: nil
        )
        let upgraded = try libraryQueries.metadata(assetId: "a1")
        #expect(upgraded?.resolvedExifStatus == .indexed)
        guard case .badge(let item)? = GridBadgeCache.entry(for: upgraded) else {
            Issue.record("expected .badge after upgrade")
            return
        }
        #expect(item.iso == 800)
    }

    @Test func everySortOrderEndsWithUniqueTiebreaker() {
        for sort in SortOption.allCases {
            #expect(LibraryQueries.orderClause(for: sort).hasSuffix("assetId ASC"))
        }
    }

    @Test func resolveUnknownCamerasRewritesOnlyCoveredModels() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        try store.saveBatch([
            makeRecord(assetId: "a1", camera: "ILCE-7M2", focal: 50, format: SensorFormat.unknown.rawValue),
            makeRecord(assetId: "a2", camera: "Mystery Cam", format: SensorFormat.unknown.rawValue),
        ], cursorAssetId: nil)

        let lookup = SensorLookup(records: [
            SensorCameraRecord(manufacturer: "Sony", model: "A7 II", sensorFormat: "Full Frame", cropFactor: 1.0, aliases: ["ILCE-7M2"])
        ])
        #expect(try store.resolveUnknownCameras(using: lookup) == 1)
        #expect(try store.unknownCameraModels() == ["Mystery Cam"])

        let resolved = try LibraryQueries(database: database).metadata(assetId: "a1")
        #expect(resolved?.sensorFormat == "Full Frame")
        #expect(resolved?.cropFactor == 1.0)
        #expect(resolved?.equivalentFocalLength == 50)
        // A second pass finds nothing left to do.
        #expect(try store.resolveUnknownCameras(using: lookup) == 0)
    }

    @Test func customMappingRoundTrip() throws {
        let database = try AppDatabase.makeEmpty()
        let store = MetadataStore(database: database)
        try store.saveCustomMapping(CustomCameraMapping(normalizedCameraModel: "Cam X", sensorFormat: "APS-C", cropFactor: 1.5))
        #expect(try store.customMappings().count == 1)
        try store.deleteAllCustomMappings()
        #expect(try store.customMappings().isEmpty)
    }

    // MARK: Smart album persistence + rule queries

    @Test func smartAlbumRulesSurvivePersistence() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SmartAlbumStore(database: database)

        let query = SmartAlbumQuery(matchMode: .any, rules: [
            SmartAlbumRule(field: .cameraBody, op: .contains, text: "R6"),
            SmartAlbumRule(field: .iso, op: .greaterThan, number: 1600),
        ])
        // Pure Codable round-trip (no GRDB) to isolate init(from:).
        let data = try JSONEncoder().encode(query)
        let back = try JSONDecoder().decode(SmartAlbumQuery.self, from: data)
        #expect(back.matchMode == .any)
        #expect(back.rules.count == 2)

        try store.upsert(SmartAlbum(id: "s1", name: "Test", query: query, createdAt: 1))

        let loaded = try #require(try store.fetchAllOrdered().first)
        #expect(loaded.query.matchMode == .any)
        #expect(loaded.query.rules.count == 2)
        #expect(loaded.query.rules.first?.text == "R6")
        #expect(loaded.query.rules.last?.number == 1600)
    }

    @Test func filterCriteriaMediaKindsSurviveJSONAndOlderJSONDecodes() throws {
        var criteria = FilterCriteria()
        criteria.mediaKinds = [.video]
        let data = try JSONEncoder().encode(criteria)
        #expect(try JSONDecoder().decode(FilterCriteria.self, from: data).mediaKinds == [.video])

        // A smart album saved before the field existed still decodes.
        let legacy = Data(#"{"favoritesOnly":true}"#.utf8)
        #expect(try JSONDecoder().decode(FilterCriteria.self, from: legacy).mediaKinds.isEmpty)
    }

    @Test func legacyCriteriaMigratesSingleMediaKindOnly() {
        var oneKind = FilterCriteria()
        oneKind.mediaKinds = [.video]
        let migrated = SmartAlbumQuery.migrating(oneKind)
        #expect(migrated.rules.map(\.field) == [.mediaType])
        #expect(migrated.rules.first?.text == MediaKind.video.rawValue)

        // Both kinds ANDed would match nothing, so they compile to no rule.
        var bothKinds = FilterCriteria()
        bothKinds.mediaKinds = Set(MediaKind.allCases)
        #expect(SmartAlbumQuery.migrating(bothKinds).rules.isEmpty)
    }

    @Test func smartAlbumQueryFiltersNotFullLibrary() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6", brand: "Canon", iso: 100),
            makeRecord(assetId: "a2", camera: "EOS R6", brand: "Canon", iso: 3200),
            makeRecord(assetId: "a3", camera: "A6700", brand: "Sony", iso: 3200),
        ], cursorAssetId: nil)

        let query = SmartAlbumQuery(matchMode: .all, rules: [
            SmartAlbumRule(field: .cameraBody, op: .contains, text: "R6"),
        ])
        #expect(try await libraryQueries.count(matching: query) == 2)
        let items = try await libraryQueries.gridItems(matching: query, sort: .default)
        #expect(items.map(\.assetId).sorted() == ["a1", "a2"])
    }

    @Test func filterSuggestionRepositoryCachesUntilForcedRefresh() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        let repository = FilterSuggestionCache(libraryQueries: libraryQueries)

        try metadataStore.saveBatch([
            makeRecord(assetId: "a1", camera: "EOS R6", brand: "Canon", iso: 100),
        ], cursorAssetId: nil)
        let first = await repository.load()
        #expect(first.brands == ["Canon"])
        #expect(first.bodies == ["EOS R6"])

        try metadataStore.saveBatch([
            makeRecord(assetId: "a2", camera: "A6700", brand: "Sony", iso: 100),
        ], cursorAssetId: nil)
        let cached = await repository.load()
        #expect(cached.brands == ["Canon"])

        let refreshed = await repository.load(forceRefresh: true)
        #expect(refreshed.brands == ["Canon", "Sony"])
        #expect(refreshed.bodies == ["A6700", "EOS R6"])
    }

    // MARK: Album filters (FS-06.09)

    /// AC-6: a smart album narrowed by the Filter menu is its saved query AND
    /// the quick filter — the saved query itself is untouched.
    @Test func smartAlbumQueryAndCriteria() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        var records: [PhotoMetadata] = []
        for index in 0..<20 {
            records.append(makeRecord(assetId: "high-\(index)", iso: 3200, favorite: index < 6))
        }
        for index in 0..<10 {
            records.append(makeRecord(assetId: "low-\(index)", iso: 100, favorite: true))
        }
        try metadataStore.saveBatch(records, cursorAssetId: nil)

        let highISO = SmartAlbumQuery(matchMode: .all, rules: [
            SmartAlbumRule(field: .iso, op: .greaterThan, number: 1599),
        ])
        var favorites = FilterCriteria()
        favorites.favoritesOnly = true

        #expect(try await libraryQueries.count(matchingAll: [.query(highISO)]) == 20)
        let narrowed = try await libraryQueries.gridItems(
            matchingAll: [.query(highISO), .criteria(favorites)],
            sort: .default
        )
        #expect(narrowed.count == 6)
        #expect(narrowed.allSatisfy { $0.assetId.hasPrefix("high-") })
        // An empty quick filter adds no condition.
        #expect(try await libraryQueries.count(matchingAll: [.query(highISO), .criteria(.empty)]) == 20)
    }

    /// AC-11: an album's Advanced Filter counts inside the album only, and an
    /// album of 20,000 ids still binds as one parameter.
    @Test func queryRestrictedToAssetIds() async throws {
        let database = try AppDatabase.makeEmpty()
        let metadataStore = MetadataStore(database: database)
        let libraryQueries = LibraryQueries(database: database)
        var records: [PhotoMetadata] = []
        for index in 0..<500 {
            records.append(makeRecord(assetId: "lib-\(index)", iso: 3200))
        }
        for index in 0..<32 {
            records.append(makeRecord(assetId: "album-\(index)", iso: index < 8 ? 3200 : 200))
        }
        try metadataStore.saveBatch(records, cursorAssetId: nil)

        let iso3200 = SmartAlbumQuery(matchMode: .all, rules: [
            SmartAlbumRule(field: .iso, op: .greaterThan, number: 3199),
        ])
        let albumIds = (0..<32).map { "album-\($0)" }
        #expect(try await libraryQueries.count(matchingAll: [.query(iso3200)]) == 508)
        #expect(try await libraryQueries.count(matchingAll: [.query(iso3200)], restrictedTo: albumIds) == 8)

        // 20,000 ids, most of them not in the index at all.
        let huge = albumIds + (0..<19_968).map { "missing-\($0)" }
        #expect(huge.count == 20_000)
        let rows = try await libraryQueries.gridItems(
            matchingAll: [.query(iso3200)],
            restrictedTo: huge,
            sort: .dateTakenNewest
        )
        #expect(rows.count == 8)
        // An empty id list matches nothing, not everything.
        #expect(try await libraryQueries.count(matchingAll: [], restrictedTo: []) == 0)
    }
}
