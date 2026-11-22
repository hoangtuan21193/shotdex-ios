import Foundation
import Testing
@testable import ShotDex

/// Row 7c (2026-11-23): a smart album deleted on its own screen left its
/// Collections tile up for seconds after Back, until the full reload had
/// recounted the library. The tiles now follow the table straight away
/// through `AlbumsModel.reconciled(_:with:)`.
struct SmartAlbumTileSyncTests {

    private static func album(_ id: String, _ name: String, iso: Double = 800, at createdAt: Int) -> SmartAlbum {
        SmartAlbum(id: id, name: name,
                   query: SmartAlbumQuery(rules: [SmartAlbumRule(field: .iso, op: .lessThan, number: iso)]),
                   createdAt: createdAt)
    }

    private static func tile(_ album: SmartAlbum, count: Int) -> SmartAlbumTokenItem {
        SmartAlbumTokenItem(album: album, count: count, coverAsset: nil)
    }

    @Test func deletedAlbumLeavesAtOnceAndKeepsTheOthersCounts() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SmartAlbumStore(database: database)
        let trip = Self.album("trip", "Trip Picks", at: 200)
        let nikon = Self.album("nikon", "Nikon Shots", at: 100)
        try store.upsert(trip)
        try store.upsert(nikon)
        let tiles = [Self.tile(trip, count: 7), Self.tile(nikon, count: 12)]

        try store.delete(id: trip.id)
        let result = AlbumsModel.reconciled(tiles, with: try store.fetchAllOrdered())

        #expect(result.items.map(\.id) == ["nikon"])
        #expect(result.items.first?.count == 12)
        // Nothing left to count: no full reload is needed for a delete.
        #expect(result.needsCount == false)
    }

    @Test func renameShowsAtOnceWithoutARecount() {
        let before = Self.album("a", "Old", at: 1)
        var after = before
        after.name = "New"
        let result = AlbumsModel.reconciled([Self.tile(before, count: 3)], with: [after])
        #expect(result.items.map(\.album.name) == ["New"])
        #expect(result.items.first?.count == 3)
        #expect(result.needsCount == false)
    }

    @Test func newAlbumOrChangedConditionsAskForACount() {
        let kept = Self.album("a", "A", at: 2)
        let added = Self.album("b", "B", at: 3)
        let new = AlbumsModel.reconciled([Self.tile(kept, count: 1)], with: [added, kept])
        // The new row has no count yet; it waits for load() rather than
        // showing a tile that says 0.
        #expect(new.items.map(\.id) == ["a"])
        #expect(new.needsCount)

        let edited = Self.album("a", "A", iso: 3200, at: 2)
        let changed = AlbumsModel.reconciled([Self.tile(kept, count: 1)], with: [edited])
        #expect(changed.items.first?.album.query == edited.query)
        #expect(changed.needsCount)
    }

    @Test func emptyTableClearsEveryTile() {
        let result = AlbumsModel.reconciled([Self.tile(Self.album("a", "A", at: 1), count: 1)], with: [])
        #expect(result.items.isEmpty)
        #expect(result.needsCount == false)
    }
}
