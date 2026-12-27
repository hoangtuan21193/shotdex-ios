import Foundation
import Testing
@testable import ShotDex

/// The songs and analysis results the retired video tools kept on disk go at
/// launch; every folder beside them stays.
@Suite struct RetiredVideoFilesTests {
    @Test func removesOnlyTheVideoToolsFolders() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("RetiredVideoFiles-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        let gone = ["Support/ImportedMusic/song.m4a", "Support/ImportedMusic/names.json", "Caches/AudioAnalysis/beats.json"]
        let kept = ["Support/Database/shotdex.sqlite", "Support/Watermarks/logo.png", "Support/ImportedLUTs/film.cube",
                    "Support/Looks/look.json", "Support/Kept/IMG_1.JPG", "Caches/albums-list.json"]
        for path in gone + kept {
            let url = root.appendingPathComponent(path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(path.utf8).write(to: url)
        }
        let support = root.appendingPathComponent("Support"), caches = root.appendingPathComponent("Caches")

        // Twice: every launch calls it, and there is nothing left the second time.
        RetiredVideoFiles.remove(support: support, caches: caches)
        RetiredVideoFiles.remove(support: support, caches: caches)

        #expect(try files.contentsOfDirectory(atPath: caches.path) == ["albums-list.json"])
        #expect(try Set(files.contentsOfDirectory(atPath: support.path)) == ["Database", "Watermarks", "ImportedLUTs", "Looks", "Kept"])
        for path in kept {
            #expect(try Data(contentsOf: root.appendingPathComponent(path)) == Data(path.utf8))
        }
    }
}
