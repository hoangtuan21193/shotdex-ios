import Photos
import SwiftUI

/// The Library window (board `Main`, FS-18 01 §1): sidebar 228 with
/// Library, Sources, Collections and Utilities; a toolbar of capsule groups
/// over the content; the grid under it.
struct MacRootWindow: View {
    @Environment(MacDependencies.self) private var dependencies
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    /// Edit › Undo Add to Album after a drop on a sidebar album (AC-26).
    @Environment(\.undoManager) private var undoManager
    @State private var selection: MacSidebarItem? = .allPhotos
    @State private var library: LibraryModel?
    @State private var searchText = ""
    /// The search suggestions' vocabulary and how the parser reads the field.
    @State private var searchReading: [String] = []
    /// The scope bar's choice; the library holds its condition, rebuilt when
    /// the sources change.
    @State private var searchScope = MacSearchScope.all
    /// Library values matching what is typed, with counts inside the tokens
    /// (FS-01.03c §8).
    @State private var searchGroups: [SearchGroup] = []
    /// *Did you mean …?* when nothing matches what is typed (FS-01.03c §6).
    @State private var searchDidYouMean: SearchGroup?
    /// Suggestions picked into the field.
    @State private var searchTokens: [SearchToken] = []
    /// The `Filename contains …` tokens the invite chip made (FS-01.03b §3),
    /// so an empty grid can take back just those.
    @State private var inviteTokenIds: Set<UUID> = []
    @FocusState private var isSearchFocused: Bool
    /// The grid's rules came from the search field (they share the slot
    /// with Advanced Filter): emptying the field takes them away again.
    @State private var searchOwnsQuery = false
    /// The words Return last searched: the as-you-type pass for the same
    /// words, landing after Return, must not replace — and cancel — the
    /// answer Return asked the AI Search model for.
    @State private var submittedSearch: MacSearchInput?
    /// ⌘F asked for the field while the grid (and so the field) was not on
    /// screen: the grid takes it when it appears.
    @State private var wantsSearchFocus = false
    /// The `emptyLibrary` demo's stand-in for the Photos permission.
    @State private var demoPhotosAdded = false
    /// Add Photos Library… is waiting on macOS's prompt: a second click waits too.
    @State private var isAddingPhotos = false
    /// Add a Source (board `MAC_AddSource`) and what it asked for, run once
    /// it has closed — the open panel and the server form are window sheets.
    @State private var showsAddSource = false
    @State private var addSourceRequest: MacAddSourceRequest?
    /// Add Photos Library… came back without access.
    @State private var showsPhotosDenied = false
    @State private var showsInspector = false
    /// Several photos selected: their summary or the fields they share.
    @State private var inspectorPane = MacInspectorPane.selection
    /// A common-photos run's log open as the window's page (FS-19.08 §7).
    @State private var commonPhotosRunId: String?
    /// The runs whose page a later one replaced (Undo over its run): Back returns to them.
    @State private var previousRunIds: [String] = []
    /// Back is under way: the page it returns to is not one more to remember.
    @State private var isLeavingRunPage = false
    /// A culling pass open as the window's page (board `MAC_Cull`, FS-18.02 §7).
    @State private var cullRequest: MacCullRequest?
    /// Image › Resize… (board `MAC_Compress`): a page over the place it came from.
    @State private var resize: MacResizeModel?
    /// Image › Compress Videos… (board `MAC_VideoCompress`): a page like Resize.
    @State private var videoCompress: VideoCompressionBatch?
    /// The stand-in videos' names in a Debug demo; none in a release build.
    private static var videoCompressDemoNames: [String: String] {
        #if DEBUG
        MacVideoCompressPage.demoNames
        #else
        [:]
        #endif
    }
    /// Image › Combine Photos › Panorama… open (board `MAC_Merge`).
    @State private var combine: MacCombineSession?
    /// Image › Create › Collage… open (board `MAC_Collage`).
    @State private var collage: MacCollageModel?
    /// Image › Create › Markup and the viewer's Markup open (board `MAC_Markup`).
    @State private var markup: MacMarkupSession?
    @State private var isOpeningMarkup = false
    /// The place is being put back under Markup, not changed.
    @State private var staysInMarkup = false
    /// The sidebar as it was before Markup over the grid hid it.
    @State private var columnsBeforeMarkup: NavigationSplitViewVisibility?
    /// Image › Choose Frames… open (board `MAC_BurstFrames`).
    @State private var burstFrames: MacBurstFramesModel?
    /// Panorama… reading which photos can be frames: a second ask waits.
    @State private var isOpeningCombine = false
    /// Bumped by every move in the sidebar: a Panorama… still reading opens nowhere.
    @State private var combineToken = 0
    /// Bumped when Collages changed (an export, a removal): the sidebar recounts.
    @State private var collagesRevision = 0
    /// The collage last opened from Collages: back there, its card is ringed.
    @State private var collagesFocus: String?
    /// The editor (board `MAC_Edit`): opened from the viewer, Back returns there.
    @State private var editor: MacEditorModel?
    @State private var editorZoom = MacViewerZoom.fit
    @State private var editorShowsInspector = true
    @State private var asksEditorRevert = false
    /// The viewer's photo can be edited here (a file photo, or the demo's):
    /// a Photos library picture waits for row 40.
    @State private var viewerEditable = false
    /// The sidebar as it was before the pass hid it; put back when it closes.
    @State private var columnsBeforeCull: NavigationSplitViewVisibility?
    /// Resize has the window as the editor does (board `MAC_Compress`): no sidebar; given back on leaving.
    @State private var columnsBeforeResize: NavigationSplitViewVisibility?
    /// The pass being ordered off the main actor: a second ⌥⌘P waits for it.
    @State private var cullBuild: Task<Void, Never>?
    /// The photo open in the viewer (board `MAC_Viewer`); nil shows the grid.
    @State private var viewerId: String?
    @State private var viewerZoom = MacViewerZoom.fit
    /// Bumped as the viewer closes: the grid or list takes the keyboard back.
    @State private var gridFocusGeneration = 0
    @State private var viewerOrderCache: [String] = []
    /// Each id's place in `viewerOrderCache` and its row: built with it, so
    /// the title, "12 of 226" and ← → never search 55k ids on the main actor.
    @State private var viewerPositions: [String: Int] = [:]
    /// The selection the viewer opened on: given back on close if the viewer
    /// never left that photo (a multi-selection is not lost to one look).
    @State private var selectionBeforeViewer: Set<String> = []
    @State private var viewerOpenedOn: String?
    /// The rows' generation when the viewer opened: the hidden grid ignores
    /// index-run reloads while it is covered, and catches up on close.
    @State private var frozenRowsGeneration: Int?
    /// The window in full screen (⌃⌘F): with a photo open it is the full-screen viewer.
    @State private var isFullScreen = false
    @State private var fullScreen = MacFullScreenControl()
    /// The inspector as it was before full screen hid it; put back on exit.
    @State private var inspectorBeforeFullScreen: Bool?
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    /// The sidebar goes below 1100pt wide, 1280pt with the inspector open (FS-18.01 §4, AC-2/3).
    @State private var sidebarAutoHide = MacSidebarAutoHide()
    @State private var windowWidth: Double = 0
    /// The sidebar as it was before the viewer hid it (MAC_STYLE: the viewer
    /// has the window to itself); put back on close.
    @State private var columnsBeforeViewer: NavigationSplitViewVisibility?
    #if DEBUG
    @State private var hasOpenedDemoViewer = false
    #endif
    /// On This Day's day (FS-06.07 §4): only its month and day are matched.
    @State private var onThisDayDate = MacOnThisDayDatePicker.day(of: Date())
    @State private var showsDatePicker = false
    /// "Hanoi, Vietnam" per year for On This Day's headers.
    @State private var onThisDayPlaces: [Int: String] = [:]
    /// How many years the day's photos span, counted off the main actor.
    @State private var onThisDayYears = 0
    /// Photos ShotDex hid, for the sidebar's Hidden row.
    @State private var hiddenCount = 0
    /// Names of Photos' albums opened from Albums, for the window title.
    @State private var albumTitles: [String: String] = [:]
    /// Photos' albums for the sidebar's list under Albums, read off the main actor.
    @State private var sidebarAlbums: [AlbumSummary] = []
    /// The open album's header (board `MAC_AlbumDetail`).
    @State private var albumHeader: MacAlbumHeaderSummary?
    @State private var headerAlbumId: String?
    /// Where Back goes from an album, People or Pets: the place it was opened from.
    @State private var backTarget: MacSidebarItem?
    /// All Photos opened from a Statistics bar or row: Back returns there.
    @State private var drilledFromStatistics = false
    /// The camera page open in Statistics, kept while its photos are shown.
    @State private var statisticsCamera: MacStatisticsCameraModel?
    /// Back from a drill is returning: the camera page it came from stays.
    @State private var returnsToStatisticsPage = false
    @AppStorage("macSidebarShowsAlbums") private var sidebarShowsAlbums = true
    @State private var showsBackupInspector = true
    /// File › New Backup… asked for the sheet; the Backup screen opens it.
    @State private var opensNewBackup = false
    @State private var serverForm: MacServerFormRequest?
    /// File › Upload to Server… on the selection (FS-15.02).
    @State private var uploadRequest: MacUploadRequest?
    /// The Unlock sheet (FS-27 §6, board `MAC_Unlock`). Opened by the gates
    /// (rows 29f/29g) and Settings › General (row 29i); for now only by the
    /// DEBUG `-ShotDexUnlockSheet <state>`.
    @State private var unlockRequest: UnlockRequest?
    @State private var smartAlbumForm: MacSmartAlbumFormRequest?
    @State private var smartAlbums: [SmartAlbum] = []
    /// Rename… / Delete Smart Album from a smart album's menu (FS-06.08 §3c-Mac).
    @State private var renamingSmartAlbum: SmartAlbum?
    @State private var smartAlbumNewName = ""
    @State private var deletingSmartAlbum: SmartAlbum?
    /// The album being deleted is shown in Photos: the prompt says that album stays.
    @State private var deletingKeptInPhotos = false
    /// A rename, duplicate or delete that failed: title and message (a taken
    /// name gets *Name Already Used*, with the name as typed).
    @State private var smartAlbumFailure: (title: String, message: String)?
    /// A rename refused for its name: OK reopens Rename with the text as typed.
    @State private var smartAlbumToRenameAgain: SmartAlbum?
    /// When the open smart album last read again for a photo-table write (2 s throttle).
    @State private var lastSmartAlbumLiveReload = Date.distantPast
    /// Photos with every file on some server folder: the smart album's tile glyph.
    @State private var onServerPhotoIds: Set<String> = []
    /// Why the sidebar's Add Folder… could not add (Settings shows its own).
    @State private var addFolderFailure: SourcesModel.Failure?
    /// Photo files dropped on the window: Add Folder or Copy to Photos Library? (AC-28)
    @State private var looseFileDrop: LooseFileDrop?
    /// Bumped by `.macAlbumChanged`: the sidebar's album counts are read again.
    @State private var albumChanges = 0
    /// Grid or list (FS-18.02 §3), kept between launches.
    @AppStorage("mac.library.viewMode") private var viewMode = MacViewMode.grid
    /// The grid's columns, View › Zoom In / Zoom Out (AC-30), kept between launches.
    @AppStorage(MacGridDensity.defaultsKey) private var gridColumns = MacGridMetrics.columns
    /// The list view's extra columns, by asset id.
    @State private var tableDetails: [String: LibraryTableQueries.Details] = [:]
    /// Bumped on each read of `tableDetails`, so the table sees a new read
    /// even when it holds as many photos as the last one.
    @State private var tableDetailsGeneration = 0
    /// The sidebar's sources, read when they change — not on every body.
    @State private var sources: [SourceStore.Source] = []
    @State private var sourcesReadToken = 0
    /// Filter and Sort (FS-18.02 §5): the popover, its Advanced Filter…
    /// sheet, and the bar of chips under the toolbar.
    @State private var showsFilterPopover = false
    @State private var showsAdvancedFilter = false
    @AppStorage(MacFilterBar.visibilityKey) private var showsFilterBar = true
    /// View › Group by Day (AC-31): day headers, or one flat grid.
    @AppStorage(LibraryDayGrouping.defaultsKey) private var groupsByDay = LibraryDayGrouping.defaultValue
    /// The whole library, the M of "N of M photos": the grid's count when
    /// nothing narrows it.
    @State private var libraryTotal: Int?
    /// The unfiltered library holds a video: the filtered line says items.
    @State private var libraryHasVideos = false
    /// The filtered grid's last settled count, shown while a reload runs —
    /// so the line and the empty state do not flicker on each one.
    @State private var settledMatchCount: Int?
    /// The sidebar's counts (FS-18.01 §2), read off the main actor.
    @State private var placeCounts: [MacSidebarItem: Int] = [:]
    /// When the index last finished, for the sidebar foot; read off the main actor.
    @State private var lastIndexedAt: Date?
    @State private var indexRunsEnded = 0
    /// The source whose read banner the user closed: the foot keeps the line.
    @State private var hiddenReadBannerId: String?
    /// Remove Source… asked on an offline banner, waiting for its confirmation.
    @State private var removingSource: SourcesModel.Row?
    /// Locate… picked a folder that holds few of the source's files: asked first.
    @State private var unlikelyLocate: MacUnlikelyLocate?
    /// Photos only on offline sources: their tiles carry the offline glyph.
    @State private var offlinePhotoIds: Set<String> = []
    /// The right-click menu on photos (board `MAC_ContextMenu`), grid and list.
    @State private var photoMenu: MacPhotoMenu?
    /// The photos selected in the grid or list, and their summary (inspector).
    @State private var photoSelection: MacSelectionModel?

