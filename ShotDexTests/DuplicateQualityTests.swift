import CoreGraphics
import Foundation
import os
import Testing
@testable import ShotDex

/// FS-06.06 §6 — sharpness and clipping measured on generated images (no
/// photos, no faces: AC-Q1, AC-Q3).
struct DuplicateQualityTests {

    private static let width = 160, height = 120

    /// A deterministic scene: soft gradients, blocks and fine stripes, so a
    /// blur visibly lowers the Laplacian's variance.
    private static func scene() -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: width * height)
        var seed: UInt32 = 12345
        for y in 0..<height {
            for x in 0..<width {
                seed = seed &* 1_103_515_245 &+ 12345
                let noise = Int((seed >> 16) & 0x1F)
                let stripes = (x / 3 + y / 7) % 2 == 0 ? 70 : 0
                let block = (x / 20 + y / 20) % 2 == 0 ? 60 : 0
                pixels[y * width + x] = UInt8(clamping: 40 + x / 4 + stripes + block + noise)
            }
        }
        return pixels
    }

    /// Separable Gaussian blur with a kernel of radius 3σ.
    private static func blur(_ input: [UInt8], sigma: Double) -> [UInt8] {
        let radius = Int((sigma * 3).rounded(.up))
        let kernel = (-radius...radius).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let total = kernel.reduce(0, +)
        func pass(_ source: [Double], horizontal: Bool) -> [Double] {
            var output = [Double](repeating: 0, count: source.count)
            for y in 0..<height {
                for x in 0..<width {
                    var sum = 0.0
                    for (offset, weight) in zip(-radius...radius, kernel) {
                        let sx = horizontal ? min(max(x + offset, 0), width - 1) : x
                        let sy = horizontal ? y : min(max(y + offset, 0), height - 1)
                        sum += source[sy * width + sx] * weight
                    }
                    output[y * width + x] = sum / total
                }
            }
            return output
        }
        let blurred = pass(pass(input.map(Double.init), horizontal: true), horizontal: false)
        return blurred.map { UInt8(clamping: Int($0.rounded())) }
    }

    private func photo(_ id: String, size: Int) -> HashedPhoto {
        HashedPhoto(assetId: id, hash: PerceptualHash(bits: 0), width: 6000, height: 4000, fileSize: size,
                    creationDate: 1_700_000_000, isFavorite: false)
    }

    /// AC-Q1: the sharp frame is kept and says *Sharpest*; the σ=3 frame —
    /// the biggest file — is *Soft*; no chip says *Biggest file*.
    @Test func sharpestBeatsBiggestFile() {
        let sharp = Self.scene()
        let scores: [String: DuplicateQualityScore] = [
            "P": DuplicateQuality.measure(luma: sharp, width: Self.width, height: Self.height),
            "Q": DuplicateQuality.measure(luma: Self.blur(sharp, sigma: 3), width: Self.width, height: Self.height),
            "R": DuplicateQuality.measure(luma: Self.blur(sharp, sigma: 1.5), width: Self.width, height: Self.height),
        ]
        let p = photo("P", size: 3_000_000), q = photo("Q", size: 9_000_000), r = photo("R", size: 4_000_000)
        let members = [q, r, p]
        let keeper = DuplicateReview.keeper(of: members, traits: [:], scores: scores)
        #expect(keeper?.assetId == "P")
        let reasons = DuplicateReview.reasons(keeper: p, members: members, traits: [:], scores: scores)
        #expect(reasons.contains(.sharpest))
        #expect(!reasons.contains(.biggestFile))
        let sharpest = scores.values.compactMap(\.sharpness).max()
        #expect(DuplicateReview.weakness(of: q, keeper: p, traits: [:], scores: scores, groupSharpest: sharpest) == "Soft")
    }

    /// AC-Q3: 4% of pixels at 255 against a keeper at 0.2%.
    @Test func clippingCaption() {
        func image(clippedShare: Double) -> [UInt8] {
            let count = Self.width * Self.height
            let clipped = Int(Double(count) * clippedShare)
            return Self.scene().enumerated().map { $0.offset < clipped ? 255 : min($0.element, 200) }
        }
        let scores: [String: DuplicateQualityScore] = [
            "K": DuplicateQuality.measure(luma: image(clippedShare: 0.002), width: Self.width, height: Self.height),
            "B": DuplicateQuality.measure(luma: image(clippedShare: 0.04), width: Self.width, height: Self.height),
        ]
        #expect(abs((scores["B"]?.highlightClip ?? 0) - 0.04) < 0.001)
        let k = photo("K", size: 1), b = photo("B", size: 1)
        // Same sharpness by construction is not guaranteed; pin the caption
        // rule on clipping by passing the keeper's own sharpness as the best.
        let caption = DuplicateReview.weakness(of: b, keeper: k, traits: [:], scores: scores,
                                                 groupSharpest: scores["B"]?.sharpness)
        #expect(caption == "Blown highlights")
    }

    @Test func flatImageHasNoSharpness() {
        let flat = [UInt8](repeating: 128, count: Self.width * Self.height)
        let score = DuplicateQuality.measure(luma: flat, width: Self.width, height: Self.height)
        #expect(score.sharpness == 0)
        #expect(score.highlightClip == 0 && score.shadowClip == 0)
    }

    @Test func tooSmallImageIsNotScored() {
        #expect(!DuplicateQuality.measure(luma: [1, 2], width: 1, height: 2).isScored)
    }
}

