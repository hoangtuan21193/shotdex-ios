import Foundation
import SwiftUI

/// Cross-tab navigation state: which tab is selected, plus programmatic
/// jumps like "open Library filtered by this camera" from Statistics.
@MainActor
@Observable
final class AppNavigation {
    var selectedTab: AppTab = .library {
        didSet {
            // A tab chosen on the phone layout (or by a Shortcut) moves the
            // iPad frame's sidebar to a row of the same tab, so widening the
            // window lands on it (FS-21.01b §1).
            guard selectedTab != oldValue, let tab = selectedTab.sidebarTab else { return }
            let row = SidebarItem.item(for: tab, keeping: sidebarItem)
            if row != sidebarItem { sidebarItem = row }
        }
    }

    /// The iPad frame's sidebar row (FS-21.01 §2): which place the content
    /// area shows. Kept in step with `selectedTab` both ways, so a window
    /// that crosses 700pt keeps its place (FS-21.01b §1).
    var sidebarItem: SidebarItem = .allPhotos {
        didSet {
            guard sidebarItem != oldValue else { return }
            // A reminder's day lasts while its row is open; picked by hand
            // later, On This Day opens on today.
            if sidebarItem != .onThisDay { sidebarOnThisDayDate = nil }
            let tab = AppTab(sidebarItem.tab)
            if tab != selectedTab { selectedTab = tab }
        }
    }

    /// Whether the Settings sheet is showing. Closing it drops a row nobody
    /// landed on, so the next plain open starts at the top.
    var isSettingsSheetPresented = false {
        didSet {
            if !isSettingsSheetPresented { pendingSettingsRow = nil }
        }
    }

    /// Set by `SettingsScreen` while it is on screen. A request to open
    /// Settings checks it: when something else already covers the root (the
    /// editor, a sheet) the cover cannot go up, and the request is withdrawn
    /// rather than left half-set (FS-08.04 §5e).
    var isSettingsScreenShown = false {
        didSet {
            // Appeared, however late: the request was honoured.
            if isSettingsScreenShown { settingsAppearWatch?.cancel() }
        }
    }

    /// The pending check that withdraws a request Settings never showed for.
    private var settingsAppearWatch: Task<Void, Never>?

    /// How long a request waits for Settings to appear before it is
    /// withdrawn. Long enough for a cold launch from a widget tap.
    var settingsAppearTimeout: Duration = .seconds(3)

    /// Bumped with every `openSettings(at:)`, so a Settings already on screen
    /// lands on the new row too — its first-appear task has long run.
    private(set) var settingsRowToken = 0

    // MARK: iPad menu bar (FS-21.01 §7, plan task 29)

    /// The content's inspector, while the frame's screen has one: shown or
    /// not, for View › Show/Hide Inspector. Nil: no inspector to toggle.
    var frameInspectorShown: Bool?
    /// Bumped by View › Show Inspector (⌥⌘I); the screen with the inspector
    /// toggles it.
    private(set) var inspectorToggleToken = 0
    /// Set by Edit › Search (⌘F); the frame's search field takes the caret
    /// and clears it — waiting while All Photos mounts when another row was open.
    var pendingFrameSearchFocus = false

    func toggleFrameInspector() {
        inspectorToggleToken &+= 1
    }

    /// Set by Go › Go to Date…; the Library grid opens its date sheet and
    /// clears it — waiting while All Photos mounts when another row was open.
    var pendingGoToDate = false

    /// Go › Go to Date…: the dates are the Library grid's, so a window on
    /// another row goes to All Photos first (FS-21.01b §5, row 22e).
    func openGoToDate() {
        if !sidebarItem.showsLibraryGrid { sidebarItem = .allPhotos }
        pendingGoToDate = true
    }

    /// An item chosen on the Utilities or Collections page in the iPad frame
    /// (FS-21.01 §2, AC-61, row 22c4). One that is also a sidebar row — `row`
    /// — opens exactly as that row does: the row is selected, its screen is
    /// the content's root, there is no Back, and Show Sidebar stays where it
    /// always is. Anything else is pushed onto the content's stack, with Back.
    func openPageItem(_ value: some Hashable, row: SidebarItem?, path: inout NavigationPath) {
        guard let row else {
            path.append(value)
            return
        }
        // The row already chosen goes back to its root, as a re-tapped row does.
        path = NavigationPath()
        if row != sidebarItem { sidebarItem = row }
    }

    /// Edit › Search: the field lives on the Library grid's toolbar, so a
    /// window on another row goes to All Photos first.
    func focusFrameSearch() {
        if !sidebarItem.showsLibraryGrid { sidebarItem = .allPhotos }
        pendingFrameSearchFocus = true
    }

    /// Set while a screen is in photo multi-select mode. The iOS 26 native tab
    /// bar is hidden per-screen via `.toolbar(.hidden, for: .tabBar)`.
    /// Legacy: the pre-26 custom tab bar hides on this as well as on
    /// `selectionBar != nil` — the server browser (FS-17) picks photos with its
    /// own Download bar and sets only this.
    var hidesTabBar = false

