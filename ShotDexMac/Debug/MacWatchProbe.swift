#if DEBUG
import Foundation
import GRDB
import os

/// `-ShotDexDemoLibrary -ShotDexWatchProbe`: the live-watching proof of
/// FS-19 AC-8, AC-10 and AC-11 without a folder picker. Adds, to the
/// in-memory demo database, a drive "T7 RAW Archive" at
/// `/private/tmp/shotdex-mac/row24b/vol/RAW` (a disk image mounted there by
/// the test, inside the Debug build's sandbox exception) and a folder
/// "2026 Japan" at `…/row24b/japan`; starts reading the drive; then logs
/// every source's photo count, status and duplicate paths whenever they
/// change (`log show … category == "sources"`).
enum MacWatchProbe {
    static let argument = "-ShotDexWatchProbe"
    static let base = "/private/tmp/shotdex-mac/row24b"
    private static let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "sources")

    @MainActor
    static func runIfAsked(_ dependencies: MacDependencies) async {
        guard MacDemoLibrary.isOn, ProcessInfo.processInfo.arguments.contains(argument) else { return }
        let database = dependencies.database
        let store = SourceStore(database: database)
        var driveId: String?
        for (name, path, kind) in [("T7 RAW Archive", base + "/vol/RAW", "drive"), ("2026 Japan", base + "/japan", "folder")] {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            guard FileManager.default.fileExists(atPath: path),
                  let bookmark = (try? SourceBookmark.make(for: url)) ?? (try? url.bookmarkData()),
                  let id = try? store.addFolder(name: name, bookmark: bookmark, includesSubfolders: true,
                                                pairsRawAndJpeg: true, kind: kind)
            else {
                log.error("probe: could not add \(name, privacy: .public) at \(path, privacy: .public)")
                continue
            }
            _ = try? FolderSourceAccess(database: database).open(sourceId: id)
            log.info("probe: added \(name, privacy: .public) = \(id, privacy: .public)")
            if kind == "drive" { driveId = id }
        }
        dependencies.sourcesModel.load()
        Task.detached(priority: .utility) {
            var last = ""
            while !Task.isCancelled {
                let line = (try? await database.reader.read { db in
                    try Row.fetchAll(db, sql: """
                        SELECT s.name, s.status,
                               (SELECT COUNT(*) FROM photo_copies c WHERE c.sourceId = s.id AND c.missingSince IS NULL) AS copies,
                               (SELECT COUNT(*) - COUNT(DISTINCT c.relativePathKey) FROM photo_copies c WHERE c.sourceId = s.id) AS dupes
                        FROM sources s ORDER BY s.createdAt
                        """).map { "\($0["name"] as String)=\($0["copies"] as Int) \($0["status"] as String? ?? "-") dupes \($0["dupes"] as Int)" }
                        .joined(separator: " · ")
                }) ?? ""
                if line != last {
                    log.info("probe: \(line, privacy: .public)")
                    last = line
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        if let driveId {
            Task { await dependencies.sourcesModel.read(sourceId: driveId, isAdding: true) }
        }
    }
}
#endif
