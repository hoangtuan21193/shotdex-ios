import AppKit
import Photos
import SwiftUI

/// The board's media browser numbers (`MAC_VideoStudio`, panel 8,8 228×540).
enum MacVideoMediaBrowserMetrics {
    /// Grid columns at x 17 / 89 / 161 in a panel from x 8: 9 in, 7 out.
    static let leadingInset: CGFloat = 9
    static let trailingInset: CGFloat = 7
    static let tabHeight: CGFloat = 24
    /// The traffic lights' row: the panel's top, kept clear.
    static let titleRowHeight: CGFloat = 45
    static let controlHeight: CGFloat = 28
    static let chipHeight: CGFloat = 24
    static let cell: CGFloat = 68
    static let cellGap: CGFloat = 4
    static let cellRadius: CGFloat = 4
    static let badgeHeight: CGFloat = 16
    /// The footer's line: 13 tall, 14.5 above the panel's bottom (board y 520.5).
    static let footerHeight: CGFloat = 13
    static let footerBottom: CGFloat = 14.5
    static let sidebarButton: CGFloat = 28
    static let sourceWidth: CGFloat = 146
    static let durationHeight: CGFloat = 14
    static let ringWidth: CGFloat = 2
    /// Pictures are decoded at this side (shared with the timeline's cache).
    static let pictureSide = 160
}

/// What the browser lists from (FS-18.04 §5c). Albums come later.
enum MacVideoMediaSource: String, CaseIterable, Identifiable {
    case allPhotos, favorites, videos
    var id: String { rawValue }

    var title: String {
        switch self {
        case .allPhotos: String(localized: "All Photos", comment: "Mac Video Studio media browser: source")
        case .favorites: String(localized: "Favorites", comment: "Mac Video Studio media browser: source")
        case .videos: String(localized: "Videos", comment: "Mac Video Studio media browser: source")
        }
    }

    var systemImage: String {
        switch self {
        case .allPhotos: "photo.on.rectangle"
        case .favorites: "heart"
        case .videos: "video"
        }
    }
}

enum MacVideoMediaFilter: String, CaseIterable, Identifiable {
    case all, picks, threeStars, inProject
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All", comment: "Mac Video Studio media browser: filter")
        case .picks: String(localized: "Picks", comment: "Mac Video Studio media browser: filter, flagged as Pick")
        case .threeStars: String(localized: "3+ Stars", comment: "Mac Video Studio media browser: filter, rated 3 stars or more")
        case .inProject: String(localized: "In Project", comment: "Mac Video Studio media browser: filter, already used in this video")
        }
    }
}

enum MacVideoMediaTab: String, CaseIterable, Identifiable {
    case media, text, stickers, music
    var id: String { rawValue }

    var title: String {
        switch self {
        case .media: String(localized: "Media", comment: "Mac Video Studio media browser tab")
        case .text: String(localized: "Text", comment: "Mac Video Studio media browser tab")
        case .stickers: String(localized: "Stickers", comment: "Mac Video Studio media browser tab")
        case .music: String(localized: "Music", comment: "Mac Video Studio media browser tab")
        }
    }
}

/// What one read of the index gave.
enum MacVideoMediaRead: Sendable {
    case read([MacVideoMediaItem], [String: Double])
    case failed
    case cancelled
}

/// One item of the grid, read off the main actor.
struct MacVideoMediaItem: Identifiable, Equatable, Sendable {
    let id: String
    let isVideo: Bool
    /// A Photos video's length; nil for photos and for videos not in Photos.
    var duration: Double?
}

/// The list behind the grid: an index read off the main actor whenever the
/// source, filter or search changes; the newest read wins.
@MainActor
@Observable
final class MacVideoMediaBrowserModel {
    var tab: MacVideoMediaTab = .media
    var source: MacVideoMediaSource = .allPhotos { didSet { reload() } }
    var filter: MacVideoMediaFilter = .all { didSet { reload() } }
    var search = "" { didSet { scheduleSearch() } }
    private(set) var items: [MacVideoMediaItem] = []
    private(set) var isLoading = true
    /// The index could not be read: said, with Try Again.
    private(set) var loadFailed = false
    /// Picked items (click, ⌘-click, ⇧-click); appended in grid order.
    var selection: Set<String> = []
    /// Where a ⇧-click range starts and the arrow keys move from.
    var anchor: String?

