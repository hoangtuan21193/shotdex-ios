import CoreGraphics
import Foundation
@testable import ShotDex
import Testing

/// FS-18.02 §1, AC-30: the grid at 1440×900 with the sidebar shown and the
/// inspector closed is 7 columns of ~165; ⌘+ once gives 6, ⌘− twice from
/// there gives 8 — the numbers `MacPhotoGrid` lays its tiles out by.
struct MacGridDensityTests {
    /// The grid's width in a 1440 window: the sidebar's column off, no inspector.
    static let contentWidth: CGFloat = 1440 - MacWindowMetrics.sidebarWidth

    /// The tiles a row really holds at `width`: what the flow layout fits
    /// with the side the grid hands it, insets and gaps included.
    static func tilesPerRow(width: CGFloat, columns: Int) -> Int {
        let side = MacGridMetrics.tileSide(contentWidth: width, columns: columns)
        let usable = width - MacGridMetrics.sideInset * 2
        return Int(((usable + MacGridMetrics.spacing) / (side + MacGridMetrics.spacing)).rounded(.down))
    }

    @Test func opensAtSevenColumnsOfAbout165() {
        let columns = MacGridDensity.columns(library: MacGridMetrics.columns, isAlbum: false)
        #expect(columns == 7)
        let side = MacGridMetrics.tileSide(contentWidth: Self.contentWidth, columns: columns)
        #expect(abs(side - 165) <= 2, "tile \(side)")
        #expect(Self.tilesPerRow(width: Self.contentWidth, columns: columns) == 7)
    }

    /// AC-30: ⌘+ once → 6, then ⌘− twice → 8, each a real row of that many tiles.
    @Test func zoomInOnceThenOutTwice() throws {
        let start = MacGridMetrics.columns
        let zoomedIn = try #require(MacGridDensity.zoomedIn(start))
        #expect(zoomedIn == 6)
        #expect(Self.tilesPerRow(width: Self.contentWidth, columns: zoomedIn) == 6)
        let once = try #require(MacGridDensity.zoomedOut(zoomedIn))
        let twice = try #require(MacGridDensity.zoomedOut(once))
        #expect(twice == 8)
        #expect(Self.tilesPerRow(width: Self.contentWidth, columns: twice) == 8)
        // Bigger tiles at 6, smaller at 8.
        let side = { MacGridMetrics.tileSide(contentWidth: Self.contentWidth, columns: $0) }
        #expect(side(6) > side(7))
        #expect(side(8) < side(7))
    }

    /// The menu rows' keys are ⌘+ (⌘= on the key, as the Video Studio's) and ⌘−, under View.
    @Test func theRowsAreViewZoomInAndOut() {
        #expect(MacCommand.gridZoomIn.menu == .view)
        #expect(MacCommand.gridZoomOut.menu == .view)
        #expect(MacCommand.gridZoomIn.key.map(VideoShortcut.label) == "⌘+")
        #expect(MacCommand.gridZoomOut.key.map(VideoShortcut.label) == "⌘−")
        #expect(MacCommand.gridZoomIn.title == "Zoom In")
        #expect(MacCommand.gridZoomOut.title == "Zoom Out")
    }

    /// The ends: the row goes off (nil) instead of doing nothing.
    @Test func stopsAtThreeAndTwelve() {
        #expect(MacGridDensity.zoomedIn(3) == nil)
        #expect(MacGridDensity.zoomedOut(12) == nil)
        #expect(MacGridDensity.zoomedIn(4) == 3)
        #expect(MacGridDensity.zoomedOut(11) == 12)
        // A stored count from outside the range comes back inside it.
        #expect(MacGridDensity.clamped(0) == 3)
        #expect(MacGridDensity.clamped(40) == 12)
        #expect(MacGridDensity.zoomedIn(40) == 11)
        var columns = 7, steps = 0
        while let next = MacGridDensity.zoomedOut(columns) { columns = next; steps += 1 }
        #expect(columns == 12 && steps == 5)
        while let next = MacGridDensity.zoomedIn(columns) { columns = next; steps += 1 }
        #expect(columns == 3 && steps == 14)
    }

    /// An album keeps its one column more than the Library (board `MAC_AlbumDetail`: 8 at 1440).
    @Test func anAlbumIsOneColumnMore() {
        #expect(MacGridDensity.columns(library: 7, isAlbum: true) == 8)
        #expect(MacGridDensity.columns(library: 6, isAlbum: true) == 7)
        #expect(MacGridDensity.columns(library: 3, isAlbum: true) == 4)
        #expect(MacGridDensity.columns(library: 12, isAlbum: true) == 12)
    }

    /// A narrow window zoomed out: a row holds fewer tiles rather than tiles
    /// under 80, and every row is as wide as the one before (no ragged wrap).
    @Test func aNarrowWindowDropsColumnsNotTileSize() {
        let narrow = MacWindowMetrics.minimumSize.width - MacWindowMetrics.sidebarWidth
        let side = MacGridMetrics.tileSide(contentWidth: narrow, columns: 12)
        #expect(side >= MacGridMetrics.minimumTileSide)
        let fitted = MacGridMetrics.fittingColumns(contentWidth: narrow, columns: 12)
        #expect(fitted < 12)
        #expect(Self.tilesPerRow(width: narrow, columns: 12) == fitted)
        // At 1440 every count of the range fits as asked.
        for columns in MacGridDensity.columnRange {
            #expect(MacGridMetrics.fittingColumns(contentWidth: Self.contentWidth, columns: columns) == columns)
            #expect(Self.tilesPerRow(width: Self.contentWidth, columns: columns) == columns, "\(columns)")
        }
    }

    /// The fit, pinned: a row of n tiles needs 32 of insets, n × 80 and
    /// (n − 1) × 2 of gaps — one point less and it holds one tile fewer.
    @Test(arguments: [(2, 1), (100, 1), (192, 1), (193, 1), (194, 2), (1014, 12), (1013, 11), (796, 9)])
    func fittingColumnsAtWidth(_ width: Int, _ expected: Int) {
        #expect(MacGridMetrics.fittingColumns(contentWidth: CGFloat(width), columns: 12) == expected)
    }

    @Test func noRowHasFewerThanOneColumn() {
        #expect(MacGridMetrics.fittingColumns(contentWidth: 1212, columns: 0) == 1)
        #expect(MacGridMetrics.fittingColumns(contentWidth: 0, columns: 7) == 1)
        #expect(MacGridMetrics.tileSide(contentWidth: 0, columns: 7) == MacGridMetrics.minimumTileSide)
    }

    @Test func anAlbumFromAnOutOfRangeCountStaysInRange() {
        #expect(MacGridDensity.columns(library: 0, isAlbum: true) == 4)
        #expect(MacGridDensity.columns(library: 99, isAlbum: true) == 12)
    }
}
