import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import ShotDex

/// FS-21.01b §1 — which root a window gets: AC-20, AC-21, AC-21b.
@Suite struct ShellLayoutTests {
    /// AC-21: the marks at 700 and 1100.
    @Test func marksAt700And1100() {
        #expect(ShellLayout.resolve(windowWidth: 699, idiom: .pad) == .phone)
        #expect(ShellLayout.resolve(windowWidth: 700, idiom: .pad) == .overlaySidebar)
        #expect(ShellLayout.resolve(windowWidth: 1099, idiom: .pad) == .overlaySidebar)
        #expect(ShellLayout.resolve(windowWidth: 1100, idiom: .pad) == .pinnedSidebar)
    }

    /// AC-21b: real window sizes; only the width counts.
    @Test(arguments: [
        (CGSize(width: 1376, height: 1032), ShellLayout.pinnedSidebar),
        (CGSize(width: 1210, height: 834), .pinnedSidebar),
        (CGSize(width: 1032, height: 1376), .overlaySidebar),
        (CGSize(width: 834, height: 1210), .overlaySidebar),
        (CGSize(width: 688, height: 1032), .phone),
    ])
    func realWindows(size: CGSize, expected: ShellLayout) {
        #expect(ShellLayout.resolve(windowWidth: size.width, idiom: .pad) == expected)
    }

    /// AC-20: Split View's third and Slide Over are the phone layout.
    @Test func splitViewThirdIsPhone() {
        #expect(ShellLayout.resolve(windowWidth: 320, idiom: .pad) == .phone)
        #expect(ShellLayout.resolve(windowWidth: 507, idiom: .pad) == .phone)
    }

    /// Plan R1: the Duo's 951pt inner screen and every iPhone keep the phone layout.
    @Test func phonesNeverGetTheFrame() {
        for width in [402.0, 466, 951, 1376] {
            #expect(ShellLayout.resolve(windowWidth: width, idiom: .phone) == .phone)
        }
    }

    @Test func whatEachLayoutShows() {
        #expect(!ShellLayout.phone.usesFrame)
        #expect(ShellLayout.overlaySidebar.usesFrame && !ShellLayout.overlaySidebar.showsSidebarAtFirst && !ShellLayout.overlaySidebar.inspectorIsColumn)
        #expect(ShellLayout.pinnedSidebar.showsSidebarAtFirst && ShellLayout.pinnedSidebar.inspectorIsColumn)
        #expect(ShellLayout.sidebarWidth == 320 && ShellLayout.inspectorWidth == 360)
    }

    /// FS-21 K8, AC-39/AC-58: a tier-D tool keeps its 360pt inspector column
    /// in portrait (1032, 834) where the Library's is a sheet; the phone
    /// layout — the Duo's 951pt inner screen included — keeps its own.
    @Test func toolsKeepTheInspectorColumnInPortrait() {
        for width in [1376.0, 1032, 834, 700] {
            #expect(ShellLayout.resolve(windowWidth: width, idiom: .pad).toolInspectorIsColumn)
        }
        #expect(!ShellLayout.resolve(windowWidth: 1032, idiom: .pad).inspectorIsColumn)
        #expect(!ShellLayout.resolve(windowWidth: 699, idiom: .pad).toolInspectorIsColumn)
        #expect(!ShellLayout.resolve(windowWidth: 951, idiom: .phone).toolInspectorIsColumn)
    }
}

