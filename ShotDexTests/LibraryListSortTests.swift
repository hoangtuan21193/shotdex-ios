import Foundation
import Testing
@testable import ShotDex

/// FS-21 task 39 (AC-55 1/3): List mode — the sort a header tap gives, the
/// order the rows come out in, the columns at a width, and Grid / List as
/// commands. One implementation with the Mac's list (`MacTableColumn`
/// forwards here).
struct LibraryListSortTests {
    private func item(_ id: String, name: String?, date: Int = 0) -> LibraryGridItem {
        LibraryGridItem(assetId: id, creationDate: date, mediaType: 1, originalFilename: name, iso: nil, aperture: nil,
                        shutterSpeedDisplay: nil, focalLength: nil, equivalentFocalLength: nil, width: nil, height: nil,
                        fileSize: nil)
    }

    private func details(camera: String? = nil, rating: Int = 0) -> LibraryTableQueries.Details {
        LibraryTableQueries.Details(camera: camera, lens: nil, rating: rating, sourceName: nil, sourceKind: nil)
    }

    @Test func aFirstTapUsesTheColumnsOwnDirectionAndASecondTurnsItRound() {
        let date = LibraryListSort.tapping(.date, current: nil)
        #expect(date == LibraryListSort(column: .date, ascending: false))
        #expect(LibraryListSort.tapping(.date, current: date) == LibraryListSort(column: .date, ascending: true))
        #expect(LibraryListSort.tapping(.name, current: date) == LibraryListSort(column: .name, ascending: true))
        #expect(LibraryListSort.tapping(.rating, current: date).ascending == false)
    }

    @Test func libraryColumnsSetTheLibrarysOrderAndLocalOnesDoNot() {
        #expect(LibraryListSort(column: .date, ascending: false).libraryOrder == .dateTakenNewest)
        #expect(LibraryListSort(column: .iso, ascending: true).libraryOrder == .isoAscending)
        #expect(LibraryListSort(column: .shutter, ascending: true).libraryOrder == .shutterSpeedFastest)
        for column in [LibraryListColumn.name, .camera, .lens, .rating] {
            #expect(LibraryListSort(column: column, ascending: true).libraryOrder == nil)
        }
        #expect(LibraryListSort.following(.focalLengthDescending) == LibraryListSort(column: .focal, ascending: false))
        // Date Modified has no column: no header shows a sort.
        #expect(LibraryListSort.following(.dateModifiedNewest) == nil)
    }

    @Test func rowsComeNewestFirstThenByALocalColumnWithMissingValuesLast() {
        // Bottom-anchored library order: the sort's first row is last.
        let items = [item("a", name: "b.jpg", date: 1), item("b", name: nil, date: 2), item("c", name: "A.jpg", date: 3)]
        #expect(LibraryListSort.order(items, local: nil, details: [:]) == [2, 1, 0])
        let byName = LibraryListSort.order(items, local: LibraryListSort(column: .name, ascending: true), details: [:])
        #expect(byName.map { items[$0].assetId } == ["c", "a", "b"])
        let byNameDown = LibraryListSort.order(items, local: LibraryListSort(column: .name, ascending: false), details: [:])
        #expect(byNameDown.map { items[$0].assetId } == ["a", "c", "b"])
    }

    @Test func ratingAndCameraSortOnTheDetailsAndTiesKeepTheLibraryOrder() {
        let items = [item("a", name: "1"), item("b", name: "2"), item("c", name: "3"), item("d", name: "4")]
        let details = ["a": details(camera: "Sony", rating: 3), "b": details(camera: "canon", rating: 5),
                       "c": details(camera: "Sony", rating: 3), "d": details(camera: nil, rating: 0)]
        let byRating = LibraryListSort.order(items, local: LibraryListSort(column: .rating, ascending: false), details: details)
        // Library order is d, c, b, a; the two 3s keep it (c before a).
        #expect(byRating.map { items[$0].assetId } == ["b", "c", "a", "d"])
        let byCamera = LibraryListSort.order(items, local: LibraryListSort(column: .camera, ascending: true), details: details)
        #expect(byCamera.map { items[$0].assetId } == ["b", "c", "a", "d"])
    }

    @Test func aLibraryColumnLeavesTheRowsInTheLibrarysOrder() {
        let items = [item("a", name: "z"), item("b", name: "a")]
        #expect(LibraryListSort.order(items, local: LibraryListSort(column: .iso, ascending: true), details: [:]) == [1, 0])
    }

