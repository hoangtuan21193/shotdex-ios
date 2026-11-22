import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ShotDex

/// The people-and-pets pass: what it puts on its work list, what it writes,
/// and what it deliberately leaves alone.
struct SubjectScanTests {

    private func makeRecord(_ id: String, kind: MediaKind = .photo, created: Int = 1_700_000_000) -> PhotoMetadata {
        PhotoMetadata(
            assetId: id,
            creationDate: created,
            modificationDate: created,
            mediaType: kind.storedValue,
            cameraManufacturer: nil,
            cameraModel: nil,
            normalizedCameraModel: nil,
            normalizedCameraManufacturer: nil,
            lensManufacturer: nil,
            lensModel: nil,
            normalizedLensModel: nil,
            originalFilename: nil,
            iso: nil,
            aperture: nil,
            shutterSpeedSeconds: nil,
            shutterSpeedDisplay: nil,
            focalLength: nil,
            focalLengthIn35mm: nil,
            calculatedEquivalentFocalLength: nil,
            equivalentFocalLength: nil,
            sensorFormat: nil,
            cropFactor: nil,
            width: 6000,
            height: 4000,
            fileSize: 10_000_000,
            latitude: nil,
            longitude: nil,
            isFavorite: false,
            indexedAt: created,
            exifStatus: ExifStatus.indexed.rawValue
        )
    }

    private func makeStore() throws -> (AppDatabase, MetadataStore) {
        let database = try AppDatabase.makeEmpty()
        return (database, MetadataStore(database: database))
    }

    @Test func workListHoldsUnscannedPhotosOnly() throws {
        let (_, store) = try makeStore()
        for record in [makeRecord("a"), makeRecord("b"), makeRecord("clip", kind: .video)] {
            try store.upsert(record)
        }
        try store.applySubjectObservations([
            SubjectObservation(assetId: "a", faceCount: 0, animalCount: 0, didRead: true),
        ])
        // "a" was looked at and found empty — still scanned, so off the list.
        // The video was never a candidate: the reader handles stills only.
        #expect(try store.assetIdsMissingSubjectScan() == ["b"])
    }

    @Test func zeroFoundStillCountsAsScanned() throws {
        let (_, store) = try makeStore()
        try store.upsert(makeRecord("a"))
        try store.applySubjectObservations([
            SubjectObservation(assetId: "a", faceCount: 0, animalCount: 0, didRead: true),
        ])
        let coverage = try store.subjectScanCoverage()
        #expect(coverage == (scanned: 1, total: 1))
    }

    @Test func clearingPutsEverythingBackOnTheList() throws {
        let (_, store) = try makeStore()
        try store.upsert(makeRecord("a"))
        try store.applySubjectObservations([
            SubjectObservation(assetId: "a", faceCount: 2, animalCount: 0, didRead: true),
        ])
        try store.clearSubjectObservations()
        #expect(try store.assetIdsMissingSubjectScan() == ["a"])
        #expect(try store.subjectScanCoverage().scanned == 0)
    }

    /// Re-indexing must not throw the scan away. The indexer upserts a whole
    /// `PhotoMetadata` record, so a face count kept as a column of that table
    /// would be blanked every re-index — and rebuilding it costs a full decode
    /// of every photo, which is exactly what the feature is rationed around.
    @Test func reindexKeepsSubjectResults() throws {
        let (_, store) = try makeStore()
        try store.upsert(makeRecord("a"))
        try store.applySubjectObservations([
            SubjectObservation(assetId: "a", faceCount: 2, animalCount: 0, didRead: true),
        ])
        try store.upsert(makeRecord("a", created: 1_800_000_000))
        #expect(try store.assetIdsMissingSubjectScan().isEmpty)
        #expect(try store.subjectScanCoverage() == (scanned: 1, total: 1))
    }

    @Test func collectionsSplitPeopleFromPets() async throws {
        let (database, store) = try makeStore()
        for record in [makeRecord("person", created: 2), makeRecord("pet", created: 1), makeRecord("empty", created: 3)] {
            try store.upsert(record)
        }
        try store.applySubjectObservations([
            SubjectObservation(assetId: "person", faceCount: 3, animalCount: 0, didRead: true),
            SubjectObservation(assetId: "pet", faceCount: 0, animalCount: 1, didRead: true),
            SubjectObservation(assetId: "empty", faceCount: 0, animalCount: 0, didRead: true),
        ])
        let queries = LibraryQueries(database: database)
        #expect(try await queries.assetIdsWithFaces() == ["person"])
        #expect(try await queries.assetIdsWithAnimals() == ["pet"])
    }

