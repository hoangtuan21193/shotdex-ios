import Foundation
import GRDB

/// Compiles a `SmartAlbumQuery` (match mode + rules) into a SQL predicate over
/// `photo_metadata`. Shared by `LibraryQueries` (smart-album grid/count) and
/// `StatisticsQueries` (chart filters) so the two stay in exact sync.
///
/// All column names come from closed `switch`es keyed by `RuleField` — never
/// from user text — so string-built SQL here carries no injection surface.
/// Only bound values (`?` placeholders) originate from user input.
/// The `PHAssetMediaSubtype` bits `PhotoMediaSubtype` does not name, by value
/// so the builder needs no Photos import.
enum PHAssetMediaSubtypeBit: Int {
    case spatial = 1024          // 1 << 10, PHAssetMediaSubtypeSpatialMedia
    case screenRecording = 524_288 // 1 << 19, PHAssetMediaSubtypeVideoScreenRecording
}

enum SmartAlbumSQLBuilder {
    /// The rules joined by `AND` (match all) / `OR` (match any), **without** a
    /// leading `WHERE`. An `.any` join with more than one clause is wrapped in
    /// parentheses so an outer `AND` (date scope, NOT-NULL guards) can't bind
    /// across the inner `OR`. Empty when the query has no compilable rule.
    static func predicate(for query: SmartAlbumQuery) -> (sql: String, values: [DatabaseValueConvertible]) {
        var clauses: [String] = []
        var values: [DatabaseValueConvertible] = []
        for rule in query.validRules {
            guard let compiled = clause(for: rule) else { continue }
            clauses.append(compiled.sql)
            values.append(contentsOf: compiled.values)
        }
        // A nested group is one more condition, in parentheses (FS-06.08 §2b).
        for group in query.validGroups {
            let inner = predicate(for: SmartAlbumQuery(matchMode: group.matchMode, rules: group.rules))
            // Terms that fold to nothing: the group matches no photo rather
            // than vanish (a group-only album would become the library).
            clauses.append(inner.sql.isEmpty ? "0" : "(\(inner.sql))")
            values.append(contentsOf: inner.values)
        }
        guard !clauses.isEmpty else { return ("", []) }

        let joiner = query.matchMode == .all ? " AND " : " OR "
        let joined = clauses.joined(separator: joiner)
        let sql = (clauses.count > 1 && query.matchMode == .any) ? "(\(joined))" : joined
        return (sql, values)
    }

    /// The predicate as a full `WHERE …` clause (empty → no WHERE).
    static func whereClause(for query: SmartAlbumQuery) -> (sql: String, arguments: StatementArguments) {
        let (sql, values) = predicate(for: query)
        guard !sql.isEmpty else { return ("WHERE " + PhotoVisibility.condition, StatementArguments()) }
        return ("WHERE (" + sql + ") AND " + PhotoVisibility.condition, StatementArguments(values))
    }