struct DuplicateQualityStoreTests {
    @Test func scoresRoundTripAndEditRequeues() throws {
        let database = try AppDatabase.makeEmpty()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, modificationDate)
                VALUES ('a', 1, 0, 1, 'indexed', 100), ('b', 1, 0, 1, 'indexed', 200), ('c', 1, 0, 1, 'indexed', 300)
                """)
        }
        let store = DuplicateQualityStore(database: database)
        let face = CGRect(x: 0.25, y: 0.1, width: 0.2, height: 0.3)
        try store.upsert([
            DuplicateQualityRecord(assetId: "a", modificationDate: 100,
                                   score: .init(sharpness: 812.5, eyesOpen: 0.9, eyeConfidence: 0.95, highlightClip: 0.01, faceRect: face),
                                   exposureBias: -2, software: "Adobe Lightroom", scoredAt: 1, featurePrint: Data([1])),
            DuplicateQualityRecord(assetId: "b", modificationDate: 150, score: .init(sharpness: 5), scoredAt: 1, featurePrint: Data([2])),
            DuplicateQualityRecord(assetId: "c", modificationDate: 300, score: .init(sharpness: nil), scoredAt: 1),
        ])
        let scores = try store.scores(for: ["a", "b", "c"])
        #expect(scores["a"]?.sharpness == 812.5)
        #expect(scores["a"]?.faceRect == face)
        #expect(try store.featurePrints(for: ["a", "b"]) == ["a": Data([1])])
        // b was edited since; c could not be read and waits for the network.
        #expect(Set(try store.pendingAssetIds(among: ["a", "b", "c"], retryingFailed: false)) == ["b"])
        #expect(Set(try store.pendingAssetIds(among: ["a", "b", "c"], retryingFailed: true)) == ["b", "c"])

        let hashes = PerceptualHashStore(database: database)
        try hashes.upsert([PerceptualHashRecord(assetId: "a", hash: PerceptualHash(bits: 1), modificationDate: 100, computedAt: 1)])
        #expect(try hashes.hashedPhotos().first?.exposureBias == -2)
        #expect(try hashes.hashedPhotos().first?.software == "Adobe Lightroom")
    }
}

/// FS-06.06 §3 step 5, AC-Q5 (logic half): only grouped photos —
/// screenshots too, for their feature print — and a cancel keeps what was scored.
struct DuplicateQualityPassTests {
    private struct Stub: DuplicateQualityReading {
        let seen: OSAllocatedUnfairLock<[String]>
        let delay: Duration
        func measure(assetId: String, allowNetwork: Bool) async -> DuplicateQualityRecord? {
            try? await Task.sleep(for: delay)
            seen.withLock { $0.append(assetId) }
            return DuplicateQualityRecord(assetId: assetId, modificationDate: 1, score: .init(sharpness: 10), scoredAt: 1,
                                         featurePrint: Data([1]))
        }
    }

    private func database(_ ids: [String]) throws -> AppDatabase {
        let database = try AppDatabase.makeEmpty()
        try database.writer.write { db in
            for id in ids {
                try db.execute(sql: "INSERT INTO photo_metadata (assetId, mediaType, isFavorite, indexedAt, exifStatus, modificationDate) VALUES (?, 1, 0, 1, 'indexed', 1)",
                               arguments: [id])
            }
        }
        return database
    }

    private func group(_ ids: [String], _ kind: DuplicateKind, screenshots: Bool = false) -> DuplicateGroup {
        DuplicateGroup(members: ids.map { HashedPhoto(assetId: $0, hash: PerceptualHash(bits: 0), width: 1, height: 1,
                                                      fileSize: 1, creationDate: 1, isFavorite: false,
                                                      isScreenshot: screenshots) }, kind: kind)
    }

    @Test func scoresGroupedPhotosScreenshotsIncluded() async throws {
        let database = try database(["a", "b", "s1", "s2"])
        let seen = OSAllocatedUnfairLock<[String]>(initialState: [])
        let pass = DuplicateQualityPass(store: DuplicateQualityStore(database: database),
                                        reader: Stub(seen: seen, delay: .zero), shouldPause: { false })
        // onStart gives the progress total before the first photo (D30 round 2).
        let started = OSAllocatedUnfairLock<[Int]>(initialState: [])
        try await pass.run(groups: [group(["a", "b"], .similar), group(["s1", "s2"], .similar, screenshots: true)],
                           allowNetwork: false, onStart: { n in started.withLock { $0.append(n) } }) { _, _ in }
        #expect(Set(seen.withLock { $0 }) == ["a", "b", "s1", "s2"])
        // A second run has nothing left to do, and says so up front.
        try await pass.run(groups: [group(["a", "b"], .similar)], allowNetwork: false,
                           onStart: { n in started.withLock { $0.append(n) } }) { _, _ in }
        #expect(seen.withLock { $0 }.count == 4)
        #expect(started.withLock { $0 } == [4, 0])
    }

    @Test func cancelKeepsWhatWasScored() async throws {
        let ids = (0..<60).map { "p\($0)" }
        let database = try database(ids)
        let seen = OSAllocatedUnfairLock<[String]>(initialState: [])
        let store = DuplicateQualityStore(database: database)
        let pass = DuplicateQualityPass(store: store, reader: Stub(seen: seen, delay: .milliseconds(5)), shouldPause: { false })
        let batches = OSAllocatedUnfairLock(initialState: 0)
        let task = Task {
            try await pass.run(groups: [group(ids, .burst)], allowNetwork: false) { _, _ in
                batches.withLock { $0 += 1 }
            }
        }
        // Cancel once the first batch is on disk, mid-way through the second.
        while batches.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(30))
        let cancelledAt = ContinuousClock.now
        task.cancel()
        _ = await task.result
        #expect(ContinuousClock.now - cancelledAt < .milliseconds(500))
        let scored = try store.scores(for: ids).count
        #expect(scored > 0)
        #expect(scored < ids.count)
        // The photo in flight when the cancel came is not written: its empty
        // answer is no verdict on the photo (photokit-guard review).
        #expect((0...1).contains(seen.withLock { $0 }.count - scored))
    }

    /// AC-I16 (FS-06.06 §14.1, failure path): Cancel while the photos the
    /// print nominated (one capture second, one camera) are being read stops
    /// within 0.5 s, keeps the prints already read, and leaves the last
    /// scan's list as it was.
    @Test func cancelWhileNominatingKeepsPrintsAndTheOldList() async throws {
        let ids = (0..<120).map { String(format: "n%03d", $0) }
        let database = try database(ids + ["x1", "x2"])
        let hashes = PerceptualHashStore(database: database)
        try await database.writer.write { db in
            for id in ["x1", "x2"] {
                try db.execute(sql: "INSERT INTO perceptual_hash (assetId, hash, modificationDate, computedAt) VALUES (?, 7, 1, 1)",
                               arguments: [id])
            }
        }
        // The last scan's list: one exact pair.
        let old = group(["x1", "x2"], .exact)
        try hashes.replaceGroups([old], scannedAt: Date(timeIntervalSince1970: 1_000))
        let before = try #require(try hashes.cachedGroups()).map(\.memberIds)

        // Two capture seconds × one camera → buckets of at most 60. Hashes
        // far apart: a crop or an edit the hash did not pair (and not a
        // focus stack, whose frames sit a few bits apart).
        let photos = ids.enumerated().map { index, id in
            HashedPhoto(assetId: id, hash: PerceptualHash(bits: UInt64(index + 1) &* 0x9E37_79B9_7F4A_7C15), width: 4000, height: 3000,
                        fileSize: 5_000_000 + index, creationDate: 1_700_000_000 + index % 2, isFavorite: false,
                        cameraModel: "X-T5")
        }
        let nominated = FeaturePrintCandidates.nominate(photos, grouped: ["x1", "x2"])
        #expect(nominated.count == 2)
        #expect(nominated.allSatisfy { $0.kind == .similar && $0.members.count == 60 })

        let seen = OSAllocatedUnfairLock<[String]>(initialState: [])
        let store = DuplicateQualityStore(database: database)
        let pass = DuplicateQualityPass(store: store, reader: Stub(seen: seen, delay: .milliseconds(5)), shouldPause: { false })
        let batches = OSAllocatedUnfairLock(initialState: 0)
        let task = Task {
            try await pass.run(groups: nominated, allowNetwork: false) { _, _ in
                batches.withLock { $0 += 1 }
            }
        }
        while batches.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(30))
        let cancelledAt = ContinuousClock.now
        task.cancel()
        _ = await task.result
        #expect(ContinuousClock.now - cancelledAt < .milliseconds(500))

        let prints = try store.featurePrints(for: ids)
        #expect(!prints.isEmpty)
        #expect(prints.count < ids.count)
        // A second, uncancelled pass reads only what is left.
        let readBefore = seen.withLock { $0 }.count
        try await pass.run(groups: nominated, allowNetwork: false) { _, _ in }
        #expect(seen.withLock { $0 }.count - readBefore <= ids.count - prints.count)
        // The pass never touches the group cache: the old list stands.
        #expect(try #require(try hashes.cachedGroups()).map(\.memberIds) == before)
        #expect(try hashes.scanState()?.scannedAt == Date(timeIntervalSince1970: 1_000))
    }
}

/// Review 2026-11-16 (loop row 12): the measured keeper does not depend on the
/// order the members arrive in — a 0.9 sharpness band is not transitive.
struct DuplicateQualityOrderTests {
    private func photo(_ id: String) -> HashedPhoto {
        HashedPhoto(assetId: id, hash: PerceptualHash(bits: 0), width: 4000, height: 3000, fileSize: 5_000_000,
                    creationDate: 1_700_000_000, isFavorite: false)
    }

    private func score(_ sharpness: Double, eyesClosed: Bool = false, clip: Double = 0) -> DuplicateQualityScore {
        var score = DuplicateQualityScore()
        score.sharpness = sharpness
        score.highlightClip = clip
        if eyesClosed { score.eyesOpen = 0; score.eyeConfidence = 1 }
        return score
    }

    @Test func keeperNeverComesFromOutsideTheBand() {
        let a = photo("a"), b = photo("b"), c = photo("c")
        let scores = ["a": score(100), "b": score(95), "c": score(85)]
        let orders = [[a, b, c], [a, c, b], [b, a, c], [b, c, a], [c, a, b], [c, b, a]]
        let keepers = Set(orders.map { DuplicateReview.keeper(of: $0, traits: [:], scores: scores)?.assetId })
        // The band anchors on the sharpest (100): 95 is a tie with it, 85 is
        // out; the tie goes to the file rule, which keeps input order — so
        // the keeper is a or b, never c, and always from the band.
        #expect(!keepers.contains("c"))
        let leaders = Set(DuplicateQuality.leaders(of: [c, b, a], scores: scores).map(\.assetId))
        #expect(leaders == ["a", "b"])
    }

    @Test func eyesThenSharpnessThenClipping() {
        let a = photo("a"), b = photo("b"), c = photo("c")
        #expect(DuplicateQuality.leaders(of: [a, b, c], scores: [
            "a": score(100, eyesClosed: true), "b": score(60), "c": score(50),
        ]).map(\.assetId) == ["b"])
        #expect(DuplicateQuality.leaders(of: [a, b], scores: [
            "a": score(100, clip: 0.03), "b": score(98, clip: 0.0),
        ]).map(\.assetId) == ["b"])
    }

    @Test func edgeCases() {
        let a = photo("a"), b = photo("b"), c = photo("c")
        // Every eye closed: sharpness decides among them all.
        #expect(DuplicateQuality.leaders(of: [a, b], scores: [
            "a": score(100, eyesClosed: true), "b": score(50, eyesClosed: true)]).map(\.assetId) == ["a"])
        // One member leads alone.
        #expect(DuplicateQuality.leaders(of: [a], scores: ["a": score(10, eyesClosed: true, clip: 0.9)]).map(\.assetId) == ["a"])
        // Clipping anchors on the least clipped, not on the first member.
        let m = DuplicateQuality.clipKeeperMax
        let clipped = ["a": score(100, clip: 0), "b": score(100, clip: m), "c": score(100, clip: 2 * m + 0.001)]
        #expect(Set(DuplicateQuality.leaders(of: [c, b, a], scores: clipped).map(\.assetId)) == ["a", "b"])
    }

    /// A scored group never claims "Biggest file": its scores decided.
    @Test func scoredKeeperNeverSaysBiggestFile() {
        var small = photo("s"); small.fileSize = 1_000_000
        let big = photo("b")
        let reasons = DuplicateReview.reasons(keeper: big, members: [big, small], traits: [:],
                                              scores: ["b": score(100, clip: 0.0), "s": score(98, clip: 0.0)])
        #expect(!reasons.contains(.biggestFile))
    }

    /// Suggested picks: clear only when one photo leads alone.
    @Test func clearMeansOneLeader() {
        let a = photo("a"), b = photo("b")
        let group = DuplicateGroup(members: [a, b], kind: .similar)
        #expect(SuggestedPicks.isClear(group, keeper: a, traits: [:], scores: ["a": score(100), "b": score(40)]))
        #expect(!SuggestedPicks.isClear(group, keeper: a, traits: [:], scores: ["a": score(100), "b": score(95)]))
        // A keeper that is not the leader is never clear.
        #expect(!SuggestedPicks.isClear(group, keeper: b, traits: [:], scores: ["a": score(100), "b": score(40)]))
    }
}