    /// Published by the screen currently in multi-select so the root tab view
    /// can host the selection bar in the tab bar's own slot — the tab bar and
    /// the selection bar crossfade in place (one animation) instead of living in
    /// two different containers. `nil` when nothing is selecting.
    var selectionBar: SelectionBarModel?

    /// A culling pass asked for from a selection's ⋯ (FS-01.12b §5); the
    /// root presents it.
    var cullRequest: CullRequest?

    /// The Unlock sheet (FS-27 §5) for a paid action under the root's own
    /// screens; the root presents it. Covers and Settings present their own.
    var unlockRequest: UnlockRequest?

    /// The selection's *Caption & Keywords…* (FS-02.07 §5); the root presents it.
    var captionKeywordsRequest: CaptionKeywordsRequest?

    /// The selection's *Export…* (FS-03.07b §3); the root presents it.
    var fileExportRequest: FileExportRequest?

    /// Markup on a chosen photo (FS-05.05 §2); the root presents it.
    var markupRequest: MarkupRequest?

    /// Bottom inset a grid adds to its content while selecting. The selection
    /// chrome is now a floating `SelectionOverlay` on both tiers (not system safe
    /// area), so the grid gets no automatic clearance — this reserves room for the
    /// bottom action clusters (≈48pt bar + its padding + the home-indicator strip)
    /// so the last photo row stays visible and tappable beneath them.
    var selectionGridInset: CGFloat { 100 }

    /// Set by Statistics drill-downs; consumed by the Library model owner.
    var pendingLibraryFilter: FilterCriteria?

    /// A Settings row another tab asked to land on (Insights' unknown-sensor
    /// footer → Unknown Cameras); read once as Settings opens.
    private(set) var pendingSettingsRow: SettingsRowLabel?

    /// Free text a Shortcut or Spotlight asked the Library to search for.
    var pendingSearchQuery: String?

    /// A photo another device handed over, to open in the viewer.
    private(set) var pendingPhotoAssetId: String?
    /// Bumped with it, so handing over the same photo twice still opens it.
    private(set) var pendingPhotoToken = 0

    /// True when the handover asked for the editor rather than the viewer — the
    /// share sheet's **Edit in ShotDex**. Read once by the detail screen as it
    /// appears, then cleared, so a later visit to the same photo is a plain view.
    private(set) var pendingPhotoOpensEditor = false

    /// The token last opened by a Library screen, so a screen built after the
    /// request (the iPad frame builds it per row) opens it once and only once.
    @ObservationIgnored private var takenPhotoToken = 0
    @ObservationIgnored private var takenAdvancedSearchToken = 0

    /// The pending handover photo, if no screen has opened it yet.
    func takePendingPhoto() -> String? {
        guard pendingPhotoToken != takenPhotoToken, let id = pendingPhotoAssetId else { return nil }
        takenPhotoToken = pendingPhotoToken
        return id
    }

    /// Whether Advanced Search was asked for and not opened yet.
    func takeAdvancedSearchRequest() -> Bool {
        guard advancedSearchToken != takenAdvancedSearchToken else { return false }
        takenAdvancedSearchToken = advancedSearchToken
        return true
    }

    /// Switch to Library and open this photo's viewer.
    func openPhoto(assetId: String, opensEditor: Bool = false) {
        pendingPhotoAssetId = assetId
        pendingPhotoOpensEditor = opensEditor
        pendingPhotoToken &+= 1
        selectedTab = .library
        // In the iPad frame a Favorites or source row may not hold the
        // photo, and the grid could never scroll to it: open it on All Photos.
        if sidebarItem != .allPhotos { sidebarItem = .allPhotos }
    }

    /// The detail screen taking the request: it opens the editor once and the
    /// flag does not survive to the next photo.
    func consumePendingEditorRequest() -> Bool {
        defer { pendingPhotoOpensEditor = false }
        return pendingPhotoOpensEditor
    }

    /// Bumped when the user taps the Library tab while it's already selected;
    /// the Library grid jumps back to the newest photos. Monotonic so
    /// consecutive re-taps never compare equal for `.onChange`. Programmatic
    /// tab switches set `selectedTab` directly and never bump this.
    private(set) var libraryRetapToken = 0

    /// Bumped when the user chooses Advanced Search; the Library screen opens
    /// the advanced-search sheet. Monotonic for reliable `.onChange`. Routed
    /// through the Library tab because a sheet cannot be presented over the
    /// iOS 26 `.search`-role tab (SwiftUI suppresses it).
    private(set) var advancedSearchToken = 0

    /// Bumped when a tapped "On This Day" reminder should open that day.
    /// Monotonic for reliable `.onChange`. Routed through the Albums tab's
    /// navigation path (that is where the screen lives) rather than presented,
    /// for the same reason `openAdvancedSearch` is routed through Library.
    private(set) var onThisDayToken = 0