    /// A photo that could not be read at all stays pending, so a later run
    /// retries it instead of recording a false "nobody in this one".
    @Test func unreadablePhotoStaysPending() async throws {
        let (_, store) = try makeStore()
        for record in [makeRecord("ok"), makeRecord("unreadable")] { try store.upsert(record) }
        let pipeline = SubjectScanPipeline(
            store: store,
            reader: StubSubjectReader(unreadable: ["unreadable"], faces: ["ok": 1])
        )
        let summary = await pipeline.run(allowNetwork: false) { _ in }
        #expect(summary.scanned == 1)
        #expect(summary.failed == 1)
        #expect(try store.assetIdsMissingSubjectScan() == ["unreadable"])
    }

    @Test func progressReachesEveryPhotoOnTheList() async throws {
        let (_, store) = try makeStore()
        for index in 0..<250 { try store.upsert(makeRecord("a\(index)", created: index)) }
        let pipeline = SubjectScanPipeline(store: store, reader: StubSubjectReader())
        let updates = ProgressLog()
        let summary = await pipeline.run(allowNetwork: false) { update in
            updates.append(update)
        }
        #expect(summary.scanned == 250)
        // Three batches of 100, 100, 50, plus the zero the run opens with.
        #expect(updates.processedValues == [0, 100, 200, 250])
        #expect(updates.totals.allSatisfy { $0 == 250 })
    }

    @Test func secondRunWhileOneIsGoingDoesNothing() async throws {
        let (_, store) = try makeStore()
        try store.upsert(makeRecord("a"))
        let pipeline = SubjectScanPipeline(store: store, reader: StubSubjectReader())
        async let first = pipeline.run(allowNetwork: false) { _ in }
        async let second = pipeline.run(allowNetwork: false) { _ in }
        let summaries = await [first, second]
        #expect(summaries.filter(\.didNotStart).count == 1)
    }

    // MARK: Mac Settings › Sources › Scan for People and Pets

