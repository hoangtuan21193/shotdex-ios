import Foundation
import SwiftUI
import Testing
@testable import ShotDex

@MainActor
struct IntentRoutingTests {

    @Test func libraryRequestSelectsTheLibraryTab() {
        let navigation = AppNavigation()
        navigation.selectedTab = .albums
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.library, albumsPath: &path, utilitiesPath: &utilities)

        #expect(navigation.selectedTab == .library)
    }

    @Test func searchRequestHandsTheQueryToTheLibrary() {
        let navigation = AppNavigation()
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.search("Canon 85mm"), albumsPath: &path, utilitiesPath: &utilities)

        #expect(navigation.selectedTab == .library)
        #expect(navigation.pendingSearchQuery == "Canon 85mm")
    }

    @Test func favoritesRequestFiltersTheLibrary() {
        let navigation = AppNavigation()
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.favorites, albumsPath: &path, utilitiesPath: &utilities)

        #expect(navigation.selectedTab == .library)
        #expect(navigation.pendingLibraryFilter?.favoritesOnly == true)
    }

    /// A spoken or typed camera name rarely matches the indexed body verbatim,
    /// so it has to arrive as a contains-term, not an exact-set member.
    @Test func cameraRequestUsesAContainsTerm() {
        let navigation = AppNavigation()
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.camera("R6"), albumsPath: &path, utilitiesPath: &utilities)

        #expect(navigation.pendingLibraryFilter?.cameraBodyTerms == ["R6"])
        #expect(navigation.pendingLibraryFilter?.cameraBodies.isEmpty == true)
    }

    /// Statistics lives in the Utilities tab, so a Shortcut asking for it
    /// pushes it there.
    @Test func statisticsRequestPushesOntoTheUtilitiesTab() {
        let navigation = AppNavigation()
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.statistics, albumsPath: &path, utilitiesPath: &utilities)

        #expect(navigation.selectedTab == .utilities)
        #expect(utilities.count == 1)
    }

    @Test func spotlightIdentifiersMapBackToRequests() {
        #expect(
            SpotlightIndexer.request(forSpotlightIdentifier: "shotdex://camera/Canon EOS R6")
                == .camera("Canon EOS R6")
        )
        #expect(
            SpotlightIndexer.request(forSpotlightIdentifier: "shotdex://lens/RF 85mm F1.2")
                == .search("RF 85mm F1.2")
        )
        #expect(SpotlightIndexer.request(forSpotlightIdentifier: "something-else") == nil)
    }

    // MARK: Handoff

    @Test func handedOverPhotoOpensOnTheLibraryTab() {
        let navigation = AppNavigation()
        navigation.selectedTab = .albums
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.photo(assetId: "ABC/L0/001"), albumsPath: &path, utilitiesPath: &utilities)

        #expect(navigation.selectedTab == .library)
        #expect(navigation.pendingPhotoAssetId == "ABC/L0/001")
    }

    /// Handing the same photo over twice has to open it twice. The identifier
    /// alone cannot say so — it is unchanged — which is what the token is for.
    @Test func handingTheSamePhotoTwiceFiresTwice() {
        let navigation = AppNavigation()
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.photo(assetId: "same"), albumsPath: &path, utilitiesPath: &utilities)
        let first = navigation.pendingPhotoToken
        navigation.handle(.photo(assetId: "same"), albumsPath: &path, utilitiesPath: &utilities)

        #expect(navigation.pendingPhotoToken != first)
    }

    /// A Handoff payload is a cloud identifier, so an activity of any other
    /// type, or one without that key, resolves to nothing rather than being
    /// guessed at.
    @Test func foreignActivityResolvesToNothing() async {
        let wrongType = NSUserActivity(activityType: "com.example.other")
        wrongType.userInfo = ["cloudIdentifier": "whatever"]
        #expect(await HandoffActivity.localIdentifier(from: wrongType) == nil)

        let noPayload = NSUserActivity(activityType: HandoffActivity.viewPhoto)
        #expect(await HandoffActivity.localIdentifier(from: noPayload) == nil)
    }

    // MARK: The widget list from a widget (FS-08.04 §5e, AC-77)

    @Test func aWidgetAskingForMusicOpensTheWidgetList() {
        let navigation = AppNavigation()
        var path = NavigationPath()
        var utilities = NavigationPath()

        navigation.handle(.widgetSettings, albumsPath: &path, utilitiesPath: &utilities)

        // The phone's tab and its stack, and the iPad frame's row and push.
        #expect(navigation.selectedTab == .utilities)
        #expect(utilities.count == 1)
        #expect(navigation.sidebarItem == .utilities)
        #expect(navigation.wantsWidgetLibraryInFrame)
    }

    @Test func aWidgetTapClosesSettingsOverTheList() {
        let navigation = AppNavigation()
        navigation.isSettingsSheetPresented = true
        var path = NavigationPath()
        var utilities = NavigationPath()
        navigation.handle(.widgetSettings, albumsPath: &path, utilitiesPath: &utilities)
        #expect(!navigation.isSettingsSheetPresented)
    }

    // MARK: Settings at a row

    @Test func closingSettingsDropsARowNobodyLandedOn() {
        let navigation = AppNavigation()
        navigation.openSettings(at: .unknownCameras)
        navigation.isSettingsSheetPresented = false
        #expect(navigation.consumePendingSettingsRow() == nil)
    }

    @Test func aSettingsRequestThatCannotShowIsWithdrawn() async throws {
        // The editor covers the root, so Settings never appears.
        let navigation = AppNavigation()
        navigation.settingsAppearTimeout = .milliseconds(50)
        navigation.openSettings(at: .unknownCameras)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!navigation.isSettingsSheetPresented)
        // The next plain open starts at the top, and the gear works again.
        #expect(navigation.consumePendingSettingsRow() == nil)
    }

    @Test func aSettingsRequestThatShowsIsKept() async throws {
        let navigation = AppNavigation()
        navigation.settingsAppearTimeout = .milliseconds(50)
        navigation.openSettings(at: .unknownCameras)
        navigation.isSettingsScreenShown = true
        try await Task.sleep(for: .milliseconds(400))
        #expect(navigation.isSettingsSheetPresented)
    }

    @Test func settingsAlreadyOpenGetsTheNewRowToo() {
        let navigation = AppNavigation()
        navigation.isSettingsSheetPresented = true
        navigation.isSettingsScreenShown = true
        let before = navigation.settingsRowToken
        navigation.openSettings(at: .unknownCameras)
        #expect(navigation.settingsRowToken == before + 1)
        #expect(navigation.isSettingsSheetPresented)
    }
}