    /// SQL + bound values for a single rule, or nil if it carries nothing to
    /// compile. NULL columns are wrapped in `COALESCE` for the negating
    /// operators so a missing value still satisfies "does not contain" / "is
    /// not" (and behaves under `OR` in match-any albums).
    static func clause(for rule: SmartAlbumRule) -> (sql: String, values: [DatabaseValueConvertible])? {
        switch rule.field.kind {
        case .text where rule.field == .place:
            return placeClause(rule.op, term: rule.text)

        case .text where rule.field == .anyText:
            return anyTextClause(rule.op, term: rule.text)

        case .text:
            return textClause(rule.op, term: rule.text, columns: textColumns(rule.field))

        case .choice:
            switch rule.field {
            case .sensorFormat:
                let value = rule.text
                switch rule.op {
                case .isExactly: return ("sensorFormat = ?", [value])
                case .isNot: return ("COALESCE(sensorFormat, '') <> ?", [value])
                default: return nil
                }
            case .mediaType:
                // `mediaType` is NOT NULL, so `isNot` needs no COALESCE guard.
                guard let kind = MediaKind(rawValue: rule.text) else { return nil }
                switch rule.op {
                case .isExactly: return ("mediaType = ?", [kind.storedValue])
                case .isNot: return ("mediaType <> ?", [kind.storedValue])
                default: return nil
                }
            case .fileType:
                guard let type = PhotoFileType(rawValue: rule.text) else { return nil }
                let patterns = type.extensions.map { "%.\($0)" }
                let values = patterns.map { $0 as DatabaseValueConvertible }
                switch rule.op {
                case .isExactly:
                    let ors = patterns.map { _ in "originalFilename LIKE ? COLLATE NOCASE" }
                    return ("(" + ors.joined(separator: " OR ") + ")", values)
                case .isNot:
                    let ands = patterns.map { _ in "COALESCE(originalFilename, '') NOT LIKE ? COLLATE NOCASE" }
                    return ("(" + ands.joined(separator: " AND ") + ")", values)
                default: return nil
                }
            case .flag:
                guard let value = SmartAlbumFlagValue(rawValue: rule.text) else { return nil }
                let matching = switch value {
                case .pick: PhotoMarksStore.flagCondition([.picks])
                case .reject: PhotoMarksStore.flagCondition([.rejected])
                case .unflagged: PhotoMarksStore.flagCondition([.unflagged])
                }
                guard let matching else { return nil }
                switch rule.op {
                case .isExactly: return (matching, [])
                case .isNot: return ("NOT \(matching)", [])
                default: return nil
                }
            case .source:
                guard !rule.text.isEmpty else { return nil }
                return sourceClause(rule)
            case .photoKind:
                guard let kind = PhotoKind(rawValue: rule.text) else { return nil }
                switch rule.op {
                case .isExactly: return photoKindClause(kind, is: true)
                case .isNot: return photoKindClause(kind, is: false)
                default: return nil
                }
            case .monthOfYear, .season, .dayOfWeek, .hourOfDay:
                // FS-01.03c §5: local-time calendar facts of the capture date.
                // Undated photos match neither *is* nor *is not*.
                let condition: (String, [Int])? = switch rule.field {
                case .monthOfYear: CaptureMonthOfYear(value: rule.text)?.sql
                case .season: CaptureSeason(rawValue: rule.text)?.sql
                case .hourOfDay: CaptureHour.hour(rule.text).map(CaptureHour.sql)
                default: CaptureWeekday(rawValue: rule.text)?.sql
                }
                guard let (sql, values) = condition else { return nil }
                let bound = values.map { $0 as DatabaseValueConvertible }
                switch rule.op {
                case .isExactly: return ("(creationDate IS NOT NULL AND \(sql))", bound)
                case .isNot: return ("(creationDate IS NOT NULL AND NOT \(sql))", bound)
                default: return nil
                }
            case .original:
                guard let value = OriginalPresence(rawValue: rule.text) else { return nil }
                switch rule.op {
                case .isExactly: return originalClause(value)
                case .isNot: return originalClause(value == .onDevice ? .iCloudOnly : .onDevice)
                default: return nil
                }
            default:
                return nil
            }

        case .rating:
            guard let stars = rule.number.map({ Int($0.rounded()) }) else { return nil }
            switch rule.op {
            case .equalTo: return (PhotoMarksStore.ratingSQL(comparison: "=", stars: stars), [])
            case .atLeast: return (PhotoMarksStore.ratingSQL(comparison: ">=", stars: stars), [])
            case .atMost: return (PhotoMarksStore.ratingSQL(comparison: "<=", stars: stars), [])
            default: return nil
            }

        case .number:
            guard let value = rule.number else { return nil }
            let column = numberColumn(rule.field, focalMode: rule.focalMode)
            switch rule.op {
            case .equalTo: return ("\(column) = ?", [value])
            case .greaterThan: return ("\(column) > ?", [value])
            case .lessThan: return ("\(column) < ?", [value])
            case .inRange:
                guard let upper = rule.numberUpper else { return nil }
                let (lo, hi) = value <= upper ? (value, upper) : (upper, value)
                return ("\(column) BETWEEN ? AND ?", [lo, hi])
            default: return nil
            }

        case .date:
            switch rule.op {
            case .on:
                // Match every photo captured on the picked calendar day:
                // [startOfDay, startOfNextDay). Calendar handles DST-length days.
                guard let epoch = rule.number else { return nil }
                let calendar = Calendar.current
                let start = calendar.startOfDay(for: Date(timeIntervalSince1970: epoch))
                let end = calendar.date(byAdding: .day, value: 1, to: start)
                    ?? start.addingTimeInterval(86_400)
                return ("creationDate >= ? AND creationDate < ?",
                        [Int(start.timeIntervalSince1970), Int(end.timeIntervalSince1970)])
            case .inMonth:
                // The whole calendar month around the stored mid-month instant,
                // [first day 00:00, first day of next month 00:00) local time.
                guard let epoch = rule.number else { return nil }
                let month = CaptureMonth(containing: Date(timeIntervalSince1970: epoch))
                let (sql, bounds) = month.creationDateCondition()
                return (sql, bounds.map { $0 as DatabaseValueConvertible })
            case .inLastDays, .notInLast:
                // Calendar units on the local calendar (FS-06.08 §3c): the
                // cutoff is computed each time the query compiles, so the
                // album keeps moving with the clock.
                guard let count = rule.number, count > 0 else { return nil }
                let cutoff = Int((rule.unit ?? .days).cutoff(count: Int(count.rounded())).timeIntervalSince1970)
                return rule.op == .inLastDays
                    ? ("creationDate >= ?", [cutoff])
                    : ("creationDate < ?", [cutoff])
            case .before:
                guard let epoch = rule.number else { return nil }
                return ("creationDate < ?", [Int(epoch)])
            case .after:
                guard let epoch = rule.number else { return nil }
                return ("creationDate > ?", [Int(epoch)])
            case .inRange:
                guard let lower = rule.number, let upper = rule.numberUpper else { return nil }
                let (lo, hi) = lower <= upper ? (lower, upper) : (upper, lower)
                return ("creationDate BETWEEN ? AND ?", [Int(lo), Int(hi)])
            default:
                return nil
            }

        case .favorite:
            return ("isFavorite = ?", [rule.boolValue ? 1 : 0])

        case .keyword:
            // The mirror of Photos' keywords (FS-02.07 §8) and the keywords of
            // file photos (FS-19.05 §6), on the folded key: `sunset` finds
            // Sunset, `da lat` finds Đà Lạt.
            let key = KeywordInput.foldKey(rule.text)
            switch rule.op {
            case .hasKeyword where !key.isEmpty:
                return ("assetId IN (SELECT assetId FROM (\(PhotoKeywordStore.everyKeywordSQL)) WHERE foldKey = ?)", [key])
            case .lacksKeyword where !key.isEmpty:
                return ("assetId NOT IN (SELECT assetId FROM (\(PhotoKeywordStore.everyKeywordSQL)) WHERE foldKey = ?)", [key])
            case .hasAnyKeyword: return (PhotoKeywordStore.hasAnyKeywordSQL, [])
            case .hasNoKeywords: return (PhotoKeywordStore.hasNoKeywordsSQL, [])
            default: return nil
            }

        case .caption:
            let term = KeywordInput.foldKey(rule.text)
            guard !term.isEmpty else { return nil }
            switch rule.op {
            case .contains:
                return ("assetId IN (SELECT assetId FROM photo_caption WHERE foldKey LIKE ?)", ["%\(term)%"])
            case .doesNotContain:
                return ("assetId NOT IN (SELECT assetId FROM photo_caption WHERE foldKey LIKE ?)", ["%\(term)%"])
            default:
                return nil
            }

        case .server:
            // Also on Server (FS-19.07 §7): a Photos item whose every original
            // is on the folder (Yes), or checked and missing one (No). Unchecked
            // items match neither; a source that no longer exists matches nothing.
            guard !rule.text.isEmpty else { return nil }
            let (presence, values) = rule.boolValue
                ? OnServerPresenceSQL.present(sourceId: rule.text, folder: rule.folder)
                : OnServerPresenceSQL.missing(sourceId: rule.text, folder: rule.folder)
            return ("(EXISTS (SELECT 1 FROM sources WHERE id = ? AND kind = 'server') AND \(presence))", [rule.text] + values)
        }
    }

