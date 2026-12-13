import CoreGraphics
import Testing
@testable import ShotDex

/// FS-06.07 §2b — the On This Day hero collage.
struct OnThisDayCollageTests {
    private let gap: CGFloat = 2

    // MARK: Layout

    /// The hero sizes the boards draw: iPhone, Duo cover, Duo inner, iPad.
    private static let heroSizes: [CGSize] = [
        CGSize(width: 370, height: 180),
        CGSize(width: 350, height: 180),
        CGSize(width: 835, height: 171),
        CGSize(width: 1016, height: 260),
        CGSize(width: 1344, height: 260),
    ]

    @Test(arguments: heroSizes)
    func tilesStayInsideTheHeroAndNeverOverlap(size: CGSize) {
        for seed in UInt64(0)..<50 {
            let tiles = OnThisDayCollage.tiles(in: size, photoCount: 40, seed: seed, gap: gap)
            let bounds = CGRect(origin: .zero, size: size)
            for tile in tiles {
                #expect(bounds.contains(tile), "seed \(seed): \(tile) leaves \(size)")
                #expect(tile.width >= 1 && tile.height >= 1)
            }
            for i in tiles.indices {
                for j in tiles.indices where j > i {
                    #expect(!tiles[i].intersects(tiles[j]), "seed \(seed): \(tiles[i]) overlaps \(tiles[j])")
                }
            }
        }
    }

    @Test(arguments: heroSizes)
    func tilesCoverTheHeroBarTheGaps(size: CGSize) {
        let tiles = OnThisDayCollage.tiles(in: size, photoCount: 40, seed: 7, gap: gap)
        let area = tiles.reduce(0) { $0 + $1.width * $1.height }
        let columns = Set(tiles.map(\.minX)).count
        let stackedGaps = CGFloat(tiles.count - columns) * gap
        // Every point is a tile or a gap: vertical gaps between columns, one
        // horizontal gap in each stacked column.
        let gapArea = CGFloat(columns - 1) * gap * size.height
        let expected = size.width * size.height - gapArea
        // The horizontal gaps are not full width; bound them from above.
        #expect(area <= expected + 0.5)
        #expect(area >= expected - stackedGaps * size.width)
        #expect(tiles.map(\.maxX).max() == size.width)
    }

