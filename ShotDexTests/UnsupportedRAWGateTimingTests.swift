import Foundation
import Photos
import Testing
@testable import ShotDex

/// FS-03.04b AC-4: once the verdict is in, Edit on such a photo answers from
/// the index — within a second, with no PhotoKit request (so nothing from
/// iCloud) and no "Downloading" spinner.
@MainActor
struct UnsupportedRAWGateTimingTests {
    typealias F = RAWVerdictFixtures

    @Test func answerComesFromTheIndexAlone() async throws {
        // A library-sized index: 8 unreadable ARWs among 6,000 HEICs.
        let rows = F.rows("s", 8, ext: "ARW", make: "SONY", model: "ILCE-7M5")
            + F.rows("h", 6_000, ext: "HEIC", make: "Apple", model: "iPhone 17 Pro")
        let probe = FakeRAWProbe(local: ["s1", "s2"])
        let index = UnsupportedRAWIndex(store: RAWVerdictStore(database: try F.database(rows)), probe: probe, release: F.release)
        index.runPass()
        await index.waitForPass()
        let asked = probe.asked
        let clock = ContinuousClock()
        var message: UnsupportedRAWMessage?
        let elapsed = clock.measure { message = index.message(for: "s5") }
        #expect(message != nil)
        #expect(elapsed < .seconds(1))
        // Answering asked the decoder (and so PhotoKit) nothing.
        #expect(probe.asked == asked)
    }
}