/// FS-21.01 §2 — the sidebar's groups and rows: AC-1, AC-2, AC-61.
@Suite struct SidebarItemTests {
    /// AC-1: four groups, Library's five rows, Utilities' six in the board's order.
    @Test func groupsAndRows() {
        #expect(SidebarItem.Group.allCases == [.library, .sources, .collections, .utilities])
        #expect(SidebarItem.rows(in: .library, sourceIds: [], smartAlbumIds: [])
            == [.allPhotos, .favorites, .videos, .raw, .recentlyAdded])
        #expect(SidebarItem.rows(in: .utilities, sourceIds: [], smartAlbumIds: [])
            == [.onThisDevice, .statistics, .duplicates, .eventAlbums, .collages, .onServer])
        #expect(SidebarItem.rows(in: .sources, sourceIds: ["photos", "t7"], smartAlbumIds: [])
            == [.source("photos"), .source("t7")])
        #expect(SidebarItem.rows(in: .collections, sourceIds: [], smartAlbumIds: ["night"])
            == [.onThisDay, .albums, .smartAlbum("night")])
    }

    /// Every row belongs to the group it is listed in — none lost, none twice.
    @Test func everyRowIsInItsGroup() {
        for group in SidebarItem.Group.allCases {
            for row in SidebarItem.rows(in: group, sourceIds: ["s"], smartAlbumIds: ["a"]) {
                #expect(row.group == group)
            }
        }
        #expect(SidebarItem.utilities.group == .utilities)
    }

    /// AC-2 / AC-61: Library and Sources rows show the grid; the rest their own screen.
    @Test func whichRowsShowTheGrid() {
        let allLibraryRowsShowTheGrid = SidebarItem.libraryRows.allSatisfy { $0.showsLibraryGrid }
        #expect(allLibraryRowsShowTheGrid)
        #expect(SidebarItem.source("t7").showsLibraryGrid)
        let others: [SidebarItem] = SidebarItem.collectionRows + SidebarItem.utilityRows + [.utilities, .smartAlbum("a")]
        let anyOtherShowsTheGrid = others.contains { $0.showsLibraryGrid }
        #expect(!anyOtherShowsTheGrid)
    }

    /// FS-21.01b §1: crossing 700pt keeps the place — the tab of a row, and
    /// the row a tab lands on.
    @Test func tabProjection() {
        #expect(SidebarItem.raw.tab == .library)
        #expect(SidebarItem.source("x").tab == .library)
        #expect(SidebarItem.smartAlbum("x").tab == .collections)
        #expect(SidebarItem.statistics.tab == .utilities)
        #expect(SidebarItem.item(for: .library, keeping: .favorites) == .favorites)
        #expect(SidebarItem.item(for: .library, keeping: .statistics) == .allPhotos)
        #expect(SidebarItem.item(for: .collections, keeping: nil) == .albums)
        #expect(SidebarItem.item(for: .utilities, keeping: .duplicates) == .duplicates)
        #expect(SidebarItem.item(for: .utilities, keeping: .albums) == .utilities)
    }

    /// FS-01.07: every row survives the scene storage round trip.
    @Test func restorationRoundTrip() {
        let all = SidebarItem.libraryRows + SidebarItem.collectionRows + SidebarItem.utilityRows
            + [.utilities, .source("A:B/c"), .smartAlbum("1F2E")]
        for item in all {
            #expect(SidebarItem(storageKey: item.storageKey) == item)
        }
        #expect(SidebarItem(storageKey: "") == nil)
        #expect(SidebarItem(storageKey: "source:") == nil)
        #expect(SidebarItem(storageKey: "places") == nil)
    }

    /// FS-21.01 AC-1: a window saved on the removed Video Projects row has no
    /// row to restore, and its tab gives a page that exists.
    @Test func aWindowSavedOnVideoProjectsFallsBack() {
        #expect(SidebarItem(storageKey: "videoProjects") == nil)
        #expect(SidebarItem.item(for: .utilities, keeping: nil) == .utilities)
    }

    @Test func goneRowsAreNotAvailable() {
        #expect(!SidebarItem.source("gone").isAvailable(sourceIds: ["here"], smartAlbumIds: []))
        #expect(SidebarItem.smartAlbum("a").isAvailable(sourceIds: [], smartAlbumIds: ["a"]))
        #expect(SidebarItem.statistics.isAvailable(sourceIds: [], smartAlbumIds: []))
        #expect(!SidebarItem.album("gone").isAvailable(sourceIds: [], smartAlbumIds: [], albumIds: ["here"]))
        // Albums not read yet: the restored album row stays until they are.
        #expect(SidebarItem.album("a").isAvailable(sourceIds: [], smartAlbumIds: []))
    }

    /// FS-21.01 §2: Albums › opens a flat list of albums right under it, one
    /// level in; collapsed, the albums are gone and the smart albums follow.
    @Test func albumsExpandInPlace() {
        #expect(SidebarItem.collectionRows(smartAlbumIds: ["night"], albumIds: ["iceland", "kyoto"], isAlbumsExpanded: true)
            == [.onThisDay, .albums, .album("iceland"), .album("kyoto"), .smartAlbum("night")])
        #expect(SidebarItem.collectionRows(smartAlbumIds: ["night"], albumIds: ["iceland"], isAlbumsExpanded: false)
            == SidebarItem.rows(in: .collections, sourceIds: [], smartAlbumIds: ["night"]))
        #expect(SidebarItem.album("iceland").isNested)
        #expect(!SidebarItem.albums.isNested)
        #expect(SidebarItem.album("iceland").group == .collections)
        #expect(SidebarItem.album("iceland").tab == .collections)
        #expect(!SidebarItem.album("iceland").showsLibraryGrid)
        #expect(SidebarItem(storageKey: SidebarItem.album("A/B:1").storageKey) == .album("A/B:1"))
        #expect(SidebarItem(storageKey: "album:") == nil)
    }

    /// A library with sources beside Photos keeps ShotDex albums (FS-19.05 §6):
    /// they sit under Albums › after the Photos albums, take drops, and a
    /// restored row stays only while either list has it (row 22d2).
    @Test func shotDexAlbumsSitUnderAlbums() {
        let photos = "9F2C1A/L0/040", shotDex = "6D3B7E2A-1F4C-4B8E-9A0D-2C5E7F1A3B9C"
        #expect(SidebarItem.collectionRows(smartAlbumIds: [], albumIds: [photos, shotDex], isAlbumsExpanded: true)
            == [.onThisDay, .albums, .album(photos), .album(shotDex)])
        #expect(SidebarItem.album(shotDex).acceptsPhotoDrop)
        #expect(SidebarItem(storageKey: SidebarItem.album(shotDex).storageKey) == .album(shotDex))
        #expect(SidebarItem.album(shotDex).isAvailable(sourceIds: [], smartAlbumIds: [], albumIds: [photos, shotDex]))
        #expect(!SidebarItem.album(shotDex).isAvailable(sourceIds: [], smartAlbumIds: [], albumIds: [photos]))
    }

    /// AC-17–19 (plan task 37): only a plain album takes a dropped photo; a
    /// smart album, Statistics, Utilities and the Library rows never light up.
    @Test func dropPolicy() {
        #expect(SidebarItem.album("iceland").acceptsPhotoDrop)
        let refusing: [SidebarItem] = SidebarItem.libraryRows + SidebarItem.collectionRows + SidebarItem.utilityRows
            + [.utilities, .smartAlbum("night"), .source("photos")]
        let anyRefusingAccepts = refusing.contains { $0.acceptsPhotoDrop }
        #expect(!anyRefusingAccepts)
    }
}