    /// *Photo is / is not …* (FS-06.08 §3c). A fact not read yet (NULL) matches
    /// neither answer, the way an unchecked photo matches neither Also on
    /// Server answer: `NOT` over a NULL test stays NULL.
    static func photoKindClause(_ kind: PhotoKind, is wanted: Bool) -> (sql: String, values: [DatabaseValueConvertible]) {
        func bit(_ subtype: PHAssetMediaSubtypeBit) -> String { "(mediaSubtypes & \(subtype.rawValue)) != 0" }
        let test: String
        switch kind {
        case .favorite: test = "isFavorite = 1"
        case .edited: test = "hasAdjustments = 1"
        case .burst: test = "isBurst = 1"
        case .taggedWithGPS:
            // Never NULL-unknown: no coordinate is a "no".
            return (wanted ? "latitude IS NOT NULL" : "latitude IS NULL", [])
        case .video:
            return ("mediaType \(wanted ? "=" : "<>") ?", [MediaKind.video.storedValue])
        case .raw, .animated:
            let type: PhotoFileType = kind == .raw ? .raw : .gif
            let patterns = type.extensions.map { "%.\($0)" as DatabaseValueConvertible }
            if wanted {
                return ("(" + patterns.map { _ in "originalFilename LIKE ? COLLATE NOCASE" }.joined(separator: " OR ") + ")", patterns)
            }
            return ("(" + patterns.map { _ in "COALESCE(originalFilename, '') NOT LIKE ? COLLATE NOCASE" }.joined(separator: " AND ") + ")", patterns)
        case .livePhoto: test = PhotoMediaSubtype.livePhoto.sqlTest
        case .panorama: test = PhotoMediaSubtype.panorama.sqlTest
        case .hdr: test = PhotoMediaSubtype.hdr.sqlTest
        case .portrait: test = PhotoMediaSubtype.portrait.sqlTest
        case .screenshot: test = PhotoMediaSubtype.screenshot.sqlTest
        case .slowMotion: test = PhotoMediaSubtype.slowMotion.sqlTest
        case .timelapse: test = PhotoMediaSubtype.timelapse.sqlTest
        case .cinematic: test = PhotoMediaSubtype.cinematic.sqlTest
        case .screenRecording: test = bit(.screenRecording)
        case .spatial: test = bit(.spatial)
        }
        return (wanted ? "(\(test))" : "NOT (\(test))", [])
    }

