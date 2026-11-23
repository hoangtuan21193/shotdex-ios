import Foundation
import GRDB
import Testing
@testable import ShotDex

/// FS-19.04 §5 — Statistics counts each photo once; the Source popup narrows.
@Suite struct StatisticsSourceTests {
    /// AC-71: photo A has copies on T7 and on NAS Home, photo B is only in
    /// Photos. All Sources counts 2, T7 counts 1, NAS Home counts 1 — the
    /// sources add up to more than All, as the footnote says.
    @Test func countsOncePerSource() throws {
        let database = try AppDatabase.makeEmpty()
        let sources = SourceStore(database: database)
        let t7 = try sources.addFolder(name: "T7", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true, kind: "drive")
        let nas = try sources.addServer(name: "NAS Home", connectionId: "C1")
        try database.writer.write { db in
            for (photo, copy, source, kind) in [("A", "A-t7", t7, "file"), ("A", "A-nas", nas, "server"), ("B", "B-photos", PhotoLibrarySource.id, "photos")] {
                try db.execute(sql: "INSERT OR IGNORE INTO photos (id, createdAt) VALUES (?, 1)", arguments: [photo])
                try db.execute(sql: "INSERT OR IGNORE INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, cameraModel) VALUES (?, 1, 0, 1, 'indexed', 'ILCE-7M4')",
                               arguments: [photo])
                try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey) VALUES (?, ?, ?, ?, ?, ?, ?)",
                               arguments: [copy, photo, source, kind, kind == "photos" ? photo : nil, kind == "photos" ? nil : "A.ARW",
                                           kind == "photos" ? nil : "a.arw"])
            }
        }
        let all = StatisticsQueries(database: database)
        #expect(try all.totalPhotos(scope: .allTime) == 2)
        #expect(try StatisticsQueries(database: database, sourceId: t7).totalPhotos(scope: .allTime) == 1)
        #expect(try StatisticsQueries(database: database, sourceId: nas).totalPhotos(scope: .allTime) == 1)
        #expect(try StatisticsQueries(database: database, sourceId: PhotoLibrarySource.id).totalPhotos(scope: .allTime) == 1)
        let t7Cameras = try StatisticsQueries(database: database, sourceId: t7).usage(groupedBy: "cameraModel", scope: .allTime)
        #expect(t7Cameras.map(\.count) == [1])
        #expect(StatisticsQueries.sourceFootnote == "Each photo counted once across sources")
    }

    /// AC-71: the Insights card follows the popup too — its sentences under
    /// T7 are about T7's photos, and a hidden photo is in none of them.
    @Test func insightsFollowPopup() throws {
        let database = try AppDatabase.makeEmpty()
        let t7 = try SourceStore(database: database).addFolder(name: "T7", bookmark: Data(), includesSubfolders: true,
                                                              pairsRawAndJpeg: true, kind: "drive")
        try database.writer.write { db in
            for (photo, source, kind) in [("A", t7, "file"), ("B", PhotoLibrarySource.id, "photos"), ("C", PhotoLibrarySource.id, "photos")] {
                try db.execute(sql: "INSERT INTO photos (id, createdAt) VALUES (?, 1)", arguments: [photo])
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, normalizedCameraModel, normalizedLensModel, equivalentFocalLength, focalLength) VALUES (?, 1, 0, 1, 'indexed', 'Sony A7 IV', 'FE 35mm F1.8', 35, 35)",
                               arguments: [photo])
                try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey) VALUES (?, ?, ?, ?, ?, ?, ?)",
                               arguments: [photo + "-copy", photo, source, kind, kind == "photos" ? photo : nil,
                                           kind == "photos" ? nil : photo + ".ARW", kind == "photos" ? nil : photo.lowercased() + ".arw"])
            }
        }
        #expect(try StatisticsQueries(database: database).insightInputs().photosWithCamera == 3)
        #expect(try StatisticsQueries(database: database, sourceId: t7).insightInputs().photosWithCamera == 1)
        #expect(try StatisticsQueries(database: database, sourceId: t7).insightInputs().equivalentFocalCounts[35] == 1)
        #expect(try StatisticsQueries(database: database).insightInputs().photosWithCameraAndLens == 3)
        try HiddenCopyStore(database: database).hide(photoIds: ["B"])
        #expect(try StatisticsQueries(database: database).insightInputs().photosWithCamera == 2)
        #expect(try StatisticsQueries(database: database).insightInputs().photosWithCameraAndLens == 2)
        #expect(try StatisticsQueries(database: database).insightInputs().actualFocalCount == 2)
    }

    /// AC-55: a card whose condition says Source = Photos Library keeps
    /// counting Photos Library under the popup's T7; a card with no Source
    /// condition follows the popup.
    @Test func cardConditionWinsOverPopup() throws {
        let database = try AppDatabase.makeEmpty()
        let t7 = try SourceStore(database: database).addFolder(name: "T7", bookmark: Data(), includesSubfolders: true,
                                                              pairsRawAndJpeg: true, kind: "drive")
        try database.writer.write { db in
            for (photo, source, kind) in [("A", t7, "file"), ("B", t7, "file"), ("C", PhotoLibrarySource.id, "photos")] {
                try db.execute(sql: "INSERT INTO photos (id, createdAt) VALUES (?, 1)", arguments: [photo])
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, cameraModel, normalizedCameraModel, creationDate) VALUES (?, 1, 0, 1, 'indexed', 'ILCE-7M4', 'Sony A7 IV', 1700000000)",
                               arguments: [photo])
                try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey) VALUES (?, ?, ?, ?, ?, ?, ?)",
                               arguments: [photo + "-copy", photo, source, kind, kind == "photos" ? photo : nil,
                                           kind == "photos" ? nil : photo + ".ARW", kind == "photos" ? nil : photo.lowercased() + ".arw"])
            }
        }
        let popupT7 = StatisticsQueries(database: database, sourceId: t7)
        var pinned = ChartSpec(title: "Photos by Year", kind: .bar, dimension: .cameraBody)
        pinned.filter = SmartAlbumQuery(rules: [SmartAlbumRule(field: .source, op: .isExactly, text: PhotoLibrarySource.id)])
        let open = ChartSpec(title: "Photos by Camera", kind: .bar, dimension: .cameraBody)

        #expect(try popupT7.chartData(for: pinned, scope: .allTime).filter { !$0.isUnknown }.map(\.value) == [1])
        #expect(try popupT7.chartData(for: open, scope: .allTime).filter { !$0.isUnknown }.map(\.value) == [2])
        #expect(pinned.filter.pinnedSourceId == PhotoLibrarySource.id)
        #expect(open.filter.pinnedSourceId == nil)
    }
}