/// FS-21.01b §2 — the toolbar's subtitle: AC-47, AC-48.
@Suite struct ToolbarSubtitleTests {
    private let count = "54,027 photos · 1,204 videos"

    /// AC-47: sidebar hidden and indexing → progress, not the count.
    @Test func hiddenSidebarShowsProgress() {
        let progress = IndexProgress(processed: 42, total: 100)
        let line = ToolbarSubtitle.line(countLine: count, isIndexing: true, progress: progress, isSidebarVisible: false)
        #expect(line == ToolbarSubtitle.progressLine(progress))
        #expect(line != count)
    }

    /// AC-47: sidebar shown → the count; the foot carries the progress.
    @Test func shownSidebarKeepsTheCount() {
        let progress = IndexProgress(processed: 42, total: 100)
        #expect(ToolbarSubtitle.line(countLine: count, isIndexing: true, progress: progress, isSidebarVisible: true) == count)
    }

    /// AC-48: the run ends → the count again.
    @Test func finishedRunShowsTheCount() {
        #expect(ToolbarSubtitle.line(countLine: count, isIndexing: false, progress: nil, isSidebarVisible: false) == count)
    }

    /// The sidebar foot at rest: how long ago, and no age for a future date.
    @Test func upToDateLine() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(ToolbarSubtitle.upToDate(lastIndexedAt: nil, now: now) == ToolbarSubtitle.upToDate(lastIndexedAt: now.addingTimeInterval(60), now: now))
        #expect(ToolbarSubtitle.upToDate(lastIndexedAt: now.addingTimeInterval(-10), now: now).contains("just now"))
        let older = ToolbarSubtitle.upToDate(lastIndexedAt: now.addingTimeInterval(-120), now: now)
        #expect(older.contains("indexed") && older.contains("2"))
    }

    @Test func progressBeforeTheTotalIsKnown() {
        #expect(ToolbarSubtitle.progressLine(nil) == ToolbarSubtitle.progressLine(IndexProgress(processed: 0, total: 0)))
        #expect(ToolbarSubtitle.progressLine(IndexProgress(processed: 1, total: 4)).contains("25"))
    }
}