    @ObservationIgnored private let dependencies: MacDependencies
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var readTask: Task<MacVideoMediaRead, Never>?
    /// Photos videos' lengths already read, kept across reloads.
    @ObservationIgnored private var durations: [String: Double] = [:]
    /// The project's media, for In Project (set by the view).
    @ObservationIgnored var projectIds: () -> Set<String> = { [] }

    init(dependencies: MacDependencies) {
        self.dependencies = dependencies
    }

    func reload() {
        generation &+= 1
        let mine = generation
        isLoading = true
        loadFailed = false
        let criteria = criteria()
        let restrict: Set<String>? = filter == .inProject ? projectIds() : nil
        let queries = dependencies.libraryQueries
        let known = durations
        loadTask?.cancel()
        readTask?.cancel()
        let read = Task.detached(priority: .userInitiated) { () -> MacVideoMediaRead in
            guard let rows = try? await queries.gridItems(matching: criteria, sort: .dateTakenNewest) else { return .failed }
            guard !Task.isCancelled else { return .cancelled }
            var items = rows.compactMap { row -> MacVideoMediaItem? in
                if let restrict, !restrict.contains(row.assetId) { return nil }
                return MacVideoMediaItem(id: row.assetId, isVideo: row.mediaType == PHAssetMediaType.video.rawValue)
            }
            // Photos videos' lengths (the index has none): only the ones not read before.
            var lengths = known
            let missing = items.filter { $0.isVideo && known[$0.id] == nil }.map(\.id)
            if !missing.isEmpty, !Task.isCancelled {
                PHAsset.fetchAssets(withLocalIdentifiers: missing, options: nil).enumerateObjects { asset, _, _ in
                    lengths[asset.localIdentifier] = asset.duration
                }
            }
            for index in items.indices where items[index].isVideo { items[index].duration = lengths[items[index].id] }
            return .read(items, lengths)
        }
        readTask = read
        loadTask = Task { [weak self] in
            let result = await read.value
            guard let self, mine == self.generation else { return }
            switch result {
            case .cancelled: return
            case .failed:
                self.loadFailed = true
                self.isLoading = false
            case let .read(items, lengths):
                self.durations = lengths
                self.items = items
                self.isLoading = false
                let shown = Set(items.map(\.id))
                self.selection.formIntersection(shown)
                if let anchor = self.anchor, !shown.contains(anchor) { self.anchor = nil }
            }
        }
    }

    private func criteria() -> FilterCriteria {
        var criteria = FilterCriteria()
        switch source {
        case .allPhotos: break
        case .favorites: criteria.favoritesOnly = true
        case .videos: criteria.mediaKinds = [.video]
        }
        switch filter {
        case .all, .inProject: break
        case .picks: criteria.flags = [.picks]
        case .threeStars: criteria.ratingFilter = .atLeast(3)
        }
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { criteria.searchText = text }
        return criteria
    }

    /// The picked items in grid order.
    var selectedItems: [MacVideoMediaItem] { items.filter { selection.contains($0.id) } }

    /// A click on `id` with the modifiers held (Finder's rules).
    func click(_ id: String, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            anchor = id
        } else if modifiers.contains(.shift), let anchor,
                  let from = items.firstIndex(where: { $0.id == anchor }), let to = items.firstIndex(where: { $0.id == id }) {
            selection = Set(items[min(from, to)...max(from, to)].map(\.id))
        } else {
            selection = [id]
            anchor = id
        }
    }

    /// The arrow keys: one item along, or a row (3) up and down.
    func move(by step: Int) {
        guard !items.isEmpty else { return }
        let current = anchor.flatMap { id in items.firstIndex(where: { $0.id == id }) } ?? -step.signum()
        let next = min(max(0, current + step), items.count - 1)
        selection = [items[next].id]
        anchor = items[next].id
    }

    /// Typing waits a moment; each key restarts the wait.
    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }
}

/// The media browser (FS-18.04 §5c, board `MAC_VideoStudio` x 8…236): where
/// photos and videos come from, and how they go onto the timeline.
struct MacVideoMediaBrowser: View {
    @Bindable var model: VideoStudioModel
    let browser: MacVideoMediaBrowserModel
    let append: ([MacVideoMediaItem]) -> Void
    let hide: () -> Void
    @Environment(MacDependencies.self) private var dependencies
    @FocusState private var gridFocused: Bool
    @FocusState private var searchFocused: Bool
    @State private var isSearching = false

    private typealias M = MacVideoMediaBrowserMetrics

