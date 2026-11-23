import Foundation
import os
import GRDB

/// A server photo's original on this device while the viewer or editor has
/// it open (FS-19.03 §5). Leaving drops it; the launch sweep takes whatever
/// a crash left behind.
final class ServerOriginal: Sendable {
    let url: URL
    let directory: URL

    init(url: URL, directory: URL) {
        self.url = url
        self.directory = directory
    }

    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }
}

/// Brings one server copy's original down to a scratch folder — never into
/// Photos, never into the preview cache: originals are not kept (FS-19.03 §5).
struct ServerOriginalLoader: Sendable {
    let database: AppDatabase
    let servers: FileServerStore
    var makeClient: @Sendable (FileServer, String) -> any RemoteFileClient = { RemoteFileClientFactory.make(for: $0, password: $1) }
    var workDirectory = FileManager.default.temporaryDirectory
    /// Free bytes on this device; nil when unknown.
    var freeSpace: @Sendable () -> Int64? = {
        let values = try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    enum Failure: Error, Equatable {
        case notAServerCopy
        /// Bytes short, headroom included (`DeviceSpaceCheck`).
        case notEnoughSpace(Int64)
    }

    /// Files bigger than this show their download in the viewer, with Cancel
    /// (FS-19.03 §5: "RAW > 25 MB").
    static let progressThreshold: Int64 = 25 * 1024 * 1024

    /// The original of the copy `photoId` opens from, when that copy is on a
    /// server (FS-19.03 §5, AC-34); nil when the photo opens from somewhere
    /// else. `fraction` (0…1) is called only for a file over
    /// `progressThreshold` — first with 0, before any byte comes down.
    func loadOpenCopy(photoId: String, fraction: @escaping @Sendable (Double) -> Void) async throws -> ServerOriginal? {
        guard let copy = try OpenCopyQueries(database: database).openCopy(photoId: photoId), copy.kind == "server" else { return nil }
        let size = try await database.reader.read { db in
            try Int64.fetchOne(db, sql: "SELECT size FROM photo_copies WHERE id = ?", arguments: [copy.copyId])
        } ?? 0
        let shows = size > Self.progressThreshold
        guard shows else { return try await load(copyId: copy.copyId) }
        fraction(0)
        // Whole percents only: a download reports hundreds of writes a second.
        let percent = OSAllocatedUnfairLock(initialState: 0)
        return try await load(copyId: copy.copyId) { bytes in
            let now = Int(min(1, Double(bytes) / Double(size)) * 100)
            guard percent.withLock({ last in
                guard now > last else { return false }
                last = now
                return true
            }) else { return }
            fraction(Double(now) / 100)
        }
    }

    /// `progress` gets bytes so far; a RAW over 25 MB shows it with Cancel,
    /// and cancelling the task deletes what came down.
    func load(copyId: String, progress: @escaping @Sendable (Int64) -> Void = { _ in }) async throws -> ServerOriginal {
        let found: (path: String?, size: Int64?, connectionId: String?)? = try await database.reader.read { db in
            try Row.fetchOne(db, sql: """
                SELECT c.relativePath, c.size, s.connectionId FROM photo_copies c JOIN sources s ON s.id = c.sourceId
                WHERE c.id = ? AND c.kind = 'server'
                """, arguments: [copyId]).map { ($0["relativePath"], $0["size"], $0["connectionId"]) }
        }
        guard let found, let relativePath = found.path, let connectionId = found.connectionId,
              let server = try servers.fetch(id: connectionId)
        else { throw Failure.notAServerCopy }
        if let short = DeviceSpaceCheck.shortfall(for: found.size ?? 0, free: freeSpace()) {
            throw Failure.notEnoughSpace(short)
        }
        let directory = workDirectory.appendingPathComponent(TemporaryWorkspace.serverEditPrefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let original = ServerOriginal(url: directory.appendingPathComponent((relativePath as NSString).lastPathComponent), directory: directory)
        let client = makeClient(server, servers.password(for: server.id) ?? "")
        do {
            try await client.connect()
            try await client.download(ServerUploadPath.join(server.folder, relativePath), to: original.url, progress: progress)
            await client.disconnect()
            return original
        } catch {
            await client.disconnect()
            original.discard()
            throw error
        }
    }
}