    var body: some View {
        root.focusedSceneValue(\.macGo, MacGoTarget(go: { selection = $0 },
                                                      chooseDate: selection == .onThisDay ? { showsDatePicker = true } : nil))
            // A photo in full screen has the screen (board `MAC_ViewerFullScreen`): no toolbar
            // over it — the HUD carries its commands, the menu bar comes at the top edge.
            // The editor keeps its toolbar in full screen (Back, Undo, Revert).
            .toolbar(viewerId != nil && editor == nil && isFullScreen ? .hidden : .automatic, for: .windowToolbar)
            // Too narrow for the sidebar (FS-18.01 §4): it hides, and comes back when widened.
            .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { width in
                // The window's own width: the view's runs a column wider while one slides in.
                windowWidth = MacMainWindow.window.map { Double($0.frame.width) } ?? width
                applySidebarAutoHide()
            }
            .onChange(of: sidebarInspectorOpen) { applySidebarAutoHide() }
            .onChange(of: columnVisibility) { _, visibility in
                // A page hides the sidebar for itself and gives it back: not the user's doing.
                guard !pageOwnsWindow else { return }
                sidebarAutoHide.sidebarChanged(shown: visibility != .detailOnly)
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .macDebugToggleInspector)) { _ in
                if selection == .backup { showsBackupInspector.toggle() } else { showsInspector.toggle() }
            }
            .onAppear { MacWindowProbe.startIfAsked() }
            #endif
            .onChange(of: pageOwnsWindow) { _, owns in
                if owns {
                    sidebarAutoHide.pageTookWindow()
                } else {
                    // After the page's own handler has put the sidebar back.
                    Task { @MainActor in applySidebarAutoHide() }
                }
            }
    }

    /// A page has the window and hides the sidebar itself (viewer, editor, a tool, a culling pass).
    private var pageOwnsWindow: Bool {
        viewerId != nil || editor != nil || resize != nil || videoCompress != nil || burstFrames != nil
            || collage != nil || combine != nil || markup != nil || cullRequest != nil
    }

    /// The screen's inspector is open: the sidebar then needs 1280pt, not 1100.
    private var sidebarInspectorOpen: Bool {
        guard let selection else { return showsInspector }
        if selection == .backup { return showsBackupInspector }
        return (isGridPlace(selection) || selection == .hidden || selection == .onThisMac) && showsInspector
    }

    /// What a page gives back: a shown sidebar stays hidden when the window got
    /// too narrow meanwhile — no slide in and straight out again.
    private func sidebarAfterPage(_ before: NavigationSplitViewVisibility) -> NavigationSplitViewVisibility {
        guard before != .detailOnly, windowWidth > 0,
              windowWidth < MacSidebarAutoHide.threshold(inspectorOpen: sidebarInspectorOpen) else { return before }
        // Called from each page's own close handler (a viewer inside a tool too):
        // the rule's state is set here, not left to the guarded onChange.
        return sidebarAutoHide.pageGaveBackNarrow() ? .detailOnly : before
    }

    private func applySidebarAutoHide() {
        guard windowWidth > 0, !pageOwnsWindow else { return }
        let change = sidebarAutoHide.layoutChanged(width: windowWidth, inspectorOpen: sidebarInspectorOpen,
                                                   sidebarShown: columnVisibility != .detailOnly)
        #if DEBUG
        if MacWindowProbe.isOn {
            MacWindowProbe.log.info("probe: width \(windowWidth, privacy: .public) frame \(MacMainWindow.window?.frame.width ?? -1, privacy: .public) inspector \(sidebarInspectorOpen, privacy: .public) → \(String(describing: change), privacy: .public)")
        }
        #endif
        switch change {
        case .hide: withAnimation { columnVisibility = .detailOnly }
        case .show: withAnimation { columnVisibility = .all }
        case nil: break
        }
    }

    private var root: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                // The editor, Markup and a culling pass hide the sidebar for themselves and draw
                // their own left-hand buttons (boards `MAC_Edit`, `MAC_Markup`, `MAC_Cull`): no sidebar
                // toggle there — it would bring the Library's sidebar over the page, and
                // its 44pt is what Move N Rejected… needs at 1024 (AC-1, AC-4). On the
                // sidebar column: that is where the split view looks for the removal.
                .toolbar(removing: editor != nil || cullRequest != nil || markup != nil ? .sidebarToggle : nil)
        } detail: {
            if let editor {
                MacEditorPage(model: editor, showsInspector: $editorShowsInspector, zoom: $editorZoom, asksRevert: $asksEditorRevert,
                              isCompact: MacCompactLayout.isCompact(windowWidth: windowWidth)) { id in
                    // Back on the photo the editor ended on.
                    viewerId = id
                    self.editor = nil
                }
                .id(ObjectIdentifier(editor))
            } else if let resize {
                MacResizePage(model: resize) { self.resize = nil }
                    .id(resize.id)
            } else if let videoCompress {
                MacVideoCompressPage(batch: videoCompress, names: Self.videoCompressDemoNames) { self.videoCompress = nil }
                    .id(ObjectIdentifier(videoCompress))
            } else if let burstFrames {
                MacBurstFramesPage(model: burstFrames) { self.burstFrames = nil }
                    .id(burstFrames.id)
            } else if let collage {
                MacCollagePage(model: collage) {
                    self.collage = nil
                    // An export may have added or changed a collage.
                    collagesRevision += 1
                }
                    .id(collage.id)
            } else if let markup {
                MacMarkupPage(session: markup) { saved in
                    self.markup = nil
                    if let saved { markupSaved(saved, of: markup) }
                }
                    .id(markup.id)
            } else if let combine {
                MacCombinePage(session: combine) { self.combine = nil }
                    .id(combine.id)
            // A culling pass: a page over the place it came from (Back returns to it).
            } else if let cullRequest {
                MacCullPage(request: cullRequest, menu: photoMenu, picture: Self.demoPicture,
                            isCompact: MacCompactLayout.isCompact(windowWidth: windowWidth),
                            asset: { library?.asset(for: $0) },
                            removal: library?.lastRemoval,
                            close: { id in
                                self.cullRequest = nil
                                // The grid comes back on the photo the pass stopped at.
                                if let id { photoSelection?.set([id]) }
                            })
                    .id(cullRequest.id)
            } else if let commonPhotosRunId {
                // Back from an undo run returns to the run it undid; from any other, to where it was opened.
                MacCommonPhotosRunPage(runId: commonPhotosRunId) {
                    isLeavingRunPage = true
                    self.commonPhotosRunId = previousRunIds.popLast()
                }
                    // Another run is another page: the last one's log is let go, its questions not carried over.
                    .id(commonPhotosRunId)
            } else if case .card(let id) = selection {
                MacIngestPage(cardId: id)
            } else if selection == .backup {
                MacBackupScreen(showsInspector: $showsBackupInspector, opensNewBackup: $opensNewBackup)
            } else if selection == .albums {
                MacAlbumsScreen(photoMenu: photoMenu, smartAlbums: smartAlbums, open: { item, title in
                    if case .album(let id) = item, let title { albumTitles[id] = title }
                    selection = item
                })
            } else if selection == .hidden {
                MacHiddenScreen(sources: sources, photoMenu: photoMenu, showsInspector: $showsInspector)
            } else if selection == .onServer {
                MacOnServerScreen(menu: photoMenu, picture: Self.demoPicture)
            } else if selection == .onThisMac {
                // Utilities › On This Mac (board `MAC_OnThisMac`): a page here, not a window.
                MacOnThisMacScreen(photoMenu: photoMenu, showsInspector: $showsInspector)
            } else if let source = serverSource {
                MacServerBrowserScreen(source: source)
            } else if selection == .duplicates {
                MacDuplicatesScreen()
            } else if selection == .eventAlbums {
                // Utilities › Event Albums (board `MAC_EventAlbums`, FS-25).
                MacEventAlbumsPage(dependencies: dependencies)
            } else if selection == .statistics {
                // A bar, a row or an insight: the whole library on those photos.
                MacStatisticsScreen(sources: sources, camera: $statisticsCamera) { criteria, sourceId in
                    library?.advancedQuery = nil
                    library?.criteria = criteria
                    selection = .allPhotos
                    drilledFromStatistics = true
                    // The Source popup goes along: the count the tooltip gave is the count shown.
                    // After the place change, which clears a scope that does not follow.
                    if let sourceId {
                        Task { @MainActor in
                            await Task.yield()
                            library?.sourceScope = SmartAlbumQuery(rules: [SmartAlbumRule(field: .source, op: .isExactly, text: sourceId)])
                        }
                    }
                }
            } else if selection == .collages {
                collagesDetail
            } else if selection == .videoProjects {
                // Utilities › Video Projects (board `MAC_VideoProjects`).
                MacVideoProjectsPage(dependencies: dependencies, newProject: {
                    // The library's selection is what a project starts from (FS-18.04 §5a).
                    MacVideoStudioRequest.askToSelectFirst { selection = .allPhotos }
                }) { collagesRevision += 1 }
            } else if let selection, selection.isPendingScreen {
                MacPendingPlace(item: selection)
            } else {
                libraryDetail
            }
        }
        .tint(MacTheme.accent)
        .modifier(MacWindowLook(isDarkPage: editor != nil || resize != nil || videoCompress != nil || collage != nil
                                    || markup != nil || combine != nil || cullRequest != nil))
        .modifier(MacActivityToolbar())
        .confirmationDialog(String(localized: "Revert to the original?", comment: "Mac editor: confirm Revert to Original"),
                            isPresented: $asksEditorRevert) {
            Button(String(localized: "Revert to Original", comment: "Mac editor: drop every edit of this photo"), role: .destructive) {
                editor?.revert()
            }
            Button(String(localized: "Cancel", comment: "Mac sheet: cancel"), role: .cancel) {}
        } message: {
            if editor?.isPhotosLibrary == true {
                Text("Every edit of this photo goes. Done (or leaving the editor) writes the original back into Photos; until then ⌘Z brings the edits back.",
                     comment: "Mac editor: what Revert to Original does to a Photos library picture")
            } else {
                Text("Every edit of this photo goes. ⌘Z brings it back while the editor is open; the original file was never changed.",
                     comment: "Mac editor: what Revert to Original does")
            }
        }
        // The full-screen viewer has no toolbar to say how an export ended.
        .onChange(of: dependencies.exports.photoNote) { _, note in
            guard isFullScreen, viewerId != nil, let note, !note.isRunning else { return }
            MacDependencies.showToast(MacExportNoteLine.words(note))
        }
        .modifier(MacSupportSheetHost())
        .modifier(MacCommonPhotosRunHost(runId: $commonPhotosRunId))
        .modifier(MacIngestHost(selection: $selection))
        // The page has the window: a viewer left open under it would keep its toolbar.
        .onChange(of: resize == nil && videoCompress == nil && combine == nil && collage == nil && burstFrames == nil) { _, closed in
            if closed {
                if let before = columnsBeforeResize { columnVisibility = sidebarAfterPage(before) }
                columnsBeforeResize = nil
            } else {
                columnsBeforeResize = columnsBeforeViewer ?? columnVisibility
                columnVisibility = .detailOnly
            }
        }
        // Over the viewer the sidebar is already hidden, and stays so on the way back.
        .onChange(of: markup == nil) { _, closed in
            if !closed {
                guard viewerId == nil else { return }
                columnsBeforeMarkup = columnVisibility
                columnVisibility = .detailOnly
            } else if let before = columnsBeforeMarkup {
                columnVisibility = sidebarAfterPage(before)
                columnsBeforeMarkup = nil
            }
        }
        .onChange(of: cullRequest == nil) { _, closed in
            guard closed, let before = columnsBeforeCull else { return }
            columnVisibility = sidebarAfterPage(before)
            columnsBeforeCull = nil
        }
        .onChange(of: commonPhotosRunId) { old, id in
            if id != nil { viewerId = nil; cullRequest = nil }
            // One run replacing another's page: remembered for Back. Left for elsewhere: forgotten.
            if isLeavingRunPage {
                isLeavingRunPage = false
            } else if let old, let id, old != id {
                previousRunIds.append(old)
                if previousRunIds.count > 8 { previousRunIds.removeFirst() }
            }
            if id == nil { previousRunIds = [] }
        }
        // Get Info answers on every screen of the window, as the old panel did.
        .modifier(MacGetInfoCommand(showsInspector: $showsInspector, pane: $inspectorPane,
                                    selectionCount: photoSelection?.ids.count ?? 0,
                                    hasPanel: selection.map { isGridPlace($0) || $0 == .hidden } ?? true))
        .onAppear { reloadSources() }
        .onChange(of: dependencies.sourcesModel.rows) { reloadSources() }
        // Back from an album returns where it was opened from (Albums, or the sidebar's last place).
        .onChange(of: selection) { old, new in
            if staysInMarkup { staysInMarkup = false; return }
            // Unsaved layers: back to where they are, then asked (FS-05.05 AC-97).
            if let markup, markup.holdsThePage {
                staysInMarkup = true
                selection = old
                Task {
                    guard markup.confirmLeaving() else { return }
                    self.markup = nil
                    selection = new
                }
                return
            }
            // Another place: the viewer belongs to the one it was opened in,
            // and a run's log gives way to it.
            viewerId = nil
            commonPhotosRunId = nil
            cullRequest = nil
            // A run under way keeps going (Activity shows it); the page goes with its place.
            resize = nil
            combine?.stop()
            combine = nil
            collage?.close()
            collage = nil
            markup = nil
            burstFrames = nil
            combineToken += 1
            if new?.isOpenedFromAlbums == true, old?.isOpenedFromAlbums != true { backTarget = old }
            if new != .allPhotos { drilledFromStatistics = false }
            // Another place: the editor saves and goes with the viewer it came from.
            if let editor {
                editor.flushSave()
                self.editor = nil
            }
            // Statistics opened any way but Back from its photos: the dashboard, not a camera page.
            if new != .allPhotos, !(new == .statistics && returnsToStatisticsPage) { statisticsCamera = nil }
            returnsToStatisticsPage = false
            if case .album(let id) = new { photoMenu?.openAlbumId = id } else { photoMenu?.openAlbumId = nil }
            if case .shotDexAlbum(let id) = new { photoMenu?.openShotDexAlbumId = id } else { photoMenu?.openShotDexAlbumId = nil }
        }
        // A search that leaves nothing: the viewer has no grid to go back over.
        .onChange(of: library?.items.isEmpty ?? true) { _, isEmpty in if isEmpty { viewerId = nil } }
        // Remove from Album: the open album reads its photos again.
        .onReceive(NotificationCenter.default.publisher(for: .macAlbumChanged)) { _ in
            // The place is unchanged, so setting it again would do nothing: read it again.
            if isAlbumOpen { library?.reload() }
            // A drop on a sidebar album (AC-26), or its Undo: the rows' counts follow (one read at a time).
            albumChanges += 1
        }
        // A smart album edited (or its list first read): the grid follows its rules.
        // The open ShotDex album deleted (here, in another window, on the iPhone): back to Albums, not an empty name.
        // Only once it was listed: the window's first read must not close an album opened at launch.
        .onChange(of: photoMenu?.shotDexAlbums.map(\.id)) { old, ids in
            if case .shotDexAlbum(let id) = selection, old?.contains(id) == true, let ids, !ids.contains(id) { selection = .albums }
        }
        .onChange(of: smartAlbums) {
            guard isSmartAlbumOpen, let selection else { return }
            // Deleted here or on another device: not the whole library under its name.
            if !isPlaceKnown(selection) {
                self.selection = .albums
                return
            }
            library?.place = place(for: selection)
        }
        // The "on server" glyph on a smart album's tiles (FS-19.07 §11): again on each check pass.
        .task(id: isSmartAlbumOpen ? dependencies.onServerCheck.generation : -1) {
            guard isSmartAlbumOpen else { onServerPhotoIds = []; return }
            let database = dependencies.database
            let queries = OnServerProgressQueries(database: database)
            onServerPhotoIds = await OnServerReadGate.shared.value("presentAnywhere", database: database) {
                try queries.presentAnywhere()
            } ?? []
        }
        .onChange(of: selection) {
            // Only a row that shows the grid moves it: Backup or Statistics
            // must not reload 55k rows nobody sees.
            if let selection, isGridPlace(selection) {
                libraryTotal = nil
                libraryHasVideos = false
                // Words typed but never searched do not follow to the next place.
                if !searchOwnsQuery { searchText = "" }
                // A scope is part of a search: it does not follow to the next place on its own.
                if !searchOwnsQuery { library?.sourceScope = nil }
                // On This Day has no filter (board): a Library filter must not narrow it unseen.
                // It opens on today; a day picked last visit is not kept.
                if selection == .onThisDay {
                    if !searchOwnsQuery {
                        library?.criteria = .empty
                        library?.advancedQuery = nil
                    }
                    onThisDayDate = MacOnThisDayDatePicker.day(of: Date())
                }
                // A smart album not read yet waits for its list (onChange of smartAlbums):
                // a nil place would be the whole library under its name.
                if isPlaceKnown(selection) { library?.place = place(for: selection) }
            }
        }
        // One LibraryModel serves every Library window: the key window's
        // place is the one it shows.
        .background(MacKeyWindowObserver { if let selection, isGridPlace(selection), isPlaceKnown(selection) { library?.place = place(for: selection) } })
        // Another day picked: the grid follows (only its month and day count).
        .onChange(of: onThisDayDate) {
            guard selection == .onThisDay else { return }
            onThisDayPlaces = [:]
            library?.place = place(for: selection)
        }
        // Each year's place for the headers, read on GRDB's pool.
        .task(id: selection == .onThisDay ? "\(onThisDayDate)-\(library?.rowsGeneration ?? 0)-\(library?.items.count ?? 0)" : "") {
            guard selection == .onThisDay, let ids = library?.items.map(\.assetId), !ids.isEmpty else {
                if !onThisDayPlaces.isEmpty { onThisDayPlaces = [:] }
                onThisDayYears = 0
                return
            }
            let items = library?.items ?? []
            let years = await Task.detached(priority: .userInitiated) {
                let calendar = Calendar.current
                return Set(items.compactMap { $0.creationDateValue.map { calendar.component(.year, from: $0) } }).count
            }.value
            let places = (try? await dependencies.libraryQueries.placesByYear(ids: ids)) ?? [:]
            guard !Task.isCancelled else { return }
            if years != onThisDayYears { onThisDayYears = years }
            if places != onThisDayPlaces { onThisDayPlaces = places }
        }
        .task(id: countsKey) { await reloadPlaceCounts() }
        .task(id: countsKey) { await reloadHiddenCount() }
        // The list under Albums: read only while it shows, again when access or albums change.
        .task(id: "\(dependencies.photoLibrary.collectionChangeToken)-\(dependencies.photoLibrary.authorizationState)-\(sidebarShowsAlbums)-\(albumChanges)") {
            if sidebarShowsAlbums || isAlbumOpen { await reloadSidebarAlbums() }
        }
        // The open album's header: when, where and how much, read off the main actor.
        // The count is in the key: a delete removes rows without a new generation.
        .task(id: isAlbumOpen ? "\(selection?.id ?? "")-\(library?.rowsGeneration ?? 0)-\(library?.items.count ?? 0)" : "") {
            guard isAlbumOpen, let library else { albumHeader = nil; headerAlbumId = nil; return }
            // Another album: never A's numbers under B's name while B loads.
            if headerAlbumId != selection?.id { albumHeader = nil; headerAlbumId = selection?.id }
            // An index run bumps the generation in bursts: one read once it settles.
            if albumHeader != nil { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            let items = library.items, queries = dependencies.libraryQueries
            var summary = await Task.detached(priority: .userInitiated) {
                let places = (try? await queries.topPlaces(ids: items.map(\.assetId), limit: 4)) ?? []
                return MacAlbumHeaderSummary.make(items, places: places)
            }.value
            // A search narrows the rows, not the album: its cover stays.
            if library.hasActiveQuery, let cover = albumHeader?.cover { summary.cover = cover }
            guard !Task.isCancelled else { return }
            albumHeader = summary
        }
        .onReceive(NotificationCenter.default.publisher(for: .macHiddenChanged)) { _ in Task { await reloadHiddenCount() } }
        // Show CSV in Browser (FS-19.08 §7): the run's source opens; its
        // browser goes to the destination.
        .onChange(of: dependencies.commonPhotos.browserRequest?.path) {
            openBrowserRequest()
        }
        // Keep gathering's notice clicked (FS-19.08 §6c): the run's window.
        .onChange(of: dependencies.commonPhotos.logRequest?.runId, initial: true) {
            guard let request = dependencies.commonPhotos.logRequest else { return }
            dependencies.commonPhotos.logRequest = nil
            guard Date().timeIntervalSince(request.at) < 60 else { return }
            MacCommonPhotosRunRoute.open(request.runId, openWindow)
        }
        // Run Again (FS-19.08 §6c): the run's source opens; its browser
        // opens the sheet on the run's set.
        .onChange(of: dependencies.commonPhotos.runAgainRequest?.id, initial: true) {
            openRunAgainRequest()
        }
        .modifier(MacRootRequests(root: self))
    }

    /// The menu commands' and the app's requests to this window — split from
    /// `body` so the type checker can take it.
    fileprivate func requests(_ content: some View) -> some View {
        smartAlbumActions(alerts(content))
            .modifier(MacPhotoMenuHostIfReady(menu: photoMenu, library: library, selection: photoSelection))
            .modifier(MacToast())
            .background(MacMainWindowMarker())
            .onReceive(NotificationCenter.default.publisher(for: .macServersChanged)) { _ in reloadSources() }
            .task { await start() }
            .onReceive(NotificationCenter.default.publisher(for: .macShowBackup)) { _ in selection = .backup }
            // Edit › Search ⌘F: search is the grid's, so from Backup or a server
            // All Photos opens first and its field takes the focus once it exists.
            .onReceive(NotificationCenter.default.publisher(for: .macFocusSearchRequest)) { _ in
                guard selection.map(isGridPlace) != true else {
                    NotificationCenter.default.post(name: .macFocusSearch, object: nil)
                    return
                }
                wantsSearchFocus = true
                selection = .allPhotos
            }
            // ⇧⌘O and ⌘K wait while Add a Source is open: one sheet at a time.
            .onReceive(NotificationCenter.default.publisher(for: .macAddFolder)) { _ in
                if !showsAddSource { addFolderFromSidebar() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .macViewMode)) { note in
                if let mode = (note.object as? String).flatMap(MacViewMode.init(rawValue:)) { viewMode = mode }
            }
            .onReceive(NotificationCenter.default.publisher(for: .macShowAddSource)) { _ in
                addSourceRequest = nil
                showsAddSource = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .macAddPhotosLibrary)) { _ in addPhotosLibrary() }
            .onReceive(NotificationCenter.default.publisher(for: .macGoTo)) { note in
                if let item = note.object as? MacSidebarItem { selection = item }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                dependencies.backupControl.appBecameActive()
                // Back from System Settings › Photos with access allowed.
                if dependencies.photoLibrary.refreshAuthorization(), dependencies.photoLibrary.authorizationState.canReadLibrary {
                    photosBecameReadable()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .macAddServer)) { note in
                guard !showsAddSource else { return }
                let servers = dependencies.fileServers
                let id = note.object as? String
                Task {
                    let editing = await Task.detached(priority: .userInitiated) { id.flatMap { try? servers.fetch(id: $0) } }.value
                    serverForm = MacServerFormRequest(editing: editing)
                }
            }
            .sheet(item: $smartAlbumForm) { request in
                MacSmartAlbumEditorSheet(existing: request.editing, initialQuery: request.query, onSaved: { album in
                    reloadSmartAlbums()
                    selection = .smartAlbum(album.id)
                })
            }
            .onReceive(NotificationCenter.default.publisher(for: .macNewSmartAlbum)) { _ in smartAlbumForm = MacSmartAlbumFormRequest() }
            .onReceive(NotificationCenter.default.publisher(for: .macEditSmartAlbum)) { note in
                guard MacSmartAlbumActions.take(note) else { return }
                if let id = note.object as? String, let album = smartAlbums.first(where: { $0.id == id }) {
                    smartAlbumForm = MacSmartAlbumFormRequest(editing: album)
                }
            }
            .onAppear { reloadSmartAlbums() }
            .sheet(isPresented: $showsAddSource, onDismiss: runAddSourceRequest) {
                MacAddSourceSheet(photosAdded: photosAdded,
                                  addPhotosLibrary: { addSourceRequest = .photos },
                                  addFolder: { addSourceRequest = .folder($0, includesSubfolders: $1, pairsRawAndJpeg: $2) },
                                  connectToServer: { addSourceRequest = .server })
            }
            .sheet(item: $uploadRequest) { request in
                MacServerUploadSheet(request: request) { uploadRequest = nil }
            }
            .modifier(MacUnlockHost(unlockRequest: $unlockRequest,
                                    access: dependencies.access,
                                    backupControl: dependencies.backupControl,
                                    isOnPage: pageOwnsWindow))
            .sheet(item: $serverForm) { request in
                MacServerFormSheet(editing: request.editing) { _ in
                    NotificationCenter.default.post(name: .macServersChanged, object: nil)
                }
            }
            .modifier(MacUploadAgainTaker(uploadRequest: $uploadRequest,
                                          isBusy: showsAddSource || serverForm != nil || smartAlbumForm != nil))
            .onReceive(NotificationCenter.default.publisher(for: .macNewBackup)) { _ in
                selection = .backup
                opensNewBackup = true
            }
            // Settings › General › Indexing: "Index Now" reads what originals-only
            // skipped, with iCloud allowed; a changed switch starts a fresh run.
            .onReceive(NotificationCenter.default.publisher(for: .macIndexMissingNow)) { _ in
                library?.reindexIncompleteAssets(manual: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: .macIndexSettingsChanged)) { _ in
                library?.startIndexing()
            }
    }

    /// Why an add did not happen, at the window's root: the sidebar may be hidden.
    private func alerts(_ content: some View) -> some View {
        content
            // Loose photo files dropped (FS-18.01b §5, board `MAC_DropFiles`).
            .alert(looseFileDrop?.title ?? "",
                   isPresented: Binding(get: { looseFileDrop != nil }, set: { if !$0 { looseFileDrop = nil } }),
                   presenting: looseFileDrop) { drop in
                if drop.offersAddFolder {
                    Button(String(localized: "Add Folder", comment: "Mac drop dialog: make the dropped files' folder a source")) {
                        addFoldersOfDroppedFiles(drop.foldersToAdd)
                    }
                    .keyboardShortcut(.defaultAction)
                }
                Button(String(localized: "Copy to Photos Library", comment: "Mac drop dialog: copy the dropped files into Photos, no source")) {
                    copyToPhotosLibrary(drop.photos)
                }
                Button(String(localized: "Cancel", comment: "Mac drop dialog: do nothing"), role: .cancel) {}
            } message: { drop in
                Text(drop.message)
            }
            .alert(addFolderFailure?.title ?? "",
                   isPresented: Binding(get: { addFolderFailure != nil }, set: { if !$0 { addFolderFailure = nil } })) {
                Button(String(localized: "OK", comment: "Mac alert: dismiss")) {}
            } message: {
                Text(addFolderFailure?.message ?? "")
            }
            .alert(String(localized: "ShotDex Can’t Read Your Photos Library", comment: "Mac alert: Photos access refused"),
                   isPresented: $showsPhotosDenied) {
                Button(String(localized: "Open System Settings", comment: "Mac alert: go to Privacy › Photos")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
                }
                Button(String(localized: "Not Now", comment: "Mac alert: dismiss"), role: .cancel) {}
            } message: {
                Text("Allow ShotDex in System Settings › Privacy & Security › Photos. Folders, drives and servers work without it.",
                     comment: "Mac alert: how to grant Photos access")
            }
    }

    /// The server source picked in the sidebar: its browser fills the
    /// content (board `MAC_ServerBrowser`, FS-19.03 §4).
    /// The sidebar, with what its + › Add Folder… could not add.
    private var sidebar: some View {
        // The first run counts nothing (board `MAC_EmptyLibrary`): no row of zeros.
        MacSidebar(selection: $selection, library: library, counts: isLibraryEmpty ? [:] : placeCounts,
                   sources: photosAdded ? sources : sources.filter { $0.kind != "photos" },
                   backup: backupBadge, smartAlbums: smartAlbums, hiddenCount: hiddenCount, albums: sidebarAlbums,
                   shotDexAlbums: photoMenu?.shotDexAlbums ?? [],
                   newSmartAlbum: { smartAlbumForm = MacSmartAlbumFormRequest() },
                   addSource: {
                       // A request left by a close that never reached onDismiss is not run later.
                       addSourceRequest = nil
                       showsAddSource = true
                   },
                   addFolders: { addFolders($0) },
                   dropOnAlbum: { ids, albumId in photoMenu?.dropOnAlbum(ids, albumId: albumId, undoManager: undoManager) },
                   dropOnShotDexAlbum: { ids, albumId in photoMenu?.dropOnShotDexAlbum(ids, albumId: albumId, undoManager: undoManager) },
                   renameShotDexAlbum: { photoMenu?.shotDexAlbumToRename = $0 },
                   deleteShotDexAlbum: { photoMenu?.shotDexAlbumToDelete = $0 },
                   lastIndexedAt: lastIndexedAt,
                   sourcesModel: dependencies.sourcesModel,
                   showReadBanner: { hiddenReadBannerId = nil },
                   busyFooter: dependencies.commonPhotos.footRunId.map { AnyView(MacCommonPhotosFoot(runId: $0)) })
            // Read at open, at a run's start and end — `.indexRunEnded` also
            // covers the runs that found nothing to do and never flip isIndexing.
            .task(id: "\(library?.isIndexing == true)-\(indexRunsEnded)") {
                let store = dependencies.metadataStore
                let read = await Task.detached(priority: .utility) {
                    (try? store.indexState())?.lastIndexedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
                }.value
                guard !Task.isCancelled else { return }
                lastIndexedAt = read
            }
            .onReceive(NotificationCenter.default.publisher(for: .indexRunEnded)) { _ in indexRunsEnded &+= 1 }
            // A new read shows its banner again, whatever was closed before.
            .onChange(of: dependencies.sourcesModel.readingSourceId) { _, reading in
                if reading != nil { hiddenReadBannerId = nil }
            }
            .navigationSplitViewColumnWidth(MacWindowMetrics.sidebarWidth)
    }

    private var serverSource: SourceStore.Source? {
        guard case .source(let id) = selection else { return nil }
        return sources.first { $0.id == id && $0.kind == "server" }
    }

    /// Photos was added as a source: its permission was asked (FS-18.01 §7
    /// asks only on Add Photos Library…, never at launch). Read straight from
    /// the observable permission, so the first frame is already right.
    private var photosAdded: Bool {
        #if DEBUG
        if MacDemoLibrary.section == "emptyLibrary" { return demoPhotosAdded }
        if MacDemoLibrary.isOn { return true }
        #endif
        // Refused counts as not added: the welcome screen stays, and its
        // Add Photos Library… says where to allow it.
        return dependencies.photoLibrary.authorizationState.canReadLibrary
    }

    /// No source yet (board `MAC_EmptyLibrary`): Photos not added and no
    /// folder, drive or server.
    private var isLibraryEmpty: Bool {
        !photosAdded && !sources.contains { $0.kind != "photos" }
    }

    /// Add Photos Library…: macOS asks now, not at launch. Access granted, the
    /// grid loads and the index starts; refused, the alert says where to fix it.
    private func addPhotosLibrary() {
        #if DEBUG
        if MacDemoLibrary.section == "emptyLibrary" {
            // The demo's Photos is its seeded rows; the real permission is not asked.
            Task {
                await MacDemoLibrary.seedRows(dependencies)
                demoPhotosAdded = true
                library?.reload()
            }
            return
        }
        #endif
        guard !isAddingPhotos else { return }
        isAddingPhotos = true
        Task {
            defer { isAddingPhotos = false }
            // Allowed in System Settings since the last look: no prompt, no alert.
            dependencies.photoLibrary.refreshAuthorization()
            if dependencies.photoLibrary.authorizationState == .notDetermined {
                await dependencies.photoLibrary.requestAuthorization()
            }
            guard dependencies.photoLibrary.authorizationState.canReadLibrary else {
                showsPhotosDenied = true
                return
            }
            photosBecameReadable()
        }
    }

    /// Photos is readable now: the grid loads and the index starts.
    private func photosBecameReadable() {
        library?.loadIfNeeded()
        library?.reload()
        library?.startIndexing()
    }

    /// Folders, drives or cards — dropped on the window or the sidebar, or
    /// picked with Add Folder or Drive…. Every one is tried; what could not
    /// be added is said once, after.
    private func addFolders(_ urls: [URL], includesSubfolders: Bool = true, pairsRawAndJpeg: Bool = true) {
        // Loose photo files are a question, not a refusal (FS-18.01b §5, AC-28).
        let drop = LooseFileDrop.plan(urls.map { LooseFileDrop.Dropped(url: $0, isFolder: MacEmptyLibrary.isFolder($0)) },
                                      sources: dependencies.sourcesModel.existingFolders(),
                                      mediaExtensions: LooseFileDrop.mediaExtensions)
        if drop.asks { looseFileDrop = drop }
        let folders = drop.folders
        if folders.isEmpty {
            guard !drop.asks else { return }
            addFolderFailure = SourcesModel.Failure(
                title: String(localized: "Drop a Folder", comment: "Mac alert: something other than a folder was dropped"),
                message: String(localized: "ShotDex adds folders, drives and memory cards. To read your Photos library, use Add Photos Library….",
                                comment: "Mac alert: a file or a Photos library package was dropped"))
            return
        }
        let model = dependencies.sourcesModel
        Task {
            var failures: [SourcesModel.Failure] = []
            for folder in folders {
                await model.addFolder(folder, includesSubfolders: includesSubfolders, pairsRawAndJpeg: pairsRawAndJpeg)
                if let failure = model.failure {
                    model.failure = nil
                    failures.append(failure)
                }
            }
            reloadSources()
            library?.loadIfNeeded()
            library?.reload()
            if let first = failures.first {
                addFolderFailure = failures.count == 1 ? first : SourcesModel.Failure(
                    title: first.title,
                    message: failures.map(\.message).joined(separator: "\n\n"))
            }
        }
    }

    /// Add Folder for dropped files: a dropped file opens only itself to a
    /// sandboxed app, so each folder is confirmed in an open panel that
    /// starts in it — one click on Add Folder — then added as any folder is.
    private func addFoldersOfDroppedFiles(_ folders: [URL]) {
        guard let folder = folders.first else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = folder
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Add Folder", comment: "Mac Sources: the open panel's button")
        panel.message = String(localized: "Click Add Folder to add “\(folder.lastPathComponent)”. ShotDex reads it in place and never changes its files.",
                               comment: "Mac drop dialog: the open panel confirming the dropped files' folder")
        let done: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let picked = panel.url else { return }
            addFolders([picked])
            // The next folder once this one is on its way.
            addFoldersOfDroppedFiles(Array(folders.dropFirst()))
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    /// Copy to Photos Library: the dropped files go into Photos as new
    /// photos; no source is added. The new photos reach the grid through
    /// Photos' change notice, as any new photo does. The run shows in the
    /// sidebar foot with a stop button (`MacPhotosCopy`); its end is a toast,
    /// or an alert naming the files that failed.
    /// Files dropped and copied into Photos are photos copied to this Mac
    /// (FS-27 §3.2, the Files row): the Unlock sheet after the free week,
    /// nothing copied; bought, the copy starts. Adding their folder as a
    /// source stays free.
    private func copyToPhotosLibrary(_ files: [URL]) {
        Task {
            await dependencies.access.runPaid(.copyFromFiles, present: { unlockRequest = $0 }) { copyToPhotosLibraryNow(files) }
        }
    }

    private func copyToPhotosLibraryNow(_ files: [URL]) {
        #if DEBUG
        // The demo never writes to Photos (tests use it).
        if MacDemoLibrary.isOn {
            addFolderFailure = SourcesModel.Failure(
                title: String(localized: "Demo Library", comment: "Mac alert title: the demo library"),
                message: String(localized: "The demo library doesn't copy files into Photos.", comment: "Mac drop dialog: demo"))
            return
        }
        #endif
        let copy = dependencies.photosCopy
        copy.finished = { outcome in
            guard !outcome.failedNames.isEmpty else {
                MacDependencies.showToast(MacPhotosCopy.toastLine(outcome))
                return
            }
            addFolderFailure = SourcesModel.Failure(
                title: String(localized: "Couldn’t Copy to Photos Library", comment: "Mac alert: dropped files not copied into Photos"),
                message: MacPhotosCopy.failureMessage(outcome))
        }
        copy.copy(files, photoLibrary: dependencies.photoLibrary)
    }

    /// The row shows the library grid (and so its search field).
    private func isGridPlace(_ item: MacSidebarItem) -> Bool {
        switch item {
        case .allPhotos, .favorites, .videos, .raw, .recentlyAdded, .onThisDay, .album, .shotDexAlbum, .smartAlbum, .people, .pets: true
        case .source: serverSource == nil
        default: false
        }
    }

    /// A smart album's rules are known once the list is read.
    private func isPlaceKnown(_ item: MacSidebarItem) -> Bool {
        guard case .smartAlbum(let id) = item else { return true }
        return smartAlbums.contains { $0.id == id }
    }

    /// What the grid shows for a sidebar row; nil is the whole library.
    private func place(for item: MacSidebarItem?) -> LibraryPlace? {
        switch item {
        case .favorites: .favorites
        case .videos: .videos
        case .raw: .raw
        case .recentlyAdded: .recentlyAdded
        case .album(let id): .album(id)
        case .shotDexAlbum(let id): .shotDexAlbum(id)
        // A smart album is its rules over the Library (board `MAC_SmartAlbum`).
        case .smartAlbum(let id): smartAlbums.first { $0.id == id }.map { .rules($0.query) }
        case .people: .people
        case .pets: .pets
        case .onThisDay:
            .onThisDay(month: Calendar.current.component(.month, from: onThisDayDate),
                       day: Calendar.current.component(.day, from: onThisDayDate))
        case .source(let id): .source(id)
        default: nil
        }
    }

    /// Recounted when the library, the index or the sources change (a
    /// source read: photos imported from a card join it) — not on every body. The grid's own count stands in for "a file was indexed".
    private var countsKey: String {
        "\(dependencies.photoLibrary.assetChangeToken)-\(library?.isIndexing == true)-\(sources.map(\.id))-\(dependencies.sourcesModel.readCount)-\(collagesRevision)"
    }

    /// What an empty place says (FS-18.01 §2).
    private var emptyPlaceTitle: String {
        switch selection {
        case .favorites: String(localized: "No Favorites", comment: "Mac library: Favorites is empty")
        case .videos: String(localized: "No Videos", comment: "Mac library: Videos is empty")
        case .raw: String(localized: "No RAW Photos", comment: "Mac library: RAW is empty")
        case .recentlyAdded: String(localized: "Nothing Added Recently", comment: "Mac library: Recently Added is empty")
        case .album, .shotDexAlbum: String(localized: "Empty Album — add photos with Add to Album", comment: "Mac library: an album with no photo")
        case .smartAlbum: String(localized: "No Photos Match", comment: "Mac smart album: nothing matches the conditions")
        case .onThisDay: String(localized: "Nothing from \(onThisDayDate.formatted(.dateTime.month(.wide).day()))",
                                comment: "Mac On This Day: no photo on this day in earlier years")
        default: String(localized: "No Photos", comment: "Mac library: a source with no photos")
        }
    }

    /// The window title: the row's name — a source's own name, not "Source".
    private var placeTitle: String {
        if let viewerItem { return viewerItem.originalFilename ?? String(localized: "Photo", comment: "Mac viewer: a photo with no file name") }
        if case .source(let id) = selection, let source = sources.first(where: { $0.id == id }) { return source.name }
        if case .album(let id) = selection { return albumTitle(id) }
        if case .shotDexAlbum(let id) = selection { return shotDexAlbumTitle(id) }
        if case .smartAlbum(let id) = selection, let album = smartAlbums.first(where: { $0.id == id }) { return album.name }
        return selection?.title ?? "ShotDex"
    }

    /// The grid's order: newest on top, oldest first in On This Day. Built
    /// off the main actor when the rows change, never per frame.
    private var viewerOrder: [String] { viewerOrderCache }

    private var viewerItem: LibraryGridItem? {
        guard let library, let position = viewerId.flatMap({ viewerPositions[$0] }) else { return nil }
        let flat = selection == .onThisDay ? position : library.items.count - 1 - position
        return library.items.indices.contains(flat) ? library.items[flat] : nil
    }

    /// Return, ⌘↓ or a double-click on a photo: the viewer, on the first
    /// selected in the grid's order (the selection itself is a set).
    private func openViewer() {
        guard let selected = photoSelection?.idSet, !selected.isEmpty else { return }
        selectionBeforeViewer = selected
        viewerId = selected.min { (viewerPositions[$0] ?? .max) < (viewerPositions[$1] ?? .max) }
        viewerOpenedOn = viewerId
    }

    /// One of Photos' albums or one of ShotDex's: one run of photos under the album header.
    private var isAlbumOpen: Bool {
        switch selection {
        case .album, .shotDexAlbum: true
        default: false
        }
    }

    private var isSmartAlbumOpen: Bool {
        if case .smartAlbum = selection { true } else { false }
    }

    /// An album or a smart album: one run of photos, no day headers.
    private var isCollectionOpen: Bool { isAlbumOpen || isSmartAlbumOpen }

    /// The viewer's inspector keeps the board's 300; the Library's panel is 340.
    private var inspectorWidth: CGFloat {
        viewerId != nil ? MacWindowMetrics.inspectorWidth : MacLibraryInspector.width
    }

    /// The "on server" glyph's photos: a smart album's only (board `MAC_SmartAlbum`).
    private var gridOnServer: Set<String> { isSmartAlbumOpen ? onServerPhotoIds : [] }

    /// An album's name: as opened from Albums, else from the sidebar's list.
    private func albumTitle(_ id: String) -> String {
        // The fresh list first: a rename in Photos shows at once.
        sidebarAlbums.first { $0.id == id }?.title ?? albumTitles[id] ?? MacSidebarItem.album(id).title
    }

    /// A ShotDex album's name, as the photo menu last read the list.
    private func shotDexAlbumTitle(_ id: String) -> String {
        photoMenu?.shotDexAlbums.first { $0.id == id }?.name ?? MacSidebarItem.shotDexAlbum(id).title
    }

    /// The sidebar's albums: on album changes, off the main actor.
    private func reloadSidebarAlbums() async {
        let albums: [AlbumSummary]
        #if DEBUG
        if MacDemoLibrary.isOn { albums = MacDemoLibrary.albumSummaries() } else { albums = await Self.readSidebarAlbums() }
        #else
        albums = await Self.readSidebarAlbums()
        #endif
        guard !Task.isCancelled, albums != sidebarAlbums else { return }
        sidebarAlbums = albums
        // The open album was deleted in Photos: leave it rather than show an empty name.
        if case .album(let id) = selection, !albums.isEmpty, !albums.contains(where: { $0.id == id }) {
            selection = .albums
        }
    }

    private static func readSidebarAlbums() async -> [AlbumSummary] {
        guard [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite)) else { return [] }
        return await Task.detached(priority: .utility) { PhotoLibraryService.fetchUserAlbumCounts() }.value
    }

    /// The Hidden row's count, off the main actor.
    private func reloadHiddenCount() async {
        let store = HiddenCopyStore(database: dependencies.database)
        let count = (try? await Task.detached(priority: .utility) { try store.hiddenCount() }.value) ?? 0
        if count != hiddenCount { hiddenCount = count }
    }

    /// All Photos, Favorites, Videos, RAW and each source, counted on GRDB's
    /// pool so a click never waits on them. Waits a beat first: an index run
    /// changes the key often, and only the last change needs counting.
    private func reloadPlaceCounts() async {
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let queries = dependencies.libraryQueries
        var counts: [MacSidebarItem: Int] = [:]
        if let all = await library?.wholeLibraryCount() { counts[.allPhotos] = all }
        var places: [(MacSidebarItem, LibraryPlace)] = [(.favorites, .favorites), (.videos, .videos), (.raw, .raw)]
        places += sources.filter { $0.kind != "server" }.map { (.source($0.id), .source($0.id)) }
        for (item, place) in places {
            guard !Task.isCancelled else { return }
            if let filters = try? await place.filters(), let count = try? await queries.count(matchingAll: filters) {
                counts[item] = count
            }
        }
        let creations = CreationStore(database: dependencies.database)
        // Counted as the page lists them: only collages that can be read back.
        if let collages = await Task.detached(priority: .utility, operation: {
            try? creations.fetchOrdered(kind: .collage).filter { $0.collageRecipe != nil }.count
        }).value, collages > 0 {
            // No "0" on the row: an empty place has no count (as Albums).
            counts[.collages] = collages
        }
        if let projects = await Task.detached(priority: .utility, operation: { try? creations.count(kind: .video) }).value, projects > 0 {
            counts[.videoProjects] = projects
        }
        guard !Task.isCancelled else { return }
        placeCounts = counts
    }

    /// Show CSV in Browser: the run's connection's source, read off the main actor.
    private func openBrowserRequest() {
        guard let request = dependencies.commonPhotos.browserRequest else { return }
        // One source per connection; sorted, so two would pick the same one every time.
        let store = dependencies.sources
        let connectionId = request.connectionId
        Task {
            // Off the main actor, as every read here (hang report 2026-11-08).
            let sourceId = await Task.detached(priority: .userInitiated) {
                ((try? store.serverConnections()) ?? [:]).filter({ $0.value == connectionId }).keys.sorted().first
            }.value
            guard let sourceId else {
                dependencies.commonPhotos.browserRequest = nil
                return
            }
            selection = .source(sourceId)
        }
    }

    /// Run Again: the run's source, read off the main actor.
    private func openRunAgainRequest() {
        guard let run = dependencies.commonPhotos.runAgainRequest else { return }
        let store = dependencies.sources
        let connectionId = run.connectionId
        Task {
            let sourceId = await Task.detached(priority: .userInitiated) {
                ((try? store.serverConnections()) ?? [:]).filter({ $0.value == connectionId }).keys.sorted().first
            }.value
            guard let sourceId else {
                dependencies.commonPhotos.runAgainRequest = nil
                return
            }
            // The browser that opens the sheet is under the log's page: the page goes first
            // (already on that source, `selection` alone would change nothing).
            commonPhotosRunId = nil
            selection = .source(sourceId)
        }
    }

    // MARK: Smart album actions (FS-06.08 §3c-Mac)

    /// Rename… / Duplicate / Delete Smart Album from the header's pop-up, an
    /// Albums tile or a sidebar row, and the live list: an edit, rename,
    /// duplicate or delete from anywhere (this window, another, the iPhone
    /// through a shared index) reaches the sidebar, Albums and the open album.
    private func smartAlbumActions(_ content: some View) -> some View {
        content
            .task {
                for await _ in DatabaseChangeSignal.changes(in: dependencies.database, tables: ["smart_albums"]) {
                    reloadSmartAlbums()
                }
            }
            // The open album follows index batches and marks, at most one read
            // every 2 s (as on iOS); its rules follow `smart_albums` above.
            .task(id: openSmartAlbumId) {
                guard openSmartAlbumId != nil else { return }
                for await _ in DatabaseChangeSignal.changes(in: dependencies.database,
                                                            tables: ["photo_metadata", "photo_flag", "pending_photo_rating"]) {
                    let wait = 2 - Date().timeIntervalSince(lastSmartAlbumLiveReload)
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                    guard !Task.isCancelled else { return }
                    lastSmartAlbumLiveReload = Date()
                    library?.reload()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .macRenameSmartAlbum)) { note in
                guard MacSmartAlbumActions.take(note), let album = smartAlbum(note) else { return }
                smartAlbumNewName = album.name
                renamingSmartAlbum = album
            }
            .onReceive(NotificationCenter.default.publisher(for: .macDuplicateSmartAlbum)) { note in
                guard MacSmartAlbumActions.take(note), let album = smartAlbum(note) else { return }
                duplicateSmartAlbum(album)
            }
            .onReceive(NotificationCenter.default.publisher(for: .macDeleteSmartAlbum)) { note in
                guard MacSmartAlbumActions.take(note), let album = smartAlbum(note) else { return }
                // Shown in Photos with an album there: the prompt says that album stays (FS-06.12).
                let links = SmartAlbumPhotosAlbumStore(database: dependencies.database)
                Task {
                    let link = await Task.detached(priority: .userInitiated) { try? links.link(album.id) }.value
                    deletingKeptInPhotos = link?.collectionLocalId != nil
                    deletingSmartAlbum = album
                }
            }
            .alert(String(localized: "Rename Smart Album", comment: "Alert title"),
                   isPresented: Binding(get: { renamingSmartAlbum != nil }, set: { if !$0 { renamingSmartAlbum = nil } }),
                   presenting: renamingSmartAlbum) { album in
                TextField(String(localized: "Name", comment: "Rename smart album field"), text: $smartAlbumNewName)
                Button(String(localized: "Cancel", comment: "Mac sheet: cancel"), role: .cancel) {}
                Button(String(localized: "Rename", comment: "Rename smart album: confirm")) { renameSmartAlbum(album, to: smartAlbumNewName) }
                    .disabled(smartAlbumNewName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog(String(localized: "Delete “\(deletingSmartAlbum?.name ?? "")”?", comment: "Delete smart album prompt"),
                                isPresented: Binding(get: { deletingSmartAlbum != nil }, set: { if !$0 { deletingSmartAlbum = nil } }),
                                presenting: deletingSmartAlbum) { album in
                Button(String(localized: "Delete Smart Album", comment: "Delete smart album: confirm"), role: .destructive) { deleteSmartAlbum(album) }
                Button(String(localized: "Cancel", comment: "Mac sheet: cancel"), role: .cancel) {}
            } message: { album in
                Text(deletingKeptInPhotos
                     ? String(localized: "This deletes the smart album. The album “\(album.name)” stays in the Photos app, but it no longer updates.", comment: "Delete smart album that is shown in Photos")
                     : String(localized: "The photos stay in your library and in other albums.", comment: "Delete smart album prompt message"))
            }
            .alert(smartAlbumFailure?.title ?? "",
                   isPresented: Binding(get: { smartAlbumFailure != nil }, set: { if !$0 { smartAlbumFailure = nil } })) {
                Button(String(localized: "OK", comment: "Mac alert: dismiss"), role: .cancel) {
                    if let album = smartAlbumToRenameAgain {
                        smartAlbumToRenameAgain = nil
                        renamingSmartAlbum = album
                    }
                }
            } message: {
                Text(smartAlbumFailure?.message ?? "")
            }
    }

    private var openSmartAlbumId: String? {
        if case .smartAlbum(let id) = selection { id } else { nil }
    }

    private func smartAlbum(_ note: Notification) -> SmartAlbum? {
        guard let id = note.object as? String else { return nil }
        return smartAlbums.first { $0.id == id }
    }

    /// Writes off the main actor (the writer may be busy with an index
    /// batch); a failure is said after the prompt that asked has gone.
    private func runSmartAlbumWrite(_ write: @escaping @Sendable () throws -> Void,
                                    onNameError: @escaping () -> Void = {},
                                    then done: @escaping () -> Void = {}) {
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try write() }.value
                done()
                reloadSmartAlbums()
            } catch {
                try? await Task.sleep(for: .milliseconds(350))
                if error is SmartAlbumStore.NameError { onNameError() }
                smartAlbumFailure = SmartAlbumStore.failureAlert(
                    for: error,
                    fallbackTitle: String(localized: "Couldn’t Change Smart Album", comment: "Alert title: rename or duplicate failed"))
            }
        }
    }

    private func renameSmartAlbum(_ album: SmartAlbum, to name: String) {
        let store = dependencies.smartAlbums
        // `smartAlbumNewName` keeps what was typed for the reopened prompt.
        runSmartAlbumWrite({ _ = try store.rename(id: album.id, to: name) },
                           onNameError: { smartAlbumToRenameAgain = album }) {
            // The album in Photos takes the new name too.
            dependencies.photosAlbumSync?.setNeedsSync()
        }
    }

    /// "<name> copy", same conditions, Show in Photos App on (SmartAlbumStore.duplicate).
    private func duplicateSmartAlbum(_ album: SmartAlbum) {
        let store = dependencies.smartAlbums
        runSmartAlbumWrite({ _ = try store.duplicate(id: album.id) }, then: {
            dependencies.photosAlbumSync?.setNeedsSync()
        })
    }

    private func deleteSmartAlbum(_ album: SmartAlbum) {
        let store = dependencies.smartAlbums
        runSmartAlbumWrite({ try store.delete(id: album.id) }, then: {
            // Its Show in Photos App link went with it: the sync lets go of the album in Photos.
            dependencies.photosAlbumSync?.linksChanged()
        })
    }

    private func reloadSmartAlbums() {
        let store = dependencies.smartAlbums
        Task {
            let read = await Task.detached(priority: .userInitiated) { (try? store.fetchAllOrdered()) ?? [] }.value
            if read != smartAlbums { smartAlbums = read }
        }
    }

    /// Off the main actor (hang report 2026-11-08: a read here waits for a
    /// free reader of the pool, and long background reads can hold them
    /// all). Runs on every Sources change, so the newest read wins.
    @discardableResult
    private func reloadSources() -> Task<Void, Never> {
        sourcesReadToken &+= 1
        let token = sourcesReadToken
        // The names Backup and Settings draw per row: read again with them.
        dependencies.storeNames.refresh()
        let store = dependencies.sources
        return Task {
            let read = await Task.detached(priority: .userInitiated) { (try? store.sources()) ?? [] }.value
            guard token == sourcesReadToken else { return }
            if read != sources { sources = read }
        }
    }

    /// The first run's Add Folder or Drive… and File › Add Folder…: what
    /// Settings › Sources adds, with its defaults; the failure said here rather
    /// than in a Settings window that may be shut.
    private func addFolderFromSidebar() {
        MacPhotoSourcesSection.chooseFolder { addFolders([$0]) }
    }

    private func runAddSourceRequest() {
        guard let request = addSourceRequest else { return }
        addSourceRequest = nil
        switch request {
        case .photos: addPhotosLibrary()
        case .folder(let folder, let subfolders, let pairs):
            addFolders([folder], includesSubfolders: subfolders, pairsRawAndJpeg: pairs)
        case .server: serverForm = MacServerFormRequest()
        }
    }

    /// Jobs, or a warning when one is stuck on something only the user can
    /// fix (FS-22.06 §5.1).
    private var backupBadge: (jobs: Int, needsAttention: Bool) {
        let coordinator = dependencies.backupCoordinator
        let stuck: Set<BackupJobState.Status> = [.unreachable, .destinationFull, .signInFailed, .noPhotosAccess]
        return (coordinator.jobs.count, coordinator.states.values.contains { stuck.contains($0.status) })
    }

    /// Drives and servers not connected (FS-19.01b §2), each with its banner.
    private var offlineSources: [SourcesModel.Row] {
        dependencies.sourcesModel.rows.filter { $0.text.status == .offline }
    }

    @ViewBuilder
    private var sourceBanners: some View {
        MacSourceReadBannerHost(model: dependencies.sourcesModel, hiddenSourceId: $hiddenReadBannerId)
        // One offline source, or the one picked in the sidebar: its banner.
        // Several elsewhere: one line, so shelved drives don't eat the grid.
        let shown = offlineSources.count == 1 ? offlineSources : offlineSources.filter { selection == .source($0.id) }
        ForEach(shown) { row in
            let isServer = if case .server = row.text.kind { true } else { false }
            MacSourceOfflineBanner(name: row.name, photoCount: row.text.count, isServer: isServer,
                                   locate: { locate(row) }, remove: { removingSource = row })
                .padding(.horizontal, 16)
                .padding(.top, 8)
        }
        if offlineSources.count > 1, shown.isEmpty {
            MacOfflineSummary(names: offlineSources.map(\.name)) { name in
                if let row = offlineSources.first(where: { $0.name == name }) { selection = .source(row.id) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }

    /// Remove Source…'s message: what leaves, what stays, by drive or server.
    private var removeSourceMessage: String {
        guard let row = removingSource else { return "" }
        let isServer = if case .server = row.text.kind { true } else { false }
        return isServer
            ? String(localized: "Its \(row.text.count) photos leave ShotDex unless another source has a copy. Ratings and edits are kept for 30 days in case you add it back. Nothing on the server is deleted.",
                     comment: "Mac: Remove Source confirmation, a server (plural)")
            : String(localized: "Its \(row.text.count) photos leave ShotDex unless another source has a copy. Ratings and edits are kept for 30 days in case you add it back. Nothing on the drive is deleted.",
                     comment: "Mac: Remove Source confirmation, a drive or folder (plural)")
    }

    /// Locate…: the folder's new place; read back to the same photos (FS-19.01b §2).
    /// Not while another read runs, and a folder holding almost none of the
    /// source's files is asked about first — read against the wrong folder,
    /// every photo would be marked missing.
    private func locate(_ row: SourcesModel.Row) {
        let model = dependencies.sourcesModel
        guard model.readingSourceId == nil else {
            addFolderFailure = SourcesModel.Failure(
                title: String(localized: "Can’t Locate Now", comment: "Mac: Locate while a source is read"),
                message: String(localized: "Wait for the current read to finish, then locate “\(row.name)” again.",
                                comment: "Mac: Locate while a source is read"))
            return
        }
        MacPhotoSourcesSection.chooseFolder(startingAt: model.lastKnownPath(sourceId: row.id)?.deletingLastPathComponent()) { folder in
            let queries = CopyReachabilityQueries(database: dependencies.database)
            Task {
                let paths = (try? await queries.knownPaths(sourceId: row.id)) ?? []
                let found = await Task.detached(priority: .userInitiated) {
                    let scoped = folder.startAccessingSecurityScopedResource()
                    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                    return paths.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }.count
                }.value
                if paths.isEmpty || found * 5 >= paths.count {
                    await model.grantAccess(sourceId: row.id, folder: folder)
                } else {
                    unlikelyLocate = MacUnlikelyLocate(row: row, folder: folder, found: found, checked: paths.count)
                }
            }
        }
    }

    private var libraryDetail: some View {
            VStack(spacing: 0) {
                sourceBanners
                // From the first frame: the name at once, the numbers when read.
                if case .smartAlbum(let id) = selection, let album = smartAlbums.first(where: { $0.id == id }) {
                    MacSmartAlbumHeader(album: album, shown: library?.hasActiveQuery == true ? library?.items.count : nil,
                                        generation: library?.rowsGeneration ?? 0,
                                        edit: { smartAlbumForm = MacSmartAlbumFormRequest(editing: album) },
                                        reload: { library?.reload() })
                        // The photo has the window while the viewer is open (board `MAC_Viewer`);
                        // kept mounted, so its checks do not restart on each open and close.
                        .frame(height: viewerId == nil ? nil : 0)
                        .opacity(viewerId == nil ? 1 : 0)
                        .clipped()
                        .accessibilityHidden(viewerId != nil)
                }
                if case .album(let id) = selection {
                    MacAlbumHeader(title: albumTitle(id), summary: albumHeader ?? MacAlbumHeaderSummary(),
                                   selected: photoSelection?.ids.count ?? 0,
                                   total: library?.hasActiveQuery == true ? sidebarAlbums.first { $0.id == id }?.count : nil)
                } else if case .shotDexAlbum(let id) = selection {
                    MacAlbumHeader(title: shotDexAlbumTitle(id), summary: albumHeader ?? MacAlbumHeaderSummary(),
                                   selected: photoSelection?.ids.count ?? 0,
                                   total: library?.hasActiveQuery == true ? photoMenu?.shotDexAlbums.first { $0.id == id }?.count : nil)
                }
                // Once a search is run, or a scope set — not while words are only typed.
                // An album's search is the album's: no source scope there.
                if let library, !isCollectionOpen, searchOwnsQuery || library.sourceScope != nil {
                    MacSearchScopeBar(scope: Binding(get: { searchScope }, set: { setScope($0) }), count: subtitle,
                                      canSave: canSaveSearch,
                                      readBy: readBy(library),
                                      invite: library.searchInvite,
                                      acceptInvite: { acceptSearchInvite($0) },
                                      dismissInvite: { dismissSearchInvite($0) },
                                      saveAsSmartAlbum: { smartAlbumForm = MacSmartAlbumFormRequest(query: savedSearchQuery) })
                }
                if let library, showsFilterBar, !library.criteria.isEmpty || library.advancedQuery?.isEmpty == false {
                    MacFilterBar(library: library)
                }
                content
                    // Folders become sources; loose photo files ask first (FS-18.01b §5, AC-28).
                    .dropDestination(for: URL.self) { urls, _ in
                        addFolders(urls)
                        return !urls.isEmpty
                    }
            }
                // Which photos are offline, read again when a source comes or goes.
                .task(id: "\(offlineSources.map(\.id))-\(dependencies.sourcesModel.readCount)") {
                    guard !offlineSources.isEmpty else { offlinePhotoIds = []; return }
                    let queries = CopyReachabilityQueries(database: dependencies.database)
                    let ids = (try? await queries.offlinePhotoIds()) ?? []
                    guard !Task.isCancelled, ids != offlinePhotoIds else { return }
                    offlinePhotoIds = ids
                }
                .onChange(of: library.map { "\($0.items.count)-\($0.isLoading)-\($0.hasActiveQuery)" }, initial: true) {
                    guard let library, !library.isLoading else { return }
                    if library.hasActiveQuery {
                        settledMatchCount = library.items.count
                    } else {
                        settledMatchCount = nil
                        libraryTotal = library.items.count
                        libraryHasVideos = library.videoCount > 0
                    }
                }
                // While filtered, M follows the library: a change in Photos,
                // an index run ending — read from the unfiltered grid's source.
                .task(id: "\(selection?.id ?? "")-\(library?.hasActiveQuery == true)-\(dependencies.photoLibrary.assetChangeToken)-\(library?.isIndexing == true)") {
                    guard let library, library.hasActiveQuery else { return }
                    if let total = await library.unfilteredCount(), !Task.isCancelled { libraryTotal = total }
                }
                .macWatchesOriginalOnDevice(library?.criteria.originalOnDeviceOnly == true) { library?.reload() }
                .onReceive(NotificationCenter.default.publisher(for: .macShowFilterPopover)) { _ in
                    // On This Day has no filter (board `MAC_OnThisDay`): say so, not nothing.
                    if selection == .onThisDay { NSSound.beep() } else { showsFilterPopover = true }
                }
                .sheet(isPresented: $showsAdvancedFilter) {
                    MacSmartAlbumEditorSheet(initialQuery: libraryQuery,
                                             applyFilter: {
                                                 searchOwnsQuery = false
                                                 library?.advancedQuery = $0.isEmpty ? nil : $0
                                             })
                }
                .alert(removingSource.map { String(localized: "Remove “\($0.name)”?", comment: "Mac: Remove Source confirmation title") } ?? "",
                       isPresented: Binding(get: { removingSource != nil }, set: { if !$0 { removingSource = nil } })) {
                    Button(String(localized: "Remove", comment: "Mac: confirm Remove Source"), role: .destructive) {
                        guard let row = removingSource else { return }
                        Task { await dependencies.sourcesModel.remove(sourceId: row.id) }
                    }
                    Button(String(localized: "Cancel", comment: "Mac: keep the source"), role: .cancel) {}
                } message: {
                    Text(removeSourceMessage)
                }
                .alert(String(localized: "This Folder Doesn’t Look Like “\(unlikelyLocate?.row.name ?? "")”", comment: "Mac: Locate picked another folder"),
                       isPresented: Binding(get: { unlikelyLocate != nil }, set: { if !$0 { unlikelyLocate = nil } })) {
                    Button(String(localized: "Use This Folder", comment: "Mac: Locate anyway"), role: .destructive) {
                        guard let pick = unlikelyLocate else { return }
                        Task { await dependencies.sourcesModel.grantAccess(sourceId: pick.row.id, folder: pick.folder) }
                    }
                    Button(String(localized: "Cancel", comment: "Mac: keep the source where it was"), role: .cancel) {}
                } message: {
                    Text("Only \(unlikelyLocate?.found ?? 0) of \(unlikelyLocate?.checked ?? 0) files checked are in “\(unlikelyLocate?.folder.lastPathComponent ?? "")”. Using it marks the photos it lacks as missing.",
                         comment: "Mac: Locate picked a folder with few of the source's files")
                }                .navigationTitle(placeTitle)
                .navigationSubtitle(subtitle)
                .toolbar { toolbar }
                .searchable(text: $searchText, tokens: $searchTokens, placement: .toolbar,
                            prompt: isLibraryEmpty ? Text("Search", comment: "Mac search field placeholder before any photo")
                                  : isAlbumOpen || isSmartAlbumOpen ? Text("Search Album", comment: "Mac search field placeholder in an album")
                                                   : Text("Canon R6 85mm ISO 3200", comment: "Mac search field placeholder: a sample query")) { token in
                    Label(token.name, systemImage: token.symbol)
                }
                // The album's header carries its name (board): no title in the toolbar.
                .toolbar(removing: isAlbumOpen ? .title : nil)
                .modifier(MacViewerChrome(isViewing: viewerId != nil, zoom: $viewerZoom))
                .background(MacFullScreenObserver(control: fullScreen) { isFullScreen = $0 })
                // The photo has the screen: the inspector waits for the HUD's button,
                // and comes back as it was when the full-screen viewer goes —
                // whichever of the two (full screen, the viewer) went first.
                // The viewer moved on or closed: a download for the photo it left stops (it
                // restarts on the way back). Here, not in the photo view, which full screen swaps.
                .onChange(of: viewerId) { old, _ in if let old { dependencies.cloudDownloads.leave(old) } }
                // Edit is offered where the editor can save: file photos (and the demo's).
                .task(id: viewerId) {
                    guard let id = viewerId else { viewerEditable = false; return }
                    #if DEBUG
                    if MacDemoLibrary.isOn { viewerEditable = true; return }
                    #endif
                    viewerEditable = !(await MacPhotoFiles.isPhotosOnly(id, database: dependencies.database))
                }
                .onChange(of: viewerId != nil && isFullScreen) { _, isFullScreenViewer in
                    if isFullScreenViewer {
                        inspectorBeforeFullScreen = showsInspector
                        showsInspector = false
                    } else if let before = inspectorBeforeFullScreen {
                        showsInspector = before
                        inspectorBeforeFullScreen = nil
                    }
                }
                .searchFocused($isSearchFocused)
                .searchSuggestions { searchSuggestions }
                // A beat after typing stops (FS-01.03c §8): the parser's reading,
                // the library values that match — counted inside the tokens —
                // and the grid searched as it goes, like the iOS search screen.
                .task(id: MacSearchInput(text: searchText, tokens: searchTokens.map(\.id))) {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let tokens = searchTokens
                    // Catches a stale index up in the background (it is never
                    // rebuilt while the library is busy, FS-01.03c §7).
                    if !text.isEmpty { dependencies.searchIndexer.refresh() }
                    let reading = await dependencies.search.preview(text)
                    var groups = await dependencies.search.suggestionGroups(for: text, in: dependencies.searchIndex).groups
                    let chosen = Set(tokens.flatMap(\.rules).map { "\($0.field.rawValue)|\($0.text)|\($0.number ?? -1)" })
                    groups.removeAll { chosen.contains("\($0.rule.field.rawValue)|\($0.rule.text)|\($0.rule.number ?? -1)") }
                    if !tokens.isEmpty, !groups.isEmpty,
                       let counts = try? await dependencies.searchIndex.counts(of: groups, within: SmartAlbumQuery(rules: tokens.flatMap(\.rules))) {
                        groups = groups.map { var scoped = $0; scoped.count = counts[$0.id] ?? 0; return scoped }
                    }
                    let ranked = SearchSuggestionRanker.rank(groups, typed: text, limit: 8)
                    let nearest = ranked.isEmpty ? await didYouMean(text: text, tokens: tokens) : nil
                    guard !Task.isCancelled else { return }
                    (searchReading, searchGroups, searchDidYouMean) = (reading, ranked, nearest)
                    guard let library, !text.isEmpty || !tokens.isEmpty else { return }
                    let input = MacSearchInput(text: searchText, tokens: tokens.map(\.id))
                    guard submittedSearch != input else { return }
                    let search = await fieldSearch(tokens: tokens, text: text)
                    guard !Task.isCancelled, submittedSearch != input else { return }
                    searchOwnsQuery = true
                    library.applySearchQuery(search.query, remembering: "", invite: search.invite, using: dependencies.search)
                }
                .onReceive(NotificationCenter.default.publisher(for: .macFocusSearch)) { _ in isSearchFocused = true }
                .onAppear {
                    guard wantsSearchFocus else { return }
                    wantsSearchFocus = false
                    isSearchFocused = true
                }
                // Return searches (FS-18.02 §4); an emptied field shows the
                // grid again at once. Parsing runs off the main actor.
                .onSubmit(of: .search) {
                    searchOwnsQuery = true
                    markSubmitted(searchText)
                    guard searchTokens.isEmpty else {
                        let tokens = searchTokens, text = searchText
                        Task {
                            let search = await fieldSearch(tokens: tokens, text: text)
                            // Recents keep the search the photos came from (FS-01.03b §3).
                            let kept = search.invite.map { SearchInvite.removing($0.words, from: text) } ?? text
                            let words = (tokens.map(\.name) + [kept]).joined(separator: " ").trimmingCharacters(in: .whitespaces)
                            library?.applySearchQuery(search.query, remembering: words, invite: search.invite, using: dependencies.search)
                        }
                        return
                    }
                    library?.applySearch(searchText, using: dependencies.search)
                }
                // A Reset (filter bar, popover, empty state) that empties the
                // grid's query takes the search words with it.
                .onChange(of: library?.hasActiveQuery == true) {
                    if library?.hasActiveQuery == false, searchOwnsQuery {
                        searchOwnsQuery = false
                        searchText = ""
                    }
                }
                .onChange(of: MacSearchInput(text: searchText, tokens: searchTokens.map(\.id))) {
                    // New words: the as-you-type pass runs for them, even if
                    // they come back to what Return searched. A suggestion
                    // picked sets the words and marks them in one go: kept.
                    if submittedSearch != MacSearchInput(text: searchText, tokens: searchTokens.map(\.id)) { submittedSearch = nil }
                    guard searchText.trimmingCharacters(in: .whitespaces).isEmpty, searchTokens.isEmpty, let library else { return }
                    library.applySearch("", using: dependencies.search)
                    // Clearing a search clears its scope too: back to the whole grid.
                    if searchOwnsQuery {
                        library.advancedQuery = nil
                        setScope(.all)
                    }
                    searchOwnsQuery = false
                }
                // A source added or gone: the scope's condition names the sources anew.
                .onChange(of: sources) { if searchScope != .all { library?.sourceScope = searchScope.query(sources: sources) } }
                // Every Reset that drops the condition drops the choice with it.
                .onChange(of: library?.sourceScope == nil) { _, isNil in if isNil { searchScope = .all } }
                .inspector(isPresented: $showsInspector) {
                    Group {
                        if let viewerId {
                            MacViewerInspector(photoId: viewerId, marks: tableDetails[viewerId], menu: photoMenu, picture: Self.demoPicture)
                        } else if let photoSelection, let photoMenu {
                            MacLibraryInspector(selection: photoSelection, menu: photoMenu, picture: Self.demoPicture, pane: $inspectorPane)
                        }
                    }
                    .inspectorColumnWidth(inspectorWidth)
                }
                .focusedSceneValue(\.macLibrary, libraryTarget)
    }

    /// The menu bar's way into this window's library (FS-18.01b §2).
    private var libraryTarget: MacLibraryTarget? {
        guard let library, let photoMenu else { return nil }
        // Read when the command runs: a key right after a click acts on the new selection.
        let selection = photoSelection
        var ids: [String] { selection?.ids ?? [] }
        // A selection counts only where the grid or the viewer is on screen: on
        // Duplicates, Collages, a tool page… a selection kept from the grid must
        // not be trashed, hidden or shared by a menu key (review row 46).
        let showsPhotos = editor == nil && resize == nil && combine == nil && collage == nil && markup == nil
            && videoCompress == nil && burstFrames == nil && commonPhotosRunId == nil
            && (viewerId != nil || (self.selection.map(isGridPlace) ?? false))
        let duplicates = dependencies.duplicates
        return MacLibraryTarget(
            hasSelection: showsPhotos && !(selection?.ids.isEmpty ?? true),
            deleteMarkedDuplicates: self.selection == .duplicates && duplicates.markedCount > 0 && !duplicates.isBusy
                ? { Task { await duplicates.deleteMarked() } } : nil,
            viewerOpen: viewerId != nil,
            showsInspector: showsInspector,
            sort: library.sort,
            quickLook: { photoMenu.quickLook(ids) },
            showInFinder: { photoMenu.showInFinder(ids) },
            // The viewer's photo, else the selection (the viewer toolbar's Favorite is this row).
            toggleFavorite: { photoMenu.toggleFavorite(viewerId.map { [$0] } ?? ids) },
            rate: { photoMenu.apply(.rate($0), to: ids) },
            flag: { photoMenu.apply(.flag($0), to: ids) },
            moveToTrash: { photoMenu.moveToTrash(ids) },
            hide: { photoMenu.requestHide(ids) },
            advancedSearch: { showsAdvancedFilter = true },
            toggleInspector: { showsInspector.toggle() },
            setSort: { library.sort = $0 },
            startCull: startCull,
            rotate: { direction in
                // The photo on screen in the viewer, else the selection (AC-20).
                let chosen = viewerId.map { [$0] } ?? ids
                guard !chosen.isEmpty else { NSSound.beep(); return }
                // Rotate is saved as an edit: needs ShotDex Unlock after the free week (FS-27 §3.2).
                // Its Undo stays free: it only turns back a turn just made.
                Task {
                    await dependencies.access.runPaid(.viewerRotate, present: { unlockRequest = $0 }) {
                        photoMenu.rotator.rotate(chosen, direction, undoManager: undoManager)
                    }
                }
            },
            resize: {
                // The photo on screen in the viewer, else the selection.
                let chosen = viewerId.map { [$0] } ?? ids
                guard !chosen.isEmpty, resize == nil, editor == nil else { NSSound.beep(); return }
                // One run at a time: a second one would race the first for the folder's names.
                if dependencies.exports.isResizing {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "A resize is still running", comment: "Mac Resize: a second run asked for while one runs")
                    alert.informativeText = String(localized: "Activity shows how far it is. Resize these photos once it finishes.",
                                                   comment: "Mac Resize: what to do")
                    alert.runModal()
                    return
                }
                resize = MacResizeModel(ids: chosen, dependencies: dependencies)
            },
            compressVideos: {
                // The video on screen in the viewer, else the selection's videos.
                let chosen = viewerId.map { [$0] } ?? ids
                let videos = PhotoLibraryService.fetchAssets(ids: chosen)
                    .filter { $0.mediaType == .video }
                    .map(\.localIdentifier)
                guard !videos.isEmpty, videoCompress == nil, resize == nil, editor == nil else { NSSound.beep(); return }
                videoCompress = MacVideoCompressPage.makeBatch(ids: videos, photoLibrary: dependencies.photoLibrary)
            },
            chooseFrames: {
                // The photo on screen in the viewer, else the first selected.
                guard let id = viewerId ?? ids.first, burstFrames == nil, editor == nil, resize == nil, combine == nil, collage == nil
                else { NSSound.beep(); return }
                let bursts = dependencies.bursts
                Task {
                    // The burst identifier is a library read: off the main actor (the demo's is its own list).
                    var burst: String?
                    var isDemo = false
                    #if DEBUG
                    if MacDemoLibrary.isOn { isDemo = true; burst = bursts.burstId(of: id) }
                    #endif
                    if burst == nil, !isDemo {
                        burst = await Task.detached(priority: .userInitiated) {
                            PhotoLibraryService.fetchAssets(ids: [id]).first?.burstIdentifier
                        }.value
                    }
                    guard let burst else {
                        let alert = NSAlert()
                        alert.messageText = String(localized: "This photo isn’t part of a burst", comment: "Mac Choose Frames: not a burst")
                        alert.informativeText = String(localized: "Choose Frames works on photos your camera took as a burst.", comment: "Mac Choose Frames: what it works on")
                        alert.runModal()
                        return
                    }
                    guard burstFrames == nil, editor == nil, resize == nil, combine == nil, collage == nil else { return }
                    viewerId = nil
                    burstFrames = makeBurstFrames(MacBurstRequest(burstId: burst, startFrameId: id))
                }
            },
            collage: {
                guard resize == nil, combine == nil, collage == nil, editor == nil, !isOpeningCombine else { NSSound.beep(); return }
                guard ids.count >= 2 else {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Select two or more photos", comment: "Mac Collage: one photo chosen")
                    alert.informativeText = String(localized: "A collage holds 2 to 9 photos. Select them, then choose Collage… again.",
                                                   comment: "Mac Collage: what to select")
                    alert.runModal()
                    return
                }
                isOpeningCombine = true
                let token = combineToken
                Task {
                    defer { isOpeningCombine = false }
                    // Up to 9 in cells; the rest of the selection waits in Set Aside (FS-11 §3).
                    let found = await MacPhotoOrigins.resolve(ids: ids, limit: 30, dependencies: dependencies)
                    guard token == combineToken, resize == nil, editor == nil, combine == nil, collage == nil else { return }
                    guard found.photos.count >= 2 else {
                        let alert = NSAlert()
                        alert.messageText = String(localized: "Choose at least two photos for a collage", comment: "Mac Collage: too few usable photos")
                        alert.informativeText = String(localized: "A collage is made from photos whose originals are on this Mac or in Photos. Videos and photos still in the cloud are left out.",
                                                       comment: "Mac Collage: which photos can go in")
                        alert.runModal()
                        return
                    }
                    viewerId = nil
                    let model = MacCollageModel(photos: found.photos.map(\.origin),
                                                names: Dictionary(found.photos.map { ($0.origin.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                                                placed: min(found.photos.count, 9),
                                                photoLibrary: dependencies.photoLibrary, presetStore: CollagePresetStore(),
                                              creationStore: CreationStore(database: dependencies.database))
                    var notes: [String] = []
                    if found.leftOut > 0 {
                        notes.append(MacInflect.string("^[\(found.leftOut) item](inflect: true) left out — videos, or photos whose original isn’t on this Mac.",
                                                       comment: "Mac Collage: what of the selection was not used"))
                    }
                    if found.overLimit > 0 {
                        notes.append(MacInflect.string("Only the first 30 photos came along; ^[\(found.overLimit) more](inflect: true) left out.",
                                                       comment: "Mac Collage: more photos than a collage takes"))
                    }
                    model.leftOutNote = notes.isEmpty ? nil : notes.joined(separator: " ")
                    collage = model
                }
            },
            markup: showsPhotos ? MacLibraryTarget.exportedPhoto(viewer: viewerId, selection: ids).flatMap { id in
                isVideo(id) ? nil : { openMarkup(id) }
            } : nil,
            videoProject: {
                MacVideoStudioRequest.newProject(ids: ids, dependencies: dependencies, openWindow: openWindow)
            },
            panorama: {
                guard resize == nil, combine == nil, collage == nil, editor == nil, !isOpeningCombine else { NSSound.beep(); return }
                guard ids.count >= 2 else {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Select two or more photos", comment: "Mac Combine: one photo chosen")
                    alert.informativeText = String(localized: "A panorama joins overlapping photos of one sweep. Select them all, then choose Panorama… again.",
                                                   comment: "Mac Combine: what to select")
                    alert.runModal()
                    return
                }
                isOpeningCombine = true
                let token = combineToken
                Task {
                    defer { isOpeningCombine = false }
                    let session = await MacCombineSession.make(ids: ids, dependencies: dependencies)
                    // Somewhere else by now, or another page took the window: it does not open over it.
                    guard token == combineToken, resize == nil, editor == nil, combine == nil else { return }
                    guard let session else {
                        let alert = NSAlert()
                        alert.messageText = String(localized: "Choose at least two photos to join", comment: "Mac Combine: too few usable photos")
                        alert.informativeText = String(localized: "A panorama is made from photos whose originals are on this Mac or in Photos. Videos and photos still in the cloud are left out.",
                                                       comment: "Mac Combine: which photos can be frames")
                        alert.runModal()
                        return
                    }
                    viewerId = nil
                    combine = session
                }
            },
            upload: {
                // One sheet at a time on this window: another one open, or an upload under way, wins.
                guard !ids.isEmpty, uploadRequest == nil, !showsAddSource, serverForm == nil, smartAlbumForm == nil
                else { NSSound.beep(); return }
                uploadRequest = MacUploadRequest(photoIds: ids)
            },
            keep: { [photoMenu] in
                guard !ids.isEmpty, photoMenu.keepRequest == nil else { NSSound.beep(); return }
                photoMenu.keepRequest = MacKeepRequest(ids: ids)
            },
            importLightroomEdits: { [dependencies] in
                guard !ids.isEmpty else { NSSound.beep(); return }
                let roots = dependencies.folderRoots
                let importer = LightroomEditsImport(database: dependencies.database) { sourceId, path in
                    roots.fileURL(sourceId: sourceId, relativePath: path)
                }
                Task { @MainActor in
                    _ = await importer.perform(photoIds: ids, sidecarQueue: dependencies.sidecarQueue) { line in
                        NotificationCenter.default.post(name: .macToast, object: line)
                    }
                }
            },
            // The toolbars' ◀, Edit, Share and sidebar button, as menu rows (AC-17).
            // A tool page (Resize, Combine, a burst…) has its own ◀ and ⌘[: the menu row stays out of its way.
            back: editor != nil || resize != nil || combine != nil || collage != nil || markup != nil || videoCompress != nil
                || burstFrames != nil || commonPhotosRunId != nil ? nil
                : viewerId != nil ? { viewerId = nil } : canGoBack ? { goBack() } : nil,
            edit: viewerId != nil && viewerEditable && editor == nil && markup == nil ? { openEditor() } : nil,
            export: showsPhotos && MacLibraryTarget.exportedPhoto(viewer: viewerId, selection: ids) != nil
                ? { MacLibraryTarget.exportedPhoto(viewer: viewerId, selection: ids).map(photoMenu.export) } : nil,
            share: showsPhotos && !(viewerId.map { [$0] } ?? ids).isEmpty
                ? { service in photoMenu.share(viewerId.map { [$0] } ?? ids, with: service) } : nil,
            showsSidebar: columnVisibility != .detailOnly,
            toggleSidebar: pageOwnsWindow ? nil
                : { withAnimation { columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly } },
            // The count is read when the key runs: two quick presses are two steps.
            zoomGridIn: showsGrid && MacGridDensity.zoomedIn(gridColumns) != nil
                ? { if let next = MacGridDensity.zoomedIn(gridColumns) { gridColumns = next } } : nil,
            zoomGridOut: showsGrid && MacGridDensity.zoomedOut(gridColumns) != nil
                ? { if let next = MacGridDensity.zoomedOut(gridColumns) { gridColumns = next } } : nil)
    }

    /// The photo grid is what the window shows: not the list, the viewer or a page.
    private var showsGrid: Bool {
        guard let selection, isGridPlace(selection), !pageOwnsWindow, commonPhotosRunId == nil,
              let library, !library.items.isEmpty else { return false }
        return viewMode == .grid || selection == .onThisDay
    }

    /// The library toolbar's ◀ (Go › Back): an album back to where it was
    /// opened, a Statistics drill back to Statistics.
    private var canGoBack: Bool { selection?.isOpenedFromAlbums == true || drilledFromStatistics }

    private func goBack() {
        if drilledFromStatistics {
            drilledFromStatistics = false
            library?.criteria = .empty
            library?.sourceScope = nil
            returnsToStatisticsPage = true
            selection = .statistics
        } else {
            selection = backTarget ?? .albums
        }
    }

    /// Image › Start Culling Pass ⌥⌘P (FS-18.02 §7): the selected photos when
    /// there are several, else the place's whole grid; from the viewer, the
    /// grid from the photo on screen (Cull From Here). Ordered off the main actor.
    private func startCull() {
        // One pass at a time: a second ⌥⌘P would drop the open one's undo.
        guard cullRequest == nil, cullBuild == nil, let library, !library.items.isEmpty else { NSSound.beep(); return }
        let selected = viewerId == nil ? (photoSelection?.idSet ?? []) : []
        let rows = library.items
        // From the viewer, or one photo selected: the whole grid, from that photo (Cull From Here).
        let startId = viewerId ?? (selected.count == 1 ? selected.first : nil)
        let title = placeTitle
        let marks = dependencies.photoMarks
        let flagged = marks.assetIds(flagged: .pick).union(marks.assetIds(flagged: .reject))
        let details = tableDetails
        let place = selection
        cullBuild = Task {
            defer { cullBuild = nil }
            let request = await Task.detached(priority: .userInitiated) {
                let chosen = selected.count > 1 ? rows.filter { selected.contains($0.assetId) } : rows
                return MacCullRequest.make(rows: chosen, startId: startId, flagged: flagged, details: details, placeTitle: title)
            }.value
            // The window moved on while it was built (another place, another pass): drop it.
            guard selection == place, cullRequest == nil else { return }
            // The pass has the window, as the viewer does: no sidebar; the
            // viewer's own hiding is the pass's to give back.
            columnsBeforeCull = columnsBeforeCull ?? columnsBeforeViewer ?? columnVisibility
            columnsBeforeViewer = nil
            viewerId = nil
            columnVisibility = .detailOnly
            cullRequest = request
        }
    }

    private func patchDetails() async {
        guard let ids = photoMenu?.changedIds, !ids.isEmpty else { return }
        let queries = LibraryTableQueries(database: dependencies.database)
        guard let changed = try? await queries.details(ids: ids), !Task.isCancelled else { return }
        let old = tableDetails
        let patched = await Task.detached(priority: .userInitiated) {
            var details = old
            for id in ids { details[id] = changed[id] }
            return details
        }.value
        guard !Task.isCancelled else { return }
        tableDetails = patched
        tableDetailsGeneration += 1
        Task.detached(priority: .utility) { _ = old }
    }

    /// The photo menu, told which photos are offline as it opens.
    /// Image's single keys while the grid or list has the keyboard; the
    /// selection is read when the key comes, not when the view was built.
    private var markKey: ((NSEvent) -> Bool)? {
        guard let photoMenu else { return nil }
        let selection = photoSelection
        let open = openViewer
        return { event in
            // Return or ⌘↓ opens the selected photo (01b §3).
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if (event.keyCode == 36 && modifiers.isEmpty) || (event.keyCode == 125 && modifiers == .command) {
                open()
                return true
            }
            return photoMenu.markKey(event, ids: selection?.ids ?? [])
        }
    }

    private var photoMenuBuilder: (([String]) -> NSMenu?)? {
        guard let photoMenu else { return nil }
        let offline = offlinePhotoIds
        return { ids in
            photoMenu.offline = offline
            return photoMenu.menu(for: ids)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLibraryEmpty {
            MacEmptyLibrary(addPhotosLibrary: addPhotosLibrary, addFolder: { addFolderFromSidebar() },
                            connectToServer: { serverForm = MacServerFormRequest() }, addFolders: { addFolders($0) })
        } else if let library, !library.items.isEmpty {
          ZStack {
            Group {
                if viewMode == .list, selection != .onThisDay {
                    MacPhotoTable(items: library.items, generation: frozenRowsGeneration ?? library.rowsGeneration, details: tableDetails,
                                  detailsGeneration: tableDetailsGeneration, photoLibrary: dependencies.photoLibrary,
                                  assetAt: { library.asset(atFlatIndex: library.items.count - 1 - $0) },
                                  assetGeneration: library.contentRefreshGeneration &+ library.assetGeneration, picture: Self.demoPicture,
                                  rotations: dependencies.rotations, rotationGeneration: dependencies.rotations.generation,
                                  finderDrag: photoMenu?.finderDrag,
                                  sort: library.sort, setSort: { library.sort = $0 },
                                  onSelection: { photoSelection?.set($0) }, contextMenu: photoMenuBuilder,
                                  markKey: markKey, focusGeneration: gridFocusGeneration, onOpen: openViewer,
                                  initialSelection: photoSelection?.idSet ?? [])
                } else {
                    // Newest-first position i is the model's (bottom-anchored) count − 1 − i.
                    MacPhotoGrid(items: library.items, photoLibrary: dependencies.photoLibrary, asset: { library.asset(for: $0) },
                                 picture: Self.demoPicture,
                                 rotations: dependencies.rotations, rotationGeneration: dependencies.rotations.generation,
                                 finderDrag: photoMenu?.finderDrag,
                                 // An album is one run of photos (board `MAC_AlbumDetail`), no day headers;
                                 // neither is a size order, where neighbours are days apart (FS-01.05 §5.1);
                                 // nor the Library with View › Group by Day off (AC-31).
                                 showsDays: LibraryDayGrouping.showsDayHeaders(groupsByDay: groupsByDay, isCollection: isCollectionOpen,
                                                                               isDateOrdered: library.appliedSort.isDateOrdered,
                                                                               isOnThisDay: selection == .onThisDay),
                                 yearHeaders: selection == .onThisDay ? MacYearHeaders(currentYear: Calendar.current.component(.year, from: Date()), showsAge: isOnThisDayToday, places: onThisDayPlaces) : nil,
                                 endKey: selection == .onThisDay ? "\(onThisDayDate)" : nil,
                                 columns: MacGridDensity.columns(library: gridColumns, isAlbum: isAlbumOpen),
                                 onServer: gridOnServer,
                                 offline: offlinePhotoIds, onSelection: { photoSelection?.set($0) },
                                 initialSelection: photoSelection?.idSet ?? [],
                                 contextMenu: photoMenuBuilder, markKey: markKey, focusGeneration: gridFocusGeneration, onOpen: openViewer, marks: tableDetails, marksGeneration: tableDetailsGeneration,
                                 generation: frozenRowsGeneration ?? library.rowsGeneration,
                                 assetAt: { library.asset(atFlatIndex: library.items.count - 1 - $0) },
                                 assetGeneration: library.contentRefreshGeneration &+ library.assetGeneration)
                }
            }
            // The grid stays under the viewer: closing it lands where the grid was.
            .opacity(viewerId == nil ? 1 : 0)
            .allowsHitTesting(viewerId == nil)
            .accessibilityHidden(viewerId != nil)
            .onChange(of: viewerId == nil) { _, closed in
                if closed {
                    if let opened = viewerOpenedOn, photoSelection?.idSet == [opened], selectionBeforeViewer.contains(opened) {
                        photoSelection?.set(selectionBeforeViewer)
                    }
                    selectionBeforeViewer = []
                    viewerOpenedOn = nil
                    frozenRowsGeneration = nil
                    gridFocusGeneration += 1
                    if let before = columnsBeforeViewer { columnVisibility = sidebarAfterPage(before) }
                    columnsBeforeViewer = nil
                } else {
                    columnsBeforeViewer = columnVisibility
                    columnVisibility = .detailOnly
                    frozenRowsGeneration = library.rowsGeneration
                }
            }
            // Only while a photo is open, or about to be (the grid has a selection): no 55k
            // build per index-run bump for a viewer nobody opened.
            .task(id: "\(library.rowsGeneration)-\(selection == .onThisDay)-\(viewerId != nil || !(photoSelection?.idSet.isEmpty ?? true))") {
                guard viewerId != nil || !(photoSelection?.idSet.isEmpty ?? true) else {
                    if viewerId == nil, !viewerOrderCache.isEmpty { (viewerOrderCache, viewerPositions) = ([], [:]) }
                    return
                }
                let items = library.items, oldestFirst = selection == .onThisDay
                let work = Task.detached(priority: .userInitiated) { () -> ([String], [String: Int])? in
                    let ids = items.map(\.assetId)
                    guard !Task.isCancelled else { return nil }
                    let order = oldestFirst ? ids : Array(ids.reversed())
                    let positions = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                    return Task.isCancelled ? nil : (order, positions)
                }
                guard let built = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() }),
                      !Task.isCancelled else { return }
                let oldPosition = viewerId.flatMap { viewerPositions[$0] }
                let old = (viewerOrderCache, viewerPositions)
                (viewerOrderCache, viewerPositions) = built
                // The old 55k entries go off the main actor.
                Task.detached(priority: .utility) { _ = old }
                // The open photo left the place (rejected under a filter, deleted):
                // the pass goes on with the photo now in its place, as Lightroom does.
                if let id = viewerId, built.1[id] == nil {
                    viewerId = built.0.isEmpty ? nil : built.0[min(oldPosition ?? 0, built.0.count - 1)]
                }
            }
            // The photo on screen is the selection: Share, ⌘I and the menus act on it,
            // and Return after closing opens it again.
            .onChange(of: viewerId) { _, id in
                // Still on the photo it opened on: the multi-selection stands.
                if let id, !(id == viewerOpenedOn && selectionBeforeViewer.contains(id)) { photoSelection?.set([id]) }
            }
            // Typing a search leaves the viewer for the results.
            .onChange(of: searchText) { if viewerId != nil { viewerId = nil } }
            #if DEBUG
            // `-ShotDexSection upload`: the sheet on the three newest photos, aimed at the local test SMB.
            Color.clear.task(id: library.items.count) {
                // Demo only: never on the real library and its saved servers.
                if MacDemoLibrary.isOn, MacDemoLibrary.section == "upload", uploadRequest == nil, library.items.count > 3, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    MacDemoLibrary.seedUploadServer(dependencies)
                    try? await Task.sleep(for: .milliseconds(500))
                    uploadRequest = MacUploadRequest(photoIds: library.items.suffix(3).map(\.assetId))
                }
            }
            // `-ShotDexSection cull` (board `MAC_Cull`): a pass over the whole library.
            Color.clear.task(id: library.items.count) {
                if MacDemoLibrary.isOn, MacDemoLibrary.section == "cull", cullRequest == nil, !library.items.isEmpty, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    try? await Task.sleep(for: .milliseconds(500))
                    startCull()
                }
            }
            // `-ShotDexSection videoCompress` (board `MAC_VideoCompress`): five
            // stand-in videos through a worker that never touches Photos.
            Color.clear.task(id: library.items.count) {
                // `videoCompressRun`: the same, already compressing (board `MAC_VideoCompressRun`).
                let section = MacDemoLibrary.section
                // `videoCompressDone` / `videoCompare`: a quick run to the summary
                // (board `MAC_VideoCompressDone`), then Compare (`MAC_VideoCompare`).
                let runs = ["videoCompressRun", "videoCompressDone", "videoCompare"]
                if section == "videoCompress" || runs.contains(section ?? ""), videoCompress == nil, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    let batch = MacVideoCompressPage.demoBatch()
                    videoCompress = batch
                    if runs.contains(section ?? "") {
                        // Its own task: this one is cancelled whenever the
                        // library count changes, which would leave the demo
                        // half-loaded and never started.
                        Task {
                            await batch.load()
                            batch.start()
                        }
                    }
                }
            }
            // `-ShotDexSection videoStudio` (board `MAC_VideoStudio`): the board's
            // 5-clip draft of Oct 3 in the Video Studio window.
            Color.clear.task(id: library.items.count) {
                if MacDemoLibrary.section == "videoStudio", !library.items.isEmpty, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    selection = .videoProjects
                    let store = CreationStore(database: dependencies.database)
                    let draft = await Task.detached { try? store.fetch(id: "demo-project-0") }.value
                    if let draft { _ = MacVideoStudioRequest.open(draft, dependencies: dependencies, openWindow: openWindow) }
                }
            }
            // `-ShotDexSection resize` (board `MAC_Compress`): the 8 newest photos in Resize.
            Color.clear.task(id: library.items.count) {
                if MacDemoLibrary.section == "resize", resize == nil, library.items.count >= 8, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    // The photos the demo seeded with their four sources.
                    let database = dependencies.database
                    let ids = await Task.detached {
                        (try? database.reader.read { db in
                            try String.fetchAll(db, sql: "SELECT photoId FROM photo_copies WHERE id LIKE 'demo-rs:%' ORDER BY id")
                        }) ?? []
                    }.value
                    resize = MacResizeModel(ids: ids, dependencies: dependencies)
                }
            }
            // `-ShotDexSection burst` (board `MAC_BurstFrames`): a 24-frame burst of demo photos.
            Color.clear.task(id: library.items.count) {
                if MacDemoLibrary.section == "burst", burstFrames == nil, !library.items.isEmpty, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    var request = MacBurstRequest(burstId: MacDemoBursts.burstId, startFrameId: MacDemoBursts.frameIds[8])
                    request.chips = [MacDemoBursts.frameIds[8]: [String(localized: "Sharpest", comment: "Burst chip")],
                                     MacDemoBursts.frameIds[9]: [String(localized: "Soft", comment: "Burst chip")],
                                     MacDemoBursts.frameIds[11]: [String(localized: "Blown highlights", comment: "Burst chip")]]
                    request.weakFrameIds = Set([1, 9, 11, 14, 18, 22].map { MacDemoBursts.frameIds[$0] })
                    request.initiallyKept = Set([3, 8, 17].map { MacDemoBursts.frameIds[$0] })
                    burstFrames = makeBurstFrames(request)
                }
            }
            // `-ShotDexSection collage` (board `MAC_Collage`): six demo photos, four in the layout.
            Color.clear.task(id: library.items.count) {
                if MacDemoLibrary.section == "collage", collage == nil, !library.items.isEmpty, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    let urls = await Task.detached(priority: .userInitiated) { MacDemoLibrary.collagePhotos() }.value
                    guard urls.count >= 4 else { return }
                    let photos = urls.enumerated().map { PhotoEditOrigin.fileCopy(FileCopyPhoto(photoId: "demo-collage-\($0.offset)", url: $0.element)) }
                    collage = MacCollageModel(photos: photos,
                                              names: Dictionary(uniqueKeysWithValues: zip(photos.map(\.id), urls.map(\.lastPathComponent))),
                                              placed: 4, photoLibrary: dependencies.photoLibrary,
                                              presetStore: CollagePresetStore(defaults: Self.freshDemoDefaults("ShotDexDemoCollage")))
                }
            }
            // `-ShotDexSection panorama` (board `MAC_Merge`): the demo sweep in Panorama.
            Color.clear.task(id: library.items.count) {
                if MacDemoLibrary.section == "panorama", combine == nil, !library.items.isEmpty, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    combine = await MacCombineSession.demo(dependencies: dependencies)
                }
            }
            // `-ShotDexSection viewer`: the board's state, a photo open, once the rows are in.
            Color.clear.task(id: library.items.count) {
                if ["viewer", "viewerFullScreen", "viewerCloud", "editPhotos"].contains(MacDemoLibrary.section),
                   viewerId == nil, !library.items.isEmpty, !hasOpenedDemoViewer {
                    hasOpenedDemoViewer = true
                    showsInspector = true
                    // The 12th newest, as the board, edited in ShotDex as the board's is.
                    let id = library.items.reversed().dropFirst(11).first?.assetId ?? library.items.last?.assetId
                    // `viewerCloud` (board `MAC_ViewerCloudDownload`): its file is only in iCloud Drive, no edits.
                    if MacDemoLibrary.section == "viewerCloud", let id {
                        MacDemoLibrary.cloudIds = [id]
                    } else if MacDemoLibrary.section == "editPhotos" {
                        // Nothing edited yet: Done lights with the first change.
                    } else if let id {
                        let store = PhotoRecipeStore(database: dependencies.database)
                        await Task.detached {
                            try? store.save(MacDemoLibrary.viewerRecipe, photoId: id)
                            MacDemoLibrary.spoilEditsIfAsked(store.database)
                        }.value
                    }
                    viewerId = id
                    // `viewerFullScreen` (board `MAC_ViewerFullScreen`): the window goes full screen too.
                    if MacDemoLibrary.section == "viewerFullScreen" {
                        try? await Task.sleep(for: .seconds(1))
                        fullScreen.toggle()
                    }
                }
            }
            #endif
            if viewerId != nil, isFullScreen {
                // Full screen with a photo open (board `MAC_ViewerFullScreen`).
                MacViewerFullScreen(photoId: $viewerId, ids: viewerOrder, positions: viewerPositions, title: placeTitle, menu: photoMenu,
                                    marks: viewerId.flatMap { tableDetails[$0] }, picture: Self.demoPicture,
                                    asset: { library.asset(for: $0) }, showsInspector: $showsInspector,
                                    exit: { fullScreen.toggle() })
            } else if viewerId != nil {
                MacViewerView(photoId: $viewerId, ids: viewerOrder, positions: viewerPositions, zoom: viewerZoom, menu: photoMenu,
                              marks: viewerId.flatMap { tableDetails[$0] },
                              picture: Self.demoPicture, asset: { library.asset(for: $0) },
                              // The filmstrip's tiles from the grid's cache, never a fetch per tile.
                              cachedAsset: { id in
                                  guard let position = viewerPositions[id] else { return nil }
                                  let flat = selection == .onThisDay ? position : library.items.count - 1 - position
                                  return library.asset(atFlatIndex: flat)
                              },
                              toggleZoom: { viewerZoom = viewerZoom == .fit ? .actual : .fit })
            }
          }
            // Camera, lens, marks, source (list columns and tile marks): one
            // read of the index, off the main actor — again when the set of
            // photos or a mark changes, not on a sort. An index run changes
            // the count often: the read waits for a pause, and a read like
            // the last one is not handed over.
            .task(id: "\(library.items.count)-\(library.place.map { "\($0)" } ?? "")-\(dependencies.photoLibrary.assetChangeToken)") {
                if !tableDetails.isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
                let marksAtStart = photoMenu?.marksGeneration
                let queries = LibraryTableQueries(database: dependencies.database)
                let old = tableDetails
                guard let details = try? await queries.details(), !Task.isCancelled else { return }
                let isSame = await Task.detached(priority: .userInitiated) { details == old }.value
                guard !isSame, !Task.isCancelled else { return }
                tableDetails = details
                tableDetailsGeneration += 1
                // The old 55k entries are let go off the main actor.
                Task.detached(priority: .utility) { _ = old }
                // A mark changed while the library was read: the read may
                // predate it, so those photos are read again.
                if photoMenu?.marksGeneration != marksAtStart { await patchDetails() }
            }
            // A star, flag or favorite: only those photos are read again
            // and patched in, off the main actor.
            .task(id: photoMenu?.marksGeneration ?? 0) { await patchDetails() }
        } else if let library, let error = library.loadError {
            ContentUnavailableView {
                Label(error, systemImage: "exclamationmark.triangle")
            } actions: {
                Button(String(localized: "Try Again", comment: "Mac library: load the grid again")) { library.reload() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let library, library.criteria.originalOnDeviceOnly,
                  let line = dependencies.originalPresenceCheck.partialLine {
            // Unchecked photos match neither way (FS-06.10 §3): the grid is
            // filling, not empty.
            ContentUnavailableView {
                Label(String(localized: "Checking Originals", comment: "Mac library: Original on This Mac, check still running"),
                      systemImage: "desktopcomputer")
            } description: {
                Text(line).monospacedDigit()
            } actions: {
                Button(MacFilterCopy.resetFilters) {
                    library.criteria = .empty
                    library.advancedQuery = nil
                    library.sourceScope = nil
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let library, library.hasActiveQuery, !library.isLoading || settledMatchCount == 0 {
            ContentUnavailableView {
                Label(String(localized: "No Photos Match", comment: "Mac library: the filter leaves nothing"),
                      systemImage: "line.3.horizontal.decrease")
            } description: {
                if library.sourceScope != nil {
                    Text(MacInfoScopeText.empty(searchScope, sources: sources))
                } else {
                    Text("No photo matches the current filters.", comment: "Mac library: empty filtered grid")
                }
            } actions: {
                // The filename search the invite made comes first: it is what
                // emptied the grid (FS-01.03b §3), and iOS leads with it too.
                if searchTokens.contains(where: { inviteTokenIds.contains($0.id) }) {
                    Button(String(localized: "Remove Filename Search", comment: "Search: under No Results after the invite chip was taken up")) {
                        searchTokens.removeAll { inviteTokenIds.contains($0.id) }
                        inviteTokenIds = []
                        AccessibilityNotification.LayoutChanged().post()
                    }
                    .buttonStyle(.borderedProminent)
                }
                if library.sourceScope != nil {
                    Button(String(localized: "Search All Sources", comment: "Mac library: drop only the source scope")) { setScope(.all) }
                }
                Button(MacFilterCopy.resetFilters) {
                    library.criteria = .empty
                    library.advancedQuery = nil
                    library.sourceScope = nil
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let library, !library.isLoading, library.items.isEmpty, !library.hasActiveQuery, library.place != nil {
            // A place with nothing in it says so; the spinner is only for loading.
            if selection == .onThisDay {
                ContentUnavailableView {
                    Label(emptyPlaceTitle, systemImage: selection?.systemImage ?? "photo")
                } description: {
                    Text("No photo was taken on this day in an earlier year.", comment: "Mac On This Day: empty, why")
                } actions: {
                    Button(String(localized: "Choose Date…", comment: "Mac On This Day: pick another day")) { showsDatePicker = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if case .smartAlbum(let id) = selection, let album = smartAlbums.first(where: { $0.id == id }) {
                // The one way out is the conditions (board `MAC_SmartAlbum`, `empty` tweak).
                ContentUnavailableView {
                    Label(emptyPlaceTitle, systemImage: "gearshape.2")
                } description: {
                    Text("Photos that match these conditions appear here as they're added.",
                         comment: "Mac smart album: empty state explanation")
                } actions: {
                    Button(String(localized: "Edit Smart Album…", comment: "Mac: edit the open smart album")) {
                        smartAlbumForm = MacSmartAlbumFormRequest(editing: album)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(emptyPlaceTitle, systemImage: selection?.systemImage ?? "photo")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if dependencies.photoLibrary.authorizationState == .denied {
            ContentUnavailableView(String(localized: "No Access to Photos", comment: "Mac library: Photos access denied"),
                                   systemImage: "photo.on.rectangle",
                                   description: Text("Allow ShotDex in System Settings › Privacy & Security › Photos.",
                                                     comment: "Mac library: how to grant Photos access"))
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Who read the search, while the grid still shows what the model made
    /// of it — a condition edited in the filter bar is the user's own.
    private func readBy(_ library: LibraryModel) -> String? {
        guard let reading = library.modelReading, reading == library.advancedQuery else { return nil }
        return library.modelReader
    }

    /// "54,027 photos · 1,204 videos", or "212 of 55,231 photos" while a
    /// filter is on (FS-18.02 §5).
    private var subtitle: String {
        // "Sunday, September 27, 2026 at 5:42 PM · 12 of 112" (board `MAC_Viewer`).
        if let viewerId, let viewerItem {
            let position = (viewerPositions[viewerId] ?? 0) + 1
            let date = viewerItem.creationDateValue.map { $0.formatted(date: .complete, time: .shortened) }
            return [date, String(localized: "\(position) of \(viewerOrderCache.count)", comment: "Mac viewer: the photo's place in the grid")]
                .compactMap { $0 }.joined(separator: " · ")
        }
        if isLibraryEmpty { return String(localized: "No photos yet", comment: "Mac toolbar subtitle: no source added yet") }
        guard let library else { return "" }
        // "6 selected · 214.8 MB" (board `MAC_LibrarySelected`); the size
        // follows once the selection's summary is read.
        if let photoSelection, !photoSelection.ids.isEmpty {
            let count = String(localized: "\(photoSelection.ids.count) selected", comment: "Mac toolbar subtitle: photos selected (plural)")
            guard let summary = photoSelection.summary else { return count }
            return count + " · " + ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file)
        }
        if selection == .onThisDay { return onThisDayLine(library) }
        // The count is in the album's header (board `MAC_SmartAlbum`): the toolbar says what it is.
        if isSmartAlbumOpen { return String(localized: "Smart Album", comment: "Mac toolbar subtitle of a smart album") }
        let shown = library.hasActiveQuery && library.isLoading ? settledMatchCount ?? library.items.count : library.items.count
        let line = LibraryCountLine.text(shown: shown, videos: library.videoCount, total: libraryTotal,
                                         isFiltered: library.hasActiveQuery, libraryHasVideos: libraryHasVideos)
        // "55,267 photos · 1,204 videos · 26,107 offline" (FS-19.01b §2), in the whole library.
        // Photos with no copy that opens now — not every photo a drive holds.
        let offline = offlinePhotoIds.count
        guard offline > 0, library.place == nil, !library.hasActiveQuery else { return line }
        return line + " · " + String(localized: "\(offline) offline", comment: "Mac toolbar subtitle: photos on sources not connected")
    }

    /// The day picked is today's month and day.
    private var isOnThisDayToday: Bool {
        onThisDayDate == MacOnThisDayDatePicker.day(of: Date())
    }

    /// "October 4 · 26 photos from 3 years" (board `MAC_OnThisDay`).
    private func onThisDayLine(_ library: LibraryModel) -> String {
        let day = onThisDayDate.formatted(.dateTime.month(.wide).day())
        guard !library.items.isEmpty else { return day }
        // A search here narrows the day: say so with the Library's own words.
        if library.hasActiveQuery {
            return day + " · " + LibraryCountLine.text(shown: library.items.count, videos: library.videoCount, total: nil, isFiltered: true)
        }
        guard onThisDayYears > 0 else {
            return day + " · " + String(AttributedString(localized: "^[\(library.items.count) photo](inflect: true)",
                                                         comment: "Mac On This Day subtitle before the years are counted").characters)
        }
        let words = AttributedString(localized: "^[\(library.items.count) photo](inflect: true) from ^[\(onThisDayYears) year](inflect: true)",
                                     comment: "Mac On This Day subtitle: 26 photos from 3 years")
        return day + " · " + String(words.characters)
    }

    /// What narrows the grid as rules: the Advanced Filter, or the quick
    /// filters converted — the starting point of Advanced Filter… and of
    /// Save as Smart Album….
    /// The suggestions under the search field (board `MAC_Search`).
    private var searchSuggestions: some View {
        MacSearchSuggestions(text: searchText, groups: searchGroups, smartAlbums: smartAlbums,
                             recents: dependencies.search.recentSearches.queries, reading: searchReading,
                             didYouMean: searchDidYouMean,
                             indexingRemaining: IndexProgress.remaining(library?.indexProgress),
                             openSmartAlbum: { album in
                                 searchText = ""
                                 setScope(.all)
                                 selection = .smartAlbum(album.id)
                             },
                             search: { runSearch($0) },
                             choose: { group in
                                 searchTokens.append(SearchToken(group: group))
                                 searchText = ""
                             },
                             advancedSearch: { showsAdvancedFilter = true })
    }

    /// The nearest library name to what is typed, asked only when no value
    /// matches and the search finds no photo in the scope — the iOS rule
    /// (FS-01.03c §6). Never applied on its own.
    private func didYouMean(text: String, tokens: [SearchToken]) async -> SearchGroup? {
        guard text.count >= SearchSpelling.minimumLength else { return nil }
        var query = await dependencies.search.query(tokens: tokens, text: text)
        if let scope = library?.sourceScope {
            query.groups.append(SmartAlbumRuleGroup(matchMode: scope.matchMode, rules: scope.rules))
        }
        guard (try? await dependencies.libraryQueries.count(matching: query)) == 0 else { return nil }
        let candidates = (try? await dependencies.searchIndex.groups(in: SearchSpelling.candidateCategories)) ?? []
        return SearchSpelling.suggestion(for: text, in: candidates)
    }

    /// The field as a grid search, with the invite rule (FS-01.03b §3):
    /// words nothing understood that would leave no photo are set aside when
    /// the other conditions find some, and offered on the scope bar.
    private func fieldSearch(tokens: [SearchToken], text: String) async -> (query: SmartAlbumQuery, invite: SearchInvite?) {
        let query = await dependencies.search.query(tokens: tokens, text: text)
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty,
              (try? await dependencies.libraryQueries.count(matching: query)) == 0,
              let aside = await dependencies.search.setAside(tokens: tokens, text: text, in: dependencies.libraryQueries)
        else { return (query, nil) }
        return (aside.conditions, aside.invite)
    }

    /// The invite chip tapped: the words become `Filename contains …` tokens
    /// in the field, like the iOS Search screen, and the grid searches again.
    private func acceptSearchInvite(_ invite: SearchInvite) {
        let added = invite.filenameTokens
        inviteTokenIds.formUnion(added.map(\.id))
        searchTokens += added
        // Only the words themselves: the field may have changed since.
        searchText = SearchInvite.removing(invite.words, from: searchText)
    }

    /// The invite's x: the words leave the field; the photos stay.
    private func dismissSearchInvite(_ invite: SearchInvite) {
        library?.dismissSearchInvite()
        searchText = SearchInvite.removing(invite.words, from: searchText)
    }

    private func setScope(_ scope: MacSearchScope) {
        searchScope = scope
        library?.sourceScope = scope.query(sources: sources)
    }

    /// A suggestion picked: the field shows it and the grid is searched.
    private func runSearch(_ text: String) {
        searchText = text
        searchOwnsQuery = true
        markSubmitted(text)
        library?.applySearch(text, using: dependencies.search)
    }

    /// These words were searched with the model allowed: the as-you-type
    /// pass leaves them alone.
    private func markSubmitted(_ text: String) {
        submittedSearch = MacSearchInput(text: text, tokens: searchTokens.map(\.id))
    }

    /// The scope fits in a saved album: one source, and an "all of" search.
    private var canSaveSearch: Bool {
        guard let scope = library?.sourceScope else { return true }
        return scope.rules.count == 1 && (libraryQuery?.matchMode ?? .all) == .all
    }

    /// Save as Smart Album… from the scope bar: the search, and the scope
    /// when it is one source (an "any of several" scope does not nest in an
    /// "all of" album).
    private var savedSearchQuery: SmartAlbumQuery? {
        var query = libraryQuery ?? SmartAlbumQuery(matchMode: .all, rules: [])
        if let scope = library?.sourceScope, scope.rules.count == 1, query.matchMode == .all {
            query.rules += scope.rules
        }
        return query.isEmpty ? nil : query
    }

    private var libraryQuery: SmartAlbumQuery? {
        guard let library else { return nil }
        if let advanced = library.advancedQuery, !advanced.isEmpty { return advanced }
        return library.criteria.isEmpty ? nil : .migrating(library.criteria)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if viewerId != nil {
            viewerToolbar
        } else {
            libraryToolbar
        }
    }

    /// ⌘E / Edit in the viewer (FS-18.03 §1): the editor over the window,
    /// stepping through the photos the viewer steps through.
    private func openEditor() {
        guard let viewerId, editor == nil else { return }
        let model = MacEditorModel(ids: viewerOrder, start: viewerId, dependencies: dependencies)
        editorZoom = .fit
        editor = model
    }

    /// Markup on one photo (FS-05.05 §2). What cannot open is said, and
    /// everything stays where it was.
    private func openMarkup(_ id: String) {
        guard markup == nil, editor == nil, !isOpeningMarkup else { NSSound.beep(); return }
        isOpeningMarkup = true
        let token = combineToken
        Task {
            defer { isOpeningMarkup = false }
            do throws(MacMarkupSession.Refusal) {
                let session = try await MacMarkupSession.make(photoId: id, dependencies: dependencies)
                // Somewhere else by now: it does not open over it.
                guard token == combineToken, !pageOwnsWindow || viewerId == id, editor == nil else { return }
                markup = session
            } catch {
                MacMarkupSession.say(error)
            }
        }
    }

    /// Markup closed with something saved: a new photo in Photos opens in the
    /// viewer; a file beside the original is said, and its folder read again.
    private func markupSaved(_ saved: MarkupModel.Saved, of session: MacMarkupSession) {
        var lines: [String] = []
        switch saved.result {
        case .changed: break
        case .file(let url):
            lines.append(String(localized: "Saved \(url.lastPathComponent) next to the original.",
                                comment: "Editor banner after Save as Copy on a file photo"))
            let copies = OpenCopyQueries(database: dependencies.database), sources = dependencies.sourcesModel, photoId = session.photoId
            Task {
                let source = await Task.detached { try? copies.openCopy(photoId: photoId)?.sourceId }.value
                guard let source else { return }
                await sources.readWhenFree(sourceId: source)
                library?.reload()
            }
        case .copy(let id): showCopy(id)
        }
        if saved.fellBackToJPEG {
            lines.append(String(localized: "This Mac can’t write HEIC, so the copy is a JPEG.",
                                comment: "Mac Markup: HEIC was asked for and could not be written"))
        }
        guard !lines.isEmpty else { return }
        let line = lines.joined(separator: " ")
        Task {
            // The save sheet is still going away, and only the front window
            // takes a line: said again until it is up.
            for _ in 0..<20 {
                MacDependencies.showToast(line)
                if MacToast.showingLine == line { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// The viewer on a photo that has only just come into Photos, once the
    /// grid has it; an album or a filter may leave it out, and then it is said.
    private func showCopy(_ id: String) {
        guard let library else { return }
        library.reload()
        let token = combineToken
        Task {
            for _ in 0..<40 {
                guard token == combineToken, markup == nil else { return }
                if library.items.contains(where: { $0.assetId == id }) {
                    // `viewerPositions` is built from the rows: without the
                    // photo in it the viewer would step off it at once.
                    if viewerId == nil { photoSelection?.set([id]) }
                    for _ in 0..<40 where viewerPositions[id] == nil { try? await Task.sleep(for: .milliseconds(50)) }
                    if viewerPositions[id] != nil { viewerId = id }
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            MacDependencies.showToast(String(localized: "Saved to Photos", comment: "Mac editor toolbar: Done wrote the edit a moment ago"))
        }
    }

    private func isVideo(_ id: String) -> Bool {
        guard let library, let position = viewerPositions[id] else { return false }
        let flat = selection == .onThisDay ? position : library.items.count - 1 - position
        guard library.items.indices.contains(flat), library.items[flat].assetId == id else { return false }
        return MediaKind(storedValue: library.items[flat].mediaType) == .video
    }

    /// The viewer's toolbar (board `MAC_Viewer`): back to the grid, then
    /// Fit ▾ · Favorite · Rotate · Share · inspector · Edit.
    @ToolbarContentBuilder
    private var viewerToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            // ⌘[ is Go › Back's (`MacGoCommands`): one key, one row.
            Button { viewerId = nil } label: { Label(MacCommand.back.title, systemImage: "chevron.left") }
                .help(String(localized: "Back to \(selection?.title ?? "Library") (\(MacCommand.back.keyLabel) or Esc)", comment: "Mac viewer toolbar: Back tooltip (place, then Go › Back's key)"))
        }
        exportNote
        ToolbarItemGroup(placement: .primaryAction) {
            // "Fit ▾" hugging its word (board), in the same capsule as the photo's actions.
            Menu {
                Picker(String(localized: "Zoom", comment: "Mac viewer toolbar: the zoom popup"), selection: $viewerZoom) {
                    ForEach(MacViewerZoom.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                // command: zoomToFit actualSize — the popup shows the zoom chosen, the rows are View's.
                Text(viewerZoom.title)
            }
            .fixedSize()
            .accessibilityLabel(String(localized: "Zoom", comment: "Mac viewer toolbar: the zoom popup"))
            .help(String(localized: "Zoom", comment: "Mac viewer toolbar: the zoom popup"))
            Button { if let viewerId { photoMenu?.toggleFavorite([viewerId]) } } label: {
                let isFavorite = viewerId.flatMap { tableDetails[$0]?.isFavorite } ?? false
                // command: favorite — Unfavorite is its other state.
                Label(isFavorite ? String(localized: "Unfavorite", comment: "Mac viewer toolbar") : MacCommand.favorite.title,
                      systemImage: isFavorite ? "heart.fill" : "heart")
            }
            .help(MacCommand.favorite.help)
            Button { if let viewerId { openMarkup(viewerId) } } label: {
                Label(MacCommand.markup.title, systemImage: "pencil.tip.crop.circle")
            }
            .disabled(viewerId.map(isVideo) ?? true)
            .help(MacCommand.markup.help)
            .accessibilityIdentifier("viewer.markup")
            // Rotate comes with the Mac editor; a dead icon would weaken the live ones beside it.
            Menu {
                ForEach(MacPhotoMenu.shareServices, id: \.title) { service in
                    Button(service.menuItemTitle) { if let viewerId { photoMenu?.share([viewerId], with: service) } }
                }
            } label: {
                Label(MacCommand.share.title, systemImage: "square.and.arrow.up")
            }
            .menuIndicator(.hidden)
            .help(MacCommand.share.title)
            Button { showsInspector.toggle() } label: {
                Label(MacCommand.toggleInspector.title(shown: showsInspector), systemImage: "sidebar.right")
            }
            .help(MacCommand.toggleInspector.help(shown: showsInspector))
        }
        // Edit on its own at the right edge (board): navigation, not a command.
        ToolbarItemGroup(placement: .primaryAction) {
            // ⌘E is Image › Edit's (`MacImageCommands`).
            Button { openEditor() } label: {
                Label(MacCommand.edit.title, systemImage: "slider.horizontal.3")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(!viewerEditable)
            .help(viewerEditable ? String(localized: "Edit this photo (\(MacCommand.edit.keyLabel))", comment: "Mac viewer toolbar: open the editor (Image › Edit's key)")
                                 : String(localized: "Photos library pictures can't be edited here yet", comment: "Mac viewer toolbar: Edit is off for a Photos picture"))
            .accessibilityIdentifier("viewer.edit")
        }
    }

    @ToolbarContentBuilder
    private var libraryToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            // Back from a place opened in Albums returns to Albums; a full history comes later.
            // ⌘[ and ⌘] are Go › Back / Forward's (`MacGoCommands`).
            Button { goBack() } label: { Label(MacCommand.back.title, systemImage: "chevron.left") }
                .disabled(!canGoBack)
                .help(drilledFromStatistics
                      ? String(localized: "Back to Statistics", comment: "Mac toolbar: Back to Statistics after opening a bar's photos")
                      : selection?.isOpenedFromAlbums == true
                      ? String(localized: "Back to \((backTarget ?? .albums).title)", comment: "Mac toolbar: Back to the place an album was opened from") : "")
            Button { } label: { Label(MacCommand.forward.title, systemImage: "chevron.right") }
                .disabled(true)
        }
        // No title in an album's toolbar (its header has it): the groups stay at the right.
        if isAlbumOpen {
            if #available(macOS 26, *) { ToolbarSpacer(.flexible) }
        }
        exportNote
        if selection == .onThisDay {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { showsDatePicker.toggle() } label: {
                    Label(MacCommand.chooseDate.toolbarTitle, systemImage: "calendar")
                }
                .help(MacCommand.chooseDate.title)
                .popover(isPresented: $showsDatePicker, arrowEdge: .bottom) {
                    MacOnThisDayDatePicker(date: $onThisDayDate)
                }
                Button { } label: {
                    Label(MacCommand.playSlideshow.title, systemImage: "play")
                }
                .disabled(true)
                .help(MacCommand.playSlideshow.help)
            }
        }
        if selection != .onThisDay {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker(selection: $viewMode) {
                    Label(MacCommand.asGrid.toolbarTitle, systemImage: "square.grid.2x2").tag(MacViewMode.grid)
                    Label(MacCommand.asList.toolbarTitle, systemImage: "list.bullet").tag(MacViewMode.list)
                } label: {
                    // command: asGrid asList — the segments are the rows' words; this label is VoiceOver's.
                    Text("View", comment: "Mac toolbar view mode picker")
                }
                .pickerStyle(.segmented)
                .disabled(isLibraryEmpty)
                Button { showsFilterPopover.toggle() } label: {
                    // Filled while something narrows the grid, as in Photos.
                    // One symbol, its variant switched: a new image would rebuild
                    // the item and close a popover open on it.
                    Label(MacCommand.filterAndSort.toolbarTitle, systemImage: "line.3.horizontal.decrease.circle")
                        .symbolVariant(library?.hasActiveQuery == true ? .fill : .none)
                }
                .help(MacCommand.filterAndSort.help)
                .disabled(isLibraryEmpty)
                .popover(isPresented: $showsFilterPopover, arrowEdge: .bottom) {
                    if let library {
                        MacFilterPopover(library: library, countLine: subtitle,
                                         advancedFilter: {
                                             showsFilterPopover = false
                                             showsAdvancedFilter = true
                                         },
                                         saveAsSmartAlbum: {
                                             showsFilterPopover = false
                                             smartAlbumForm = MacSmartAlbumFormRequest(query: libraryQuery)
                                         })
                    }
                }
            }
        }
        shareAndInspector
    }

    /// How the last Save and Export went, in a capsule of its own before the
    /// commands. No item without one: an empty group would leave an empty capsule.
    @ToolbarContentBuilder
    private var exportNote: some ToolbarContent {
        if dependencies.exports.photoNote != nil {
            ToolbarItemGroup(placement: .primaryAction) { MacExportNoteView(exports: dependencies.exports) }
            if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
        }
    }

    /// Share and the panel's toggle.
    @ToolbarContentBuilder
    private var shareAndInspector: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            // Share the selection's files (Photos versions written out first).
            Menu {
                ForEach(MacPhotoMenu.shareServices, id: \.title) { service in
                    Button(service.menuItemTitle) { photoMenu?.share(photoSelection?.ids ?? [], with: service) }
                }
            } label: {
                Label(MacCommand.share.title, systemImage: "square.and.arrow.up")
            }
            .menuIndicator(.hidden)
            .help(photoSelection?.ids.isEmpty != false ? String(localized: "Select photos to share", comment: "Mac toolbar: Share is off with nothing selected")
                                                       : MacCommand.share.title)
            .disabled(isLibraryEmpty || photoSelection?.ids.isEmpty != false)
            // The label says what a click does (FS-18.01 §3).
            Button { showsInspector.toggle() } label: {
                Label(MacCommand.toggleInspector.title(shown: showsInspector), systemImage: "sidebar.right")
            }
            .help(MacCommand.toggleInspector.help(shown: showsInspector))
        }
    }

    private func start() async {
        // One model for every Library window, so a window reopened during a
        // run shows that run and Settings reads the same progress.
        if library == nil { library = dependencies.library ?? LibraryModel(dependencies: dependencies) }
        dependencies.library = library
        if photoMenu == nil { photoMenu = MacPhotoMenu(dependencies: dependencies) }
        if photoSelection == nil { photoSelection = MacSelectionModel(database: dependencies.database) }
        Task { await dependencies.photoMarks.loadIfNeeded() }
        dependencies.rotations.loadIfNeeded(dependencies.database)
        #if DEBUG
        // Boards `MAC_OnThisMac` / `MAC_KeepOnMac`: kept demo photos, the queue paused so the shot holds still.
        if MacDemoLibrary.section == "onThisMac" || MacDemoLibrary.section == "keepOnMac" {
            // The page first: the seed waits behind the demo library's own writes.
            if MacDemoLibrary.section == "onThisMac" { selection = .onThisMac }
            await MacDemoLibrary.seedKept(dependencies)
            dependencies.keepRunner.startPaused()
            if MacDemoLibrary.section == "keepOnMac" { photoMenu?.keepRequest = MacKeepRequest(ids: MacDemoLibrary.keepSheetIds) }
        } else {
            dependencies.keepRunner.start()
        }
        #else
        dependencies.keepRunner.start()
        #endif
        #if DEBUG
        // The demo starts from the board's window: a sidebar hidden in an
        // earlier run (the viewer hides it) is not restored into a script.
        if MacDemoLibrary.isOn { columnVisibility = .all }
        if MacDemoLibrary.section == "backup" { selection = .backup }
        if MacDemoLibrary.section == "onThisDay" { selection = .onThisDay }
        if MacDemoLibrary.section == "hidden" { selection = .hidden }
        if MacDemoLibrary.section == "albums" { selection = .albums }
        // Boards `MAC_Collections` and `MAC_ContextMenu` (AC-61): ShotDex albums in Albums,
        // one open, and Add to Album on three photos that are only on the drive.
        if MacDemoLibrary.section == "shotDexAlbums" { selection = .albums }
        if MacDemoLibrary.section == "shotDexAlbum", let id = MacDemoLibrary.kyotoAlbumId { selection = .shotDexAlbum(id) }
        if MacDemoLibrary.section == "addToAlbum" {
            Task {
                try? await Task.sleep(for: .seconds(3))
                let ids = MacDemoLibrary.fileOnlyIds
                photoSelection?.set(Set(ids))
                guard let album = photoMenu?.menu(for: ids)?.items.first(where: { $0.identifier?.rawValue == "addToAlbum" }),
                      let submenu = album.submenu, let view = NSApp.keyWindow?.contentView ?? NSApp.windows.first?.contentView
                else { return }
                // On its own: a submenu still in its menu cannot be popped up.
                album.submenu = nil
                submenu.popUp(positioning: nil, at: NSPoint(x: view.bounds.maxX - 420, y: view.isFlipped ? 140 : view.bounds.maxY - 140), in: view)
            }
        }
        // `-ShotDexSection duplicates` (board `MAC_Duplicates`).
        if MacDemoLibrary.section == "duplicates" { selection = .duplicates }
        if MacDemoLibrary.section == "collages" { selection = .collages }
        if MacDemoLibrary.section == "videoProjects" { selection = .videoProjects }
        // `-ShotDexSection eventAlbums` (board `MAC_EventAlbums`): the demo days carry a city each.
        if MacDemoLibrary.section == "eventAlbums" { selection = .eventAlbums }
        if MacDemoLibrary.section == "statistics" {
            // Board `MAC_StatisticsCamera`: a camera with 5-star photos for its Top Rated strip.
            selection = .statistics
            let database = dependencies.database
            Task.detached {
                try? await database.writer.write { db in
                    try db.execute(sql: """
                        UPDATE photo_metadata SET rating = 5 WHERE assetId IN (
                            SELECT assetId FROM photo_metadata WHERE cameraModel = 'ILCE-7M4' AND mediaType = 1 ORDER BY assetId LIMIT 12)
                        """)
                }
            }
        }
        // Board `MAC_Ingest`: a demo card and a folder to import it into.
        if MacDemoLibrary.section == "ingest" {
            Task { if let id = await MacDemoCard.seed(dependencies) { selection = .card(id) } }
        }
        // `-ShotDexSection uploadAgain`: the test connection only, for a kept row's Upload Again….
        if MacDemoLibrary.section == "uploadAgain" { MacDemoLibrary.seedUploadServer(dependencies) }
        if MacDemoLibrary.section == "uploads" { MacDemoLibrary.seedUploads(dependencies); selection = .onServer }
        if MacDemoLibrary.section == "albumDetail" { selection = .album("demo-album-Iceland 2026") }
        if MacDemoLibrary.section == "addServer" { serverForm = MacServerFormRequest() }
        if MacDemoLibrary.section == "addSource" { showsAddSource = true }
        // `sourceIndexing` needs `-ShotDexDemoSources`: the read and the offline drive.
        if MacDemoLibrary.section == "newBackup" { selection = .backup; opensNewBackup = true }
        if MacDemoLibrary.section == "backupOrganize" { selection = .backup; opensNewBackup = true }
        if MacDemoLibrary.section == "smartAlbum" { selection = .smartAlbum("demo-night") }
        if MacDemoLibrary.section == "onNAS" { selection = .smartAlbum(OnServerMismatchDemo.albumId) }
        if MacDemoLibrary.section == "onServer" { selection = .smartAlbum(MacDemoLibrary.onServerAlbumId) }
        if MacDemoLibrary.section == "emptySmartAlbum" { selection = .smartAlbum("demo-empty") }
        if MacDemoLibrary.section == "newSmartAlbum" { smartAlbumForm = MacSmartAlbumFormRequest() }
        // The board's album: a line of each kind and a nested Any group.
        if MacDemoLibrary.section == "smartAlbumEditor" {
            selection = .albums
            smartAlbumForm = MacSmartAlbumFormRequest(query: MacDemoLibrary.editorBoardQuery)
        }
        if MacDemoLibrary.section == "settings" { openSettings() }
        if MacDemoLibrary.section == "aiProviderForm" { MacSettingsPane.pending = .ai; openSettings() }
        // With `-ShotDexOriginalCheck`: the album on the Original rule, or its editor.
        if MacDemoLibrary.section == "originalAlbum" { selection = .smartAlbum(MacDemoLibrary.originalAlbumId) }
        if MacDemoLibrary.section == "editOriginalAlbum" {
            selection = .smartAlbum(MacDemoLibrary.originalAlbumId)
            smartAlbumForm = MacSmartAlbumFormRequest(editing: (try? dependencies.smartAlbums.fetchAllOrdered())?
                .first { $0.id == MacDemoLibrary.originalAlbumId })
        }
        if ProcessInfo.processInfo.arguments.contains("-ShotDexOpenActivity") {
            Task {
                try? await Task.sleep(for: .seconds(1))
                MacWindowRequest.showsActivity = true
                NotificationCenter.default.post(name: .macShowActivity, object: nil)
            }
        }
        if MacDemoLibrary.section == "support" {
            // After the window's first frame: its host is listening by then.
            Task {
                try? await Task.sleep(for: .seconds(1))
                MacWindowRequest.showsSupport = true
                NotificationCenter.default.post(name: .macShowSupport, object: nil)
            }
        }
        // `-ShotDexLogMenus`: what the Window menu holds, with its keys, to the log.
        if ProcessInfo.processInfo.arguments.contains("-ShotDexLogMenus") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                for item in NSApp.mainMenu?.items ?? [] where item.title == "Window" {
                    for entry in item.submenu?.items ?? [] where !entry.isSeparatorItem {
                        let mods = entry.keyEquivalentModifierMask
                        let keys = (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "")
                            + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + entry.keyEquivalent
                        MacAgentProbe.log.notice("window menu: \(entry.title, privacy: .public) \(entry.keyEquivalent.isEmpty ? "" : keys, privacy: .public)")
                    }
                }
            }
        }
        if MacDemoLibrary.section == "serverBrowser", let item = await MacDemoLibrary.seedServerSource(dependencies) {
            await reloadSources().value
            selection = item
        }
        if MacDemoLibrary.isOn {
            library?.readsGridFromIndex = true
            library?.loadIfNeeded()
            // `-ShotDexDemoSources`: the folder sources in the sidebar too.
            await MacDemoSources.seedIfAsked(dependencies)
            // `-ShotDexWatchProbe`: a temp folder and a disk-image drive, watched.
            await MacWatchProbe.runIfAsked(dependencies)
            await reloadSources().value
            MacDemoLibrary.seedScaleIfAsked(dependencies) { library?.reload() }
            // `-ShotDexPerfCycle`: switch list/grid and sort by itself, then
            // quit — the hang watchdog's numbers without XCTest reading the
            // accessibility tree on the main thread at the same time.
            if ProcessInfo.processInfo.arguments.contains("-ShotDexPerfCycle") {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(8))
                    viewMode = ProcessInfo.processInfo.arguments.contains("-ShotDexPerfGrid") ? .grid : .list
                    try? await Task.sleep(for: .seconds(3))
                    for step in 0..<6 {
                        MacAgentProbe.log.notice("perf cycle: sort \(step, privacy: .public)")
                        library?.sort = step.isMultiple(of: 2) ? .isoDescending : .isoAscending
                        try? await Task.sleep(for: .seconds(2))
                    }
                    for step in 0..<4 {
                        MacAgentProbe.log.notice("perf cycle: mode \(step, privacy: .public)")
                        viewMode = step.isMultiple(of: 2) ? .grid : .list
                        try? await Task.sleep(for: .seconds(2))
                    }
                    MacAgentProbe.log.notice("perf cycle: done")
                    NSApp.terminate(nil)
                }
            }
            // `dropFiles` (board `MAC_DropFiles`, AC-28): one photo file dropped from Downloads.
            // `hourFilter` (AC-57): the Library as a Time of Day column at 18 opens it.
            if MacDemoLibrary.section == "dropFiles" {
                try? await Task.sleep(for: .seconds(1))
                let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
                looseFileDrop = LooseFileDrop.plan([LooseFileDrop.Dropped(url: downloads.appendingPathComponent("DSC0001.JPG"), isFolder: false)],
                                                   sources: [], mediaExtensions: LooseFileDrop.mediaExtensions)
            }
            // `albumDropRun` (AC-26): three photos dropped on Kyoto Autumn, then Edit › Undo — logged
            // (category `agent`) with the album's count after each step and the Undo item's title.
            if MacDemoLibrary.section == "albumDropRun" {
                try? await Task.sleep(for: .seconds(2))
                let albumId = "demo-album-Kyoto Autumn"
                let members = MacDemoLibrary.albumPhotoIds(albumId) ?? []
                // Three new photos and one already there: the toast says so (row 24h4).
                let ids = Array((library?.items ?? []).map(\.assetId).filter { !members.contains($0) }.prefix(3)) + members.prefix(1)
                func logCount(_ step: String) {
                    let count = MacDemoLibrary.albumPhotoIds(albumId)?.count ?? -1
                    let undo = undoManager?.undoMenuItemTitle ?? "", redo = undoManager?.redoMenuItemTitle ?? ""
                    MacAgentProbe.log.notice("album drop run: \(step, privacy: .public) count \(count) edit menu “\(undo, privacy: .public)” / “\(redo, privacy: .public)”")
                }
                logCount("before")
                photoMenu?.dropOnAlbum(ids, albumId: albumId, undoManager: undoManager)
                try? await Task.sleep(for: .seconds(4))
                logCount("dropped")
                try? await Task.sleep(for: .seconds(4))
                undoManager?.undo()
                try? await Task.sleep(for: .seconds(2))
                logCount("undone")
            }
            // `rotateRun` / `rotateViewer` (AC-20) and `finderDragRun` (AC-27): `MacInteractionProbes`.
            if MacDemoLibrary.section == "rotateRun" || MacDemoLibrary.section == "rotateViewer", let photoMenu {
                try? await Task.sleep(for: .seconds(2))
                let ids = Array((library?.items ?? []).reversed().filter { MediaKind(storedValue: $0.mediaType) != .video }.map(\.assetId).prefix(2))
                if MacDemoLibrary.section == "rotateViewer", let first = ids.first {
                    viewerId = first
                    try? await Task.sleep(for: .seconds(1))
                    await MacInteractionProbes.rotate(ids: [first], dependencies: dependencies, menu: photoMenu, undoManager: undoManager,
                                                      direction: .clockwise)
                } else {
                    photoSelection?.set(Set(ids))
                    gridFocusGeneration &+= 1
                    await MacInteractionProbes.rotate(ids: ids, dependencies: dependencies, menu: photoMenu, undoManager: undoManager,
                                                      direction: .counterclockwise)
                }
            }
            if MacDemoLibrary.section == "finderDragRun", let photoMenu {
                try? await Task.sleep(for: .seconds(2))
                let rows = Array((library?.items ?? []).reversed().filter { MediaKind(storedValue: $0.mediaType) != .video }.prefix(2))
                await MacInteractionProbes.finderDrag(rows: rows, dependencies: dependencies, menu: photoMenu)
            }
            // `hourSave`: then Save as Smart Album… — the hour is a Time of Day rule (row 24h4).
            if MacDemoLibrary.section == "hourFilter" || MacDemoLibrary.section == "hourSave" {
                try? await Task.sleep(for: .seconds(1))
                var criteria = FilterCriteria()
                criteria.captureHour = 18
                library?.criteria = criteria
                if MacDemoLibrary.section == "hourSave" {
                    try? await Task.sleep(for: .seconds(1))
                    smartAlbumForm = MacSmartAlbumFormRequest(query: libraryQuery)
                }
            }
            // `filterPopover` (default), `filterSet` (conditions + popover),
            // `filterBar` (conditions, popover closed) — board `MAC_FilterPopover`;
            // `filterSet` wants `-ShotDexOriginalCheck checked` for its Storage row.
            // `filterAdvanced`: the same conditions as an Advanced Filter.
            if let section = MacDemoLibrary.section, ["filterPopover", "filterSet", "filterBar", "filterAdvanced"].contains(section) {
                try? await Task.sleep(for: .seconds(1))
                if section != "filterPopover" {
                    var criteria = FilterCriteria()
                    criteria.cameraBodies = ["EOS R6m2"]
                    criteria.isoRange = NumericRangeFilter(lowerBound: 400, upperBound: 3200)
                    criteria.apertureRange = NumericRangeFilter(lowerBound: 1.2, upperBound: 2)
                    criteria.originalOnDeviceOnly = true
                    if section == "filterAdvanced" {
                        library?.advancedQuery = .migrating(criteria)
                    } else {
                        library?.criteria = criteria
                    }
                }
                showsFilterPopover = section != "filterBar"
            }
            return
        }
        #endif
        // A read paused before the last quit comes back paused (FS-19.01 §4).
        dependencies.sourcesModel.restorePausedRead()
        // The Photos permission is asked by Add Photos Library…, never here
        // (FS-18.01 §7): until then the window is the first-run screen.
        // The helper runs the jobs and the On Server check, or the app while
        // it is open (FS-22.06 §2, FS-19.07 §11); appStarted starts this
        // side's pass when the app is the runner.
        dependencies.backupControl.appStarted()
        #if DEBUG
        MacAgentProbe.runIfAsked(dependencies)
        MacSMBProbe.runIfAsked(dependencies) { item in
            smartAlbums = (try? dependencies.smartAlbums.fetchAllOrdered()) ?? []
            selection = item
        }
        #endif
        guard let library else { return }
        // A folder, drive or server is enough for a grid; the Photos index
        // needs the permission.
        if !isLibraryEmpty { library.loadIfNeeded() }
        guard dependencies.photoLibrary.authorizationState.canReadLibrary else { return }
        library.loadIfNeeded()
        library.startIndexing()
    }
}

enum MacViewMode: String, Hashable { case grid, list }

/// A Locate… pick that does not look like the source (FS-19.01b §2).
struct MacUnlikelyLocate {
    let row: SourcesModel.Row
    let folder: URL
    let found: Int
    let checked: Int
}

/// What Add a Source asked for (board `MAC_AddSource`).
enum MacAddSourceRequest {
    case photos
    case folder(URL, includesSubfolders: Bool, pairsRawAndJpeg: Bool)
    case server
}

/// New Smart Album… or editing one.
struct MacSmartAlbumFormRequest: Identifiable {
    let id = UUID()
    var editing: SmartAlbum?
    /// A new album's conditions: the Library's, from Save as Smart Album….
    var query: SmartAlbumQuery?
}

/// Add a Server… or Edit Server for one connection.
struct MacServerFormRequest: Identifiable {
    let id = UUID()
    var editing: FileServer?
}

extension MacRootWindow {
    /// The demo library's pictures; nil outside it.
    /// Utilities › Collages (board `MAC_Creations`): Open goes into the Collage page.
    private var collagesDetail: some View {
        // Utilities › Collages (board `MAC_Creations`).
        MacCollagesPage(dependencies: dependencies, open: { card, photos, names, exports in
            let model = MacCollageModel(photos: photos, names: names, placed: photos.count,
                                        photoLibrary: dependencies.photoLibrary, presetStore: CollagePresetStore(),
                                        creationStore: CreationStore(database: dependencies.database), restoring: card.creation)
            model.exportsOnOpen = exports
            collagesFocus = card.id
            collage = model
        }, showInLibrary: { picture, photos in
            selection = .allPhotos
            Task { @MainActor in
                // The grid of All Photos first: a selection made before it loads is dropped.
                for _ in 0..<30 where library?.items.isEmpty != false {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                let here = Set(library?.items.map(\.id) ?? [])
                // The exported picture, else the collage's photos, else say so.
                let shown = Set(picture).intersection(here).isEmpty ? Set(photos).intersection(here) : Set(picture).intersection(here)
                if shown.isEmpty {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Nothing of this collage is in the library", comment: "Mac Collages: Show in Library found nothing")
                    alert.informativeText = String(localized: "Its exported picture and its photos were deleted, or aren’t indexed yet.",
                                                   comment: "Mac Collages: Show in Library found nothing")
                    alert.runModal()
                    return
                }
                photoSelection?.set(shown)
            }
        }, newCollage: {
            let alert = NSAlert()
            alert.messageText = String(localized: "Select the photos first", comment: "Mac Collages: New Collage")
            alert.informativeText = String(localized: "Select 2 to 9 photos in the library, then choose Image › Create › Collage….",
                                           comment: "Mac Collages: how to start one")
            alert.addButton(withTitle: String(localized: "Go to All Photos", comment: "Mac Collages: New Collage"))
            alert.addButton(withTitle: String(localized: "Cancel", comment: "Mac Collages"))
            if alert.runModal() == .alertFirstButtonReturn { selection = .allPhotos }
        }, changed: { collagesRevision += 1 }, focus: collagesFocus)
    }

    /// Choose Frames' model: the real deletion goes through the server check
    /// to Photos; the demo's touches nothing.
    private func makeBurstFrames(_ request: MacBurstRequest) -> MacBurstFramesModel {
        let photoLibrary = dependencies.photoLibrary
        var delete: ([String]) async throws -> (deleted: [String], keptWhy: String?) = { ids in
            let assets = await Task.detached(priority: .userInitiated) { MacBurstAssetsBox(assets: PhotoLibraryService.fetchAssets(ids: ids)) }.value.assets
            do {
                try await photoLibrary.deleteAssetsCheckingServer(assets)
                return (assets.map(\.localIdentifier), nil)
            } catch let kept as PhotoDeletionGate.Kept {
                // Some went, some a server kept: only those that went leave the strip.
                return (kept.outcome.deletable, kept.errorDescription)
            }
        }
        #if DEBUG
        // The demo never deletes: its frames are not photos (user 2026-11-06).
        if MacDemoLibrary.isOn { delete = { ids in (ids, nil) } }
        #endif
        return MacBurstFramesModel(request: request, library: dependencies.bursts, photoLibrary: photoLibrary,
                                   database: dependencies.database, isLimited: photoLibrary.authorizationState == .limited,
                                   deleteAssets: delete)
    }

    /// A defaults suite emptied first: the demo's saved presets start clean every launch.
    static func freshDemoDefaults(_ name: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    static var demoPicture: ((String) -> CGImage?)? {
        #if DEBUG
        if MacDemoLibrary.isOn { return MacDemoLibrary.picture(for:) }
        #endif
        return nil
    }
}

private struct MacRootRequests: ViewModifier {
    let root: MacRootWindow
    func body(content: Content) -> some View { root.requests(content) }
}

/// Calls back when this view's window becomes the key window.
private struct MacKeyWindowObserver: NSViewRepresentable {
    let becameKey: () -> Void

    func makeNSView(context: Context) -> NSView { Probe(becameKey: becameKey) }
    func updateNSView(_ nsView: NSView, context: Context) { (nsView as? Probe)?.becameKey = becameKey }

    final class Probe: NSView {
        var becameKey: () -> Void
        private var token: NSObjectProtocol?

        init(becameKey: @escaping () -> Void) {
            self.becameKey = becameKey
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            token.map(NotificationCenter.default.removeObserver)
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.becameKey() }
            }
        }
    }
}

/// On This Day's Choose Date… (FS-06.07 §4): a month calendar and Today;
/// only the month and day are matched, so any year's calendar works.
struct MacOnThisDayDatePicker: View {
    @Binding var date: Date

    /// The calendar is 2024's, a leap year: every month and day, Feb 29
    /// included, and the year is never the point.
    static let leapYear = 2024

    static func day(of date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return calendar.date(from: DateComponents(year: leapYear, month: parts.month, day: parts.day)) ?? date
    }

    private static let range: ClosedRange<Date> = {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.date(from: DateComponents(year: leapYear, month: 1, day: 1))!
            ... calendar.date(from: DateComponents(year: leapYear, month: 12, day: 31))!
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DatePicker(String(localized: "Day", comment: "Mac On This Day: the date picker"), selection: $date, in: Self.range, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                // The chosen day in ShotDex amber, not system blue (MAC_STYLE).
                .tint(.accentColor)
            HStack {
                Spacer()
                Button(String(localized: "Today", comment: "Mac On This Day: back to today")) { date = Self.day(of: Date()) }
                    .disabled(date == Self.day(of: Date()))
            }
        }
        .padding(12)
        .fixedSize()
    }
}

/// While a photo is open: no search over a single photo (board
/// `MAC_Viewer`), and View › Zoom acts on it. Split out of the window's
/// chain, which the type checker cannot take longer.
private struct MacViewerChrome: ViewModifier {
    let isViewing: Bool
    @Binding var zoom: MacViewerZoom

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26, *) {
                content
                    .toolbar(removing: isViewing ? .search : nil)
                    .focusedSceneValue(\.macViewerZoom, isViewing ? $zoom : nil)
            } else {
                content.focusedSceneValue(\.macViewerZoom, isViewing ? $zoom : nil)
            }
        }
    }
}

/// Upload Again… from Activity (FS-15.02 §9): the same photos and server in
/// the front window's sheet — taken when it arrives, or as soon as this
/// window comes to the front, never by a window behind.
private struct MacUploadAgainTaker: ViewModifier {
    @Binding var uploadRequest: MacUploadRequest?
    let isBusy: Bool
    @Environment(MacDependencies.self) private var dependencies
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        content
            .onChange(of: dependencies.uploads.againRequest?.id) { take() }
            .onChange(of: appearsActive) { take() }
    }

    private func take() {
        guard appearsActive, !isBusy, uploadRequest == nil, let request = dependencies.uploads.againRequest else { return }
        dependencies.uploads.againRequest = nil
        uploadRequest = request
    }
}

/// What the Mac search field holds, as one value a task can key on.
struct MacSearchInput: Equatable {
    var text: String
    var tokens: [UUID]
}

/// The window's Unlock sheet (FS-27): Backup's and Activity's gated taps ask
/// here, because the Activity popover closes before its own sheet could show.
/// A modifier of its own keeps `requests(_:)` within the type checker's budget.
private struct MacUnlockHost: ViewModifier {
    @Binding var unlockRequest: UnlockRequest?
    let access: AccessStore
    let backupControl: MacBackupControl
    /// A page owns the window (viewer, editor, a tool, a culling pass): the
    /// trial reminders wait until the person is back on the library.
    let isOnPage: Bool
    @Environment(\.appearsActive) private var appearsActive
    /// This Library window: another window's sheet neither blocks this one
    /// nor is where a reminder shows.
    @State private var window = MacWindowBox()

    func body(content: Content) -> some View {
        content
            .macUnlockSheet(item: $unlockRequest, access: access)
            // `ShotDex Unlock was refunded.` once per refund (FS-27 §5, AC-8,
            // row 29i): the window's toast, taken only while the window is
            // in front with no sheet over it — the toast drops a line for a
            // window in the back, and the notice would be used up unseen.
            // A moment after the trigger, not at it: the toast's receiver
            // sits on an outer view and may not be listening yet when a
            // reopened window already meets the trigger at its first frame.
            .task(id: MacRefundNoticeTrigger(state: access.state,
                                             isChecked: access.purchases.hasCheckedEntitlement,
                                             isActive: appearsActive && unlockRequest == nil)) {
                guard appearsActive, unlockRequest == nil, access.purchases.hasCheckedEntitlement else { return }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                // A change of the trigger restarts the task: cancelled here
                // means the window went to the back or a sheet came up.
                guard !Task.isCancelled, access.takeRefundNotice() else { return }
                MacDependencies.showToast(UnlockCopy.refunded)
            }
            // The free week's two reminders (FS-27 §5, AC-29, row 29k), the
            // iOS rules and marks: `Your free trial ends tomorrow.` as the
            // window's toast once, and the Unlock sheet's `offer` once after
            // the week — only while this window is key with nothing over it
            // and no page (editor, viewer, a tool) owns it.
            // The helper has no window, so it never shows either.
            .background(MacWindowReader(box: window))
            .task(id: MacTrialReminderTrigger(state: access.state,
                                              isChecked: access.purchases.hasCheckedEntitlement,
                                              isActive: appearsActive && !isOnPage)) {
                guard appearsActive, !isOnPage else { return }
                await TrialReminderPacing.run(due: { access.dueReminder() }, isIdle: { isIdle },
                                              show: { try await show($0) })
            }
            .onChange(of: backupControl.unlockRequest?.id) { _, id in
                guard id != nil, let request = backupControl.unlockRequest else { return }
                backupControl.unlockRequest = nil
                unlockRequest = request
            }
            .onAppear {
                #if DEBUG
                if let demo = UnlockDemo.current, unlockRequest == nil {
                    unlockRequest = UnlockRequest(prompt: demo.prompt)
                }
                #endif
            }
    }
}

extension MacUnlockHost {
    /// Shows it and marks it shown. The toast counts once it has been up a
    /// moment, or was clicked away: another toast can replace it (there is no
    /// queue), and then it is still due and the wait goes on. Cancelled while
    /// it is up (the window went to the back) still counts — it was on screen.
    private func show(_ reminder: TrialReminder) async throws -> Bool {
        switch reminder {
        case .endsTomorrow:
            let line = UnlockCopy.endsTomorrow
            MacToast.clickedLine = nil
            MacToast.postedLine = nil
            MacDependencies.showToast(line)
            func wasSeen() -> Bool { MacToast.showingLine == line || MacToast.clickedLine == line }
            do {
                try await Task.sleep(for: TrialReminderPacing.settle)
            } catch {
                // Reached the screen (even if its window has closed since).
                if MacToast.postedLine == line { access.markReminderShown(.endsTomorrow) }
                throw error
            }
            guard wasSeen() else { return false }
            access.markReminderShown(.endsTomorrow)
            return true
        case .weekEnded:
            access.markReminderShown(.weekEnded)
            unlockRequest = UnlockRequest(prompt: .reminder)
            return true
        }
    }

    /// The app in front; this window key with no sheet, modal alert or
    /// popover over it (a sheet takes the key away from its window) and on
    /// its own screens — not the editor, the viewer or another page that owns
    /// the window; nothing being typed, no mouse button held (a drag); its own
    /// Unlock sheet not asked for; and no other toast up.
    private var isIdle: Bool {
        guard !isOnPage, unlockRequest == nil, MacToast.showingLine == nil, NSApp.isActive,
              NSEvent.pressedMouseButtons == 0,
              NSApp.modalWindow == nil, let library = window.value, library.isKeyWindow,
              library.attachedSheet == nil, !(library.firstResponder is NSText) else { return false }
        return (library.childWindows ?? []).allSatisfy { !$0.isVisible }
    }
}

/// What the trial reminders wait on: the access state, the first StoreKit
/// read and the window being in front.
private struct MacTrialReminderTrigger: Equatable {
    let state: AccessState
    let isChecked: Bool
    let isActive: Bool
}

/// The window a view sits in, read once it is in one.
@MainActor
private final class MacWindowBox {
    weak var value: NSWindow?
}

private struct MacWindowReader: NSViewRepresentable {
    let box: MacWindowBox

    func makeNSView(context: Context) -> NSView {
        let view = Probe()
        view.box = box
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? Probe)?.box = box
        box.value = nsView.window
    }

    private final class Probe: NSView {
        var box: MacWindowBox?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            box?.value = window
        }
    }
}

/// What the refund toast waits on: the access state, the first StoreKit
/// read (a remembered `revoked` is not proof) and the window being in front.
private struct MacRefundNoticeTrigger: Equatable {
    let state: AccessState
    let isChecked: Bool
    let isActive: Bool
}

/// The window's look, always said outright. A page that asks for dark and goes
/// leaves dark behind it in a light window: white names on white, a toolbar
/// with no icons to see.
private struct MacWindowLook: ViewModifier {
    let isDarkPage: Bool
    @State private var isDarkApp = Self.isDark(NSApp.effectiveAppearance)

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(isDarkPage || isDarkApp ? .dark : .light)
            .onReceive(NSApp.publisher(for: \.effectiveAppearance)) { isDarkApp = Self.isDark($0) }
    }

    private static func isDark(_ look: NSAppearance) -> Bool { look.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}
