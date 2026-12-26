import CryptoKit
import Foundation
import ShotDexKit
import Testing
@testable import ShotDex

/// FS-05.05 — what happens between a way in and the Markup screen, and what a
/// server photo's Export… sends.
@MainActor
@Suite(.serialized) struct MarkupEntryTests {
    private static func hash(_ url: URL) throws -> SHA256.Digest { SHA256.hash(data: try Data(contentsOf: url)) }

    /// AC-87: a RAW iOS does not read is refused by its file name with the
    /// reason; a photo iOS reads is not.
    @Test(.enabled(if: RAWFixtures.has(RAWFixtures.fuji))) func anUnreadableRAWIsNamed() async throws {
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let unreadable = try #require(try RAWFixtures.unsupportedCamera(in: folder))
        let refusal = try #require(await MarkupRequest.refusal(of: unreadable))
        #expect(refusal.title == "Can't Open DSCF0001.RAF")
        #expect(refusal.text.contains("X-Q9"))
        #expect(await MarkupRequest.refusal(of: try #require(RAWFixtures.available(RAWFixtures.fuji))) == nil)
        let jpeg = folder.appendingPathComponent("a.jpg")
        try ServerEditHandoffTests.jpeg(width: 60, height: 40, gps: false).write(to: jpeg)
        #expect(await MarkupRequest.refusal(of: jpeg) == nil)
    }

    /// A drive that is not connected: the file is named and nothing opens.
    @Test func aFileThatIsAwayIsNamed() {
        #expect(MarkupPrompt.Refusal.fileIsAway(name: "DSCF4127.jpg").title == "Can't Open DSCF4127.jpg")
        #expect(MarkupPrompt.Refusal.fileIsAway(name: nil).title == "Can't Open This Photo")
    }

    /// AC-86: Markup opens the file of the pair that was chosen.
    @Test(.enabled(if: RAWFixtures.has(RAWFixtures.fuji)), arguments: [PhotoEditSource.raw, .rendered])
    func thePairOpensTheFileChosen(_ source: PhotoEditSource) async throws {
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = folder.appendingPathComponent("DSCF4127.RAF"), jpeg = folder.appendingPathComponent("DSCF4127.JPG")
        try FileManager.default.copyItem(at: try #require(RAWFixtures.available(RAWFixtures.fuji)), to: raw)
        try ServerEditHandoffTests.jpeg(width: 600, height: 400, gps: false).write(to: jpeg)
        let entries = [jpeg, raw].map { RemoteEntry(name: $0.lastPathComponent, isDirectory: false, size: 1, modified: nil) }
        let photo = FetchedServerPhoto(
            serverId: "S", folder: "Trip", photo: ServerPhoto(files: entries),
            files: zip(entries, [jpeg, raw]).map { FetchedFile(file: $0, url: $1, sha256: "") }
        )
        let model = MarkupModel(origin: .serverFile(photo), service: PhotoEditingService(temporaryRoot: folder), requestedSource: source)
        await model.load()
        defer { model.close() }
        #expect(model.loadFailure == nil)
        #expect(model.recipe.source == source)
        #expect((model.shortEdgePixels == 400) == (source == .rendered))
    }

    /// AC-85: a RAW saves as a JPEG of its full size, and is not touched.
    @Test(.enabled(if: RAWFixtures.has(RAWFixtures.fuji))) func aRAWSavesAsAJPEG() async throws {
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = folder.appendingPathComponent("DSCF4127.RAF")
        try FileManager.default.copyItem(at: try #require(RAWFixtures.available(RAWFixtures.fuji)), to: raw)
        let before = try Self.hash(raw)
        let model = MarkupModel(origin: .fileCopy(FileCopyPhoto(photoId: "p", url: raw)), service: PhotoEditingService(temporaryRoot: folder))
        await model.load()
        defer { model.close() }
        model.addShape(.rectangle)
        guard case .file(let copy) = await model.saveCopy(format: .jpeg, metadata: .all)?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        let size = try #require(PhotoEditOrigin.orientedPixelSize(of: copy))
        #expect(copy.lastPathComponent == "DSCF4127 (edited).jpg")
        #expect(size.width * size.height > 25_000_000, "\(size)")
        #expect(try Self.hash(raw) == before)
    }

    /// AC-89: Export… → Original Folder leaves `_edited` beside the original
    /// with the layers drawn, and never offers to replace the original.
    @Test func aServerPhotoGetsAnEditedCopyBesideIt() async throws {
        let fixture = ServerEditExportTests.Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let photo = try fixture.photo("a.JPG", bytes: ServerEditHandoffTests.jpeg(width: 600, height: 400, gps: false))
        let original = try #require(fixture.client.files["Trip/a.JPG"])
        let dependencies = AppDependencies.preview()
        let server = FileServer(name: "NAS", transferProtocol: .smb, host: "nas.local", username: "u", share: "photos")
        let context = ServerExportContext(server: server, access: DirectRemoteAccess(fixture.client), workDirectory: fixture.directory)
        func export(_ recipe: PhotoEditRecipe) async -> ServerExportModel {
            let sheet = ServerExportModel.make(photos: [photo], recipes: [photo.id: recipe], context: context,
                                               dependencies: dependencies, keepsOriginals: true)
            if !sheet.destinations.contains(.originalFolder) { sheet.toggle(.originalFolder) }
            sheet.placement = .replaceOriginal
            sheet.export()
            for _ in 0..<400 where sheet.stage == .exporting { try? await Task.sleep(for: .milliseconds(25)) }
            return sheet
        }

        let model = MarkupModel(origin: .serverFile(photo), service: dependencies.photoEditing)
        await model.load()
        defer { model.close() }
        let plain = await export(model.exportRecipe)
        #expect(!plain.canReplaceOriginals)
        #expect(plain.stage == .done)
        model.addShape(.rectangle)
        let marked = await export(model.exportRecipe)
        #expect(marked.stage == .done)

        #expect(fixture.client.files["Trip/a.JPG"] == original)
        let first = try #require(fixture.client.files["Trip/a_edited.jpg"]), second = try #require(fixture.client.files["Trip/a_edited (2).jpg"])
        #expect(first != second, "the layer is drawn")
    }
}