    /// `Source is …`, narrowed to a folder when the rule has one. A server
    /// source asks whether the Photos item is on it, file by file
    /// (FS-19.07 §7) — the album people delete from to free iCloud. Any other
    /// source asks for a copy there that is present and not hidden
    /// (FS-19.04 §5). Which one is read from `sources` in the query itself.
    /// The photo has a copy in the source — there now, not hidden — under
    /// `folder` when one is given (FS-19.04 §5). What `Source is` means for a
    /// Photos or folder source, and the Library's Source ▸ filter for any.
    static func copyClause(sourceId id: String, folder: String? = nil) -> (sql: String, values: [DatabaseValueConvertible]) {
        var copies = "assetId IN (SELECT photoId FROM photo_copies WHERE sourceId = ? AND missingSince IS NULL AND isHidden = 0"
        var copyValues: [DatabaseValueConvertible] = [id]
        if let prefix = OnServerPresenceSQL.folderPrefix(folder) {
            copies += " AND substr(relativePathKey, 1, ?) = ?"
            copyValues += [prefix.unicodeScalars.count, prefix]
        }
        copies += ")"
        return (copies, copyValues)
    }

    private static func sourceClause(_ rule: SmartAlbumRule) -> (sql: String, values: [DatabaseValueConvertible])? {
        let id = rule.text
        let (copies, copyValues) = copyClause(sourceId: id, folder: rule.folder)
        let isServer = "(SELECT kind FROM sources WHERE id = ?) IS 'server'"
        switch rule.op {
        case .isExactly:
            let (present, values) = OnServerPresenceSQL.present(sourceId: id, folder: rule.folder)
            return ("((\(isServer) AND \(present)) OR (NOT \(isServer) AND \(copies)))",
                    [id] + values + [id] + copyValues)
        case .isNot:
            let (missing, values) = OnServerPresenceSQL.missing(sourceId: id, folder: rule.folder)
            // A source that is gone matches nothing, not every photo: an album
            // people delete from must never widen to the whole library (AC-254).
            return ("((\(isServer) AND \(missing)) OR (NOT \(isServer) AND EXISTS (SELECT 1 FROM sources WHERE id = ?) AND NOT \(copies)))",
                    [id] + values + [id, id] + copyValues)
        default:
            return nil
        }
    }

