import Foundation
import Testing
@testable import ShotDex

/// The iPad frame's Collections page header (row 22c8, board `IP_Collections`):
/// Sort By's three orders and the count line.
struct AlbumsPageSortTests {

    private struct Album: Equatable {
        let name: String
        let count: Int
    }

    private let albums = [
        Album(name: "Kyoto", count: 12),
        Album(name: "astro", count: 40),
        Album(name: "Album 10", count: 12),
        Album(name: "Album 9", count: 3),
    ]

    private func names(_ order: AlbumsPageSort) -> [String] {
        order.sorted(albums, name: \.name, count: \.count).map(\.name)
    }

    @Test func customOrderKeepsPhotosOrder() {
        #expect(names(.custom) == ["Kyoto", "astro", "Album 10", "Album 9"])
    }

    @Test func nameSortsAsFinderDoes() {
        // Case-insensitive, numbers by value: Album 9 before Album 10.
        #expect(names(.name) == ["Album 9", "Album 10", "astro", "Kyoto"])
    }

    @Test func mostPhotosPutsTheBiggestFirstAndKeepsTiesInCustomOrder() {
        #expect(names(.size) == ["astro", "Kyoto", "Album 10", "Album 9"])
    }

    @Test func countLineInflectsBothHalves() {
        #expect(AlbumsPageCountLine.text(albums: 38, smartAlbums: 7) == "38 albums · 7 smart albums")
        #expect(AlbumsPageCountLine.text(albums: 1, smartAlbums: 1) == "1 album · 1 smart album")
        #expect(AlbumsPageCountLine.text(albums: 0, smartAlbums: 0) == "0 albums · 0 smart albums")
    }
}

/// Search Albums (row 22c8): every word, any case, any order.
struct AlbumsPageSearchTests {

    @Test func everyWordMustBeInTheName() {
        #expect(AlbumsPageSearch.matches("Kyoto Trip 2024", query: "kyoto 2024"))
        #expect(AlbumsPageSearch.matches("Kyoto Trip 2024", query: "2024 KYO"))
        #expect(!AlbumsPageSearch.matches("Kyoto Trip 2024", query: "kyoto 2023"))
    }

    @Test func ignoresDiacritics() {
        #expect(AlbumsPageSearch.matches("Café Nights", query: "cafe"))
    }

    @Test func noWordsMatchesEverything() {
        #expect(AlbumsPageSearch.matches("Astro", query: "   "))
    }
}
