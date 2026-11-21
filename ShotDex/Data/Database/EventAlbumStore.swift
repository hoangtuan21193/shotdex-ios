import Foundation
import GRDB

/// Event Albums' own tables (FS-25 §5) and the one read of the library it
/// groups. Grouping itself happens in memory (`EventGrouper`): one SQL read of
/// the slim rows, then rules that are easier to test in Swift than in SQL.
struct EventAlbumStore: Sendable {
    let database: AppDatabase

    enum State: String, Sendable {
        /// Made in Photos and kept up to date.
        case created
        /// Left out at the preview; never offered again.
        case dismissed
        /// The person deleted the album in Photos; never made again.
        case deletedInPhotos
    }

    struct Record: Equatable, Sendable {
        var key: String
        var collectionLocalId: String?
        var lastTitle: String?
        var state: State
        var startDay: String
    }

    struct Settings: Equatable, Sendable {
        var minimumPhotos = 8
        var joinsDays = false
        var keepsUnprocessed = true
        var folderLocalId: String?
        var unprocessedLocalId: String?
        var lastCreatedAt: Date?

        var grouping: EventGrouper.Settings { .init(minimumPhotos: minimumPhotos, joinsDays: joinsDays) }
    }

    // MARK: Library

    /// Every visible Photos asset, slim, with its place and time zone.
    func photos() throws -> [EventPhoto] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT c.photoKitId AS id, m.creationDate, m.latitude, m.longitude, m.mediaSubtypes,
                       m.isBurst, m.placeLocality, m.placeAdminArea, m.placeCountry, m.placeCountryCode,
                       pc.timeZone, pc.cityName
                FROM photo_metadata m
                JOIN photo_copies c ON c.photoId = m.assetId AND c.kind = 'photos'
                    AND c.photoKitId IS NOT NULL AND c.isHidden = 0 AND c.missingSince IS NULL
                LEFT JOIN place_cells pc ON pc.cellKey = m.placeCellKey
                WHERE m.creationDate IS NOT NULL
                """).map(Self.photo(from:))
        }
    }

    static func photo(from row: Row) -> EventPhoto {
        let subtypes: Int = row["mediaSubtypes"] ?? 0
        let zone: String? = row["timeZone"]
        return EventPhoto(
            id: row["id"],
            date: Date(timeIntervalSince1970: TimeInterval(row["creationDate"] as Int)),
            latitude: row["latitude"],
            longitude: row["longitude"],
            // PHAssetMediaSubtype.photoScreenshot (bit 2); screen recordings are
            // video subtypes PhotoKit does not flag, so they count as video.
            isScreenshot: subtypes & (1 << 2) != 0,
            isBurst: row["isBurst"] ?? false,
            city: cityName((row["cityName"] as String?) ?? row["placeLocality"]),
            region: row["placeAdminArea"],
            country: row["placeCountry"],
            countryCode: row["placeCountryCode"],
            timeZone: zone.flatMap(TimeZone.init(identifier:))
        )
    }

    /// The iOS 26 geocoder writes the town "with context" ("Dublin, Ireland");
    /// an album title wants the town alone.
    static func cityName(_ locality: String?) -> String? {
        guard let locality, !locality.isEmpty else { return nil }
        // Postal districts ("Dublin 1", "Paris 8") name the town, not a new one.
        let town = locality.components(separatedBy: ", ").first ?? locality
        return town.replacingOccurrences(of: #"\s+\d{1,2}$"#, with: "", options: .regularExpression)
    }

    // MARK: Settings

    func settings() throws -> Settings {
        try database.writer.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM event_album_settings WHERE id = 1") else { return Settings() }
            let created: Int? = row["lastCreatedAt"]
            return Settings(
                minimumPhotos: row["minimumPhotos"], joinsDays: row["joinsDays"], keepsUnprocessed: row["keepsUnprocessed"],
                folderLocalId: row["folderLocalId"], unprocessedLocalId: row["unprocessedLocalId"],
                lastCreatedAt: created.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            )
        }
    }

    func save(_ settings: Settings) throws {
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO event_album_settings (id, minimumPhotos, joinsDays, keepsUnprocessed, folderLocalId, unprocessedLocalId, lastCreatedAt)
                VALUES (1, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET minimumPhotos = excluded.minimumPhotos, joinsDays = excluded.joinsDays,
                    keepsUnprocessed = excluded.keepsUnprocessed, folderLocalId = excluded.folderLocalId,
                    unprocessedLocalId = excluded.unprocessedLocalId, lastCreatedAt = excluded.lastCreatedAt
                """, arguments: [
                    min(max(settings.minimumPhotos, EventGrouper.Settings.range.lowerBound), EventGrouper.Settings.range.upperBound),
                    settings.joinsDays, settings.keepsUnprocessed, settings.folderLocalId, settings.unprocessedLocalId,
                    settings.lastCreatedAt.map { Int($0.timeIntervalSince1970) },
                ])
        }
    }

    // MARK: Places

    func places() throws -> [FrequentPlace] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM event_album_places ORDER BY kind = 'custom', dayCount DESC, id").map { row in
                FrequentPlace(
                    id: row["id"], kind: FrequentPlace.Kind(rawValue: row["kind"]) ?? .frequent, name: row["name"],
                    latitude: row["latitude"], longitude: row["longitude"], radiusMeters: row["radiusMeters"],
                    firstYear: row["firstYear"], lastYear: row["lastYear"], isEnabled: row["isEnabled"],
                    shareOfDays: row["shareOfDays"], dayCount: row["dayCount"], areaName: row["areaName"]
                )
            }
        }
    }

    /// Replaces the found places with a fresh detection, keeping the on/off the
    /// person chose for any place found again. Added places are untouched.
    func replaceFoundPlaces(with found: [FrequentPlace]) throws {
        try database.writer.write { db in
            let enabled = try Row.fetchAll(db, sql: "SELECT id, isEnabled FROM event_album_places WHERE kind != 'custom'")
                .reduce(into: [String: Bool]()) { $0[$1["id"]] = $1["isEnabled"] }
            try db.execute(sql: "DELETE FROM event_album_places WHERE kind != 'custom'")
            for var place in found {
                place.isEnabled = enabled[place.id] ?? place.isEnabled
                try Self.insert(place, db)
            }
        }
    }

    func save(_ place: FrequentPlace) throws {
        try database.writer.write { db in
            try db.execute(sql: "DELETE FROM event_album_places WHERE id = ?", arguments: [place.id])
            try Self.insert(place, db)
        }
    }

    func deletePlace(id: String) throws {
        try database.writer.write { db in
            try db.execute(sql: "DELETE FROM event_album_places WHERE id = ? AND kind = 'custom'", arguments: [id])
        }
    }

    private static func insert(_ place: FrequentPlace, _ db: Database) throws {
        try db.execute(sql: """
            INSERT INTO event_album_places (id, kind, name, latitude, longitude, radiusMeters, firstYear, lastYear,
                isEnabled, shareOfDays, dayCount, areaName) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, arguments: [place.id, place.kind.rawValue, place.name, place.latitude, place.longitude, place.radiusMeters,
                             place.firstYear, place.lastYear, place.isEnabled, place.shareOfDays, place.dayCount, place.areaName])
    }

    // MARK: Events

    func records() throws -> [String: Record] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM event_albums").reduce(into: [:]) { result, row in
                let record = Record(key: row["key"], collectionLocalId: row["collectionLocalId"], lastTitle: row["lastTitle"],
                                    state: State(rawValue: row["state"]) ?? .dismissed, startDay: row["startDay"])
                result[record.key] = record
            }
        }
    }

    func save(_ record: Record) throws {
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO event_albums (key, collectionLocalId, lastTitle, state, startDay, updatedAt) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET collectionLocalId = excluded.collectionLocalId, lastTitle = excluded.lastTitle,
                    state = excluded.state, updatedAt = excluded.updatedAt
                """, arguments: [record.key, record.collectionLocalId, record.lastTitle, record.state.rawValue, record.startDay,
                                 Int(Date().timeIntervalSince1970)])
        }
    }

    /// Photos ShotDex has already put in any event album, by event.
    func addedAssets() throws -> [String: Set<String>] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT eventKey, assetId FROM event_album_assets").reduce(into: [:]) {
                $0[$1["eventKey"] as String, default: []].insert($1["assetId"])
            }
        }
    }

    func recordAdded(_ assetIds: [String], to eventKey: String) throws {
        try database.writer.write { db in
            for id in assetIds {
                try db.execute(sql: "INSERT OR IGNORE INTO event_album_assets (eventKey, assetId) VALUES (?, ?)", arguments: [eventKey, id])
            }
        }
    }

    /// After Remove These Albums: forget every album, keep places and knobs.
    func forgetAlbums() throws {
        try database.writer.write { db in
            try db.execute(sql: "DELETE FROM event_albums")
            try db.execute(sql: "DELETE FROM event_album_assets")
            try db.execute(sql: "UPDATE event_album_settings SET folderLocalId = NULL, unprocessedLocalId = NULL, lastCreatedAt = NULL")
        }
    }
}