/// Board `MAC_StatisticsCamera`: one camera's header and tiles, read in one
/// pass; the Source popup narrows it like every card.
@Suite struct CameraProfileTests {
    @Test func profileOfOneCamera() throws {
        let database = try AppDatabase.makeEmpty()
        let t7 = try SourceStore(database: database).addFolder(name: "T7", bookmark: Data(), includesSubfolders: true,
                                                              pairsRawAndJpeg: true, kind: "drive")
        let rows: [(id: String, model: String, lens: String?, favorite: Int, date: Int, source: String)] = [
            ("A", "Canon EOS R6 Mark II", "RF 24-70mm", 1, 1_673_700_000, t7),
            ("B", "Canon EOS R6 Mark II", "RF 85mm", 0, 1_791_000_000, t7),
            ("C", "Canon EOS R6 Mark II", nil, 0, 1_700_000_000, PhotoLibrarySource.id),
            ("D", "ILCE-7M4", "FE 24mm", 1, 1_700_000_000, PhotoLibrarySource.id),
        ]
        try database.writer.write { db in
            for row in rows {
                let kind = row.source == t7 ? "file" : "photos"
                try db.execute(sql: "INSERT INTO photos (id, createdAt) VALUES (?, 1)", arguments: [row.id])
                try db.execute(sql: """
                    INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, cameraModel, normalizedCameraModel,
                        normalizedCameraManufacturer, normalizedLensModel, sensorFormat, cropFactor, creationDate)
                    VALUES (?, 1, ?, 1, 'indexed', ?, ?, 'Canon', ?, 'Full Frame', 1.0, ?)
                    """, arguments: [row.id, row.favorite, row.model, row.model, row.lens, row.date])
                try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey) VALUES (?, ?, ?, ?, ?, ?, ?)",
                               arguments: [row.id + "-copy", row.id, row.source, kind, kind == "photos" ? row.id : nil,
                                           kind == "photos" ? nil : row.id + ".CR3", kind == "photos" ? nil : row.id.lowercased() + ".cr3"])
            }
        }
        let profile = try StatisticsQueries(database: database).cameraProfile(model: "Canon EOS R6 Mark II")
        #expect(profile.photos == 3)
        #expect(profile.favorites == 1)
        #expect(profile.lenses == 2)
        #expect(profile.brand == "Canon")
        #expect(profile.sensorFormat == .fullFrame)
        #expect(profile.cropFactor == 1.0)
        #expect(profile.firstPhoto == Date(timeIntervalSince1970: 1_673_700_000))
        #expect(profile.latestPhoto == Date(timeIntervalSince1970: 1_791_000_000))
        let onT7 = try StatisticsQueries(database: database, sourceId: t7).cameraProfile(model: "Canon EOS R6 Mark II")
        #expect(onT7.photos == 2)
        #expect(try StatisticsQueries(database: database).cameraProfile(model: "Nikon Z8").photos == 0)
    }
}

