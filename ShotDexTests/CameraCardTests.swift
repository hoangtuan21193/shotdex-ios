import CryptoKit
import Foundation
import Testing
@testable import ShotDex

/// FS-20 §4 — a camera on the cable (ImageCaptureCore) read the way a card
/// is: `CameraCardReader` over a fake transport, `CameraRoster`'s rows, and a
/// whole import from a camera ending in its eject (AC-19 camera half, AC-18).
/// The real transport needs a camera: row 30. Shared with ShotDexMacTests
/// (`ShotDexMacTests/Ingest/` links here).
@Suite struct CameraCardTests {
    static let shot = Date(timeIntervalSince1970: 1_791_018_000)

    // MARK: Reader

    @Test func listIsTheCardsFileListOnePathOnce() async throws {
        let camera = FakeCamera(files: [
            "DCIM/100CANON/IMG_0042.CR3": FakeCamera.bytes(5_000, seed: 1),
            "DCIM/100CANON/IMG_0042.JPG": FakeCamera.bytes(700, seed: 2),
        ], date: Self.shot)
        camera.duplicatePath = "DCIM/100CANON/IMG_0042.JPG"
        let files = try await CameraCardReader(transport: camera).list()
        #expect(files.map(\.path).sorted() == ["DCIM/100CANON/IMG_0042.CR3", "DCIM/100CANON/IMG_0042.JPG"])
        #expect(files.first { $0.name == "IMG_0042.CR3" }?.size == 5_000)
        #expect(files.allSatisfy { $0.modified == Self.shot })
        // The catalog pairs them exactly as it does a card's.
        #expect(CardCatalog.items(files).count == 1)
    }