    @Test func atTheBoardsWidthEveryColumnHasTheBoardsWidth() {
        let layout = LibraryListLayout.resolve(width: 1016, isSelecting: true)
        #expect(!layout.isCompact)
        #expect(layout.tickWidth == 36)
        #expect(layout.cells.map(\.column) == LibraryListColumn.touchColumns)
        let widths = Dictionary(uniqueKeysWithValues: layout.cells.map { ($0.column, $0.width) })
        #expect(widths[.name] == 168)
        #expect(widths[.date] == 134)
        #expect(widths[.camera] == 172)
        #expect(widths[.lens] == 138)
        #expect(widths[.rating] == 74)
        #expect(layout.cells.first?.x == 36)
        #expect(layout.cells.last.map { $0.x + $0.width } == 1012)
    }

    @Test func narrowerContentDropsLensAndExposureBeforeCamera() {
        // The inspector column open beside a 1016pt list (AC-4): 656pt.
        let layout = LibraryListLayout.resolve(width: 656, isSelecting: true)
        let shown = layout.cells.map(\.column)
        #expect(!shown.contains(.lens))
        #expect(!shown.contains(.shutter))
        #expect(shown.contains(.camera))
        #expect(shown.contains(.name) && shown.contains(.date) && shown.contains(.iso) && shown.contains(.rating))
        #expect(layout.cells.last.map { $0.x + $0.width }! <= 656)
        #expect((layout.cells.first { $0.column == .name }?.width ?? 0) >= 168)
    }

    @Test func aPhoneWideListIsCompact() {
        #expect(LibraryListLayout.resolve(width: 402, isSelecting: false).isCompact)
        #expect(LibraryListLayout.resolve(width: 559, isSelecting: true).isCompact)
        #expect(!LibraryListLayout.resolve(width: 951 - 84, isSelecting: false).isCompact)
    }

    @Test func gridAndListAreTheMenuBarsRowsAndTheirKeys() {
        #expect(LibraryViewMode.grid.command == .asGrid)
        #expect(LibraryViewMode.list.command == .asList)
        #expect(AppCommand.asGrid.isBuilt && AppCommand.asList.isBuilt)
        #expect(AppCommand.asGrid.menuKey?.modifiers == [.command])
        #expect(CommandCatalog.builtMenuBar(.view).first?.map(\.command) == [.asGrid, .asList])
        // ⌘1 / ⌘2 answer on the Library at its root only.
        let elsewhere = ShellCommandPublisher.enabled(selection: nil, inspectorShown: nil, canGoBack: false, canSearch: true)
        #expect(!elsewhere.contains(.asList))
        let library = ShellCommandPublisher.enabled(selection: nil, inspectorShown: false, canGoBack: false, canSearch: true)
        #expect(library.isSuperset(of: [.asGrid, .asList]))
    }

    @Test func aLocalSortLastsOnlyWhileTheLibraryKeepsItsOrder() {
        let byName = LibraryListSort(column: .name, ascending: true)
        let stored = byName.storageValue(over: .dateTakenNewest)
        #expect(LibraryListSort.restored(stored, librarySort: .dateTakenNewest) == byName)
        // Sort By changed since (in the grid, say): the local order is gone.
        #expect(LibraryListSort.restored(stored, librarySort: .fileSizeLargest) == nil)
        // A library column is never stored as local.
        #expect(LibraryListSort.restored("iso|ascending|dateTakenNewest", librarySort: .dateTakenNewest) == nil)
        #expect(LibraryListSort.restored("", librarySort: .dateTakenNewest) == nil)
    }

    @Test func aFlexibleColumnNeverGoesUnderItsMinimum() {
        // Lens dropped, Camera kept: the weights alone would give Name < 168.
        for width in stride(from: 560.0, through: 1400, by: 7) {
            let layout = LibraryListLayout.resolve(width: width, isSelecting: true)
            for cell in layout.cells where LibraryListLayout.fixedWidth(cell.column) == nil {
                #expect(cell.width >= LibraryListLayout.flexibleShare(cell.column).minimum - 0.001, "\(cell.column) at \(width)")
            }
            #expect((layout.cells.last.map { $0.x + $0.width } ?? 0) <= width)
        }
    }

    @Test func accessibilityTextSizesTakeTheTwoLineRows() {
        #expect(LibraryListLayout.resolve(width: 1016, isSelecting: false, forcesCompact: true).isCompact)
    }

    @Test func shutterHasOneUnit() {
        #expect(LibraryListColumn.shutterText("1/200s") == "1/200 s")
        #expect(LibraryListColumn.shutterText("1/250") == "1/250 s")
        #expect(LibraryListColumn.shutterText("2.5 s") == "2.5 s")
    }

    @Test func starsReadAsTheBoardDrawsThem() {
        #expect(ListStarText.text(4) == "★★★★·")
        #expect(ListStarText.text(9) == "★★★★★")
        #expect(ListStarText.text(-1) == "·····")
    }
}
