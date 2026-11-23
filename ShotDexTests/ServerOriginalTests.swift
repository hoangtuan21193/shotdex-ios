import Foundation
import Testing
@testable import ShotDex

/// FS-19.03 §5 — a server photo's original comes down only while it is open.
@Suite struct ServerOriginalTests {
    /// AC-34: NAS Home indexed; an ARW is opened in the viewer, then left.
    /// The original downloads to a scratch folder (the grid's preview was
    /// already there), leaving deletes the folder, and nothing reaches
    /// Photos — the library still counts one photo. Without room for it
    /// plus the headroom, nothing downloads.
    @Test func tempDeletedOnClose() async throws {
        let client = InMemoryRemoteFileClient()
        let raw = try ServerSourceIndexTests.raw(padding: 3 * 1024 * 1024, seed: 7)
        client.put("Photos/2026/DSC07.ARW", raw)
        let database = try AppDatabase.makeEmpty()
        let servers = FileServerStore(database: database, passwords: InMemoryPasswordStore())
        try servers.save(FileServer(id: "C1", name: "NAS Home", transferProtocol: .smb, host: "nas.local", username: "u",
                                    folder: "Photos/2026"), password: "pw")
        let source = try SourceStore(database: database).addServer(name: "NAS Home", connectionId: "C1")
        _ = try await ServerSourceIndexer(database: database, composer: ServerSourceIndexTests.composer, client: client, readsSidecars: false)
            .index(sourceId: source, folder: "Photos/2026", pairsRawAndJpeg: true)
        let copyId = try #require(try await database.reader.read { db in
            try String.fetchOne(db, sql: "SELECT id FROM photo_copies WHERE sourceId = ?", arguments: [source])
        })
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ServerOriginal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let cramped = ServerOriginalLoader(database: database, servers: servers, makeClient: { _, _ in client },
                                           workDirectory: work, freeSpace: { 500_000_000 })
        await #expect(throws: ServerOriginalLoader.Failure.self) { try await cramped.load(copyId: copyId) }
        #expect(client.downloadCount == 0)

        let loader = ServerOriginalLoader(database: database, servers: servers, makeClient: { _, _ in client },
                                          workDirectory: work, freeSpace: { 100_000_000_000 })
        let original = try await loader.load(copyId: copyId)
        #expect(try Data(contentsOf: original.url) == raw)
        #expect(original.directory.lastPathComponent.hasPrefix(TemporaryWorkspace.serverEditPrefix))
        #expect(original.url.lastPathComponent == "DSC07.ARW")

        original.discard()
        #expect(try FileManager.default.contentsOfDirectory(atPath: work.path).isEmpty)
        #expect(try await database.reader.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photos") } == 1)
        #expect(try await database.reader.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_copies WHERE kind = 'photos'")
        } == 0)
    }

    /// AC-34 as the viewer runs it (`PhotoLibraryService.serverOriginals`):
    /// the page on screen opens the photo, its original comes down once into
    /// a scratch folder, and closing the page empties that folder. A file
    /// over 25 MB reports its progress (the ring), starting at 0; Cancel
    /// stops it and the page does not ask again until it is opened anew. A
    /// photo that does not open from a server copy downloads nothing.
    @MainActor @Test func viewerSessionKeepsOriginalOnlyWhileOpen() async throws {
        let client = InMemoryRemoteFileClient()
        let raw = try ServerSourceIndexTests.raw(padding: 1024 * 1024, seed: 9)
        client.put("Photos/2026/DSC09.ARW", raw)
        let database = try AppDatabase.makeEmpty()
        let servers = FileServerStore(database: database, passwords: InMemoryPasswordStore())
        try servers.save(FileServer(id: "C1", name: "NAS Home", transferProtocol: .smb, host: "nas.local", username: "u",
                                    folder: "Photos/2026"), password: "pw")
        let source = try SourceStore(database: database).addServer(name: "NAS Home", connectionId: "C1")
        _ = try await ServerSourceIndexer(database: database, composer: ServerSourceIndexTests.composer, client: client, readsSidecars: false)
            .index(sourceId: source, folder: "Photos/2026", pairsRawAndJpeg: true)
        let photoId = try #require(try await database.reader.read { db in
            try String.fetchOne(db, sql: "SELECT photoId FROM photo_copies WHERE sourceId = ?", arguments: [source])
        })
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ServerSession-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let loader = ServerOriginalLoader(database: database, servers: servers, makeClient: { _, _ in client },
                                          workDirectory: work, freeSpace: { 100_000_000_000 })
        let fractions = MixedDeletionTests.Recorder()
        let session = ServerOriginalSession()
        session.load = { id, fraction in
            try await loader.loadOpenCopy(photoId: id) { fractions.record([String(format: "%.2f", $0)]); fraction($0) }
        }
        func scratch() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: work.path) }

        // Not a server photo: nothing is asked of the server.
        #expect(try await loader.loadOpenCopy(photoId: "no-such-photo") { _ in } == nil)

        // Open: the original lands in one scratch folder, byte for byte.
        let url = await withCheckedContinuation { done in session.open(photoId) { done.resume(returning: $0) } }
        #expect(try Data(contentsOf: url) == raw)
        #expect(try scratch().count == 1)
        #expect(session.hasOriginal(photoId))
        #expect(fractions.ids.isEmpty)          // 1 MB: no ring
        // Open again while it is here: no second download.
        let again = await withCheckedContinuation { done in session.open(photoId) { done.resume(returning: $0) } }
        #expect(again == url)
        #expect(client.downloadCount == 1)

        // Close (both pages): the scratch folder is gone; nothing reached Photos.
        session.close(photoId)
        #expect(session.hasOriginal(photoId))     // the other page still holds it
        session.close(photoId)
        #expect(try scratch().isEmpty)
        #expect(!session.hasOriginal(photoId))
        #expect(try await database.reader.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM photo_copies WHERE kind = 'photos'")
        } == 0)

        // Over 25 MB (as recorded at index time): the ring starts at 0 and ends at 1.
        let big = ServerOriginalLoader.progressThreshold + 1
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE photo_copies SET size = ? WHERE sourceId = ?", arguments: [big, source])
        }
        let bigOriginal = try #require(try await loader.loadOpenCopy(photoId: photoId) { fractions.record([String(format: "%.2f", $0)]) })
        #expect(fractions.ids.first == "0.00")
        #expect(fractions.ids.count == 2)          // the in-memory client reports once, at the end
        bigOriginal.discard()
        #expect(try scratch().isEmpty)

        // Cancel: the download stops, nothing is kept, and it is not asked
        // again until Download Original (resume).
        session.open(photoId) { _ in Issue.record("cancelled download was shown") }
        session.cancel(photoId)
        #expect(session.cancelled.contains(photoId))
        session.open(photoId) { _ in Issue.record("asked again after Cancel") }   // a second page, same photo
        try await Task.sleep(for: .milliseconds(200))
        #expect(!session.hasOriginal(photoId))
        #expect(try scratch().isEmpty)
        let resumed = await withCheckedContinuation { done in
            session.open(photoId) { done.resume(returning: $0) }   // the newest page's handler is the one told
            session.resume(photoId)
        }
        #expect(!session.cancelled.contains(photoId))
        #expect(FileManager.default.fileExists(atPath: resumed.path))
        // Three pages held it: only the last close deletes.
        session.close(photoId)
        session.close(photoId)
        #expect(session.hasOriginal(photoId))
        session.close(photoId)
        #expect(!session.hasOriginal(photoId))
        #expect(try scratch().isEmpty)
    }

    /// A failed download is told once (the app's banner) and leaves nothing;
    /// a download closed while it runs throws what came down away.
    @MainActor @Test func viewerSessionFailureAndCloseMidway() async throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ServerSession-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let session = ServerOriginalSession()
        var failures = 0
        session.onFailure = { _ in failures += 1 }
        session.load = { _, _ in throw ServerOriginalLoader.Failure.notEnoughSpace(1) }
        session.open("A") { _ in Issue.record("failed download shown") }
        try await Self.waitUntil { failures == 1 }
        #expect(failures == 1)
        #expect(!session.hasOriginal("A"))
        #expect(session.cancelled.contains("A"))   // Download Original offers it again
        session.close("A")

        // Closed mid-download: the late original is discarded, never shown.
        let gate = AsyncStream<Void>.makeStream()
        session.load = { _, fraction in
            fraction(0.5)
            for await _ in gate.stream { break }
            let folder = work.appendingPathComponent("late", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("B.JPG")
            try Data([1, 2, 3]).write(to: file)
            return ServerOriginal(url: file, directory: folder)
        }
        session.open("B") { _ in Issue.record("closed download shown") }
        try await Self.waitUntil { session.progress["B"] == 0.5 }
        #expect(session.progress["B"] == 0.5)
        session.close("B")
        #expect(session.progress["B"] == nil)
        gate.continuation.yield()
        try await Task.sleep(for: .milliseconds(200))
        #expect(try FileManager.default.contentsOfDirectory(atPath: work.path).isEmpty)
        #expect(failures == 1)
    }

    /// Cancel while bytes are coming in throws them away and marks the photo
    /// for Download Original; a retry after a failure asks again; a photo that
    /// opens from no server copy is asked once per hold.
    @MainActor @Test func viewerSessionCancelRetryAndNotOnServer() async throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ServerSession-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let session = ServerOriginalSession()
        var failures = 0
        session.onFailure = { _ in failures += 1 }

        let gate = AsyncStream<Void>.makeStream()
        session.load = { id, fraction in
            fraction(0.5)
            for await _ in gate.stream { break }
            let folder = work.appendingPathComponent(id, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data([1]).write(to: folder.appendingPathComponent("\(id).JPG"))
            return ServerOriginal(url: folder.appendingPathComponent("\(id).JPG"), directory: folder)
        }
        session.open("C") { _ in Issue.record("cancelled download shown") }
        try await Self.waitUntil { session.progress["C"] == 0.5 }
        session.cancel("C")
        #expect(session.progress["C"] == nil)
        #expect(session.cancelled.contains("C"))
        gate.continuation.yield()
        try await Task.sleep(for: .milliseconds(200))
        #expect(try FileManager.default.contentsOfDirectory(atPath: work.path).isEmpty)
        #expect(failures == 0)                          // Cancel is not a failure
        session.cancel("C")                             // nothing running: no-op
        session.close("C")
        session.resume("C")                             // no page holds it: nothing starts
        #expect(session.progress["C"] == nil)

        // Not a server photo: asked once while held, again after the last close.
        var asked = 0
        session.load = { _, _ in await MainActor.run { asked += 1 }; return nil }
        session.open("D") { _ in Issue.record("non-server photo shown") }
        try await Self.waitUntil { asked == 1 }
        session.open("D") { _ in }
        try await Task.sleep(for: .milliseconds(100))
        #expect(asked == 1)
        session.close("D"); session.close("D")
        session.open("D") { _ in }
        try await Self.waitUntil { asked == 2 }
        session.close("D")

        // Failed, then Download Original: asked again.
        var tries = 0
        session.load = { _, _ in
            await MainActor.run { tries += 1 }
            throw ServerOriginalLoader.Failure.notEnoughSpace(1)
        }
        session.open("E") { _ in }
        try await Self.waitUntil { tries == 1 && session.cancelled.contains("E") }
        session.resume("E")
        try await Self.waitUntil { tries == 2 }
        #expect(failures == 2)
        session.close("E")
    }

    /// Polls a condition on the main actor, up to two seconds.
    @MainActor static func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }
}