    var body: some View {
        @Bindable var browser = browser
        let uses = MediaUsage.uses(in: model.recipe)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                MacVideoIconButton(systemImage: "sidebar.left", label: String(localized: "Hide Sidebar", comment: "Mac Video Studio: hides the media browser"),
                                   help: String(localized: "Hide Sidebar (⌃⌘S)", comment: "Mac Video Studio: help on Hide Sidebar"),
                                   size: CGSize(width: M.sidebarButton, height: M.sidebarButton), action: hide)
                    .keyboardShortcut("s", modifiers: [.control, .command])
            }
            .frame(height: M.titleRowHeight)
            // Tier D's segmented control (`segOn` grey, not the system's accent).
            HStack(spacing: 0) {
                ForEach(MacVideoMediaTab.allCases) { tab in
                    Button { browser.tab = tab } label: {
                        Text(tab.title)
                            .font(.system(size: 12, weight: browser.tab == tab ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: M.tabHeight)
                            .background(browser.tab == tab ? MacTheme.Editor.segmentOn : .clear,
                                        in: RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(MacTheme.Editor.label)
                    .accessibilityAddTraits(browser.tab == tab ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("browser.tab.\(tab.rawValue)")
                }
            }
            .padding(2)
            .background(MacTheme.Editor.segmentTrack, in: RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius + 2, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(localized: "Browser", comment: "Mac Video Studio media browser: the tab picker"))
            switch browser.tab {
            case .media: media(browser: browser, uses: uses)
            case .text, .stickers, .music: later
            }
        }
        .padding(.leading, M.leadingInset)
        .padding(.trailing, M.trailingInset)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear {
            // Everything the ✓ / ×2 badges count: clips and stickers.
            browser.projectIds = { [weak model] in model.map { Set(MediaUsage.uses(in: $0.recipe).keys) } ?? [] }
            browser.reload()
        }
        // The project changed under In Project: read it again (a filter
        // change reloads on its own).
        .onChange(of: uses.keys.sorted()) { if browser.filter == .inProject { browser.reload() } }
    }

    @ViewBuilder
    private func media(browser: MacVideoMediaBrowserModel, uses: [String: Int]) -> some View {
        @Bindable var browser = browser
        HStack(spacing: 6) {
            Menu {
                ForEach(MacVideoMediaSource.allCases) { source in
                    Button { browser.source = source } label: {
                        Label(source.title, systemImage: browser.source == source ? "checkmark" : source.systemImage)
                    }
                    .accessibilityIdentifier("browser.source.\(source.rawValue)")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: browser.source.systemImage).font(.system(size: 11))
                    Text(browser.source.title).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(MacTheme.Editor.label)
                .padding(.horizontal, 9)
                .frame(width: M.sourceWidth, height: M.controlHeight)
                .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(String(localized: "Source: \(browser.source.title)", comment: "Mac Video Studio media browser: the source pop-up"))
            Spacer(minLength: 0)
            MacVideoIconButton(systemImage: "magnifyingglass", label: String(localized: "Search Media", comment: "Mac Video Studio media browser"),
                               isOn: isSearching) { isSearching ? closeSearch(browser) : openSearch() }
        }
        .frame(height: M.controlHeight)
        .padding(.top, 8)
        if isSearching {
            TextField(String(localized: "Search", comment: "Mac Video Studio media browser: search field placeholder"), text: $browser.search)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .accessibilityIdentifier("browser.search")
                .focused($searchFocused)
                .onExitCommand { closeSearch(browser) }
                .padding(.top, 4)
        }
        HStack(spacing: 4) {
            ForEach(MacVideoMediaFilter.allCases) { filter in
                Button { browser.filter = filter } label: {
                    Text(filter.title)
                        .font(.system(size: 11, weight: browser.filter == filter ? .semibold : .regular))
                        .padding(.horizontal, 7)
                        .frame(height: M.chipHeight)
                        .background(browser.filter == filter ? MacTheme.Editor.segmentOn : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(MacTheme.Editor.label)
                .accessibilityAddTraits(browser.filter == filter ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.top, 6)
        grid(browser: browser, uses: uses)
            .padding(.top, 8)
        HStack {
            Text(MacInflect.string("^[\(browser.items.count) item](inflect: true)", comment: "Mac Video Studio media browser: how many items"))
            Spacer()
            Text("\(uses.count) in project", comment: "Mac Video Studio media browser: how many of the library's items the project uses")
        }
        .font(.system(size: 11))
        .foregroundStyle(MacTheme.Editor.secondaryText)
        .frame(height: M.footerHeight)
        .padding(.top, 8)
        .padding(.bottom, M.footerBottom)
    }

    private func grid(browser: MacVideoMediaBrowserModel, uses: [String: Int]) -> some View {
        MacVideoMediaGrid(items: browser.items, uses: uses, selection: browser.selection,
                          isLoading: browser.isLoading, loadFailed: browser.loadFailed, emptyText: emptyText(browser),
                          browser: browser, append: append, gridFocused: $gridFocused)
            .equatable()
    }

    private func openSearch() {
        isSearching = true
        searchFocused = true
    }

    /// Esc or the magnifier: the field closes, the list is whole again and
    /// the keys go back to the grid.
    private func closeSearch(_ browser: MacVideoMediaBrowserModel) {
        isSearching = false
        browser.search = ""
        gridFocused = true
    }

    private func emptyText(_ browser: MacVideoMediaBrowserModel) -> String {
        if !browser.search.isEmpty { return String(localized: "Nothing matches “\(browser.search)”.", comment: "Mac Video Studio media browser: no search result") }
        switch browser.filter {
        case .picks: return String(localized: "No Picks here. Flag photos as Pick in the library.", comment: "Mac Video Studio media browser: empty Picks")
        case .threeStars: return String(localized: "No photos rated 3 stars or more here.", comment: "Mac Video Studio media browser: empty 3+ Stars")
        case .inProject: return String(localized: "Nothing from here is in the project yet.", comment: "Mac Video Studio media browser: empty In Project")
        case .all where browser.source == .videos: return String(localized: "No videos here.", comment: "Mac Video Studio media browser: empty Videos source")
        case .all: return String(localized: "No photos or videos here.", comment: "Mac Video Studio media browser: empty source")
        }
    }

    /// Text, Stickers and Music fill in with their rows (50, 51).
    private var later: some View {
        Text(MacVideoStudioTopBar.laterHelp)
            .font(.system(size: 12))
            .foregroundStyle(MacTheme.Editor.secondaryText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The grid on its own, compared by value: a change to the project that
/// does not change what the grid shows (a trim, a move) does not walk the
/// whole list again.
private struct MacVideoMediaGrid: View, Equatable {
    let items: [MacVideoMediaItem]
    let uses: [String: Int]
    let selection: Set<String>
    let isLoading: Bool
    let loadFailed: Bool
    let emptyText: String
    let browser: MacVideoMediaBrowserModel
    let append: ([MacVideoMediaItem]) -> Void
    var gridFocused: FocusState<Bool>.Binding

    private typealias M = MacVideoMediaBrowserMetrics

    static func == (a: Self, b: Self) -> Bool {
        a.items == b.items && a.uses == b.uses && a.selection == b.selection && a.isLoading == b.isLoading
            && a.loadFailed == b.loadFailed && a.emptyText == b.emptyText
    }

    var body: some View {
        ScrollView {
            if loadFailed {
                VStack(spacing: 8) {
                    Text("The library couldn’t be read.", comment: "Mac Video Studio media browser: index read failed")
                    Button(String(localized: "Try Again", comment: "Mac Video Studio media browser: reads the library again")) { browser.reload() }
                }
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.Editor.secondaryText)
                .frame(maxWidth: .infinity)
                .padding(.top, M.titleRowHeight)
            } else if items.isEmpty, !isLoading {
                Text(emptyText)
                    .font(.system(size: 12))
                    .foregroundStyle(MacTheme.Editor.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, M.titleRowHeight)
            }
            // Flexible up to 68: a mouse's always-on scroller takes its width
            // from the cells, never from the panel.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 56, maximum: M.cell), spacing: M.cellGap, alignment: .leading), count: 3),
                      alignment: .leading, spacing: M.cellGap) {
                ForEach(items) { item in
                    MacVideoMediaCell(item: item, uses: uses[item.id] ?? 0, isSelected: selection.contains(item.id))
                        // A click selects at once; the second click of a double-click appends.
                        .onTapGesture {
                            browser.click(item.id, modifiers: NSEvent.modifierFlags)
                            gridFocused.wrappedValue = true
                        }
                        .simultaneousGesture(TapGesture(count: 2).onEnded { append([item]) })
                        // Onto the timeline's video lane, at the seam it is dropped on (FS-18.04 §5f):
                        // the picked items when this one is among them.
                        .draggable(MacTimelineMediaDrop.prefix
                                   + (selection.contains(item.id) ? browser.selectedItems.map(\.id) : [item.id]).joined(separator: "\n"))
                        .contextMenu {
                            Button(String(localized: "Append to Timeline", comment: "Mac Video Studio media browser: context menu")) {
                                append(selection.contains(item.id) ? browser.selectedItems : [item])
                            }
                        }
                        .accessibilityAction(named: Text("Append to Timeline", comment: "Mac Video Studio media browser: VoiceOver action")) {
                            append([item])
                        }
                }
            }
            // Old results stay while a new read runs, dimmed.
            .opacity(isLoading && !items.isEmpty ? 0.5 : 1)
        }
        .scrollIndicators(.automatic)
        .focusable()
        .focused(gridFocused)
        // E and Return append the picked items, in grid order (board:
        // "Append to Timeline (E)") — once per press, not per key repeat.
        .onKeyPress(keys: ["e", .return], phases: .down) { _ in
            let picked = browser.selectedItems
            guard !picked.isEmpty else { return .ignored }
            append(picked)
            return .handled
        }
        .onKeyPress(.leftArrow) { browser.move(by: -1); return .handled }
        .onKeyPress(.rightArrow) { browser.move(by: 1); return .handled }
        .onKeyPress(.upArrow) { browser.move(by: -3); return .handled }
        .onKeyPress(.downArrow) { browser.move(by: 3); return .handled }
        .overlay { if isLoading && items.isEmpty { ProgressView().controlSize(.small) } }
    }
}

/// One square: the picture, a video's length, and ✓ / ×2 when the project
/// uses it.
private struct MacVideoMediaCell: View {
    let item: MacVideoMediaItem
    let uses: Int
    let isSelected: Bool
    @Environment(MacDependencies.self) private var dependencies
    @State private var picture: CGImage?

    private typealias M = MacVideoMediaBrowserMetrics

    var body: some View {
        ZStack {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFill()
            } else {
                MacTheme.Editor.control
            }
        }
        .frame(maxWidth: M.cell)
        .aspectRatio(1, contentMode: .fit)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: M.cellRadius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            let badge = MediaUsage.badge(forUses: uses)
            if badge != .none {
                Group {
                    switch badge {
                    case .none: EmptyView()
                    case .check: Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                    case .times(let count): Text(verbatim: "×\(count)").font(.system(size: 10, weight: .bold))
                    }
                }
                .foregroundStyle(MacTheme.onAccentFill)
                .frame(minWidth: M.badgeHeight, minHeight: M.badgeHeight)
                .padding(.horizontal, 2)
                .background(MacTheme.Timeline.badge, in: Capsule())
                .padding(4)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let duration = item.duration {
                Text(verbatim: VideoStudioMetrics.shortDuration(duration))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(height: M.durationHeight)
                    .background(MacTheme.Timeline.overPicture, in: RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.chipRadius))
                    .padding(4)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: M.cellRadius, style: .continuous)
            .strokeBorder(isSelected ? MacTheme.Timeline.itemRing : .clear, lineWidth: M.ringWidth))
        .contentShape(Rectangle())
        .help(String(localized: "Append to Timeline (E)", comment: "Mac Video Studio media browser: help on an item"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .task(id: item.id) { await load() }
    }

    /// "Video, 0:06, used in this project" (board).
    private var label: String {
        var parts = [item.isVideo ? String(localized: "Video", comment: "Mac Video Studio media browser: item kind")
                                  : String(localized: "Photo", comment: "Mac Video Studio media browser: item kind")]
        if let duration = item.duration { parts.append(VideoStudioMetrics.shortDuration(duration)) }
        if uses == 1 { parts.append(String(localized: "used in this project", comment: "Mac Video Studio media browser: item used once")) }
        if uses > 1 { parts.append(String(localized: "used \(uses) times in this project", comment: "Mac Video Studio media browser: item used several times")) }
        return parts.joined(separator: ", ")
    }

    private func load() async {
        if let cached = MacTimelinePictures.browser.picture(item.id) { picture = cached; return }
        // A cell scrolled straight past never starts its read.
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return }
        let id = item.id
        var loaded: CGImage?
        #if DEBUG
        if MacDemoLibrary.isOn { loaded = MacDemoLibrary.picture(for: id) }
        #endif
        if loaded == nil {
            loaded = await MacViewerThumbnail.load(id, side: CGFloat(M.pictureSide), dependencies: dependencies)
        }
        guard !Task.isCancelled, let loaded else { return }
        MacTimelinePictures.browser.store(loaded, for: id)
        picture = loaded
    }
}