    @Test(arguments: [1, 1_000, 4_096, 10_000])
    func readsEveryByteInChunksNoBiggerThanAsked(chunkSize: Int) async throws {
        let bytes = FakeCamera.bytes(10_000, seed: 7)
        let camera = FakeCamera(files: ["DCIM/A.JPG": bytes], date: nil)
        var got = Data()
        var biggest = 0
        try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: chunkSize) { chunk in
            got.append(chunk)
            biggest = max(biggest, chunk.count)
        }
        #expect(got == bytes)
        #expect(biggest <= chunkSize)
    }

    @Test func anEmptyFileReadsAsNothing() async throws {
        let camera = FakeCamera(files: ["DCIM/EMPTY.JPG": Data()], date: nil)
        var calls = 0
        try await CameraCardReader(transport: camera).read("DCIM/EMPTY.JPG", chunkSize: 1 << 20) { _ in calls += 1 }
        #expect(calls == 0)
    }

    /// A camera that stops answering halfway through a file must not leave a
    /// short copy that verifies against itself.
    @Test func aShortAnswerBeforeTheEndIsUnreadable() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": FakeCamera.bytes(3_000, seed: 3)], date: nil)
        camera.truncatesAt = 1_000
        await #expect(throws: IngestFailure.unreadable) {
            try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 512) { _ in }
        }
    }

    @Test func aCameraPulledOutMidFileIsDisconnected() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": FakeCamera.bytes(3_000, seed: 4)], date: nil)
        camera.unplugsAfterReads = 2
        await #expect(throws: IngestFailure.cardDisconnected) {
            try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 512) { _ in }
        }
    }

    /// The framework's own error says neither: still on the cable → this
    /// file; gone → the camera.
    @Test func aPlainErrorIsTheFileWhileConnectedAndTheCameraOnceGone() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": FakeCamera.bytes(100, seed: 5)], date: nil)
        camera.readError = URLError(.unknown)
        await #expect(throws: IngestFailure.unreadable) {
            try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 64) { _ in }
        }
        camera.isPlugged = false
        await #expect(throws: IngestFailure.cardDisconnected) {
            try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 64) { _ in }
        }
    }

    @Test func aFileTheCameraDoesNotListIsUnreadable() async throws {
        let camera = FakeCamera(files: [:], date: nil)
        await #expect(throws: IngestFailure.unreadable) {
            try await CameraCardReader(transport: camera).read("DCIM/GONE.JPG", chunkSize: 64) { _ in }
        }
    }

    @Test func noToTheAccessQuestionIsSaidAsSuch() async throws {
        let camera = FakeCamera(files: [:], date: nil)
        camera.isAuthorized = false
        await #expect(throws: CameraTransportError.notAuthorized) {
            _ = try await CameraCardReader(transport: camera).list()
        }
    }

    @Test func ejectSaysWhetherTheCameraLetGo() async {
        let camera = FakeCamera(files: [:], date: nil)
        #expect(await CameraCardReader(transport: camera).eject())
        #expect(camera.ejectCount == 1)
        camera.refusesEject = true
        #expect(await !CameraCardReader(transport: camera).eject())
    }


    /// A camera that answers with more than asked (or than is left) must
    /// not have the extra written: the copy would verify against itself.
    @Test func moreThanAskedIsUnreadableAndNeverWritten() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": FakeCamera.bytes(1_000, seed: 8)], date: nil)
        camera.overreads = true
        var written = 0
        await #expect(throws: IngestFailure.unreadable) {
            try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 600) { written += $0.count }
        }
        #expect(written == 0)
    }

    @Test func aChunkBiggerThanTheFileIsOneCall() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": Data([7])], date: nil)
        var calls = 0
        try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 1 << 20) { _ in calls += 1 }
        #expect(calls == 1)
    }

    /// A cancelled import stays a cancel — never "couldn't read this file".
    @Test func aCancelIsNeverAFileFailure() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": FakeCamera.bytes(100, seed: 9)], date: nil)
        camera.readError = CancellationError()
        await #expect(throws: CancellationError.self) {
            try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 64) { _ in }
        }
    }

    /// The transport's own card failure passes as it is, even while the
    /// camera still says it is connected.
    @Test func anIngestFailureFromTheTransportPassesThrough() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": FakeCamera.bytes(100, seed: 10)], date: nil)
        camera.readError = IngestFailure.cardDisconnected
        await #expect(throws: IngestFailure.cardDisconnected) {
            try await CameraCardReader(transport: camera).read("DCIM/A.JPG", chunkSize: 64) { _ in }
        }
    }

    @Test func listFailuresAreTheCardsTwo() async throws {
        let camera = FakeCamera(files: [:], date: nil)
        camera.isPlugged = false
        await #expect(throws: IngestFailure.cardDisconnected) { _ = try await CameraCardReader(transport: camera).list() }
        let quiet = FakeCamera(files: [:], date: nil)
        quiet.listError = CameraTransportError.notResponding
        await #expect(throws: CameraTransportError.notResponding) { _ = try await CameraCardReader(transport: quiet).list() }
        let odd = FakeCamera(files: [:], date: nil)
        odd.listError = URLError(.unknown)
        await #expect(throws: IngestFailure.unreadable) { _ = try await CameraCardReader(transport: odd).list() }
    }

    @Test func theFirstOfTwoHandlesWins() async throws {
        let camera = FakeCamera(files: ["DCIM/A.JPG": FakeCamera.bytes(10, seed: 1)], date: nil)
        camera.duplicatePath = "DCIM/A.JPG"
        camera.duplicateSize = 99
        let files = try await CameraCardReader(transport: camera).list()
        #expect(files.map(\.size) == [10])
    }

    @Test func aGoneCameraDoesNotEject() async {
        let camera = FakeCamera(files: [:], date: nil)
        camera.ejectError = CameraTransportError.disconnected
        #expect(await !CameraCardReader(transport: camera).eject())
    }

    // MARK: Source

    @Test func aSourceIsTheSameReaderOnlyForTheSameFolderOrTransport() {
        let first = FakeCamera(files: [:], date: nil)
        let again = FakeCamera(files: [:], date: nil)
        let a = IngestCardSource.camera(CameraCardReader(transport: first))
        #expect(a.isSameReader(as: .camera(CameraCardReader(transport: first))))
        #expect(!a.isSameReader(as: .camera(CameraCardReader(transport: again))))
        let folder = IngestCardSource.folder(URL(fileURLWithPath: "/Volumes/EOS_DIGITAL"))
        #expect(folder.isSameReader(as: .folder(URL(fileURLWithPath: "/Volumes/EOS_DIGITAL/"))))
        #expect(!folder.isSameReader(as: a))
        #expect(folder.root?.path == "/Volumes/EOS_DIGITAL")
        #expect(a.root == nil)
    }

    // MARK: Roster

    static func device(_ id: String, _ name: String, massStorage: Bool = false, volume: String? = nil,
                       restricted: Bool = false) -> CameraDeviceInfo {
        CameraDeviceInfo(id: id, name: name, isMassStorage: massStorage, volumePath: volume,
                         canEject: true, isAccessRestricted: restricted)
    }

    @Test func aUSBCameraAlwaysGetsARow() {
        let rows = CameraRoster.visible([Self.device("1", "Canon EOS R6 Mark II")],
                                        folderCards: [.init(name: "Canon EOS R6 Mark II", path: "/Volumes/X")])
        #expect(rows.map(\.id) == ["1"])
    }

    /// Mac: the system's camera view of a card already open as a folder card
    /// (picked at its root or its DCIM) is the same card — one row.
    @Test func aCardAlreadyHereAsAFolderIsNotListedTwiceOnTheMac() {
        let card = Self.device("2", "EOS_DIGITAL", massStorage: true, volume: "/Volumes/EOS_DIGITAL")
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "DCIM", path: "/Volumes/EOS_DIGITAL/DCIM")]).isEmpty)
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "EOS_DIGITAL", path: "/Volumes/EOS_DIGITAL")]).isEmpty)
        // A different volume whose name starts the same is another card.
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "EOS_DIGITAL 1", path: "/Volumes/EOS_DIGITAL 1")]).count == 1)
        #expect(CameraRoster.visible([card], folderCards: []).count == 1)
    }

    /// iOS does not say where a card is mounted: its volume name decides.
    @Test func onIOSTheVolumeNameDecides() {
        let card = Self.device("3", "EOS_DIGITAL", massStorage: true)
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "eos_digital", path: "/private/var/x")]).isEmpty)
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "NIKON_Z8", path: "/private/var/y")]).count == 1)
    }

    @Test func theVolumeDecidesOnTheMacNotTheName() {
        let card = Self.device("5", "EOS_DIGITAL", massStorage: true, volume: "/Volumes/EOS_DIGITAL/")
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "EOS_DIGITAL", path: "/Users/me/EOS_DIGITAL")]).count == 1)
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "x", path: "/Volumes/EOS_DIGITAL/DCIM/")]).isEmpty)
    }

    @Test func namesSortAsPeopleRead() {
        let rows = CameraRoster.visible([Self.device("1", "EOS R10"), Self.device("2", "EOS R5")], folderCards: [])
        #expect(rows.map(\.name) == ["EOS R5", "EOS R10"])
    }

    @Test func aSiblingVolumeIsAnotherCard() {
        let card = Self.device("6", "EOS", massStorage: true, volume: "/Volumes/EOS")
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "EOS", path: "/Volumes/EOS_2/DCIM")]).count == 1)
        #expect(CameraRoster.visible([card], folderCards: [.init(name: "x", path: "/Volumes/EOS/../EOS/DCIM")]).isEmpty)
    }

    @Test func aLockedPhoneGetsNoRow() {
        #expect(CameraRoster.visible([Self.device("4", "iPhone", restricted: true)], folderCards: []).isEmpty)
    }

    @Test func rowsAreInNameOrder() {
        let rows = CameraRoster.visible([Self.device("b", "Z 8"), Self.device("a", "EOS R5"), Self.device("c", "EOS R5")],
                                        folderCards: [])
        #expect(rows.map(\.id) == ["a", "c", "b"])
    }

    @Test func aCameraRowsIdNeverMeetsAFolderCards() {
        let id = CameraRoster.cardID("ABC-123")
        #expect(CameraRoster.isCamera(id))
        #expect(CameraRoster.deviceID(id) == "ABC-123")
        #expect(!CameraRoster.isCamera("/Volumes/EOS_DIGITAL"))
        #expect(!CameraRoster.isCamera("6F1C2E2A-0000-4000-8000-000000000000"))
        #expect(CameraRoster.deviceID("/Volumes/EOS_DIGITAL") == nil)
    }

    // MARK: One answer per request

    @Test func anAnswerAfterTheWaitStartsIsTheAnswer() async throws {
        let call = OnceCall<Int>()
        let value = try await withCheckedThrowingContinuation { continuation in
            call.install(continuation)
            call.finish(.success(1))
            call.finish(.success(2))
        }
        #expect(value == 1)
        #expect(call.isFinished)
    }

    @Test func anAnswerBeforeTheWaitIsKeptForIt() async throws {
        let call = OnceCall<Int>()
        call.finish(.failure(CameraTransportError.disconnected))
        call.finish(.success(2))
        await #expect(throws: CameraTransportError.disconnected) {
            try await withCheckedThrowingContinuation { call.install($0) }
        }
    }

    /// A double resume traps and a missed one hangs: under a race, exactly one.
    @Test func racingAnswersResumeExactlyOnce() async throws {
        for _ in 0..<500 {
            let call = OnceCall<Int>()
            let value = try await withCheckedThrowingContinuation { continuation in
                Task.detached { call.finish(.success(1)) }
                Task.detached { call.finish(.success(2)) }
                call.install(continuation)
            }
            #expect(value == 1 || value == 2)
        }
    }

    @Test func theWayOutRunsOnceAfterTheAnswer() async throws {
        let call = OnceCall<Int>()
        let count = CameraCallCounter()
        call.onFinish = { count.add() }
        call.finish(.success(1))
        call.finish(.success(2))
        #expect(count.value == 1)
    }

    @Test func unpluggingEndsEveryWaitOnce() {
        let pending = PendingRequests()
        let count = CameraCallCounter()
        let kept = pending.add { count.add() }
        let dropped = pending.add { count.add() }
        _ = pending.add { count.add() }
        pending.remove(dropped)
        pending.endAll()
        pending.endAll()
        pending.remove(kept)
        #expect(count.value == 2)
    }

    // MARK: A whole import

    /// AC-19 camera half + AC-18: a camera's photos go in through the same
    /// runner as a card's — a CR3+JPG pair and a clip, byte for byte, no
    /// part file left — and the camera is let go only when the summary says
    /// every copy is verified.
    @Test func aCameraImportsLikeACardThenEjects() async throws {
        let files = [
            "DCIM/100CANON/IMG_6123.CR3": FakeCamera.bytes(2_500_000, seed: 11),
            "DCIM/100CANON/IMG_6123.JPG": FakeCamera.bytes(300_000, seed: 12),
            "DCIM/100CANON/MVI_6124.MP4": FakeCamera.bytes(1_200_000, seed: 13),
        ]
        let camera = FakeCamera(files: files, date: Self.shot)
        let destination = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: destination) }
        let reader = CameraCardReader(transport: camera)
        let summary = try await Self.importAll(reader, to: destination)
        #expect(summary.ending == .finished)
        #expect(summary.imported.count == 2)
        let written = try FileManager.default.contentsOfDirectory(atPath: destination.path).sorted()
        #expect(written == ["IMG_6123.CR3", "IMG_6123.JPG", "MVI_6124.MP4"])
        for (path, bytes) in files {
            let copy = try Data(contentsOf: destination.appendingPathComponent((path as NSString).lastPathComponent))
            #expect(copy == bytes)
        }
        #expect(summary.canEject(backupEnabled: false))
        #expect(await reader.eject())
        #expect(camera.ejectCount == 1)
    }

    /// FS-20 §8: pulled out mid-run, the run stops with the camera's word,
    /// leaves no part file, and the summary never lets it be ejected.
    @Test func aCameraPulledOutStopsTheRunAndIsNeverEjected() async throws {
        let camera = FakeCamera(files: [
            "DCIM/100CANON/IMG_0001.JPG": FakeCamera.bytes(400_000, seed: 21),
            "DCIM/100CANON/IMG_0002.JPG": FakeCamera.bytes(400_000, seed: 22),
            "DCIM/100CANON/IMG_0003.JPG": FakeCamera.bytes(400_000, seed: 23),
        ], date: Self.shot)
        // One chunk a photo: pulled out while the second photo is read.
        camera.unplugsAfterReads = 1
        let destination = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: destination) }
        let summary = try await Self.importAll(CameraCardReader(transport: camera), to: destination)
        #expect(summary.ending == .cardDisconnected)
        #expect(summary.imported.count == 1)
        #expect(!summary.canEject(backupEnabled: false))
        let left = try FileManager.default.contentsOfDirectory(atPath: destination.path)
        #expect(left.allSatisfy { !$0.hasSuffix(ServerUploadPath.partSuffix) })
        #expect(left.count == summary.imported.count)
    }

    static func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CameraIngest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func importAll(_ reader: CameraCardReader, to destination: URL) async throws -> IngestSummary {
        let writer = LocalFolderWriter(root: destination)
        let items = CardCatalog.items(try await reader.list()).map { IngestPlan.exportItem($0) }
        let utc = TimeZone(identifier: "UTC")!
        let folders = IngestFolderTemplate(pattern: "")
        var existing: [String: Set<String>] = [:]
        for folder in IngestPlan.folders(for: items, template: folders, timeZone: utc) {
            existing[folder] = try await writer.existingNames(in: folder)
        }
        let plan = IngestPlan.make(items, template: .originalName, folders: folders, existing: existing, timeZone: utc)
        let runner = IngestRunner(card: reader, plan: plan, primary: IngestTarget(destination: writer, name: "T7 RAW Archive"))
        return await runner.run()
    }
}