/// FS-21.01b §1 — the frame's row and the phone's tab stay in step, so a
/// window crossing 700pt keeps its place; routes land on rows.
@MainActor
@Suite struct ShellNavigationSyncTests {
    @Test func rowMovesTheTab() {
        let navigation = AppNavigation()
        navigation.sidebarItem = .statistics
        #expect(navigation.selectedTab == .utilities)
        navigation.sidebarItem = .smartAlbum("night")
        #expect(navigation.selectedTab == .albums)
        navigation.sidebarItem = .source("t7")
        #expect(navigation.selectedTab == .library)
    }

    @Test func tabMovesTheRowAndKeepsARowOfTheSameTab() {
        let navigation = AppNavigation()
        navigation.sidebarItem = .raw
        navigation.selectedTab = .library
        #expect(navigation.sidebarItem == .raw)
        navigation.selectedTab = .utilities
        #expect(navigation.sidebarItem == .utilities)
        navigation.selectedTab = .search
        #expect(navigation.sidebarItem == .utilities)
    }

    @Test func routesLandOnRows() {
        let navigation = AppNavigation()
        navigation.sidebarItem = .duplicates
        var albums = NavigationPath(), utilities = NavigationPath()
        navigation.handle(.statistics, albumsPath: &albums, utilitiesPath: &utilities)
        #expect(navigation.sidebarItem == .statistics)
        navigation.openLibrary(with: FilterCriteria())
        #expect(navigation.sidebarItem == .allPhotos)
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        navigation.openOnThisDay(date: day)
        #expect(navigation.sidebarItem == .onThisDay)
        #expect(navigation.sidebarOnThisDayDate == day)
    }

    /// A screen built after the request opens it once, never twice.
    @Test func pendingRoutesAreTakenOnce() {
        let navigation = AppNavigation()
        #expect(navigation.takePendingPhoto() == nil)
        #expect(!navigation.takeAdvancedSearchRequest())
        navigation.openPhoto(assetId: "A")
        navigation.openAdvancedSearch()
        #expect(navigation.takePendingPhoto() == "A")
        #expect(navigation.takePendingPhoto() == nil)
        #expect(navigation.takeAdvancedSearchRequest())
        #expect(!navigation.takeAdvancedSearchRequest())
    }

    /// FS-21 AC-61 (row 22c4): a page item that is also a sidebar row opens
    /// as that row — selected, a root (empty path, no Back).
    @Test func pageItemWithARowSelectsItAndLeavesThePathEmpty() {
        let navigation = AppNavigation()
        navigation.sidebarItem = .utilities
        var path = NavigationPath([BackupScreenDestination()])
        navigation.openPageItem(StatisticsDestination(), row: SidebarItem(pageDestination: StatisticsDestination()), path: &path)
        #expect(navigation.sidebarItem == .statistics)
        #expect(navigation.selectedTab == .utilities)
        #expect(path.isEmpty)
    }

