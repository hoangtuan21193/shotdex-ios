import Foundation
import Testing
@testable import ShotDex

/// The analysis cache of the retired video tools goes at launch; the songs a
/// person added and every folder beside them stay.
@Suite struct RetiredVideoFilesTests {
    @Test func removesOnlyTheAnalysisCache() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("RetiredVideoFiles-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        let gone = ["Caches/AudioAnalysis/beats.json"]
        let kept = ["Support/ImportedMusic/song.m4a", "Support/ImportedMusic/names.json", "Support/Database/shotdex.sqlite", "Support/Watermarks/logo.png", "Support/ImportedLUTs/film.cube",
                    "Support/Looks/look.json", "Support/Kept/IMG_1.JPG", "Caches/albums-list.json"]
        for path in gone + kept {
            let url = root.appendingPathComponent(path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(path.utf8).write(to: url)
        }
        let caches = root.appendingPathComponent("Caches")

        // Twice: every launch calls it, and there is nothing left the second time.
        RetiredVideoFiles.remove(caches: caches)
        RetiredVideoFiles.remove(caches: caches)

        #expect(try files.contentsOfDirectory(atPath: caches.path) == ["albums-list.json"])
        for path in kept {
            #expect(try Data(contentsOf: root.appendingPathComponent(path)) == Data(path.utf8))
        }
    }
}
