import Foundation
import GRDB

extension AppDatabase {
    /// ShotDex no longer makes videos (2026-12-27): the saved Video Studio
    /// and Quick Video projects go, drafts included, and nothing else does.
    /// The collages in the same table and every other table stay as they are.
    /// A video exported to Photos is a Photos item, not a row here.
    ///
    /// `v17-creations` and `v29-creationDrafts` keep their bodies: DEBUG
    /// builds erase the database when a registered migration changes.
    static func registerRetiredVideos(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v71-dropVideoCreations") { db in
            try db.execute(sql: "DELETE FROM creations WHERE kind = 'video'")
        }
    }
}