    /// The row already chosen: back to its root, never a push of itself.
    @Test func pageItemForTheChosenRowGoesToItsRoot() {
        let navigation = AppNavigation()
        navigation.sidebarItem = .duplicates
        var path = NavigationPath([HiddenPhotosDestination()])
        navigation.openPageItem(DuplicatesDestination(), row: .duplicates, path: &path)
        #expect(navigation.sidebarItem == .duplicates)
        #expect(path.isEmpty)
    }

    /// A stale push under the page is dropped too: the row is a root.
    @Test func pageItemWithARowClearsAnyPush() {
        let navigation = AppNavigation()
        navigation.sidebarItem = .albums
        var path = NavigationPath([HiddenPhotosDestination()])
        navigation.openPageItem(SmartAlbumDestination(id: "night"), row: .smartAlbum("night"), path: &path)
        #expect(navigation.sidebarItem == .smartAlbum("night"))
        #expect(path.isEmpty)
    }

    /// Backup, Cloud, Hidden, a system album: no row, so they push with Back.
    @Test func pageItemWithoutARowPushes() {
        let navigation = AppNavigation()
        navigation.sidebarItem = .utilities
        var path = NavigationPath()
        navigation.openPageItem(BackupScreenDestination(), row: SidebarItem(pageDestination: BackupScreenDestination()), path: &path)
        #expect(navigation.sidebarItem == .utilities)
        #expect(path.count == 1)
    }

    /// Every Utilities page tool that is a sidebar row maps to it; the others
    /// have none.
    @Test func pageDestinationsMapToRows() {
        #expect(SidebarItem(pageDestination: StatisticsDestination()) == .statistics)
        #expect(SidebarItem(pageDestination: OnThisIPhoneDestination()) == .onThisDevice)
        #expect(SidebarItem(pageDestination: DuplicatesDestination()) == .duplicates)
        #expect(SidebarItem(pageDestination: EventAlbumsDestination()) == .eventAlbums)
        #expect(SidebarItem(pageDestination: CreationsDestination()) == .collages)
        #expect(SidebarItem(pageDestination: OnServerDestination()) == .onServer)
        #expect(SidebarItem(pageDestination: OnThisDayDestination()) == .onThisDay)
        #expect(SidebarItem(pageDestination: SmartAlbumDestination(id: "s")) == .smartAlbum("s"))
        #expect(SidebarItem(pageDestination: ShotDexAlbumDestination(id: "a")) == .album("a"))
        // The six Utilities rows are all reachable from the page.
        let destinations: [any Hashable] = [
            StatisticsDestination(), OnThisIPhoneDestination(), DuplicatesDestination(), EventAlbumsDestination(),
            CreationsDestination(), OnServerDestination(),
        ]
        let mapped = destinations.map { SidebarItem(pageDestination: $0) }
        #expect(Set(mapped.compactMap { $0 }) == Set(SidebarItem.utilityRows))
        // No row: these push.
        #expect(SidebarItem(pageDestination: BackupScreenDestination()) == nil)
        #expect(SidebarItem(pageDestination: OnCloudDestination()) == nil)
        #expect(SidebarItem(pageDestination: HiddenPhotosDestination()) == nil)
        #expect(SidebarItem(pageDestination: OnThisDayDestination(date: Date(timeIntervalSince1970: 1_790_000_000))) == nil)
        // A Photos album id is a String: the page passes its row itself.
        #expect(SidebarItem(pageDestination: "album-id") == nil)
    }

    @Test func placesOfTheGridRows() {
        #expect(ShellSplitView.place(for: .allPhotos) == nil)
        #expect(ShellSplitView.place(for: .favorites) == .favorites)
        #expect(ShellSplitView.place(for: .recentlyAdded) == .recentlyAdded)
        // A source's place is a rule query (rules carry their own ids).
        if case .rules(let query) = ShellSplitView.place(for: .source("t7")) {
            #expect(query.rules.map(\.text) == ["t7"])
        } else {
            Issue.record("a source row should show its source's place")
        }
        #expect(ShellSplitView.place(for: .statistics) == nil)
    }
}
