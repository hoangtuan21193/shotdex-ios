import CryptoKit
import Foundation
import Testing
@testable import ShotDex

/// FS-17.05 — a Files-app folder as a connection, tried on a real folder on
/// disk with a real bookmark (the simulator has no Dropbox; the client code
/// is the same for every provider).
@Suite @MainActor struct FilesFolderClientTests {
    private func makeFolder() throws -> (url: URL, server: FileServer) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Cloud-\(UUID().uuidString)/Trip", isDirectory: true)
        try FileManager.default.createDirectory(at: url.appendingPathComponent("x"), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: url.appendingPathComponent("a.JPG"))
        try Data([4, 5]).write(to: url.appendingPathComponent("b.CR3"))
        try Data([6]).write(to: url.appendingPathComponent(".hidden"))
        let described = FilesFolderClient.describe(url, device: .iPhone)
        let server = FileServer(name: "Trip", transferProtocol: .files, host: described.service, username: "",
                                share: described.folder, bookmark: try url.bookmarkData())
        return (url, server)
    }

    /// AC-46.
    @Test func bookmarkRoundTrip() async throws {
        let (url, server) = try makeFolder()
        let database = try AppDatabase.makeEmpty()
        let passwords = InMemoryPasswordStore()
        let store = FileServerStore(database: database, passwords: passwords)
        try store.save(server, password: nil)
        let saved = try #require(try store.fetch(id: server.id))
        #expect(saved.transferProtocol == .files)
        #expect(saved.bookmark == server.bookmark)
        #expect(passwords.password(for: server.id) == nil)
        #expect(saved.folderDescription.hasSuffix("Trip"))

        let client = FilesFolderClient(server: saved)
        try await client.connect()
        #expect(try client.url("").standardizedFileURL.path == url.standardizedFileURL.path)
        await client.disconnect()
    }

    /// AC-47.
    @Test func listsAndEdits() async throws {
        let (url, server) = try makeFolder()
        let client = FilesFolderClient(server: server)
        try await client.connect()

        let contents = ServerFolderListing.contents(of: try await client.entries(in: ""))
        #expect(contents.folders == ["x"])
        #expect(Set(contents.photos.map(\.id)) == ["a.JPG", "b.CR3"])

        try await client.createDirectory("New/Deep")
        #expect(try await client.directoryExists("New/Deep"))
        try await client.move("a.JPG", to: "Beach.JPG")
        #expect(FileManager.default.fileExists(atPath: url.appendingPathComponent("Beach.JPG").path))
        try await client.removeFolderTree("New")
        #expect(!(try await client.directoryExists("New")))
        try await client.remove("b.CR3")
        try await client.remove("missing.JPG")
        #expect(try await client.fileNames(in: "") == ["Beach.JPG", ".hidden"])
        #expect(client.peeksWithSystemThumbnails)
    }

    /// AC-48.
    @Test func staysInsideTheFolder() async throws {
        let (_, server) = try makeFolder()
        let client = FilesFolderClient(server: server)
        try await client.connect()
        #expect(throws: RemoteFileError.self) { try client.url("../outside") }
        #expect(throws: RemoteFileError.self) { try client.url("/etc/hosts") }
        #expect(throws: RemoteFileError.self) { try client.url("x/./y") }
        await #expect(throws: RemoteFileError.self) { try await client.removeFolderTree("") }
    }

    /// AC-50: the upload flow's steps — part file, read back, rename.
    @Test func uploadVerifiesAndRenames() async throws {
        let (url, server) = try makeFolder()
        let client = FilesFolderClient(server: server)
        try await client.connect()
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("up-\(UUID().uuidString).CR3")
        let data = Data((0..<50_000).map { UInt8($0 % 251) })
        try data.write(to: local)

        let part = "x/IMG_1.CR3" + ServerUploadPath.partSuffix
        try await client.upload(local, to: part) { _ in }
        let hash = try await client.sha256(of: part) { _ in }
        #expect(hash == FileChecksum.hex(SHA256.hash(data: data)))
        try await client.move(part, to: "x/IMG_1.CR3")
        #expect(try await client.fileNames(in: "x") == ["IMG_1.CR3"])
        #expect(try Data(contentsOf: url.appendingPathComponent("x/IMG_1.CR3")) == data)
        await #expect(throws: RemoteFileError.self) { try await client.upload(local, to: "nope/IMG.CR3") { _ in } }
    }

    @Test func describesTheService() {
        let base = "/private/var/mobile/Library/CloudStorage"
        #expect(FilesFolderClient.describe(URL(fileURLWithPath: "\(base)/Dropbox/Photos/Trip"), device: .iPad).service == "Dropbox")
        #expect(FilesFolderClient.describe(URL(fileURLWithPath: "\(base)/GoogleDrive-me@example.com/My Drive/Trip"), device: .iPad).service == "Google Drive")
        #expect(FilesFolderClient.describe(URL(fileURLWithPath: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Trip"), device: .iPad).service == "iCloud Drive")
        #expect(FilesFolderClient.describe(URL(fileURLWithPath: "\(base)/Dropbox/Photos/Trip"), device: .iPad).folder == "Trip")
    }

    /// A folder in Files' `On My …` names the device the app runs on, in
    /// the Sources badge's words — `On My iPad` on an iPad (INTENTS_LOOP 29g4).
    @Test func folderOnThisDeviceNamesTheDevice() {
        let provider = URL(fileURLWithPath: "/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/Trip")
        let documents = URL(fileURLWithPath: "/private/var/mobile/Containers/Data/Application/X/Documents/Trip")
        #expect(FilesFolderClient.describe(provider, device: .iPhone).service == "On My iPhone")
        #expect(FilesFolderClient.describe(provider, device: .iPad).service == "On My iPad")
        #expect(FilesFolderClient.describe(provider, device: .mac).service == "On My Mac")
        for device in SourceDevice.allCases {
            #expect(FilesFolderClient.describe(provider, device: device).service == SourceRowText(kind: .onDevice, status: .online, count: 0, device: device).badge)
            #expect(FilesFolderClient.describe(documents, device: device).service == SourceRowText.onDeviceName(device))
            #expect(FilesFolderClient.describe(provider, device: device).folder == "Trip")
        }
    }
}