/// A camera in memory: files by path, and the ways a real one goes wrong.
final class FakeCamera: CameraTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let files: [String: Data]
    private let date: Date?
    private var reads = 0
    private var _isPlugged = true
    private var _ejectCount = 0
    var duplicatePath: String?
    var duplicateSize: Int64?
    var overreads = false
    var listError: Error?
    var ejectError: Error?
    var truncatesAt: Int?
    var unplugsAfterReads: Int?
    var readError: Error?
    var isAuthorized = true
    var refusesEject = false

    let name = "Canon EOS R6 Mark II"
    let deviceID = UUID().uuidString

    init(files: [String: Data], date: Date?) {
        self.files = files
        self.date = date
    }

    var isPlugged: Bool {
        get { lock.withLock { _isPlugged } }
        set { lock.withLock { _isPlugged = newValue } }
    }
    var ejectCount: Int { lock.withLock { _ejectCount } }

    static func bytes(_ count: Int, seed: UInt64) -> Data {
        var state = seed | 1
        var data = Data(count: count)
        data.withUnsafeMutableBytes { raw in
            for i in 0..<count {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                raw[i] = UInt8(truncatingIfNeeded: state >> 33)
            }
        }
        return data
    }

    func isConnected() async -> Bool { isPlugged }

    func files() async throws -> [CameraFileEntry] {
        guard isAuthorized else { throw CameraTransportError.notAuthorized }
        guard isPlugged else { throw CameraTransportError.disconnected }
        if let listError { throw listError }
        var entries = files.map { CameraFileEntry(path: $0.key, size: Int64($0.value.count), date: date) }
        if let duplicatePath, let data = files[duplicatePath] {
            entries.append(CameraFileEntry(path: duplicatePath, size: duplicateSize ?? Int64(data.count), date: date))
        }
        return entries
    }

    func size(of path: String) async throws -> Int64 {
        guard isPlugged else { throw CameraTransportError.disconnected }
        guard let data = files[path] else { throw CameraTransportError.unreadable }
        return Int64(data.count)
    }

    func read(_ path: String, offset: Int64, length: Int) async throws -> Data {
        let count = lock.withLock { reads += 1; return reads }
        if let unplugsAfterReads, count > unplugsAfterReads { isPlugged = false }
        guard isPlugged else { throw CameraTransportError.disconnected }
        if let readError { throw readError }
        guard let data = files[path] else { throw CameraTransportError.unreadable }
        if overreads { return data.subdata(in: Int(offset)..<data.count) + Data([0]) }
        let end = min(Int(offset) + length, truncatesAt ?? data.count, data.count)
        guard Int(offset) < end else { return Data() }
        return data.subdata(in: Int(offset)..<end)
    }

    func thumbnail(_ path: String, maxPixel: Int) async -> Data? { nil }

    func eject() async throws {
        if let ejectError { throw ejectError }
        if refusesEject { throw CameraTransportError.unreadable }
        lock.withLock { _ejectCount += 1 }
    }
}

final class CameraCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
