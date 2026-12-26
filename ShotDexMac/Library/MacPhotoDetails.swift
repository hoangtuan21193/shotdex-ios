import Foundation
import GRDB

/// What the index says of one photo, for a page's or a sheet's words: its
/// name, where it is and what took it.
struct MacPhotoDetails: Equatable, Sendable {
    var fileName = ""
    var sourceName: String?
    var camera: String?
    var lens: String?
    var iso: Int?
    var focalLength: Double?
    var aperture: Double?
    var shutter: String?
    /// Full-frame equivalent, for a phone's built-in camera ("24 mm").
    var equivalentFocalLength: Double?
    /// When it was taken: an export's file names and Date Folders.
    var captureDate: Date?

    nonisolated static func read(_ id: String, database: AppDatabase) -> MacPhotoDetails {
        (try? database.reader.read { db -> MacPhotoDetails in
            var details = MacPhotoDetails()
            if let row = try Row.fetchOne(db, sql: """
                SELECT originalFilename, COALESCE(normalizedCameraModel, cameraModel) AS camera,
                       COALESCE(normalizedLensModel, lensModel) AS lens, iso, focalLength, aperture, shutterSpeedDisplay, creationDate,
                       COALESCE(equivalentFocalLength, focalLengthIn35mm) AS equivalentFocal
                FROM photo_metadata WHERE assetId = ?
                """, arguments: [id]) {
                details.fileName = row["originalFilename"] ?? ""
                details.camera = row["camera"]
                details.lens = row["lens"]
                details.iso = row["iso"]
                details.focalLength = row["focalLength"]
                details.aperture = row["aperture"]
                details.shutter = row["shutterSpeedDisplay"]
                details.equivalentFocalLength = row["equivalentFocal"]
                details.captureDate = (row["creationDate"] as Int64?).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            }
            details.sourceName = try String.fetchOne(db, sql: """
                SELECT s.name FROM photo_copies c JOIN sources s ON s.id = c.sourceId
                WHERE c.photoId = ? AND c.missingSince IS NULL ORDER BY c.kind = 'photos' LIMIT 1
                """, arguments: [id])
            return details
        }) ?? MacPhotoDetails()
    }
}