    @Test func onePhotoFillsTheHero() {
        let size = CGSize(width: 835, height: 171)
        #expect(OnThisDayCollage.tiles(in: size, photoCount: 1, seed: 3, gap: gap)
            == [CGRect(origin: .zero, size: size)])
    }

    @Test func noPhotosNoTiles() {
        #expect(OnThisDayCollage.tiles(in: CGSize(width: 370, height: 180), photoCount: 0, seed: 1, gap: gap).isEmpty)
    }

    @Test(arguments: heroSizes)
    func neverMoreTilesThanPhotos(size: CGSize) {
        for count in 1...14 {
            let tiles = OnThisDayCollage.tiles(in: size, photoCount: count, seed: UInt64(count), gap: gap)
            #expect(tiles.count <= count)
            #expect(!tiles.isEmpty)
        }
    }

    @Test func phoneShowsALeadAndTwoStacked() {
        let tiles = OnThisDayCollage.tiles(in: CGSize(width: 370, height: 180), photoCount: 40, seed: 11, gap: gap)
        #expect(tiles.count == 3)
        #expect(tiles[0].height == 180)
    }

    @Test func phoneWithTwoPhotosShowsTwoFullHeightTiles() {
        let tiles = OnThisDayCollage.tiles(in: CGSize(width: 370, height: 180), photoCount: 2, seed: 11, gap: gap)
        #expect(tiles.count == 2)
        #expect(tiles.allSatisfy { $0.height == 180 })
    }

    /// The complaint this exists for: the Duo's inner display and the iPad
    /// showed one photo across the whole width.
    @Test func wideHeroesShowManyPhotos() {
        for seed in UInt64(0)..<20 {
            #expect(OnThisDayCollage.tiles(in: CGSize(width: 835, height: 171), photoCount: 40, seed: seed, gap: gap).count >= 6)
            #expect(OnThisDayCollage.tiles(in: CGSize(width: 1016, height: 260), photoCount: 40, seed: seed, gap: gap).count >= 5)
        }
    }

    @Test func leadTileLeavesRoomForTheCaption() {
        for size in Self.heroSizes {
            let lead = OnThisDayCollage.tiles(in: size, photoCount: 40, seed: 5, gap: gap)[0]
            #expect(lead.minX == 0 && lead.height == size.height)
            #expect(lead.width >= 200, "\(size): caption needs ~200pt")
        }
    }

    @Test func sameSeedSameLayout() {
        let size = CGSize(width: 835, height: 171)
        #expect(OnThisDayCollage.tiles(in: size, photoCount: 40, seed: 42, gap: gap)
            == OnThisDayCollage.tiles(in: size, photoCount: 40, seed: 42, gap: gap))
    }

    @Test func seedsVaryTheLayout() {
        let size = CGSize(width: 835, height: 171)
        let layouts = Set((UInt64(0)..<20).map {
            OnThisDayCollage.tiles(in: size, photoCount: 40, seed: $0, gap: gap).map { "\($0)" }.joined()
        })
        #expect(layouts.count > 3)
    }

    // MARK: Picking

    @Test func pickCoversEveryYearBeforeRepeatingOne() {
        // 30 photos from 2020, one each from 2015, 2018, 2022.
        let years = Array(repeating: 2020, count: 30) + [2015, 2018, 2022]
        for seed in UInt64(0)..<20 {
            let picked = OnThisDayCollage.pick(years: years, limit: 4, seed: seed)
            #expect(Set(picked.map { years[$0] }) == [2015, 2018, 2020, 2022])
        }
    }

    @Test func pickHonoursTheLimitAndHasNoDuplicates() {
        let years = (0..<50).map { 2010 + $0 % 7 }
        let picked = OnThisDayCollage.pick(years: years, limit: OnThisDayCollage.maximumPhotos, seed: 9)
        #expect(picked.count == OnThisDayCollage.maximumPhotos)
        #expect(Set(picked).count == picked.count)
        #expect(picked.allSatisfy { years.indices.contains($0) })
    }

    @Test func pickTakesEverythingWhenThereIsLittle() {
        let picked = OnThisDayCollage.pick(years: [2019, 2019, 2021], limit: 12, seed: 1)
        #expect(Set(picked) == [0, 1, 2])
    }

    @Test func pickIsStableForASeedAndVariesAcrossSeeds() {
        let years = (0..<40).map { 2012 + $0 % 5 }
        #expect(OnThisDayCollage.pick(years: years, limit: 8, seed: 77) == OnThisDayCollage.pick(years: years, limit: 8, seed: 77))
        let sets = Set((UInt64(0)..<10).map { OnThisDayCollage.pick(years: years, limit: 8, seed: $0) })
        #expect(sets.count > 1)
    }

    @Test func pickOfNothingIsEmpty() {
        #expect(OnThisDayCollage.pick(years: [], limit: 12, seed: 1).isEmpty)
        #expect(OnThisDayCollage.pick(years: [2020], limit: 0, seed: 1).isEmpty)
    }
}

extension OnThisDayCollageTests {
    /// Rounding the column count down keeps every column at the 96pt floor,
    /// on heroes short enough that the floor, not the height, sets the width.
    @Test func columnsNeverNarrowerThanTheMinimum() {
        for width in stride(from: CGFloat(300), through: 1400, by: 7) {
            for height in [CGFloat(90), 120, 171, 180, 260] {
                let tiles = OnThisDayCollage.tiles(in: CGSize(width: width, height: height), photoCount: 40, seed: 3, gap: gap)
                for tile in tiles.dropFirst() {
                    #expect(tile.width >= OnThisDayCollage.minimumColumnWidth - 1,
                            "\(width)x\(height): \(tile.width)")
                }
            }
        }
    }
}
