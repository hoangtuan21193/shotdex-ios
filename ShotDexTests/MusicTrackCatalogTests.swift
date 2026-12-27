import Foundation
import Testing
@testable import ShotDex

/// The songs that ship in the app, and their credits.
struct MusicTrackCatalogTests {
    @Test func bundledChainStartsWithTheChoiceAndWraps() {
        let ids = MusicTrackCatalog.availableTracks.map(\.id)
        let chain = MusicTrackCatalog.chain(startingWith: ids[2]).map(\.id)
        #expect(chain == Array(ids[2...] + ids[..<2]))
        #expect(MusicTrackCatalog.chain(startingWith: "missing").isEmpty)
    }

    /// Every catalog entry has its file in the app and a credit naming its
    /// author — the licence's one condition.
    @Test func everyBundledSongShipsWithItsCredit() {
        for track in MusicTrackCatalog.availableTracks {
            #expect(track.url != nil, "\(track.id).m4a is not in the app bundle")
            #expect(track.credit.contains(track.artist) && track.credit.contains("4.0"))
            // The author's site or the licence link, as each asks.
            #expect(track.credit.contains("incompetech.com") || track.credit.contains("scottbuckley.com.au"))
            #expect(MusicTrackCatalog.track(id: track.id) == track)
        }
    }
}