    /// Photos items the offline check found in `state` (FS-06.10 §3). *is
    /// not* asks for the other answer rather than `NOT IN`, so an item not
    /// checked yet — no row, or a row marked for a recheck — is in neither.
    static func originalClause(_ state: OriginalPresence) -> (sql: String, values: [DatabaseValueConvertible]) {
        ("""
            assetId IN (SELECT pc.photoId FROM photo_copies pc JOIN original_presence o ON o.photoKitId = pc.photoKitId
                WHERE pc.kind = 'photos' AND o.state = ?)
            """, [state.rawValue])
    }

    /// Text clause across one or more columns (normalized + raw for
    /// camera/lens, so "R6" matches "Canon EOS R6").
    private static func textClause(
        _ op: RuleOperator,
        term rawTerm: String,
        columns: [String]
    ) -> (sql: String, values: [DatabaseValueConvertible])? {
        let term = rawTerm.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty, !columns.isEmpty else { return nil }
        let likeValues = columns.map { _ in "%\(term)%" as DatabaseValueConvertible }
        let exactValues = columns.map { _ in term as DatabaseValueConvertible }
        switch op {
        case .contains:
            let ors = columns.map { "\($0) LIKE ? COLLATE NOCASE" }
            return ("(" + ors.joined(separator: " OR ") + ")", likeValues)
        case .doesNotContain:
            let ands = columns.map { "COALESCE(\($0), '') NOT LIKE ? COLLATE NOCASE" }
            return ("(" + ands.joined(separator: " AND ") + ")", likeValues)
        case .isExactly:
            let ors = columns.map { "\($0) = ? COLLATE NOCASE" }
            return ("(" + ors.joined(separator: " OR ") + ")", exactValues)
        case .isNot:
            let ands = columns.map { "COALESCE(\($0), '') <> ? COLLATE NOCASE" }
            return ("(" + ands.joined(separator: " AND ") + ")", exactValues)
        default:
            return nil
        }
    }

