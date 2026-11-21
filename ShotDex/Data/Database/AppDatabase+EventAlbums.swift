import Foundation
import GRDB

extension AppDatabase {
    /// Event Albums (FS-25 §5): the person's choices and what ShotDex wrote
    /// to Photos. User data, so tables of their own (BD-02) — never columns of
    /// `photo_metadata`, which the indexer rewrites.
    ///
    /// Do not edit once shipped to a device: DEBUG builds erase the database
    /// when a registered migration changes. A later change is a new migration.
    static func registerEventAlbums(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v70-eventAlbums") { db in
            // One row: the four knobs plus the folder and Unprocessed album ids.
            try db.create(table: "event_album_settings") { t in
                t.primaryKey("id", .integer)
                t.column("minimumPhotos", .integer).notNull().defaults(to: 8)
                t.column("joinsDays", .boolean).notNull().defaults(to: false)
                t.column("keepsUnprocessed", .boolean).notNull().defaults(to: true)
                t.column("folderLocalId", .text)
                t.column("unprocessedLocalId", .text)
                t.column("lastCreatedAt", .integer)
            }
            // Places left out of events: found ones (with the person's on/off)
            // and added ones.
            try db.create(table: "event_album_places") { t in
                t.primaryKey("id", .text)
                t.column("kind", .text).notNull()
                t.column("name", .text).notNull()
                t.column("latitude", .double).notNull()
                t.column("longitude", .double).notNull()
                t.column("radiusMeters", .double).notNull()
                t.column("firstYear", .integer)
                t.column("lastYear", .integer)
                t.column("isEnabled", .boolean).notNull().defaults(to: true)
                t.column("shareOfDays", .double).notNull().defaults(to: 0)
                t.column("dayCount", .integer).notNull().defaults(to: 0)
                t.column("areaName", .text)
            }
            // One row per event the person has seen: made, left out, or deleted
            // in Photos. The key is start day + town, so the threshold never
            // moves an album already made.
            try db.create(table: "event_albums") { t in
                t.primaryKey("key", .text)
                t.column("collectionLocalId", .text)
                // The title ShotDex set last; a different title in Photos means
                // the person renamed it and ShotDex leaves the name alone.
                t.column("lastTitle", .text)
                t.column("state", .text).notNull()
                t.column("startDay", .text).notNull()
                t.column("updatedAt", .integer).notNull()
            }
            // Every photo ShotDex ever put in an album, so one the person took
            // out is never put back (FS-25.02 §4).
            try db.create(table: "event_album_assets") { t in
                t.column("eventKey", .text).notNull()
                t.column("assetId", .text).notNull()
                t.primaryKey(["eventKey", "assetId"])
            }
            // Local time zone of a looked-up place (FS-25.01 §2). A cache column:
            // a new lookup fills it again.
            try db.alter(table: "place_cells") { t in
                t.add(column: "timeZone", .text)
                // The town alone, for album titles; `locality` may carry context.
                t.add(column: "cityName", .text)
            }
        }
    }
}
