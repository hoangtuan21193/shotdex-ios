import Foundation
import Testing
@testable import ShotDex

/// FS-03.04b AC-10: Markup's own attempt settles a camera the pass
/// could not judge, and its tiles are marked without reopening the app.
@MainActor
struct UnsupportedRAWEditorVerdictTests {
    typealias F = RAWVerdictFixtures

    func index(_ rows: [PhotoMetadata]) throws -> UnsupportedRAWIndex {
        UnsupportedRAWIndex(store: RAWVerdictStore(database: try F.database(rows)), probe: FakeRAWProbe(), release: F.release)
    }

    /// Six ARWs only in iCloud: unknown, nothing marked; Markup is
    /// refused on one → all six marked.
    @Test func refusalMarksAnUnknownCamera() async throws {
        let index = try index(F.rows("s", 6, ext: "ARW", make: "SONY", model: "ILCE-7M5"))
        index.runPass()
        await index.waitForPass()
        #expect(index.assetIds.isEmpty)
        await index.recordOpening(assetId: "s3", decoded: false)
        #expect(index.assetIds == Set((1...6).map { "s\($0)" }))
        let camera = try #require(RAWCamera(manufacturer: "Sony", model: "ILCE-7M5"))
        #expect(try index.store.verdict(for: camera, build: F.release.build) == .unreadable)
    }

    /// One odd file of a camera the decoder reads changes nothing.
    @Test func readableCameraStaysReadable() async throws {
        let index = UnsupportedRAWIndex(
            store: RAWVerdictStore(database: try F.database(F.rows("n", 3, ext: "NEF", make: "NIKON CORPORATION", model: "NIKON Z 6_2"))),
            probe: FakeRAWProbe(models: ["Nikon Z 6 2"]), release: F.release
        )
        index.runPass()
        await index.waitForPass()
        await index.recordOpening(assetId: "n2", decoded: false)
        #expect(index.assetIds.isEmpty)
    }

    /// Markup opening the file settles unknown as readable.
    @Test func openingSettlesUnknownAsReadable() async throws {
        let index = try index(F.rows("s", 2, ext: "ARW", make: "SONY", model: "ILCE-7M5"))
        index.runPass()
        await index.waitForPass()
        await index.recordOpening(assetId: "s1", decoded: true)
        let camera = try #require(RAWCamera(manufacturer: "Sony", model: "ILCE-7M5"))
        #expect(try index.store.verdict(for: camera, build: F.release.build) == .readable)
        #expect(index.assetIds.isEmpty)
    }

    /// What Markup hands the index: read, refused, or nothing to say.
    @Test(.enabled(if: RAWFixtures.has(RAWFixtures.fuji), "needs the RAW samples in ~/Library/Caches/ShotDexFixtures/raw/"))
    func markupSaysWhetherTheRAWOpened() async throws {
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let jpeg = folder.appendingPathComponent("a.jpg")
        try ServerEditHandoffTests.jpeg(width: 60, height: 40, gps: false).write(to: jpeg)
        func opening(_ url: URL) async -> Bool? {
            let model = MarkupModel(origin: .fileCopy(FileCopyPhoto(photoId: url.lastPathComponent, url: url)),
                                    service: PhotoEditingService(temporaryRoot: folder))
            #expect(model.openedRAW == nil)
            await model.load()
            return model.openedRAW
        }
        #expect(await opening(try #require(RAWFixtures.available(RAWFixtures.fuji))) == true)
        #expect(await opening(try #require(try RAWFixtures.unsupportedCamera(in: folder))) == false)
        #expect(await opening(jpeg) == nil)
        #expect(await opening(folder.appendingPathComponent("gone.jpg")) == nil)
    }

    @Test func markupReportsItsOpening() throws {
        let screen = try AssetMetadataCarryOverTests.codeLines(of: "ShotDex/Features/Markup/MarkupScreen.swift").joined(separator: "\n")
        #expect(screen.contains("recordOpening(assetId: assetId, decoded: decoded)"))
    }
}