    @Test func statusLineSaysHowFarTheScanGot() {
        #expect(SubjectScanModel.statusLine(scanned: 0, total: 0) == "No photos indexed yet")
        #expect(SubjectScanModel.statusLine(scanned: 41_870, total: 55_231)
                == "\(41_870.formatted()) of \(55_231.formatted()) photos scanned")
        #expect(SubjectScanModel.statusLine(scanned: 12, total: 12) == "Every photo scanned")
    }

    /// The switch turning on looks at what is left, once; with nothing left
    /// it starts nothing.
    @MainActor @Test func keepUpScansWhatIsLeftThenStops() async throws {
        let (_, store) = try makeStore()
        for record in [makeRecord("a"), makeRecord("b"), makeRecord("c")] { try store.upsert(record) }
        try store.applySubjectObservations([
            SubjectObservation(assetId: "a", faceCount: 0, animalCount: 0, didRead: true),
        ])
        let model = SubjectScanModel(
            pipeline: SubjectScanPipeline(store: store, reader: StubSubjectReader(faces: ["b": 1])),
            store: store,
            allowNetwork: { false }
        )
        model.keepUp()
        #expect(model.isScanning)
        #expect(model.coverageFraction == 1.0 / 3.0)
        for _ in 0..<200 where model.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!model.isScanning)
        #expect(model.scannedCount == 3 && model.totalCount == 3)
        #expect(model.scannedSoFar == 3)
        model.keepUp()
        #expect(!model.isScanning)
    }

    /// Off then straight back on, while the cancelled run winds down: the
    /// scan starts again instead of the switch reading On over nothing.
    @MainActor @Test func switchBackOnRestartsAfterCancel() async throws {
        let (_, store) = try makeStore()
        for record in [makeRecord("a"), makeRecord("b")] { try store.upsert(record) }
        let model = SubjectScanModel(
            pipeline: SubjectScanPipeline(store: store, reader: StubSubjectReader()),
            store: store,
            allowNetwork: { false }
        )
        model.keepUp()
        model.cancel()
        model.keepUp()
        for _ in 0..<300 where model.scannedCount < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.scannedCount == 2)
    }

    /// Photos that cannot be opened here (servers, an unplugged drive) do not
    /// start a run of their own every time the row appears.
    @MainActor @Test func unreadablePhotosAloneStartNothing() async throws {
        let (_, store) = try makeStore()
        for record in [makeRecord("ok"), makeRecord("server")] { try store.upsert(record) }
        let model = SubjectScanModel(
            pipeline: SubjectScanPipeline(store: store, reader: StubSubjectReader(unreadable: ["server"])),
            store: store,
            allowNetwork: { false }
        )
        model.keepUp()
        for _ in 0..<200 where model.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.unreadableCount == 1)
        model.keepUp()
        #expect(!model.isScanning)
        #expect(SubjectScanModel.statusLine(scanned: 1, total: 2, unreadable: 1)
                == "1 of 2 photos scanned · 1 can’t be opened here")
    }

    /// A RAW on a drive is scaled from its embedded preview — `Always` would
    /// demosaic the whole frame. Other files keep `Always` (a JPEG's own
    /// thumbnail is 160 px, too small to find a face in).
    @Test func rawFilesScaleTheirEmbeddedPreview() {
        #expect(EmbeddedPreview.isRAW(URL(fileURLWithPath: "/Volumes/T7/DSCF4127.RAF")))
        #expect(EmbeddedPreview.isRAW(URL(fileURLWithPath: "/a/b.ARW")))
        #expect(EmbeddedPreview.isRAW(URL(fileURLWithPath: "/a/b.dng")))
        #expect(!EmbeddedPreview.isRAW(URL(fileURLWithPath: "/a/b.jpg")))
        #expect(!EmbeddedPreview.isRAW(URL(fileURLWithPath: "/a/b.HEIC")))
        let raw = EmbeddedPreview.fileThumbnailOptions(maxPixelSize: 512, prefersEmbedded: true)
        #expect(raw[kCGImageSourceCreateThumbnailFromImageIfAbsent] as? Bool == true)
        #expect(raw[kCGImageSourceCreateThumbnailFromImageAlways] == nil)
        #expect(raw[kCGImageSourceThumbnailMaxPixelSize] as? Int == 512)
        let other = EmbeddedPreview.fileThumbnailOptions(maxPixelSize: 512, prefersEmbedded: false)
        #expect(other[kCGImageSourceCreateThumbnailFromImageAlways] as? Bool == true)
    }

    /// The switch going off mid-batch: the photos not yet started are not
    /// read — the run stops within the reads already in flight, not after
    /// the batch of 100.
    @Test func cancelStopsWithinABatch() async throws {
        let (_, store) = try makeStore()
        for index in 0..<100 { try store.upsert(makeRecord("p\(index)", created: index)) }
        let reader = SlowCountingReader()
        let pipeline = SubjectScanPipeline(store: store, reader: reader)
        let run = Task { await pipeline.run(allowNetwork: false) { _ in } }
        for _ in 0..<200 where reader.count == 0 { try await Task.sleep(for: .milliseconds(5)) }
        run.cancel()
        let summary = await run.value
        #expect(summary.wasCancelled)
        #expect(reader.count <= SubjectScanPipeline.readConcurrency * 2)
    }

    /// A folder or drive photo has no Photos asset: the reader opens its
    /// file. A plain grey frame — the tests never use a picture of a person.
    @Test func readerOpensFilePhotos() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "subject-scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "grey.png")
        try Self.writeGreyPNG(to: url)
        let reader = SubjectVisionReader(fileURL: { $0 == "file-photo" ? url : nil })
        let read = await reader.observe(assetId: "file-photo", allowNetwork: false)
        #expect(read.didRead)
        #expect(read.faceCount == 0 && read.animalCount == 0)
        // No asset and no file: left pending, never recorded as empty.
        let missing = await reader.observe(assetId: "nowhere", allowNetwork: false)
        #expect(!missing.didRead)
    }

    private static func writeGreyPNG(to url: URL) throws {
        let context = try #require(CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

/// Collects the progress callbacks from a run, which arrive off the actor.
private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var updates: [SubjectScanProgress] = []

    func append(_ update: SubjectScanProgress) {
        lock.lock()
        updates.append(update)
        lock.unlock()
    }

    var processedValues: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return updates.map(\.processed)
    }

    var totals: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return updates.map(\.total)
    }
}

/// Stand-in for Vision: answers from a script instead of decoding anything.
private struct StubSubjectReader: SubjectVisionReading {
    var unreadable: Set<String> = []
    var faces: [String: Int] = [:]
    var animals: [String: Int] = [:]

    func observe(assetId: String, allowNetwork: Bool) async -> SubjectObservation {
        SubjectObservation(
            assetId: assetId,
            faceCount: faces[assetId] ?? 0,
            animalCount: animals[assetId] ?? 0,
            didRead: !unreadable.contains(assetId)
        )
    }
}

/// Takes 20 ms a photo and counts the photos it was asked for.
private final class SlowCountingReader: SubjectVisionReading, @unchecked Sendable {
    private let lock = NSLock()
    private var asked = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }

    func observe(assetId: String, allowNetwork: Bool) async -> SubjectObservation {
        lock.lock()
        asked += 1
        lock.unlock()
        try? await Task.sleep(for: .milliseconds(20))
        return SubjectObservation(assetId: assetId, faceCount: 0, animalCount: 0, didRead: true)
    }
}
