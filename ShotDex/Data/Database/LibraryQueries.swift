import Foundation
import GRDB

/// Read-side queries for the Library grid: filter, search, sort.
struct LibraryQueries: Sendable {
    let database: AppDatabase

    /// The whole filtered library as slim grid rows, in display sort order.
    /// No paging — the grid virtualizes rendering over the full list.
    /// Async so the (potentially 100k-row) decode runs on GRDB's reader
    /// pool, not the main thread. `limit` serves the Library first-paint
    /// slice; nil (the default) returns everything.
    func gridItems(
        matching criteria: FilterCriteria,
        sort: SortOption,
        limit: Int? = nil
    ) async throws -> [LibraryGridItem] {
        let (whereSQL, arguments) = Self.whereClause(for: criteria)
        let sql = """
            SELECT assetId, creationDate, mediaType, originalFilename,
                   iso, aperture, shutterSpeedDisplay,
                   focalLength, equivalentFocalLength, width, height, fileSize
            FROM photo_metadata
            \(whereSQL)
            ORDER BY \(Self.orderClause(for: sort))
            \(limit.map { "LIMIT \($0)" } ?? "")
            """
        return try await database.reader.read { db in
            try LibraryGridItem.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    /// Photos the subject scan found at least one face in, newest first.
    ///
    /// Faces, not people: Vision offers no public face-embedding request, so
    /// the app can say a photo has someone in it but never who, and never that
    /// two photos show the same person.
    func assetIdsWithFaces(limit: Int? = nil) async throws -> [String] {
        try await subjectAssetIds(column: "faceCount", limit: limit)
    }

    /// Photos the subject scan found a cat or a dog in, newest first.
    func assetIdsWithAnimals(limit: Int? = nil) async throws -> [String] {
        try await subjectAssetIds(column: "animalCount", limit: limit)
    }

    private func subjectAssetIds(column: String, limit: Int?) async throws -> [String] {
        try await database.reader.read { db in
            try String.fetchAll(db, sql: """
                SELECT p.assetId FROM photo_metadata p
                JOIN subject_scan s ON s.assetId = p.assetId
                WHERE s.\(column) > 0
                ORDER BY p.creationDate DESC
                \(limit.map { "LIMIT \($0)" } ?? "")
                """)
        }
    }

    /// How much space the library takes, summed from indexed file sizes.
    ///
    /// `knownCount` is how many rows actually carry a size: the fast index pass
    /// writes a row before the EXIF pass fills its bytes, so early on the total
    /// is a floor, and the caller prints it with a `~`.
    struct StorageTotals: Equatable, Sendable {
        var bytes: Int64
        var knownCount: Int
        var totalCount: Int
    }

    func storageTotals() async throws -> StorageTotals {
        try await database.reader.read { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT COALESCE(SUM(fileSize), 0) AS bytes,
                       COUNT(fileSize) AS known,
                       COUNT(*) AS total
                FROM photo_metadata
                """)
            return StorageTotals(
                bytes: row?["bytes"] ?? 0,
                knownCount: row?["known"] ?? 0,
                totalCount: row?["total"] ?? 0
            )
        }
    }

    /// Full row for the detail viewer / metadata panel, fetched on demand.
    func metadata(assetId: String) throws -> PhotoMetadata? {
        try database.reader.read { db in
            try PhotoMetadata.fetchOne(db, key: assetId)
        }
    }

    /// Batch full rows (Compare screen), keyed by asset id.
    func metadata(assetIds: [String]) throws -> [String: PhotoMetadata] {
        guard !assetIds.isEmpty else { return [:] }
        let rows = try database.reader.read { db in
            try PhotoMetadata.fetchAll(db, keys: assetIds)
        }
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.assetId, $0) })
    }

    /// Indexed byte total for a selection, plus how many of the ids had a known
    /// size. `knownCount < assetIds.count` means some assets aren't indexed yet
    /// (or carry no size) — the caller shows the sum as an estimate (`~`). Covers
    /// photos and videos alike; `photo_metadata` holds both.
    func fileSizeTotal(assetIds: [String]) async throws -> (bytes: Int64, knownCount: Int) {
        guard !assetIds.isEmpty else { return (0, 0) }
        let placeholders = Array(repeating: "?", count: assetIds.count).joined(separator: ", ")
        let sql = """
            SELECT COALESCE(SUM(fileSize), 0) AS bytes, COUNT(fileSize) AS known
            FROM photo_metadata
            WHERE assetId IN (\(placeholders))
            """
        return try await database.reader.read { db in
            let row = try Row.fetchOne(db, sql: sql, arguments: StatementArguments(assetIds))
            return (row?["bytes"] ?? 0, row?["known"] ?? 0)
        }
    }

    /// Number of photos matching the criteria (for the filter tokens bar).
    /// Files only in the cloud (FS-19.01b §4) as grid rows: the name and the
    /// file's date, nothing else — no EXIF until the user opens one. Only
    /// the unfiltered grid shows them; filters and Statistics never count
    /// them, because they read `photo_metadata`, which these have no row in.
    func cloudPlaceholderItems() async throws -> [LibraryGridItem] {
        try await database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT c.photoId, MIN(c.modifiedAt) AS modifiedAt, MIN(c.relativePath) AS relativePath
                FROM photo_copies c
                WHERE c.isCloudPlaceholder = 1 AND c.missingSince IS NULL AND c.isHidden = 0
                  AND NOT EXISTS (SELECT 1 FROM photo_metadata m WHERE m.assetId = c.photoId)
                GROUP BY c.photoId
                """).map { row in
                let path: String? = row["relativePath"]
                return LibraryGridItem(
                    assetId: row["photoId"], creationDate: row["modifiedAt"], mediaType: 1, // PHAssetMediaType.image
                    originalFilename: path.map { ($0 as NSString).lastPathComponent },
                    iso: nil, aperture: nil, shutterSpeedDisplay: nil, focalLength: nil, equivalentFocalLength: nil,
                    width: nil, height: nil, fileSize: nil)
            }
        }
    }

    /// Every photo with a live folder, drive or server copy — the rows a
    /// `.limited` Photos grant cannot hide, because they do not come from
    /// Photos.
    func assetIdsWithCopiesOutsidePhotos() async throws -> Set<String> {
        try await database.reader.read { db in
            Set(try String.fetchAll(db, sql: "SELECT DISTINCT photoId FROM photo_copies WHERE kind != 'photos' AND missingSince IS NULL"))
        }
    }

    /// True once any photo has a copy that is not a Photos asset — the grid
    /// can no longer be drawn from PhotoKit alone.
    func hasPhotosOutsidePhotos() throws -> Bool {
        try database.reader.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM photo_copies WHERE kind != 'photos' AND missingSince IS NULL)") ?? false
        }
    }

    /// Photos with a folder, drive or server copy, indexed (last read) since
    /// a date — that half of the Mac's Recently Added (FS-18.01 §2).
    func assetIdsOutsidePhotos(indexedSince date: Date) async throws -> [String] {
        try await database.reader.read { db in
            try String.fetchAll(db, sql: """
                SELECT assetId FROM photo_metadata
                WHERE indexedAt >= ?
                  AND assetId IN (SELECT photoId FROM photo_copies WHERE kind != 'photos' AND missingSince IS NULL)
                """, arguments: [Int64(date.timeIntervalSince1970)])
        }
    }

    /// On This Day (FS-06.07 §1, Mac FS-18.04 §1.1): photos taken on this
    /// month and day in earlier years — one indexed range per year, built by
    /// `OnThisDayWindows` in local time, never `strftime` on the column.
    func assetIdsOnThisDay(month: Int, day: Int, calendar userCalendar: Calendar = .current, now: Date = Date()) async throws -> [String] {
        // Years and Feb 29 in Gregorian — a Japanese era year or a Buddhist
        // year would break both — with the user's time zone for day bounds.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = userCalendar.timeZone
        let calendar = gregorian
        return try await database.reader.read { db in
            guard let earliest = try Int.fetchOne(db, sql: "SELECT MIN(creationDate) FROM photo_metadata") else { return [] }
            let earliestYear = calendar.component(.year, from: Date(timeIntervalSince1970: TimeInterval(earliest)))
            var components = calendar.dateComponents([.year], from: now)
            components.month = month
            components.day = day
            // Feb 29 asked in a year without one: windows of the leap years only.
            if month == 2, day == 29 { components.year = 2024 }
            guard let reference = calendar.date(from: components) else { return [] }
            let windows = OnThisDayWindows.windows(for: reference, earliestYear: earliestYear, calendar: calendar, now: now)
            guard !windows.isEmpty else { return [] }
            let ranges = windows.map { _ in "(creationDate >= ? AND creationDate < ?)" }.joined(separator: " OR ")
            let arguments = windows.flatMap { [Int64($0.start.timeIntervalSince1970), Int64($0.end.timeIntervalSince1970)] }
            return try String.fetchAll(db, sql: "SELECT assetId FROM photo_metadata WHERE \(ranges)",
                                       arguments: StatementArguments(arguments))
        }
    }

    /// The place most of each year's photos were taken, "Hanoi, Vietnam" —
    /// On This Day's section headers. Years whose photos have no resolved
    /// place are left out.
    func placesByYear(ids: [String], calendar: Calendar = .current) async throws -> [Int: String] {
        guard !ids.isEmpty else { return [:] }
        var tally: [Int: [String: Int]] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 900).map({ Array(ids[$0..<min($0 + 900, ids.count)]) }) {
            let rows: [(date: Int, name: String)] = try await database.reader.read { db in
                try Row.fetchAll(db, sql: """
                    SELECT creationDate, placeLocality, placeAdminArea, placeCountry FROM photo_metadata
                    WHERE assetId IN (\(Array(repeating: "?", count: chunk.count).joined(separator: ",")))
                      AND creationDate IS NOT NULL AND placeCountry IS NOT NULL
                    """, arguments: StatementArguments(chunk)).map { row in
                    let town: String? = row["placeLocality"] ?? row["placeAdminArea"]
                    let country: String = row["placeCountry"]
                    return (row["creationDate"], [town, country].compactMap { $0 }.joined(separator: ", "))
                }
            }
            for row in rows {
                let year = calendar.component(.year, from: Date(timeIntervalSince1970: TimeInterval(row.date)))
                tally[year, default: [:]][row.name, default: 0] += 1
            }
        }
        return tally.compactMapValues { names in names.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key }
    }

    /// The town most of each day's photos were taken in, the whole library
    /// at once — the iPad frame's day headers ("Monday, September 28 ·
    /// Kyoto", FS-21.02 §1). One read of the dated, placed rows; days are
    /// cut in the user's calendar, not SQLite's.
    func placesByDay(calendar: Calendar = .current) async throws -> [Date: String] {
        let rows: [(date: Date, place: String)] = try await database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT creationDate, COALESCE(placeLocality, placeAdminArea) AS town FROM photo_metadata
                WHERE creationDate IS NOT NULL AND COALESCE(placeLocality, placeAdminArea) IS NOT NULL
                  AND \(PhotoVisibility.condition)
                """).map { (Date(timeIntervalSince1970: TimeInterval($0["creationDate"] as Int)), $0["town"] as String) }
        }
        return FrameDayHeaders.topPlaces(rows, calendar: calendar)
    }

    /// The towns most of these photos were taken in, most first — an album's
    /// header ("Reykjavík, Vík, Höfn, Akureyri").
    func topPlaces(ids: [String], limit: Int) async throws -> [String] {
        guard !ids.isEmpty else { return [] }
        // One read, chunked inside: one snapshot, one hop.
        let tally: [String: Int] = try await database.reader.read { db in
            var tally: [String: Int] = [:]
            for start in stride(from: 0, to: ids.count, by: 900) {
                let chunk = Array(ids[start..<min(start + 900, ids.count)])
                for row in try Row.fetchAll(db, sql: """
                    SELECT COALESCE(placeLocality, placeAdminArea) AS town, COUNT(*) AS n FROM photo_metadata
                    WHERE assetId IN (\(databaseQuestionMarks(count: chunk.count))) AND COALESCE(placeLocality, placeAdminArea) IS NOT NULL
                    GROUP BY town
                    """, arguments: StatementArguments(chunk)) {
                    tally[row["town"], default: 0] += row["n"] as Int
                }
            }
            return tally
        }
        return tally.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }.prefix(limit).map(\.key)
    }

    func count(matching criteria: FilterCriteria) throws -> Int {
        let (whereSQL, arguments) = Self.whereClause(for: criteria)
        let sql = "SELECT COUNT(*) FROM photo_metadata \(whereSQL)"
        return try database.reader.read { db in
            try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
        }
    }

    // MARK: Smart-album rule queries

    /// Grid rows for a smart album's saved rule query (see `gridItems(matching
    /// criteria:)` — same SELECT, but the WHERE is compiled from rules with the
    /// album's `all`/`any` match mode).
    func gridItems(
        matching query: SmartAlbumQuery,
        sort: SortOption,
        limit: Int? = nil
    ) async throws -> [LibraryGridItem] {
        let (whereSQL, arguments) = Self.whereClause(for: query)
        let sql = """
            SELECT assetId, creationDate, mediaType, originalFilename,
                   iso, aperture, shutterSpeedDisplay,
                   focalLength, equivalentFocalLength, width, height, fileSize
            FROM photo_metadata
            \(whereSQL)
            ORDER BY \(Self.orderClause(for: sort))
            \(limit.map { "LIMIT \($0)" } ?? "")
            """
        return try await database.reader.read { db in
            try LibraryGridItem.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    /// Number of photos matching a smart album's rule query. GRDB performs the
    /// decode/read on its reader pool, so the surrounding Swift task can be
    /// cancelled/debounced without blocking the main actor.
    func count(matching query: SmartAlbumQuery) async throws -> Int {
        let (whereSQL, arguments) = Self.whereClause(for: query)
        let sql = "SELECT COUNT(*) FROM photo_metadata \(whereSQL)"
        return try await database.reader.read { db in
            try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
        }
    }

    // MARK: Combined filters (album screens, FS-06.09)

    /// One condition set for `gridItems(matchingAll:)`: quick-filter criteria
    /// or a rule query.
    enum IndexFilter: Sendable {
        case criteria(FilterCriteria)
        case query(SmartAlbumQuery)
    }

    /// Rows matching **every** filter (AND), optionally only among the given
    /// asset ids — how a smart album narrows its saved query by the Filter
    /// menu, and how an album's Advanced Filter stays inside the album.
    ///
    /// The ids travel as one JSON array read by `json_each`, not one `?` each:
    /// an album of 20,000 photos would blow SQLite's bound-parameter limit.
    func gridItems(
        matchingAll filters: [IndexFilter],
        restrictedTo assetIds: [String]? = nil,
        sort: SortOption
    ) async throws -> [LibraryGridItem] {
        let (whereSQL, arguments) = try Self.combinedWhere(filters, restrictedTo: assetIds)
        let sql = """
            SELECT assetId, creationDate, mediaType, originalFilename,
                   iso, aperture, shutterSpeedDisplay,
                   focalLength, equivalentFocalLength, width, height, fileSize
            FROM photo_metadata
            \(whereSQL)
            ORDER BY \(Self.orderClause(for: sort))
            """
        return try await database.reader.read { db in
            try LibraryGridItem.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    /// Count for `gridItems(matchingAll:restrictedTo:sort:)`.
    func count(
        matchingAll filters: [IndexFilter],
        restrictedTo assetIds: [String]? = nil
    ) async throws -> Int {
        let (whereSQL, arguments) = try Self.combinedWhere(filters, restrictedTo: assetIds)
        let sql = "SELECT COUNT(*) FROM photo_metadata \(whereSQL)"
        return try await database.reader.read { db in
            try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
        }
    }

    /// Photos ShotDex stitched into a panorama. They carry no system flag, so
    /// a Photos fetch can only find them by identifier.
    func stitchedPanoramaIds() async throws -> [String] {
        try await database.reader.read { db in
            try String.fetchAll(db, sql: "SELECT assetId FROM photo_metadata WHERE isPanorama = 1")
        }
    }

    /// PhotoKit ids the original check found with every original on this
    /// device — how an album's Photos fetch answers the Filter menu's
    /// "Original on This iPhone" (FS-06.10 §4). Sorted, so two reads of the
    /// same answer compare equal.
    func originalOnDeviceIds() async throws -> [String] {
        try await database.reader.read { db in
            try String.fetchAll(db, sql: "SELECT photoKitId FROM original_presence WHERE state = ? ORDER BY photoKitId",
                                arguments: [OriginalPresence.onDevice.rawValue])
        }
    }

    static func combinedWhere(
        _ filters: [IndexFilter],
        restrictedTo assetIds: [String]?
    ) throws -> (sql: String, arguments: StatementArguments) {
        var conditions: [String] = []
        var arguments = StatementArguments()
        for filter in filters {
            let (sql, filterArguments) = switch filter {
            case .criteria(let criteria): whereClause(for: criteria)
            case .query(let query): whereClause(for: query)
            }
            let condition = sql.hasPrefix("WHERE ") ? String(sql.dropFirst(6)) : sql
            guard !condition.isEmpty else { continue }
            conditions.append("(\(condition))")
            arguments += filterArguments
        }
        if let assetIds {
            let json = String(decoding: try JSONEncoder().encode(assetIds), as: UTF8.self)
            conditions.append("assetId IN (SELECT value FROM json_each(?))")
            arguments += [json]
        }
        conditions.append(PhotoVisibility.condition)
        let sql = "WHERE " + conditions.joined(separator: " AND ")
        return (sql, arguments)
    }

    /// Distinct normalized camera manufacturers, for the filter sheet.
    func distinctCameraBrands() throws -> [String] {
        try distinctValues(column: "normalizedCameraManufacturer")
    }

    /// Distinct normalized camera bodies, for the filter sheet and autosuggest.
    func distinctCameraBodies() throws -> [String] {
        try distinctValues(column: "normalizedCameraModel")
    }

    /// Distinct normalized lenses, for the filter sheet and autosuggest.
    func distinctLenses() throws -> [String] {
        try distinctValues(column: "normalizedLensModel")
    }

    /// Place names the library actually contains, most-photographed first — the
    /// display spelling, not the folded search text.
    ///
    /// Two jobs: autosuggest, and telling a search term apart from a camera name
    /// without guessing. "fukuoka" is a place because the library says so, so the
    /// parser never has to decide what a word looks like.
    func distinctPlaceTerms(limit: Int = 400) throws -> [String] {
        try database.reader.read { db in
            var seen = Set<String>()
            var terms: [String] = []
            // Locality first: it is what people type. Then the wider names, so a
            // country or prefecture still matches when no city was resolved.
            for column in ["placeLocality", "placeSubLocality", "placeAdminArea", "placeCountry"] {
                let rows = try String.fetchAll(
                    db,
                    sql: """
                        SELECT \(column) FROM photo_metadata
                        WHERE \(column) IS NOT NULL AND \(column) != ''
                        GROUP BY \(column) COLLATE NOCASE
                        ORDER BY COUNT(*) DESC
                        LIMIT ?
                        """,
                    arguments: [limit]
                )
                for row in rows where seen.insert(PlaceSearchText.normalized(row)).inserted {
                    terms.append(row)
                    if terms.count >= limit { return terms }
                }
            }
            return terms
        }
    }

    private func distinctValues(column: String) throws -> [String] {
        try database.reader.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT DISTINCT \(column) FROM photo_metadata
                    WHERE \(column) IS NOT NULL AND \(column) != ''
                    ORDER BY \(column) COLLATE NOCASE
                    """
            )
        }
    }

    // MARK: SQL construction

    static func whereClause(for criteria: FilterCriteria) -> (sql: String, arguments: StatementArguments) {
        var conditions: [String] = []
        var values: [DatabaseValueConvertible] = []

        func addSet(_ set: Set<String>, column: String) {
            guard !set.isEmpty else { return }
            let placeholders = Array(repeating: "?", count: set.count).joined(separator: ", ")
            conditions.append("\(column) IN (\(placeholders))")
            values.append(contentsOf: set.sorted())
        }

        func addRange(_ range: NumericRangeFilter, column: String) {
            if let lower = range.lowerBound {
                conditions.append("\(column) >= ?")
                values.append(lower)
            }
            if let upper = range.upperBound {
                conditions.append("\(column) <= ?")
                values.append(upper)
            }
        }

        // Free-typed contains-terms (smart albums): `LIKE %term%` across the
        // given columns, all terms ORed so any match includes the row.
        func addContains(_ terms: [String], columns: [String]) {
            let cleaned = terms
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !cleaned.isEmpty else { return }
            var ors: [String] = []
            for term in cleaned {
                for column in columns {
                    ors.append("\(column) LIKE ? COLLATE NOCASE")
                    values.append("%\(term)%")
                }
            }
            conditions.append("(" + ors.joined(separator: " OR ") + ")")
        }

        addSet(criteria.cameraBrands, column: "normalizedCameraManufacturer")
        addSet(criteria.cameraBodies, column: "normalizedCameraModel")
        addSet(criteria.lenses, column: "normalizedLensModel")
        addSet(Set(criteria.sensorFormats.map(\.rawValue)), column: "sensorFormat")

        addContains(criteria.cameraBrandTerms, columns: ["normalizedCameraManufacturer", "cameraManufacturer"])
        addContains(criteria.cameraBodyTerms, columns: ["normalizedCameraModel", "cameraModel"])
        addContains(criteria.lensTerms, columns: ["normalizedLensModel", "lensModel"])

        addRange(criteria.isoRange, column: "iso")
        addRange(criteria.shutterRange, column: "shutterSpeedSeconds")
        addRange(criteria.apertureRange, column: "aperture")

        let focalColumn = criteria.focalLengthMode == .equivalent
            ? "equivalentFocalLength"
            : "focalLength"
        addRange(criteria.focalRange, column: focalColumn)

        // A set holding every kind constrains nothing, so it is left out of the
        // SQL rather than expanded into an IN over all values.
        if !criteria.mediaKinds.isEmpty, criteria.mediaKinds.count < MediaKind.allCases.count {
            let stored = criteria.mediaKinds.map(\.storedValue).sorted()
            let placeholders = Array(repeating: "?", count: stored.count).joined(separator: ", ")
            conditions.append("mediaType IN (\(placeholders))")
            values.append(contentsOf: stored)
        }

        // Subtypes are bits in one mask, so "any of these" is an OR of ANDs.
        // Rows written before the column existed hold NULL and match nothing,
        // which is right: the index has not yet said what they are.
        //
        // Each kind writes its own test (`sqlTest`) because Panoramas is no
        // longer only a bit: a stitched panorama has `isPanorama` and no system
        // flag, and the filter has to find it (FS-14 §7).
        if !criteria.mediaSubtypes.isEmpty {
            let tests = criteria.mediaSubtypes
                .sorted { $0.bit < $1.bit }
                .map(\.sqlTest)
            conditions.append("(\(tests.joined(separator: " OR ")))")
        }

        if criteria.favoritesOnly {
            conditions.append("isFavorite = 1")
        }

        // The same positive match as the Original rule (FS-06.10 §3): only
        // photos the check found on this device; unchecked ones are left out.
        if criteria.originalOnDeviceOnly {
            let (sql, bound) = SmartAlbumSQLBuilder.originalClause(.onDevice)
            conditions.append(sql)
            values.append(contentsOf: bound)
        }

        if let rating = criteria.ratingFilter {
            conditions.append(PhotoMarksStore.ratingCondition(rating))
        }

        if let flags = PhotoMarksStore.flagCondition(criteria.flags) {
            conditions.append(flags)
        }

        if let month = criteria.captureMonth {
            let (sql, bounds) = month.creationDateCondition()
            conditions.append(sql)
            values.append(contentsOf: bounds.map { $0 as DatabaseValueConvertible })
        }

        if let hour = criteria.captureHour {
            conditions.append("creationDate IS NOT NULL AND \(CaptureCalendarSQL.hour) = ?")
            values.append(hour)
        }

        // Any source's copies, servers included: the set the Statistics
        // Source popup counts (FS-19.04 §5), not the smart album's server
        // rule, which asks whether a Photos item is also on the server.
        if let sourceId = criteria.sourceId {
            let (sql, bound) = SmartAlbumSQLBuilder.copyClause(sourceId: sourceId)
            conditions.append(sql)
            values.append(contentsOf: bound)
        }

        if let text = criteria.searchText, !text.isEmpty {
            let parsed = SearchParser.parse(text)

            if let iso = parsed.iso {
                conditions.append("iso = ?")
                values.append(iso)
            }
            if let aperture = parsed.aperture {
                conditions.append("aperture BETWEEN ? AND ?")
                values.append(contentsOf: [aperture - 0.05, aperture + 0.05])
            }
            if let shutter = parsed.shutterSeconds {
                conditions.append("shutterSpeedSeconds BETWEEN ? AND ?")
                values.append(contentsOf: [shutter * 0.9, shutter * 1.1])
            }
            if let focal = parsed.focalLength {
                conditions.append("(focalLength BETWEEN ? AND ? OR equivalentFocalLength BETWEEN ? AND ?)")
                values.append(contentsOf: [focal - 0.5, focal + 0.5, focal - 0.5, focal + 0.5])
            }
            if let format = parsed.sensorFormat {
                conditions.append("sensorFormat = ?")
                values.append(format.rawValue)
            }
            // Camera, lens, filename — and the Photos caption and keywords
            // (FS-02.07 §7), one shared definition with a search's leftovers.
            for term in parsed.freeTextTerms {
                let condition = SmartAlbumSQLBuilder.anyTextCondition(term: term)
                conditions.append(condition.sql)
                values.append(contentsOf: condition.values)
            }
            // Bare numbers OR into ISO / focal length / device names.
            for number in parsed.bareNumbers {
                conditions.append("""
                    (iso = ?
                     OR CAST(focalLength AS INTEGER) = ?
                     OR CAST(equivalentFocalLength AS INTEGER) = ?
                     OR cameraModel LIKE ? COLLATE NOCASE
                     OR lensModel LIKE ? COLLATE NOCASE
                     OR originalFilename LIKE ? COLLATE NOCASE)
                    """)
                let intValue = Int(number)
                let pattern = "%\(number == number.rounded() ? String(intValue) : String(number))%"
                values.append(contentsOf: [intValue, intValue, intValue, pattern, pattern, pattern] as [DatabaseValueConvertible])
            }
        }

        conditions.append(PhotoVisibility.condition)
        let sql = "WHERE " + conditions.joined(separator: " AND ")
        return (sql, StatementArguments(values))
    }

    /// Compiles a smart album's rule query into a WHERE clause. Delegates to
    /// the shared `SmartAlbumSQLBuilder` (also used by `StatisticsQueries`).
    static func whereClause(for query: SmartAlbumQuery) -> (sql: String, arguments: StatementArguments) {
        SmartAlbumSQLBuilder.whereClause(for: query)
    }

    /// Every clause ends with the `assetId` primary key so the ordering is
    /// total — ties would otherwise make the display order nondeterministic
    /// across reloads.
    static func orderClause(for sort: SortOption) -> String {
        let clause = switch sort {
        case .dateTakenNewest: "creationDate DESC NULLS LAST"
        case .dateTakenOldest: "creationDate ASC NULLS LAST"
        case .dateModifiedNewest: "modificationDate DESC NULLS LAST"
        case .dateModifiedOldest: "modificationDate ASC NULLS LAST"
        case .isoDescending: "iso DESC NULLS LAST, creationDate DESC NULLS LAST"
        case .isoAscending: "iso ASC NULLS LAST, creationDate DESC NULLS LAST"
        case .focalLengthDescending: "focalLength DESC NULLS LAST, creationDate DESC NULLS LAST"
        case .focalLengthAscending: "focalLength ASC NULLS LAST, creationDate DESC NULLS LAST"
        case .equivalentFocalLengthDescending: "equivalentFocalLength DESC NULLS LAST, creationDate DESC NULLS LAST"
        case .equivalentFocalLengthAscending: "equivalentFocalLength ASC NULLS LAST, creationDate DESC NULLS LAST"
        case .apertureAscending: "aperture ASC NULLS LAST, creationDate DESC NULLS LAST"
        case .apertureDescending: "aperture DESC NULLS LAST, creationDate DESC NULLS LAST"
        case .shutterSpeedFastest: "shutterSpeedSeconds ASC NULLS LAST, creationDate DESC NULLS LAST"
        case .shutterSpeedSlowest: "shutterSpeedSeconds DESC NULLS LAST, creationDate DESC NULLS LAST"
        case .fileSizeLargest: "fileSize DESC NULLS LAST, creationDate DESC NULLS LAST"
        case .fileSizeSmallest: "fileSize ASC NULLS LAST, creationDate DESC NULLS LAST"
        }
        return clause + ", assetId ASC"
    }
}