/// Row 24e3 (FS-19.04 §5, AC-71): the iOS Library's Source ▸ filter holds
/// the photos the Statistics Source popup counts, so a drill under one
/// source opens exactly the photos the card counted.
@Suite struct LibrarySourceFilterTests {
    /// Photo A: copies on T7 and on NAS Home. B: only in Photos. C: on T7,
    /// but its file is missing. D: on T7, hidden.
    private func library() throws -> (database: AppDatabase, t7: String, nas: String) {
        let database = try AppDatabase.makeEmpty()
        let sources = SourceStore(database: database)
        // Added a minute apart, NAS first: `choices` keeps that order.
        let nas = try sources.addServer(name: "NAS Home", connectionId: "C1", at: Date(timeIntervalSince1970: 1_800_000_000))
        let t7 = try sources.addFolder(name: "T7", bookmark: Data(), includesSubfolders: true, pairsRawAndJpeg: true, kind: "drive",
                                       at: Date(timeIntervalSince1970: 1_800_000_060))
        try database.writer.write { db in
            let rows: [(String, String, String, String, String)] = [
                ("A", "A-t7", t7, "file", "Sony A7 IV"), ("A", "A-nas", nas, "server", "Sony A7 IV"),
                ("B", "B-photos", PhotoLibrarySource.id, "photos", "Sony A7 IV"),
                ("C", "C-t7", t7, "file", "Canon EOS R6"), ("D", "D-t7", t7, "file", "Sony A7 IV"),
                ("E", "E-t7", t7, "file", "Fujifilm X-T5"),
            ]
            for (photo, copy, source, kind, camera) in rows {
                try db.execute(sql: "INSERT OR IGNORE INTO photos (id, createdAt) VALUES (?, 1)", arguments: [photo])
                try db.execute(sql: """
                    INSERT OR IGNORE INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, cameraModel, normalizedCameraModel)
                    VALUES (?, 1, 0, 1, 'indexed', ?, ?)
                    """, arguments: [photo, camera, camera])
                try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey) VALUES (?, ?, ?, ?, ?, ?, ?)",
                               arguments: [copy, photo, source, kind, kind == "photos" ? photo : nil, kind == "photos" ? nil : photo + ".ARW",
                                           kind == "photos" ? nil : photo.lowercased() + ".arw"])
            }
            try db.execute(sql: "UPDATE photo_copies SET missingSince = 1 WHERE id = 'C-t7'")
            try db.execute(sql: "UPDATE photo_copies SET isHidden = 1 WHERE id = 'D-t7'")
            try db.execute(sql: "UPDATE photo_metadata SET isFavorite = 1 WHERE assetId = 'B'")
        }
        return (database, t7, nas)
    }

    private func ids(_ database: AppDatabase, _ criteria: FilterCriteria) async throws -> [String] {
        try await LibraryQueries(database: database).gridItems(matching: criteria, sort: .dateTakenNewest).map(\.assetId).sorted()
    }

    /// Every source, and All Sources: the grid holds what the popup counts
    /// — servers included, a missing or hidden copy left out.
    @Test func gridMatchesPopupPerSource() async throws {
        let (database, t7, nas) = try library()
        for sourceId in [nil, t7, nas, PhotoLibrarySource.id] as [String?] {
            var criteria = FilterCriteria()
            criteria.sourceId = sourceId
            let grid = try await ids(database, criteria)
            let counted = try StatisticsQueries(database: database, sourceId: sourceId).totalPhotos(scope: .allTime)
            #expect(grid.count == counted, "source \(sourceId ?? "all")")
        }
        var onT7 = FilterCriteria()
        onT7.sourceId = t7
        #expect(try await ids(database, onT7) == ["A", "E"])
        onT7.sourceId = nas
        #expect(try await ids(database, onT7) == ["A"])
        onT7.sourceId = PhotoLibrarySource.id
        #expect(try await ids(database, onT7) == ["B"])
    }

    /// A chart bar drilled under T7: the bar's filter and the source both
    /// hold — the grid is the bar's count, not the whole library's.
    @MainActor @Test func drillCarriesThePopup() async throws {
        let (database, t7, _) = try library()
        let dependencies = AppDependencies.preview()
        let model = StatisticsModel(dependencies: dependencies)
        var bar = FilterCriteria()
        bar.cameraBodies = ["Sony A7 IV"]
        #expect(model.libraryFilter(bar).sourceId == nil)
        model.sourceId = t7
        let drilled = model.libraryFilter(bar)
        #expect(drilled.sourceId == t7)
        #expect(drilled.cameraBodies == ["Sony A7 IV"])
        #expect(try await ids(database, drilled) == ["A"])
        bar.sourceId = nil
        #expect(try await ids(database, bar) == ["A", "B"])
    }

    /// The condition counts as a filter, survives the stored JSON, and an
    /// empty id is no condition rather than one that matches nothing.
    @Test func criteriaCarriesSource() throws {
        var criteria = FilterCriteria()
        #expect(criteria.isEmpty)
        criteria.sourceId = "T7"
        #expect(!criteria.isEmpty)
        #expect(criteria.activeConditionCount == 1)
        let decoded = try JSONDecoder().decode(FilterCriteria.self, from: JSONEncoder().encode(criteria))
        #expect(decoded.sourceId == "T7")
        let blank = try JSONDecoder().decode(FilterCriteria.self, from: Data(#"{"sourceId":""}"#.utf8))
        #expect(blank.sourceId == nil)
        #expect(blank.isEmpty)
        #expect(AlbumFilterPredicate.needsIndex(criteria))
        let rules = SmartAlbumQuery.migrating(criteria).rules
        #expect(rules.map(\.field) == [.source])
        #expect(rules.first?.op == .isExactly)
        #expect(rules.first?.text == "T7")
    }

    /// The chip names the source, comes first, and removing it clears only
    /// the source.
    @Test func chipNamesTheSource() {
        var criteria = FilterCriteria()
        criteria.sourceId = "T7"
        criteria.favoritesOnly = true
        let tokens = ActiveFilterToken.tokens(for: criteria, sourceNames: ["T7": "T7 RAW Archive"])
        #expect(tokens.map(\.id) == ["source", "favorite"])
        #expect(tokens[0].label == "T7 RAW Archive")
        #expect(tokens[0].field == "Source")
        var cleared = criteria
        tokens[0].clear(&cleared)
        #expect(cleared.sourceId == nil)
        #expect(cleared.favoritesOnly)
        #expect(ActiveFilterToken.tokens(for: criteria).first?.label == "Source")
    }

    /// Source ▸ lists Photos Library first, then the rest as added.
    @Test func choicesPutPhotosFirst() throws {
        let (database, t7, nas) = try library()
        let choices = try SourceStore(database: database).choices()
        #expect(choices.map(\.id) == [PhotoLibrarySource.id, nas, t7])
        #expect(choices.map(\.name) == ["Photos Library", "NAS Home", "T7"])
    }

    /// The Library drops a chosen source that is gone instead of holding
    /// the grid empty.
    @MainActor @Test func goneSourceLeavesTheFilter() throws {
        let dependencies = AppDependencies.preview()
        let model = LibraryModel(dependencies: dependencies)
        model.refreshSourceChoices()
        #expect(!model.sourceChoices.isEmpty)
        var kept = FilterCriteria()
        kept.sourceId = PhotoLibrarySource.id
        model.criteria = kept
        model.refreshSourceChoices()
        #expect(model.criteria.sourceId == PhotoLibrarySource.id)
        var criteria = FilterCriteria()
        criteria.sourceId = "gone"
        criteria.favoritesOnly = true
        model.criteria = criteria
        model.refreshSourceChoices()
        #expect(model.criteria.sourceId == nil)
        #expect(model.criteria.favoritesOnly)
    }

    /// The toast after Add to Collection says how many and where.
    @Test func addedToast() {
        let english = Locale(identifier: "en_US")
        #expect(AddToCollectionSheet.addedBanner(count: 3, album: "Kyoto", locale: english) == "Added 3 photos to “Kyoto”")
        #expect(AddToCollectionSheet.addedBanner(count: 1, album: "Kyoto", locale: english) == "Added 1 photo to “Kyoto”")
        #expect(AddToCollectionSheet.addedBanner(count: 2, album: nil, locale: english) == "Added 2 photos to the album")
        #expect(AddToCollectionSheet.addedBanner(count: 1, album: "", locale: english) == "Added 1 photo to the album")
        #expect(AddToCollectionSheet.addedBanner(count: 0, album: "Kyoto", locale: english) == "These photos are already in the album.")
    }

    /// Re-adding photos to a ShotDex album counts only the new ones — what
    /// the toast says.
    @Test func addNewCountsOnlyNewMembers() throws {
        let (database, _, _) = try library()
        let store = ShotDexAlbumStore(database: database)
        let album = try store.create(name: "Kyoto", adding: ["A"])
        #expect(try store.addNew(photoIds: ["A", "B"], to: album) == ["B"])
        #expect(try store.addNew(photoIds: ["A", "B"], to: album).isEmpty)
    }

    /// The source narrows inside every other condition — favorites, a
    /// search — and the grid stays the popup's count with them.
    @Test func sourceCombinesWithOtherConditions() async throws {
        let (database, t7, _) = try library()
        var favorites = FilterCriteria()
        favorites.favoritesOnly = true
        favorites.sourceId = PhotoLibrarySource.id
        #expect(try await ids(database, favorites) == ["B"])
        favorites.sourceId = t7
        #expect(try await ids(database, favorites).isEmpty)
        var search = FilterCriteria()
        search.searchText = "Sony"
        search.sourceId = t7
        #expect(try await ids(database, search) == ["A"])
        search.sourceId = nil
        #expect(try await ids(database, search) == ["A", "B"])
    }

    /// A drive set to hide its photos while unplugged: its photos leave the
    /// grid and the popup's count together.
    @Test func unpluggedHiddenDriveAgrees() async throws {
        let (database, t7, _) = try library()
        var criteria = FilterCriteria()
        criteria.sourceId = t7
        #expect(try await ids(database, criteria) == ["A", "E"])
        #expect(try StatisticsQueries(database: database, sourceId: t7).totalPhotos(scope: .allTime) == 2)
        try SourceStore(database: database).setWhenUnplugged(.hidePhotos, sourceId: t7)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE photo_copies SET isOnline = 0 WHERE sourceId = ?", arguments: [t7])
        }
        let grid = try await ids(database, criteria)
        #expect(grid.count == (try StatisticsQueries(database: database, sourceId: t7).totalPhotos(scope: .allTime)))
        // E leaves with the drive; A has a NAS copy too, so it stays visible
        // — and so stays on T7.
        #expect(grid == ["A"])
    }

    /// Documents the known split: saved as a smart album, a *server* source
    /// becomes the narrower Also-on-Server rule — Photos items with every
    /// file matched on the server — so A (a server file, no Photos copy)
    /// is in the filter and not in the rule.
    @Test func serverSourceRuleIsNarrower() async throws {
        let (database, _, nas) = try library()
        var criteria = FilterCriteria()
        criteria.sourceId = nas
        #expect(try await ids(database, criteria) == ["A"])
        let rule = SmartAlbumQuery.migrating(criteria)
        #expect(try await LibraryQueries(database: database).count(matching: rule) == 0)
    }
}
