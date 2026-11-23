import Foundation
import GRDB
import ShotDexKit

/// Import Lightroom Edits (FS-19.02 §4): Lightroom's develop settings in a
/// photo's sidecar become its recipe, through the same table as an imported
/// preset (FS-03.14b). Only on command — reading a source never does this,
/// because a recipe the user did not ask for would change every photo they
/// open.
struct LightroomEditsImport: Sendable {
    let database: AppDatabase
    /// Where a copy's file is now; nil when its source cannot be opened.
    let fileURL: @Sendable (_ sourceId: String, _ relativePath: String) -> URL?

    struct Report: Equatable, Sendable {
        /// Photos that got a recipe.
        var imported: [String] = []
        /// Photos with no online sidecar holding Lightroom settings.
        var skipped: [String] = []
        /// Of `skipped`: photos whose files are all out of reach now — a
        /// drive unplugged, a folder without access, a cloud placeholder —
        /// so plugging the drive in may change the answer.
        var unavailable: [String] = []
    }

    func run(photoIds: [String], now: Date = Date()) throws -> Report {
        var report = Report()
        for photoId in photoIds {
            let found = try recipe(for: photoId)
            guard let recipe = found.recipe else {
                report.skipped.append(photoId)
                if found.isOutOfReach { report.unavailable.append(photoId) }
                continue
            }
            let data = try JSONEncoder().encode(recipe)
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO photo_recipes (photoId, recipe, updatedAt) VALUES (?, ?, ?)
                    ON CONFLICT(photoId) DO UPDATE SET recipe = excluded.recipe, updatedAt = excluded.updatedAt
                    """, arguments: [photoId, data, Int(now.timeIntervalSince1970)])
            }
            report.imported.append(photoId)
        }
        return report
    }

    /// The recipe from the first online copy whose sidecar holds Lightroom
    /// settings; `isOutOfReach` when the photo has file copies and none of
    /// them could be opened.
    private func recipe(for photoId: String) throws -> (recipe: PhotoEditRecipe?, isOutOfReach: Bool) {
        let copies = try database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT sourceId, relativePath, pairedPath, isOnline AND isCloudPlaceholder = 0 AS isReachable FROM photo_copies
                WHERE photoId = ? AND kind = 'file' AND missingSince IS NULL
                ORDER BY id
                """, arguments: [photoId]).map { (sourceId: $0["sourceId"] as String, path: $0["relativePath"] as String,
                                                  isPaired: ($0["pairedPath"] as String?) != nil, isReachable: $0["isReachable"] as Bool) }
        }
        var reached = false
        for copy in copies where copy.isReachable {
            guard let image = fileURL(copy.sourceId, copy.path) else { continue }
            reached = true
            let sidecar = SidecarWriter.sidecarURL(forImageAt: image, isPaired: copy.isPaired)
            guard let data = try? Data(contentsOf: sidecar),
                  let settings = try? LightroomXMPReader.read(data), !settings.values.isEmpty else { continue }
            return (LightroomMapping.map(settings).recipe, false)
        }
        return (nil, !copies.isEmpty && !reached)
    }
}

/// The **Import Lightroom Edits** command on the selected photos (FS-19.02
/// §4, AC-53): a selection's ⋯ on iOS, File › Import Lightroom Edits on the
/// Mac. Says it started, reads off the main actor, says what it did.
extension LightroomEditsImport {
    /// What the command says while it reads.
    static func progressLine(photos: Int, locale: Locale = .current) -> String {
        String(AttributedString(
            localized: "Importing Lightroom edits for ^[\(photos) photo](inflect: true)…",
            locale: locale,
            comment: "Import Lightroom Edits: the line shown while sidecars are read"
        ).characters)
    }

    /// What the command did: how many photos took a recipe, and how many
    /// had nothing to import.
    static func resultLine(_ report: Report, locale: Locale = .current) -> String {
        let imported = report.imported.count, away = report.unavailable.count
        let none = report.skipped.count - away
        var parts: [String] = []
        if imported == 0, away == 0 {
            return String(localized: "No Lightroom edits found. Only photos in folders and on drives have them, in the .xmp sidecar next to each file.",
                          locale: locale,
                          comment: "Import Lightroom Edits: none of the selected photos had Lightroom settings in a sidecar")
        }
        if imported > 0 {
            parts.append(String(AttributedString(
                localized: "Imported Lightroom edits for ^[\(imported) photo](inflect: true).",
                locale: locale,
                comment: "Import Lightroom Edits: how many photos got a recipe"
            ).characters))
        }
        if none > 0 {
            parts.append(String(AttributedString(
                localized: "^[\(none) photo](inflect: true) had no Lightroom settings.",
                locale: locale,
                comment: "Import Lightroom Edits: selected photos whose sidecar holds no Lightroom settings, after the imported count"
            ).characters))
        }
        if away > 0 {
            parts.append(String(AttributedString(
                localized: "^[\(away) photo](inflect: true) couldn't be read — connect the drive and try again.",
                locale: locale,
                comment: "Import Lightroom Edits: selected photos whose drive or folder is offline"
            ).characters))
        }
        return parts.joined(separator: " ")
    }

    /// Runs the import of `photoIds` and reports each step through `say`:
    /// the progress line first, then the result. Photos that took a recipe
    /// get it written to their sidecars too (FS-19.02 §5). Nil when the
    /// database refused the write; `say` has said so.
    @MainActor
    func perform(photoIds: [String], sidecarQueue: SidecarWriteQueue?, isEnabled: Bool = SidecarSetting.isOn(),
                 say: (String) -> Void) async -> Report? {
        guard !photoIds.isEmpty else { return nil }
        // Switch off, ShotDex reads no sidecar (FS-19.02 §5) — this one included.
        guard isEnabled else {
            say(String(localized: "Turn on Read and Write .xmp Sidecars in Settings › Sources to import Lightroom edits.",
                       comment: "Import Lightroom Edits: the .xmp sidecar switch is off, so nothing is read"))
            return nil
        }
        say(Self.progressLine(photos: photoIds.count))
        let importer = self
        let outcome: Result<Report, Error> = await Task.detached(priority: .userInitiated) {
            Result { try importer.run(photoIds: photoIds) }
        }.value
        switch outcome {
        case .success(let report):
            if !report.imported.isEmpty { await sidecarQueue?.schedule(report.imported) }
            say(Self.resultLine(report))
            return report
        case .failure(let error):
            say(String(localized: "Couldn't import Lightroom edits. Try again. (\(error.localizedDescription))",
                       comment: "Import Lightroom Edits: the database refused the recipes; the argument is the system's reason"))
            return nil
        }
    }
}