    /// The day the pending On This Day push should land on; consumed by the
    /// root tab view when it sets the Albums path.
    var pendingOnThisDayDate: Date?

    /// The day the iPad frame's On This Day row shows: a tapped reminder's.
    private(set) var sidebarOnThisDayDate: Date?

    func resetLibraryToRoot() {
        libraryRetapToken &+= 1
    }

    /// Switch to Library and open advanced search there.
    func openAdvancedSearch() {
        advancedSearchToken &+= 1
        selectedTab = .library
    }

    /// Switch to Albums and push On This Day for `date`.
    func openOnThisDay(date: Date) {
        pendingOnThisDayDate = date
        onThisDayToken &+= 1
        selectedTab = .albums
        // The iPad frame has no Collections stack: the reminder opens the row.
        sidebarOnThisDayDate = date
        sidebarItem = .onThisDay
    }

    /// Set by a widget tap that needs Utilities › Widgets; the iPad frame,
    /// whose stack is its own, pushes the list and clears it.
    var wantsWidgetLibraryInFrame = false
    private(set) var widgetLibraryToken = 0

    /// Opens Settings scrolled to `row`, the way a search result lands on it.
    func openSettings(at row: SettingsRowLabel) {
        pendingSettingsRow = row
        settingsRowToken &+= 1
        let token = settingsRowToken
        let wasPresented = isSettingsSheetPresented
        isSettingsSheetPresented = true
        // Already up (its own row token takes it to the row), or already
        // waiting on an earlier request's check.
        guard !wasPresented, !isSettingsScreenShown else { return }
        // A screen presented over the root (the editor, a sheet) keeps the
        // Settings cover from going up, and SwiftUI does not say so. Left
        // alone, the flag would stay on — the gear would then do nothing —
        // and the row would wait for the next plain open. Withdraw both;
        // what the user had open stays as it was.
        settingsAppearWatch?.cancel()
        settingsAppearWatch = Task { [weak self, timeout = settingsAppearTimeout] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, self.settingsRowToken == token,
                  !self.isSettingsScreenShown else { return }
            self.isSettingsSheetPresented = false
        }
    }

    /// Settings taking the request: it lands there once, and a later plain
    /// open starts at the top again.
    func consumePendingSettingsRow() -> SettingsRowLabel? {
        defer { pendingSettingsRow = nil }
        return pendingSettingsRow
    }

    func openLibrary(with criteria: FilterCriteria) {
        pendingLibraryFilter = criteria
        selectedTab = .library
    }

    /// A Shortcut, a Siri phrase or a Spotlight result asked for something.
    /// Routed here rather than performed by the intent itself, which runs
    /// without the app's dependency graph.
    /// Keep on This iPhone… raised from a selection or an album menu; the
    /// root tab view hosts the sheet.
    var keepRequest: KeepRequest?

    func handle(_ request: IntentRouter.Request, albumsPath: inout NavigationPath, utilitiesPath: inout NavigationPath) {
        switch request {
        case .library:
            selectedTab = .library
        case .search(let query):
            pendingSearchQuery = query
            selectedTab = .library
        case .favorites:
            var criteria = FilterCriteria()
            criteria.favoritesOnly = true
            openLibrary(with: criteria)
        case .camera(let body):
            var criteria = FilterCriteria()
            // A contains-term rather than an exact set: a spoken or typed
            // camera name ("R6") rarely matches the indexed body verbatim.
            criteria.cameraBodyTerms = [body]
            openLibrary(with: criteria)
        case .statistics:
            utilitiesPath = NavigationPath([StatisticsDestination()])
            selectedTab = .utilities
            // The iPad frame has no Utilities stack to push onto: its row.
            sidebarItem = .statistics
        case .photo(let assetId, let opensEditor):
            openPhoto(assetId: assetId, opensEditor: opensEditor)
        case .onThisDay(let date):
            openOnThisDay(date: date)
        case .widgetSettings:
            // Settings would cover it, and the list is not in there.
            isSettingsSheetPresented = false
            utilitiesPath = NavigationPath([WidgetLibraryDestination()])
            selectedTab = .utilities
            // The iPad frame pushes it on its own stack.
            sidebarItem = .utilities
            wantsWidgetLibraryInFrame = true
            widgetLibraryToken &+= 1
        }
    }
}

extension AppTab {
    /// The sidebar's view of this tab; nil for Search, which is a field in
    /// the frame's toolbar rather than a place.
    var sidebarTab: SidebarItem.Tab? {
        switch self {
        case .library: .library
        case .albums: .collections
        case .utilities: .utilities
        case .search: nil
        }
    }

    init(_ tab: SidebarItem.Tab) {
        switch tab {
        case .library: self = .library
        case .collections: self = .albums
        case .utilities: self = .utilities
        }
    }
}
