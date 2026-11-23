#if DEBUG
import Foundation
import GRDB

/// `-ShotDexSection onThisMac` / `keepOnMac` (boards `MAC_OnThisMac`,
/// `MAC_KeepOnMac`): demo photos on a drive and a NAS, some kept on this Mac,
/// some waiting, two failed because the drive is unplugged. The kept files
/// are the demo pictures, in the demo's own kept folder (temporary items).
extension MacDemoLibrary {
    /// The Keep sheet's selection: three photos only on the NAS, two in Photos.
    @MainActor private(set) static var keepSheetIds: [String] = []

    @MainActor
    static func seedKept(_ dependencies: MacDependencies) async {
        let runner = dependencies.keepRunner
        let now = Int(Date().timeIntervalSince1970)
        let plan = try? await dependencies.database.writer.write { db -> (kept: [String], waiting: [String], failed: [String], sheet: [String]) in
            try db.execute(sql: "DELETE FROM kept_items")
            for (id, kind, name) in [("demo-t7", "drive", "T7 RAW Archive"), ("demo-nas", "server", "NAS Home")] {
                try db.execute(sql: "INSERT OR REPLACE INTO sources (id, kind, name, pairsRawAndJpeg, createdAt) VALUES (?, ?, ?, 1, ?)",
                               arguments: [id, kind, name, now])
            }
            let newest = try String.fetchAll(db, sql: "SELECT assetId FROM photo_metadata WHERE mediaType = 1 ORDER BY creationDate DESC LIMIT 24")
            guard newest.count == 24 else { return ([], [], [], []) }
            // 0–7 NAS kept, 8–13 drive kept, 14–16 NAS waiting, 17–18 drive failed, 19–21 NAS not kept, 22–23 in Photos.
            for (index, assetId) in newest.enumerated() {
                let (kind, source): (String, String) = switch index {
                case 8...13, 17...18: ("file", "demo-t7")
                case 22...23: ("photos", PhotoLibrarySource.id)
                default: ("server", "demo-nas")
                }
                try db.execute(sql: "DELETE FROM photo_copies WHERE photoId = ?", arguments: [assetId])
                try db.execute(sql: """
                    INSERT INTO photo_copies (id, photoId, sourceId, kind, photoKitId, relativePath, relativePathKey, isOnline, lastSeenAt)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: ["demo-kept:" + assetId, assetId, source, kind,
                                     kind == "photos" ? assetId : nil, kind == "photos" ? nil : "Kyoto/" + assetId + ".ARW",
                                     kind == "photos" ? nil : ("kyoto/" + assetId + ".arw"), source == "demo-t7" ? 0 : 1, now])
            }
            return (Array(newest[0...13]), Array(newest[14...16]), Array(newest[17...18]), Array(newest[19...23]))
        }
        guard let plan, !plan.kept.isEmpty else { return }
        try? dependencies.sources.setOnline(false, sourceId: "demo-t7")
        keepSheetIds = plan.sheet
        let store = runner.store
        let files = runner.files
        try? FileManager.default.removeItem(at: files.root)
        try? files.prepare()
        let pictures = pictureFiles(for: plan.kept)
        var rows = plan.kept.map { KeptItem(id: $0, isVideo: false, quality: .viewingCopy, albumId: nil) }
        rows += plan.waiting.map { KeptItem(id: $0, isVideo: false, quality: .viewingCopy, albumId: nil) }
        rows += plan.failed.map { KeptItem(id: $0, isVideo: false, quality: .original, albumId: nil) }
        _ = try? store.add(rows)
        for (id, picture) in zip(plan.kept, pictures) {
            guard let work = try? files.makeWorkFolder() else { continue }
            let copy = work.appending(path: "\(id).heic")
            try? FileManager.default.copyItem(at: picture, to: copy)
            if let placed = try? files.finish(copy, id: id, as: copy.lastPathComponent) {
                // A viewing copy's size, not the small demo picture's.
                try? store.finish(id: id, fileName: placed.name, byteCount: 1_180_000 + Int64(id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) } % 50) * 7_919)
            }
            try? FileManager.default.removeItem(at: work)
        }
        for id in plan.failed {
            try? store.setState(id: id, .failed, error: MacKeepRunner.message(for: KeptCopyFailure.sourceOffline))
        }
    }
}
#endif
