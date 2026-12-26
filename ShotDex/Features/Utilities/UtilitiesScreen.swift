import Photos
import SwiftUI

/// Utilities tab: the tools, one tap from the tab bar. They used to be the
/// last group of Collections, under every album row, where a tool reached
/// now and then took a long scroll to find (user 2026-10-20). Collections
/// keeps what is browsed — albums, media types, sources.
///
/// Grouped by what the tool is for, each group one inset-grouped card of
/// rows on the grouped background (DESIGN.md §10.1). It was a grid of grey
/// pills two wide until 2026-10-23: ten identical buttons read as a wall,
/// the bold group titles shouted louder than the tools, and an odd group
/// left a hole (user: the layout is ugly). Rows also carry what is waiting —
/// duplicate groups, hidden photos, the utility albums' counts — which a pill
/// had no room for. On regular width (iPad, the Duo's inner screen) the
/// cards go into independent columns, like the Statistics dashboard, so the
/// set fills the width instead of stretching one row across it.
///
/// Statistics sits above the groups as a card with the library's numbers and
/// the last year by month (2026-10-24); the Explore group went with it, and
/// Places and Trips left the app.
struct UtilitiesScreen: View {
    @Environment(\.theme) private var theme
    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppNavigation.self) private var navigation
    /// Inside the iPad frame the gear is the sidebar's (`SettingsButton`).
    @Environment(\.isInShellFrame) private var isInShellFrame

    /// The Collections model, for the system utility albums (Recently
    /// Deleted, Unable to Upload) it already enumerates.
    private let injectedModel: AlbumsModel?
    @State private var fallbackModel = AlbumsModel()
    private var model: AlbumsModel { injectedModel ?? fallbackModel }
    private let isLibraryIndexing: Bool

    /// Photos ShotDex has hidden. The phone shows the Hidden row only above
    /// zero; the iPad frame always, count and all (board `IP_Utilities`,
    /// row 22c8).
    @State private var hiddenCount = 0
    /// Saved collages and video projects, as the iPad sidebar counts them;
    /// nil until loaded or when there are none.
    @State private var collageCount: Int?
    @State private var videoProjectCount: Int?
    @State private var contentWidth: CGFloat = 0

    /// The Statistics card's numbers; nil until the first load.
    @State private var overview: StatsOverview?

    /// The Combine Photos tool whose photo picker is up.
    @State private var combinePicking: CombinePurpose?
    @State private var stackPresentation: PhotoStackPresentation?
    @State private var panoramaPresentation: PanoramaMergePresentation?
    /// The tool the user picked too few photos for, to say so.
    @State private var combineTooFew: CombinePurpose?
    /// What a too-few pick had, so choosing again starts from it instead of
    /// an empty picker.
    @State private var combinePreselected: [String] = []
    /// The tool whose stage asked for other photos; its picker opens once
    /// the tool's cover is gone (a sheet cannot rise under a closing cover).
    @State private var combineRepick: CombinePurpose?
    /// Resize or Compress Videos, while its picker is up.
    @State private var spacePicking: SpaceTool?
    @State private var isPickingForMarkup = false
    @State private var pickedForMarkup: String?
    @State private var compressionPresentation: CompressionPresentation?
    @State private var videoCompressionRequest: VideoCompressionRequest?

    init(model: AlbumsModel? = nil, isLibraryIndexing: Bool = false) {
        self.injectedModel = model
        self.isLibraryIndexing = isLibraryIndexing
    }

    /// Narrowest a card may be: "Recently Deleted" plus its count and
    /// chevron, at the phone's content width.
    private static let minimumCardWidth: CGFloat = 300
    private static let columnSpacing = AppTheme.Spacing.lg

    /// Columns of `minimumCardWidth` that fit, one per group at most. A phone
    /// gets one.
    private var columnCount: Int {
        let usable = contentWidth - 2 * AppTheme.Size.screenMargin
        let fits = Int((usable + Self.columnSpacing) / (Self.minimumCardWidth + Self.columnSpacing))
        return min(UtilityGroup.allCases.count, max(1, fits))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Statistics leads, as a card of its own: the one tool here
                // with something to say before it is opened.
                // In the iPad frame it opens as the Statistics row (22c4).
                PageItemLink(value: StatisticsDestination()) {
                    StatisticsOverviewCard(overview: overview, isWide: columnCount > 1)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, AppTheme.Size.screenMargin)
                .padding(.bottom, AppTheme.Spacing.xxl)
                // Independent columns, not a grid: a grid would give Create
                // the height of Library beside it.
                let columns = groupColumns(count: columnCount)
                HStack(alignment: .top, spacing: Self.columnSpacing) {
                    ForEach(columns.indices, id: \.self) { column in
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.xxl) {
                            ForEach(columns[column], id: \.self) { group in
                                card(group)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .padding(.horizontal, AppTheme.Size.screenMargin)
                if #unavailable(iOS 26.0) {
                    Color.clear.frame(height: 90)
                }
            }
            .padding(.top, AppTheme.Spacing.sm)
            .padding(.bottom, AppTheme.Spacing.xxl * 2)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { contentWidth = $0 }
        .background(theme.page)
        .navigationTitle(String(localized: "Utilities", comment: "Title of the Utilities tab"))
        .modifier(ShellPageTitle())
        .toolbar {
            // Not even an empty item in the frame: an empty leading item took
            // the place of the system's Show Sidebar while the sidebar was
            // hidden (row 22c4, measured).
            if !isInShellFrame {
                ToolbarItem(placement: .topBarLeading) {
                    SettingsButton()
                }
            }
        }
        .task(id: photoLibrary.collectionsTabTokens) {
            guard photoLibrary.authorizationState.canReadLibrary else { return }
            if model.dependencies == nil { model.dependencies = dependencies }
            if model.albums.isEmpty { model.load(forChangeTokens: photoLibrary.collectionsTabTokens) }
        }
        // Runs on every appearance too, so returning from Hidden recounts.
        .task(id: dependencies.sources.readCount) { await refreshHiddenCount() }
        .task(id: photoLibrary.assetChangeToken) { await loadOverview() }
        // On every appearance: a collage saved in Creations is new here.
        .task { await loadCreationCounts() }
        .collectionsDestinations(model: model, isLibraryIndexing: isLibraryIndexing)
        .sheet(item: $spacePicking) { tool in
            VideoMediaPicker(filter: tool == .resize ? .images : .videos) { picks in
                startSpaceTool(tool, with: picks.map(\.assetID))
            }
            .mediaPickerPresentation()
        }
        // Opened once the picker is gone: RAW + JPEG asks first.
        .sheet(isPresented: $isPickingForMarkup, onDismiss: startMarkup) {
            VideoMediaPicker(selectionLimit: 1, filter: .images) { picks in
                pickedForMarkup = picks.first?.assetID
                isPickingForMarkup = false
            }
            .mediaPickerPresentation()
        }
        .fullScreenCover(item: $compressionPresentation) { presentation in
            CompressionScreen(assets: presentation.assets, sourceAlbum: nil)
        }
        .fullScreenCover(item: $videoCompressionRequest) { request in
            VideoCompressionScreen(request: request)
        }
        .sheet(item: $combinePicking) { purpose in
            VideoMediaPicker(filter: .images, preselected: combinePreselected, isOrdered: true) { picks in
                startCombine(purpose, with: picks.map(\.assetID))
            }
            .mediaPickerPresentation()
        }
        // The saved photo opens in Library, as from an album: the tool's
        // result is a photo like any other, and Library is where it lives.
        .photoStackCover(
            $stackPresentation,
            onSaved: { navigation.openPhoto(assetId: $0) },
            onChooseOther: { combineRepick = stackPresentation?.purpose },
            onDismiss: reopenCombinePicker
        )
        .panoramaMergeCover(
            $panoramaPresentation,
            onSaved: { navigation.openPhoto(assetId: $0) },
            onChooseOther: { combineRepick = .panorama },
            onDismiss: reopenCombinePicker
        )
        .alert(
            String(localized: "Choose at least 2 photos", comment: "Alert title: a Combine Photos tool opened from Utilities got fewer than two photos"),
            isPresented: Binding(get: { combineTooFew != nil }, set: { if !$0 { combineTooFew = nil } }),
            presenting: combineTooFew
        ) { purpose in
            Button(String(localized: "Choose Photos", comment: "Alert button: pick the photos for a Combine Photos tool again")) {
                combinePicking = purpose
            }
            Button(String(localized: "Cancel"), role: .cancel) { combinePreselected = [] }
        } message: { purpose in
            Text(String(
                localized: "\(purpose.title) combines two or more photos into one.",
                comment: "Alert message: why a Combine Photos tool needs at least two photos; the argument is the tool name"
            ))
        }
    }

    /// Opens the tool on the picked photos, in the order they were picked.
    private func startCombine(_ purpose: CombinePurpose, with ids: [String]) {
        combinePicking = nil
        // The picker has no minimum: Done with one photo lands here. Keep
        // that photo for the next pick instead of making them find it again.
        combinePreselected = ids
        guard !ids.isEmpty else { combinePreselected = []; return }
        let fetched = PhotoLibraryService.fetchAssets(ids: ids)
        let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.localIdentifier, $0) })
        let assets: [PHAsset] = ids.compactMap { byID[$0] }
        guard assets.count >= CombinePurpose.minimumPhotoCount else {
            combineTooFew = purpose
            return
        }
        combinePreselected = []
        switch purpose {
        case .focusStack, .hdr, .stackExposures:
            stackPresentation = PhotoStackPresentation(assets: assets, purpose: purpose)
        case .panorama:
            panoramaPresentation = PanoramaMergePresentation(assets: assets)
        }
    }

    private func startMarkup() {
        let picked = pickedForMarkup
        pickedForMarkup = nil
        navigation.openMarkup(picked, dependencies: dependencies) { [navigation] saved in
            if case .copy(let assetID) = saved { navigation.openPhoto(assetId: assetID) }
        }
    }

    /// "Choose Other Photos" on a tool's stage: the picker again, empty —
    /// these photos were the wrong ones.
    private func reopenCombinePicker() {
        guard let purpose = combineRepick else { return }
        combineRepick = nil
        combinePreselected = []
        combinePicking = purpose
    }

    /// Opens Resize or Compress Videos on the picked items, in pick order —
    /// the same screens the selection menu opens, reached without selecting
    /// first (FS-24 §2, FS-03.07).
    private func startSpaceTool(_ tool: SpaceTool, with ids: [String]) {
        spacePicking = nil
        guard !ids.isEmpty else { return }
        switch tool {
        case .resize:
            let fetched = PhotoLibraryService.fetchAssets(ids: ids)
            let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.localIdentifier, $0) })
            let assets: [PHAsset] = ids.compactMap { byID[$0] }
            guard !assets.isEmpty else { return }
            compressionPresentation = CompressionPresentation(assets: assets, sourceAlbum: nil)
        case .compressVideos:
            videoCompressionRequest = VideoCompressionRequest(selection: ids, imageIDs: [])
        }
    }

    /// Each group, in reading order, goes to the column with the fewest rows
    /// so far. Round-robin left Library and the six-row Create stacked in one
    /// column and three rows in the other — on the Duo's 669pt the last tools
    /// ended below the fold while half the screen stood empty.
    private func groupColumns(count: Int) -> [[UtilityGroup]] {
        var columns = Array(repeating: [UtilityGroup](), count: count)
        var heights = Array(repeating: 0, count: count)
        for group in UtilityGroup.allCases {
            let column = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            columns[column].append(group)
            // The header weighs about a row.
            heights[column] += items(in: group).count + 1
        }
        return columns
    }

    private func card(_ group: UtilityGroup) -> some View {
        let items = items(in: group)
        // Darkroom (DESIGN.md §2a): no card. The group's label over a
        // hairline, then the rows straight on the page, ruled off by
        // hairlines inset to the title.
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(Text(group.title), count: items.count)
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id {
                    Hairline()
                        .padding(.leading, ThemeRowMetrics.titleInset)
                }
            }
        }
    }

    private func items(in group: UtilityGroup) -> [UtilityItem] {
        switch group {
        case .library:
            // The space savers sit together: Duplicates, then Resize and
            // Compress Videos, which open a picker and then the tool.
            var items: [UtilityItem] = [.tool(.backup), .tool(.onThisIPhone), .tool(.duplicates), .tool(.eventAlbums)]
                + SpaceTool.allCases.map(UtilityItem.space)
            if hiddenCount > 0 || isInShellFrame { items.append(.hidden) }
            items += model.utilityAlbums.map(UtilityItem.album)
            return items
        // The Combine Photos tools, in the selection menu's order, so the
        // merges can start from here and not only from a selection.
        case .create: return [.tool(.collages), .tool(.videoProjects), .markup] + CombinePurpose.menuRows.map(UtilityItem.combine) + [.tool(.widgets)]
        case .elsewhere: return [.tool(.localNetwork), .tool(.cloud)]
        }
    }

    @ViewBuilder
    private func row(_ item: UtilityItem) -> some View {
        switch item {
        case .tool(let tool):
            row(tool)
        case .space(let tool):
            Button {
                spacePicking = tool
            } label: {
                UtilityRowLabel(title: tool.title, systemImage: tool.systemImage, spokenDetail: tool.spokenDetail)
            }
            .buttonStyle(.plain)
        case .combine(let purpose):
            Button {
                combinePicking = purpose
            } label: {
                UtilityRowLabel(title: purpose.title, systemImage: purpose.systemImage)
            }
            .buttonStyle(.plain)
        case .markup:
            Button { isPickingForMarkup = true } label: {
                UtilityRowLabel(title: PhotoCommand.markup.title, systemImage: PhotoCommand.markup.systemImage)
            }
            .buttonStyle(.plain)
        case .hidden:
            NavigationLink(value: HiddenPhotosDestination()) {
                UtilityRowLabel(
                    title: String(localized: "Hidden", comment: "Utilities row: photos ShotDex has hidden"),
                    systemImage: "eye.slash",
                    count: hiddenCount,
                    spokenDetail: String(
                        localized: "\(hiddenCount) photos",
                        comment: "VoiceOver detail on the Hidden row: how many photos ShotDex has hidden"
                    )
                )
            }
            .buttonStyle(.plain)
        case .album(let album):
            NavigationLink(value: album.id) {
                UtilityRowLabel(
                    title: album.title,
                    systemImage: album.symbolName ?? "wrench.and.screwdriver",
                    count: album.count,
                    spokenDetail: String(
                        localized: "\(album.count) photos",
                        comment: "VoiceOver detail on a Utilities album row: how many photos it holds"
                    )
                )
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func row(_ row: UtilityRow) -> some View {
        switch row {
        case .backup:
            link(BackupScreenDestination(), String(localized: "Backup", comment: "Utilities row: back a whole library up to a network drive (FS-22)"), "clock.arrow.circlepath")
        case .onThisIPhone:
            link(
                OnThisIPhoneDestination(),
                String(localized: "On This \(KeepDevice.name)", comment: "Utilities row: photos and videos kept on the device for offline use"),
                "arrow.down.circle",
                spokenDetail: String(localized: "Photos and videos kept on this device to open without a connection", comment: "VoiceOver detail on the On This iPhone row")
            )
        case .duplicates:
            link(DuplicatesDestination(), String(localized: "Duplicates"), "square.on.square", count: duplicatesCount, spokenDetail: duplicatesCount.map {
                String(localized: "\($0) groups", comment: "VoiceOver detail on the Duplicates row: how many duplicate groups the last scan found")
            })
                .contextMenu { pinButton(.duplicates) }
        case .eventAlbums:
            link(
                EventAlbumsDestination(),
                String(localized: "Event Albums", comment: "Utilities row: sort trips and events into albums in Photos (FS-25)"),
                "mappin.and.ellipse",
                newCount: eventAlbumsWaiting,
                spokenDetail: eventAlbumsWaiting.map { String(localized: "\($0) new events", comment: "VoiceOver detail on the Event Albums row") }
                    ?? String(localized: "Sort trips and events into albums in Photos", comment: "VoiceOver detail on the Event Albums row")
            )
        // "Video Projects", because Media Types already has a Videos album
        // and that one means the footage the user shot.
        case .collages:
            link(CreationsDestination(kind: .collage), String(localized: "Collages"), "square.grid.2x2", count: collageCount)
        case .videoProjects:
            link(CreationsDestination(kind: .video), String(localized: "Video Projects", comment: "Utilities row: videos made in the Video Studio"), "film", count: videoProjectCount)
        case .widgets:
            link(
                WidgetLibraryDestination(),
                String(localized: "Widgets", comment: "Title of the list of widgets the user made"),
                "square.grid.3x1.below.line.grid.1x2",
                count: widgetCount,
                spokenDetail: String(localized: "\(widgetCount) saved. Make widgets for the Home Screen", comment: "VoiceOver detail on the Widgets utilities row")
            )
        case .localNetwork:
            link(
                OnServerDestination(),
                String(localized: "Local Network", comment: "Utilities row: browse NAS drives and computers on this network"),
                "server.rack",
                spokenDetail: String(localized: "Browse and download from NAS drives and computers on this network", comment: "VoiceOver detail on the On Local Network utilities row")
            )
        case .cloud:
            link(
                OnCloudDestination(),
                String(localized: "Cloud", comment: "Utilities row: browse Dropbox, Google Drive and other cloud folders"),
                "icloud",
                spokenDetail: String(localized: "Browse and download from Dropbox, Google Drive and other cloud folders", comment: "VoiceOver detail on the On Cloud utilities row")
            )
        }
    }

    /// A tool that is also a sidebar row opens as that row in the iPad frame
    /// (FS-21 AC-61, row 22c4); the rest push.
    private func link(_ value: some Hashable, _ title: String, _ systemImage: String, count: Int? = nil, newCount: Int? = nil, spokenDetail: String? = nil) -> some View {
        PageItemLink(value: value) {
            UtilityRowLabel(title: title, systemImage: systemImage, count: count, newCount: newCount, spokenDetail: spokenDetail)
        }
        .buttonStyle(.plain)
    }

    /// Pinning still puts the tool at the top of Collections.
    private func pinButton(_ target: CollectionPinStore.Target) -> some View {
        let isPinned = dependencies.collectionPins.isPinned(target)
        return Button {
            dependencies.collectionPins.toggle(target)
        } label: {
            Label(
                isPinned ? "Unpin from Collections" : "Pin to Collections",
                systemImage: isPinned ? "pin.slash" : "pin"
            )
        }
    }

    /// The same numbers as the iPad sidebar's Collages and Video Projects
    /// rows, so the page and the sidebar beside it agree.
    private func loadCreationCounts() async {
        let creations = CreationStore(database: dependencies.database)
        let collages = await Task.detached(priority: .utility) {
            try? creations.fetchOrdered(kind: .collage).filter { $0.collageRecipe != nil }.count
        }.value
        let projects = await Task.detached(priority: .utility) { try? creations.count(kind: .video) }.value
        collageCount = collages.flatMap { $0 > 0 ? $0 : nil }
        videoProjectCount = projects.flatMap { $0 > 0 ? $0 : nil }
    }

    private var widgetCount: Int { dependencies.photoWidgetSettings.designs.count }

    /// Off the main thread: three aggregates over the whole index.
    private func loadOverview() async {
        let queries = dependencies.statisticsQueries
        let loaded = await Task.detached(priority: .userInitiated) { try? queries.overview() }.value
        if let loaded { overview = loaded }
    }

    /// Off the main thread: it walks every indexed photo, and while the
    /// index is writing that froze the whole tab on a 55k library.
    private func refreshHiddenCount() async {
        let store = HiddenCopyStore(database: dependencies.database)
        let count = await Task.detached(priority: .userInitiated) { (try? store.hiddenCount()) ?? 0 }.value
        hiddenCount = count
    }

    /// Events waiting for review since the last Create (FS-25.03 §1).
    private var eventAlbumsWaiting: Int? {
        let count = UserDefaults.standard.integer(forKey: SettingsKeys.eventAlbumsWaitingCount)
        return count > 0 ? count : nil
    }

    /// How many duplicate groups the last scan found, as a bare number.
    private var duplicatesCount: Int? {
        guard let count = UserDefaults.standard.object(forKey: SettingsKeys.duplicateGroupCount) as? Int,
              count > 0
        else { return nil }
        return count
    }
}

/// The groups, in reading order.
private enum UtilityGroup: Int, CaseIterable {
    case library, create, elsewhere

    var title: String {
        switch self {
        case .library: String(localized: "Library", comment: "Utilities tab group: tools that look after the photo library")
        case .create: String(localized: "Create", comment: "Utilities tab group: things made in ShotDex")
        case .elsewhere: String(localized: "Elsewhere", comment: "Utilities tab group: photos kept on other devices and services")
        }
    }
}

/// The tools drawn every time. Hidden and the system utility albums join the
/// Library group only while they have something in them.
private enum UtilityRow {
    case backup, onThisIPhone, duplicates, eventAlbums, collages, videoProjects, widgets, localNetwork, cloud
}

private enum UtilityItem: Identifiable {
    case tool(UtilityRow)
    /// Opens a photo picker, then the tool — these make a photo rather than
    /// keep a list, so there is no screen to push first.
    case combine(CombinePurpose)
    /// Resize or Compress Videos: a picker, then the tool.
    case space(SpaceTool)
    /// Markup: one photo picked, then the tool.
    case markup
    case hidden
    case album(AlbumItem)

    var id: String {
        switch self {
        case .tool(let tool): "tool.\(tool)"
        case .combine(let purpose): "combine.\(purpose)"
        case .space(let tool): "space.\(tool)"
        case .markup: "markup"
        case .hidden: "hidden"
        case .album(let album): "album.\(album.id)"
        }
    }
}

/// One row of a Utilities card: glyph, name, what is waiting, chevron.
private struct UtilityRowLabel: View {
    let title: String
    let systemImage: String
    /// Drawn trailing, unlike the Collections cards: here a number says
    /// whether a tool has work waiting, which is the reason to open it.
    var count: Int?
    /// Drawn as "3 New": things waiting for review rather than a size.
    var newCount: Int?
    /// What VoiceOver says after the title — the count with its unit, or
    /// what a tool with no count is for.
    var spokenDetail: String?

    @Environment(\.theme) private var theme

    var body: some View {
        // No side padding: the rows sit on the page under the label, not
        // inside a card.
        ThemeRow(Text(title), icon: systemImage) {
            // Readouts (Darkroom): monospaced, as a camera shows a count.
            if let count {
                Text(count, format: .number)
                    .font(theme.label(.subheadline))
                    .foregroundStyle(theme.textSecondary)
            } else if let newCount {
                Text("\(newCount) New", comment: "Utilities row: how many new items wait for review")
                    .themeCaps(.subheadline, tight: true)
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        spokenDetail.map { "\(title), \($0)" } ?? title
    }
}

/// The tools that free space on the selected items, reachable from Utilities
/// without selecting first. Named and drawn as in the selection menu.
private enum SpaceTool: String, CaseIterable, Identifiable {
    case resize, compressVideos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .resize: PhotoCommand.resize.title
        case .compressVideos: VideoCompressionCopy.command
        }
    }

    var systemImage: String {
        switch self {
        case .resize: PhotoCommand.resize.systemImage
        case .compressVideos: "film.stack"
        }
    }

    var spokenDetail: String {
        switch self {
        case .resize: String(localized: "Choose photos to make smaller", comment: "VoiceOver detail on the Utilities Resize row")
        case .compressVideos: String(localized: "Choose videos to compress to HEVC", comment: "VoiceOver detail on the Utilities Compress Videos row")
        }
    }
}