    /// Place is its own text path because both sides of the comparison have to be
    /// normalized the same way: the column holds every address component folded
    /// free of diacritics and lowercased (`PlaceSearchText`), which is what lets
    /// "da nang" find "Đà Nẵng" with a plain `LIKE` and no per-row work.
    ///
    /// `isExactly` means "this component, whole" rather than "the entire address":
    /// the column is a concatenation, so an equality test against it would never
    /// match anything a person would type. Padding both sides with spaces gives
    /// the word boundary.
    private static func placeClause(
        _ op: RuleOperator,
        term rawTerm: String
    ) -> (sql: String, values: [DatabaseValueConvertible])? {
        let term = PlaceSearchText.normalized(rawTerm)
        guard !term.isEmpty else { return nil }
        switch op {
        case .contains:
            return ("placeSearchText LIKE ?", ["%\(term)%"])
        case .doesNotContain:
            return ("COALESCE(placeSearchText, '') NOT LIKE ?", ["%\(term)%"])
        case .isExactly:
            return ("(' ' || COALESCE(placeSearchText, '') || ' ') LIKE ?", ["% \(term) %"])
        case .isNot:
            return ("(' ' || COALESCE(placeSearchText, '') || ' ') NOT LIKE ?", ["% \(term) %"])
        default:
            return nil
        }
    }

    /// What plain text search reads, as one condition: camera, lens and
    /// filename by `LIKE`, plus the Photos caption and keyword mirror on the
    /// folded key (FS-02.07 §7). The leftover words of a partly understood
    /// search come through here, so "fukuoka wedding" still finds the caption.
    static let anyTextColumns = [
        "cameraModel", "lensModel", "normalizedCameraModel", "normalizedLensModel",
        "normalizedCameraManufacturer", "originalFilename",
    ]

    /// Shortest term the trigram index can answer; shorter ones scan.
    static let trigramMinimumLength = 3

    static func anyTextCondition(term: String) -> (sql: String, values: [DatabaseValueConvertible]) {
        let like = "%\(term)%"
        let folded = "%\(KeywordInput.foldKey(term))%"
        // Three characters or more: the trigram index (`photo_text_fts`,
        // FS-01.03c §7) — a substring match like the LIKEs it replaces, case
        // folded. Shorter terms have no trigram to look up and keep the scan.
        if term.count >= trigramMinimumLength {
            let phrase = "\"" + term.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            let sql = "(" + [
                "rowid IN (SELECT rowid FROM photo_text_fts WHERE photo_text_fts MATCH ?)",
                "assetId IN (SELECT assetId FROM photo_caption WHERE foldKey LIKE ?)",
                "assetId IN (SELECT assetId FROM (\(PhotoKeywordStore.everyKeywordSQL)) WHERE foldKey LIKE ?)",
            ].joined(separator: " OR ") + ")"
            return (sql, [phrase, folded, folded])
        }
        let columns = anyTextColumns.map { "\($0) LIKE ? COLLATE NOCASE" }
        let sql = "(" + (columns + [
            "assetId IN (SELECT assetId FROM photo_caption WHERE foldKey LIKE ?)",
            "assetId IN (SELECT assetId FROM (\(PhotoKeywordStore.everyKeywordSQL)) WHERE foldKey LIKE ?)",
        ]).joined(separator: " OR ") + ")"
        return (sql, anyTextColumns.map { _ in like as DatabaseValueConvertible } + [folded, folded])
    }

    private static func anyTextClause(
        _ op: RuleOperator,
        term rawTerm: String
    ) -> (sql: String, values: [DatabaseValueConvertible])? {
        let term = rawTerm.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return nil }
        let (sql, values) = anyTextCondition(term: term)
        switch op {
        case .contains: return (sql, values)
        case .doesNotContain: return ("NOT \(sql)", values)
        default: return nil
        }
    }

    private static func textColumns(_ field: RuleField) -> [String] {
        switch field {
        case .cameraBrand: ["normalizedCameraManufacturer", "cameraManufacturer"]
        case .cameraBody: ["normalizedCameraModel", "cameraModel"]
        case .lens: ["normalizedLensModel", "lensModel"]
        case .filename: ["originalFilename"]
        default: []
        }
    }

    private static func numberColumn(_ field: RuleField, focalMode: FocalLengthMode) -> String {
        switch field {
        case .iso: "iso"
        case .aperture: "aperture"
        case .shutter: "shutterSpeedSeconds"
        case .focalLength: focalMode == .equivalent ? "equivalentFocalLength" : "focalLength"
        default: "iso"
        }
    }
}
