import CoreLocation
import Foundation
import os
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// An alert the Duplicates screen owes the user: a merge that failed for some
/// groups, or a Delete the system refused.
struct DuplicateNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// What the Duplicates model needs from the app around it — the iOS
/// `AppDependencies` and the Mac's `MacDependencies` both provide it, so one
/// model (scan, verification, ranking, marks, delete) serves both screens.
@MainActor
protocol DuplicatesServices: AnyObject {
    var database: AppDatabase { get }
    var metadataStore: MetadataStore { get }
    var photoLibrary: PhotoLibraryService { get }
    var networkStatus: NetworkMonitor { get }
    var perceptualHashStore: PerceptualHashStore { get }
    var duplicateScanPipeline: DuplicateScanPipeline { get }
    var duplicateQualityPass: DuplicateQualityPass { get }
    var duplicateReview: DuplicateReviewSession { get }
    var bursts: any BurstLibrary { get }
    /// Where ratings live — a kept photo inherits the highest (06b §2).
    var photoMarks: PhotoMarks { get }
    /// Photos' caption and keywords (iOS 27; nil below) — inherited too.
    var captionKeywords: CaptionKeywordService? { get }
    /// Checks new photos after index runs (§14.3); nil where there is none.
    var duplicateAutoCheck: DuplicateAutoCheck? { get }
    /// Deleting a group's files and server copies goes through the sources
    /// (FS-19.04 §2): the same confirmation and run as the grid.
    var sourceDeletion: SourceDeletionContext { get }
    /// A kept file takes its copies' stars, flag and keywords into its
    /// sidecar too (FS-19.04 §4).
    var sidecarQueue: SidecarWriteQueue { get }
    /// "37 photos moved to Recently Deleted…" after a delete went through.
    func showDuplicatesDeleted(_ text: String)
    /// A short note that leaves nothing else on screen — what Move Others to
    /// Trash (R) skipped. Shown and read to VoiceOver: the app banner on
    /// iOS, the window toast on the Mac.
    func showDuplicatesNote(_ text: String)
}

/// Which shortcut a menu row and its sheet are: Quick clean over Exact (§7.2),
/// Suggested picks over Similar (§14.5). One geometry, one sheet.
enum DuplicatesCleanup: String, Identifiable {
    case quickClean, suggestedPicks
    var id: String { rawValue }

    var title: String {
        switch self {
        case .quickClean: String(localized: "Quick clean", comment: "Duplicates list: band over the cards")
        case .suggestedPicks: String(localized: "Suggested picks", comment: "Duplicates list: band over the Similar cards; marks the copies of groups with a clearly better photo")
        }
    }

    var symbol: String {
        switch self {
        case .quickClean: "sparkles"
        case .suggestedPicks: "checkmark.seal"
        }
    }

    /// The sort menu's row title.
    var menuTitle: String {
        switch self {
        case .quickClean: String(localized: "Quick Clean…", comment: "Duplicates sort menu: opens Quick clean")
        case .suggestedPicks: String(localized: "Suggested Picks…", comment: "Duplicates sort menu: opens Suggested picks")
        }
    }

    /// The row's second line: what it would mark.
    @MainActor
    func menuDetail(_ model: DuplicatesModel) -> String {
        switch self {
        case .quickClean:
            String(localized: "\(model.pendingQuickClean.copies.formatted()) copies",
                   comment: "Duplicates sort menu: identical copies Quick clean would mark")
        case .suggestedPicks:
            String(localized: "\(model.pendingSuggestedPicks.photos.formatted()) photos",
                   comment: "Duplicates sort menu: look-alike photos Suggested picks would mark")
        }
    }
}

/// One step of a check, for the band's progress bar (user, 2026-11-10:
/// every step shows its progress, not only the first).
enum DuplicatesCheckStep: Equatable {
    case reading(DuplicateScanProgress)
    case grouping
    case comparing(DuplicateScoringProgress)
}

/// Which group the side-by-side opens on, and which photo goes first
/// (FS-06.06 §7.6).
struct DuplicateComparePresentation: Identifiable, Equatable {
    let id = UUID()
    let groupId: String
    let startId: String
    /// The group's photos when Compare opened: the group is found again by
    /// any of them, so deleting the photo it was opened from keeps it open.
    let memberIds: Set<String>
    /// A photo can sit in groups of several kinds: the one found again is of this kind.
    let kind: DuplicateKind
}

/// Drives the Duplicates screen. Opening the screen reads the **cached**
/// groups of the last scan (`duplicate_groups`); hashing and regrouping only
/// happen when the user taps Check Library / Check Again — never on their
/// own (user, 2026-11-10: the automatic first check showed too many wrong
/// groups). Every group the hash nominates is confirmed by Vision feature
/// prints before it shows (`DuplicateVerifier`). Marks for deletion are the
/// user's own, per group; nothing is pre-marked.
///
/// Nothing on screen moves under the finger: groups keep the place they got
/// when they first showed (`rank`), a new score never re-sorts the list, and
/// a rescan keeps the old list until its result is ready.
@MainActor
@Observable
final class DuplicatesModel {
    enum Phase: Equatable {
        case idle
        case loading
        case scanning(DuplicateScanProgress)
        case grouping
    }

    private let dependencies: any DuplicatesServices
    private var photoLibrary: PhotoLibraryService { dependencies.photoLibrary }

    private(set) var phase: Phase = .loading
    private(set) var groups: [DuplicateGroup] = [] {
        didSet { groupsVersion &+= 1 }
    }
    @ObservationIgnored private var groupsVersion = 0
    private(set) var assetsById: [String: PHAsset] = [:]
    private(set) var coverage = PerceptualHashCoverage(hashedPhotos: 0, indexedPhotos: 0)
    /// Last grouping; `nil` until the first scan.
    private(set) var scanState: DuplicateScanState?
    /// Photos the next scan would hash — new or edited since the last one.
    private(set) var pendingCount = 0
    /// Photos whose thumbnail could not be read: only in iCloud while the
    /// network is off for scanning (A4).
    private(set) var cloudOnlyCount = 0
    /// Whether this run may use the network — the iCloud line says "will
    /// check on Wi-Fi" only when it may not.
    var canUseNetwork: Bool { allowNetworkForScanning }
    /// The user's marks and decisions; lives in `AppDependencies` so it
    /// outlasts this model (FS-06.06b §1).
    let session: DuplicateReviewSession
    /// Edited / RAW / Live / favourite per member, read per card as it appears.
    private(set) var traits: [String: DuplicateMemberTraits] = [:] {
        didSet { traitsVersion &+= 1 }
    }
    @ObservationIgnored private var traitsVersion = 0
    /// What the screen derives from every group — counts, marks, Quick
    /// clean — computed once per change of what it depends on, not per redraw.
    @ObservationIgnored private var derivedCache: [String: (key: DerivedKey, value: Any)] = [:]

    private struct DerivedKey: Equatable {
        var groups: Int
        var scores: Int
        var traits: Int
        var review: Int
    }

    private func derived<Value>(_ name: String, _ make: () -> Value) -> Value {
        // Read so SwiftUI keeps observing what the value depends on.
        _ = groups.count
        _ = scores.count
        _ = traits.count
        _ = session.state
        let key = DerivedKey(groups: groupsVersion, scores: scoresVersion, traits: traitsVersion, review: session.revision)
        if let hit = derivedCache[name], hit.key == key, let value = hit.value as? Value { return value }
        let value = make()
        derivedCache[name] = (key, value)
        return value
    }
    /// What the scoring pass measured, per member (FS-06.06 §6).
    private(set) var scores: [String: DuplicateQualityScore] = [:] {
        didSet { scoresVersion &+= 1 }
    }
    @ObservationIgnored private var scoresVersion = 0
    @ObservationIgnored private var sortedGroupsCache: (key: SortedGroupsKey, groups: [DuplicateGroup], totals: DuplicatesSummary)?
    /// Each group's place in the list, given when it first showed. Only a
    /// change of sort re-ranks everything; later groups go to the end.
    @ObservationIgnored private var rank: [String: Int] = [:]
    @ObservationIgnored private var rankedSort: DuplicateSort?
    /// PhotoKit bursts, read once per screen.
    @ObservationIgnored private var burstGroups: [DuplicateGroup]?
    /// The scoring pass's progress while it runs; `nil` when idle.
    private(set) var scoring: DuplicateScoringProgress?
    /// The check the user stopped, said in the bar until the next check or
    /// the screen closes (Duo row D7) — a pushed screen and back keeps it,
    /// as nothing restarts the check behind it (D30).
    private(set) var stoppedCheck: DuplicatesStoppedCheck?
    /// Check Again waits a moment after Stop gave it back its slot (D7).
    private(set) var holdsCheckAgain = false
    /// A user Stop is final (Duo row D30): no reload — the §14.3 check, a
    /// delete, a stack save, coming back from a pushed screen — starts the
    /// comparing pass again. Only Check Again or a new visit does: on iOS a
    /// new visit is a new model; the Mac keeps one model for the app's life
    /// and calls `endVisit()` as its screen goes. A Stop during grouping
    /// (which cannot stop) holds nothing: comparing follows as before.
    private(set) var holdsScoring = false
    /// A scoring pass runs now (whether or not it has reported progress).
    var isScoringRunning: Bool { scoringTask != nil }
    @ObservationIgnored private var checkAgainHold: Task<Void, Never>?
    @ObservationIgnored private var scoringTask: Task<Void, Never>?
    /// The running pass's pending photos once it has counted them (0: it had
    /// nothing to do); nil before that, or with no pass.
    @ObservationIgnored private var scoringPending: Int?
    /// Which `startScoring` the running task belongs to: an older task that
    /// finishes late must not clear a newer one's state.
    @ObservationIgnored private var scoringGeneration = 0
    @ObservationIgnored private var traitsRequested: Set<String> = []
    /// Members whose traits the next flush reads (`loadTraits(for:)`).
    @ObservationIgnored private var traitsQueue: [PHAsset] = []
    @ObservationIgnored private var traitsFlush: Task<Void, Never>?
    var comparePresentation: DuplicateComparePresentation?
    /// Groups of every source but Photos Library, and the Exact groups of
    /// photos with two identical copies in one source (FS-19.04 §4).
    private(set) var sourceSide = DuplicateSourceSide.empty
    /// The Source popup's choice; nil is All Sources. Filtering changes
    /// which cards show, never the marks or the Delete count (06b §1).
    var sourceFilter: String? {
        didSet {
            guard sourceFilter != oldValue else { return }
            groupsVersion &+= 1
        }
    }
    /// A deletion that reaches files or server copies, waiting on the
    /// ShotDex confirmation (FS-19.04 §2); the screens present it.
    var sourceDeletionRequest: DeletionTargetQueries.Request?
    /// What runs once the files are done: the Photos part of the same
    /// Delete, behind the system's dialog — files first, as §2 orders.
    @ObservationIgnored var pendingSourceDeletion: (members: [String: DuplicateFileMember], photos: Set<String>)?
    /// Delete in the Selected sheet with files marked: the sources' dialog
    /// cannot show over the sheet, so the screen runs it once it closes.
    @ObservationIgnored var deletesAfterSheetCloses = false
    /// The failed check's alert line, in plain words (D22); the raw error is logged.
    var errorMessage: String?
    nonisolated private static let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "duplicates")
    /// Title + message of the alert raised when Merge could not write some
    /// groups, or the system refused a Delete.
    var notice: DuplicateNotice?
    var isDeleting = false
    /// Bumped after each delete that went through, for the success haptic.
    private(set) var deleteSuccessCount = 0

    /// Asset ids marked for deletion — what Compare binds to.
    var markedForDeletion: Set<String> { session.marks }

    var sort: DuplicateSort {
        didSet {
            guard sort != oldValue else { return }
            UserDefaults.standard.set(sort.rawValue, forKey: SettingsKeys.duplicateSort)
        }
    }

    /// What the list shows. Filtering changes which cards show, never the
    /// marks or the Delete count (06b §1).
    /// There is no All: one kind always shows. A remembered kind that has
    /// no group left falls back to the first one that has.
    var filter: DuplicatesFilter {
        get { chosenFilter }
        set { chosenFilter = newValue }
    }

    private var chosenFilter: DuplicatesFilter {
        didSet {
            guard chosenFilter != oldValue else { return }
            UserDefaults.standard.set(chosenFilter.storedValue, forKey: SettingsKeys.duplicateKindFilter)
        }
    }

    private var scanTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var hasLoadedOnce = false

    init(dependencies: any DuplicatesServices) {
        self.dependencies = dependencies
        self.session = dependencies.duplicateReview
        self.chosenFilter = DuplicatesFilter(stored: UserDefaults.standard.string(forKey: SettingsKeys.duplicateKindFilter))
        let storedSort = UserDefaults.standard.string(forKey: SettingsKeys.duplicateSort)
        self.sort = storedSort.flatMap(DuplicateSort.init(rawValue:)) ?? .easiestFirst
        #if DEBUG
        // `-ShotDexDuplicatesSource <source id>`: opens on one source's
        // groups, for a screenshot where nothing can click the popup.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-ShotDexDuplicatesSource"), arguments.indices.contains(index + 1) {
            self.sourceFilter = arguments[index + 1]
        }
        #endif
    }

    var isScanning: Bool {
        if case .scanning = phase { return true }
        return false
    }

    var isBusy: Bool { phase != .idle || isDeleting }

    /// The library has never been scanned.
    var hasNeverScanned: Bool { scanState == nil && hasLoadedOnce && phase == .idle }

    var duplicatePhotoCount: Int { groups.reduce(0) { $0 + $1.count } }

    /// Every mark that is in a group — whatever the filter shows (06b §1,
    /// AC-M5). A mark on a photo no longer in any group waits until it is.
    var scopedMarks: Set<String> { derived("scopedMarks") { computeScopedMarks() } }

    private func computeScopedMarks() -> Set<String> {
        let marks = session.marks
        guard !marks.isEmpty else { return [] }
        var scoped: Set<String> = []
        for group in groups {
            for member in group.members where marks.contains(member.assetId) {
                scoped.insert(member.assetId)
            }
        }
        return scoped
    }

    var markedBytes: Int { derived("markedBytes") { computeMarkedBytes() } }

    private func computeMarkedBytes() -> Int {
        let scoped = scopedMarks
        var seen: Set<String> = []
        var bytes = 0
        for member in groups.lazy.flatMap(\.members)
        where scoped.contains(member.assetId) && seen.insert(member.assetId).inserted {
            bytes += member.fileSize ?? 0
        }
        return bytes
    }

    var markedCount: Int { scopedMarks.count }

    /// Marked photos in an album the user made: the kept photo will join
    /// those albums (06b §2–§3).
    var markedInAlbumsCount: Int {
        scopedMarks.filter { !(traits[$0]?.albums.isEmpty ?? true) }.count
    }

    /// Groups holding a mark, in list order, for the Selected sheet (06b §3).
    var groupsWithMarks: [DuplicateGroup] {
        let marks = session.marks
        return sortedGroupsAll.filter { $0.members.contains { marks.contains($0.assetId) } }
    }

    private var sortedGroupsAll: [DuplicateGroup] {
        DuplicateReview.sorted(groups, by: sort, freeBytes: { self.freeBytes(of: $0) ?? 0 })
    }

    // MARK: Review

    /// Groups of the kind the filter shows, in the order the sort menu asks for.
    ///
    /// Sorted once per change of the groups, the scores, the filter or the
    /// sort — not per trait read or mark: cards load their traits as they
    /// scroll in, and re-sorting every group (a keeper pick each) on each of
    /// those made the list stutter and the cards jump under the finger.
    var sortedGroups: [DuplicateGroup] {
        // Read so the list keeps observing them; the cache key does the rest.
        // Scores are not in the key: a score landing never moves a card.
        _ = groups.count
        let key = SortedGroupsKey(groups: groupsVersion, filter: filter, sort: sort, source: sourceFilter)
        if let cache = sortedGroupsCache, cache.key == key { return cache.groups }
        if rankedSort != sort {
            rank = [:]
            rankedSort = sort
        }
        let unranked = groups.filter { rank[$0.id] == nil }
        if !unranked.isEmpty {
            var next = (rank.values.max() ?? -1) + 1
            for group in sortedBySort(unranked) {
                rank[group.id] = next
                next += 1
            }
        }
        let shown = groups.filter { filter.includes($0) && isInSourceFilter($0) }.sorted { (rank[$0.id] ?? 0) < (rank[$1.id] ?? 0) }
        sortedGroupsCache = (key, shown, DuplicatesSummary(groups: shown))
        return shown
    }

    var filteredTotals: DuplicatesSummary {
        _ = sortedGroups
        return sortedGroupsCache?.totals ?? DuplicatesSummary(groups: [])
    }

    private func sortedBySort(_ groups: [DuplicateGroup]) -> [DuplicateGroup] {
        DuplicateReview.sorted(groups, by: sort, freeBytes: { self.freeBytes(of: $0) ?? 0 }) { group in
            self.keeper(of: group).map { DuplicateReview.scoreGap(group, keeper: $0, scores: self.scores) } ?? 0
        }
    }

    private struct SortedGroupsKey: Equatable {
        var groups: Int
        var filter: DuplicatesFilter
        var sort: DuplicateSort
        var source: String?
    }

    /// Kinds that have at least one group, in filter-row order.
    var presentKinds: [DuplicateKind] {
        let kinds = Set(groups.map(\.kind))
        return DuplicateKind.allCases.filter(kinds.contains)
    }

    /// Filters that would show something, in filter-row order (§7.3).
    /// Every kind once the library was checked, even a kind with no group
    /// (user 2026-11-16: "the Burst tab alone looks broken — always show
    /// them"); none before the first check.
    var presentFilters: [DuplicatesFilter] {
        scanState == nil && groups.isEmpty ? [] : DuplicateKind.allCases.map(DuplicatesFilter.kind)
    }

    func groupCount(_ filter: DuplicatesFilter) -> Int {
        derived("groupCounts") { () -> [DuplicatesFilter: Int] in
            var counts: [DuplicatesFilter: Int] = [:]
            for group in groups where isInSourceFilter(group) { counts[.kind(group.kind), default: 0] += 1 }
            return counts
        }[filter] ?? 0
    }

    // MARK: Quick clean

    /// Copies groups nobody has decided yet, and what they would free: the
    /// Quick clean band over the list (§7.2) shows while this is not zero.
    var pendingQuickClean: (copies: Int, bytes: Int) {
        derived("pendingQuickClean") { computePendingQuickClean() }
    }

    private func computePendingQuickClean() -> (copies: Int, bytes: Int) {
        groups.reduce(into: (copies: 0, bytes: 0)) { total, group in
            guard group.kind.isCopy, group.sourceSet == nil, !isSourceGroup(group), !isReviewed(group) else { return }
            total.copies += group.count - 1
            total.bytes += freeBytes(of: group) ?? 0
        }
    }

    /// The Quick clean sheet's rows, once every copy's favorite / edit /
    /// album is known — a protected photo must never be ticked (A2).
    func quickCleanItems() async -> [QuickCleanItem] {
        // Only groups nobody decided: Select N must never undo a choice
        // (the band counts the same groups).
        let copies = groups.filter { $0.kind.isCopy && $0.sourceSet == nil && !isSourceGroup($0) && !isReviewed($0) }
        await loadAllTraits(copies)
        return QuickClean.items(groups: copies, keeper: { self.keeper(of: $0) }, traits: traits)
    }

    // MARK: Suggested picks (§14.5)

    /// Look-alike groups nobody has decided whose keeper is clearly better:
    /// the photos the Suggested picks band would mark, and their size. An
    /// estimate until every trait is read — the sheet reads them first.
    var pendingSuggestedPicks: (photos: Int, bytes: Int) {
        derived("pendingSuggestedPicks") {
            let open = groups.filter(isOpenForSuggestedPicks)
            return SuggestedPicks.items(groups: open, keeper: { self.keeper(of: $0) }, traits: traits, scores: scores)
                .reduce(into: (photos: 0, bytes: 0)) { total, item in
                    total.photos += item.removal.remove.count
                    total.bytes += item.removal.removeBytes
                }
        }
    }

    /// The Suggested picks sheet's rows, once every member's favorite / edit
    /// / album is known (A2).
    func suggestedPicksItems() async -> [QuickCleanItem] {
        let similar = groups.filter(isOpenForSuggestedPicks)
        await loadAllTraits(similar)
        return SuggestedPicks.items(groups: similar, keeper: { self.keeper(of: $0) }, traits: traits, scores: scores)
    }

    /// A look-alike group nobody has touched: no marks, not kept whole, no
    /// keeper the user chose. A group the user steered stays as they left it.
    private func isOpenForSuggestedPicks(_ group: DuplicateGroup) -> Bool {
        group.kind == .similar && group.sourceSet == nil && !isSourceGroup(group) && !isReviewed(group)
            && session.keeper(among: group.members.map(\.assetId)) == nil
    }

    /// The keeper's first reason (Sharpest, Edited, Biggest file…) for a
    /// shortcut's row, so the user sees why before selecting.
    func keeperReason(ofGroup id: String) -> String? {
        guard let group = groups.first(where: { $0.id == id }) else { return nil }
        return reasons(for: group).first?.title
    }

    /// The sheet's rows for either shortcut.
    func cleanupItems(_ cleanup: DuplicatesCleanup) async -> [QuickCleanItem] {
        switch cleanup {
        case .quickClean: await quickCleanItems()
        case .suggestedPicks: await suggestedPicksItems()
        }
    }

    /// Select N photos: the ticked rows' copies get marked. Nothing is
    /// deleted; the Delete bar takes it from here (§7.2).
    func applyQuickClean(_ items: [QuickCleanItem], excluding unticked: Set<String>) {
        let byId = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in items where !unticked.contains(item.groupId) {
            guard let group = byId[item.groupId] else { continue }
            session.setMarks(of: group.members.map(\.assetId), to: Set(item.removal.remove))
            session.setKeptAll(group.memberIds, false)
        }
    }

    /// The member the card puts big with "Keep": the user's pick, else the
    /// suggestion.
    func keeper(of group: DuplicateGroup) -> HashedPhoto? {
        if let picked = session.keeper(among: group.members.map(\.assetId)),
           let member = group.members.first(where: { $0.assetId == picked }) {
            return member
        }
        // A regroup can hand a group marks made elsewhere: never suggest
        // keeping a photo the user marked while an unmarked one is there.
        let unmarked = group.members.filter { !session.isMarked($0.assetId) }
        let pool = unmarked.isEmpty ? group.members : unmarked
        return DuplicateReview.keeper(of: pool, traits: traits, scores: scores)
    }

    /// Bytes freed by keeping only the keeper. `nil` for a bracket or focus
    /// stack: raw material never counts toward "~GB to free" (§5).
    func freeBytes(of group: DuplicateGroup) -> Int? {
        guard group.sourceSet == nil, let keeper = keeper(of: group) else { return nil }
        return DuplicateReview.freeBytes(members: group.members, keeper: keeper)
    }

    func reasons(for group: DuplicateGroup, keeper: HashedPhoto? = nil) -> [DuplicateKeepReason] {
        guard let keeper = keeper ?? self.keeper(of: group) else { return [] }
        return DuplicateReview.reasons(keeper: keeper, members: group.members, traits: traits, scores: scores)
    }

    /// Up to two lines inside a copy: what it lacks, where it is from, what
    /// was shot differently (§7.4). Empty for the keeper.
    /// - Parameter keeper: `keeper(of: group)` when the caller has it already.
    /// - Parameter includesAlbum: false where the facts under the photo
    ///   already name its albums (the wide rows, Duo row D11).
    func caption(of member: HashedPhoto, in group: DuplicateGroup, keeper: HashedPhoto? = nil,
                 includesAlbum: Bool = true) -> [String] {
        guard let keeper = keeper ?? self.keeper(of: group), keeper.assetId != member.assetId else { return [] }
        if group.sourceSet != nil {
            return DuplicateReview.settings(of: member, members: group.members).map { [$0] } ?? []
        }
        return DuplicateReview.caption(of: member, keeper: keeper, members: group.members, traits: traits, scores: scores,
                                       includesAlbum: includesAlbum)
    }

    /// What sets `member` apart from `other` (Softer, Eyes closed, Smaller…),
    /// for the compare screen, where the photo in pane A plays the keeper.
    func caption(of member: HashedPhoto, comparedWith other: HashedPhoto, in group: DuplicateGroup) -> [String] {
        guard member.assetId != other.assetId else { return [] }
        if group.sourceSet != nil {
            return DuplicateReview.settings(of: member, members: group.members).map { [$0] } ?? []
        }
        return DuplicateReview.caption(of: member, keeper: other, members: group.members, traits: traits, scores: scores)
    }

    func traits(of assetId: String) -> DuplicateMemberTraits {
        traits[assetId] ?? DuplicateMemberTraits(isFavorite: assetsById[assetId]?.isFavorite ?? false)
    }

    func isKeptAll(_ group: DuplicateGroup) -> Bool {
        session.isKeptAll(group.memberIds)
    }

    /// Decided = something in it is marked, or the user kept it whole.
    func isReviewed(_ group: DuplicateGroup) -> Bool {
        isKeptAll(group) || markedCount(in: group) > 0
    }

    func isCollapsed(_ group: DuplicateGroup) -> Bool {
        session.isCollapsed(group.memberIds) && isReviewed(group)
    }

    var reviewedCount: Int { derived("reviewedCount") { groups.filter(isReviewed).count } }

    /// "~96 MB to free" in the header: what keeping one per group would free.
    var totalFreeBytes: Int {
        groups.reduce(0) { $0 + (freeBytes(of: $1) ?? 0) }
    }

    func expand(_ group: DuplicateGroup) {
        session.setCollapsed(group.memberIds, false)
    }

    /// What Remove the other N would mark: every member but the keeper,
    /// minus favorites, edits and album photos (A2).
    func removal(in group: DuplicateGroup) -> DuplicateRemoval? {
        guard let keeper = keeper(of: group) else { return nil }
        return DuplicateRemoval.plan(members: group.members, keeper: keeper, traits: traits)
    }

    /// How long the red frames of a shortcut stay on screen before the card
    /// folds — long enough to see what was marked (D9, AC-C5).
    static let foldDelay: Duration = .milliseconds(600)

    /// "Remove the other N" (the R key, FS-06.06 §14.8): marks what
    /// `removal(in:)` names, then folds after `foldDelay`. The members' traits
    /// are read first: a group that opens folded never drew its card, so
    /// without them A2 would see no album or favorite and mark a protected
    /// copy (found 2026-11-23, iPad: R on a folded *Keeping all* group).
    func markOthers(in group: DuplicateGroup) async {
        await loadAllTraits([group])
        // The read suspends: a delete or a scan may have started, or the
        // group may be gone, by the time it returns (review 2026-11-23).
        guard !isBusy, let group = groups.first(where: { $0.id == group.id }),
              let keeper = keeper(of: group) else { return }
        // A member whose traits could not be read is treated as protected:
        // a shortcut never marks a photo A2 might have kept.
        let unread = group.members.filter { traits[$0.assetId] == nil && $0.assetId != keeper.assetId }
        var removal = DuplicateRemoval.plan(members: group.members, keeper: keeper, traits: traits)
        removal.remove.removeAll { id in unread.contains { $0.assetId == id } }
        // Say what was skipped, on screen and to VoiceOver: with nothing
        // marked nothing else moves, and a partial mark otherwise hides the
        // photos it skipped (row 13b). Unread photos are not known to be
        // favorites, edited or in albums, so the note never counts them so.
        let note = DuplicateMarkOthersNote.text(marked: removal.remove.count, kept: removal.kept.count,
                                                unread: unread.count, others: group.members.count - 1)
        guard !removal.remove.isEmpty else {
            if let note { dependencies.showDuplicatesNote(note) }
            return
        }
        withAnimation(AppTheme.Motion.standard) {
            session.setMarks(of: group.members.map(\.assetId), to: Set(removal.remove))
            session.setKeptAll(group.memberIds, false)
        }
        if let note { dependencies.showDuplicatesNote(note) }
        foldLater(group)
    }

    private func foldLater(_ group: DuplicateGroup) {
        let members = group.memberIds
        Task { [weak self] in
            try? await Task.sleep(for: Self.foldDelay)
            guard let self, self.isReviewed(group) else { return }
            withAnimation(AppTheme.Motion.standard) { self.session.setCollapsed(members, true) }
        }
    }

    /// "Unmark": drops every mark in the group, and the group is open again.
    func unmark(_ group: DuplicateGroup) {
        clearMarks(in: group)
        session.setCollapsed(group.memberIds, false)
    }

    /// "Keep all" toggles: on, it clears the group's marks and folds it as
    /// "Keeping all N"; off, the group is undecided again.
    func toggleKeepAll(_ group: DuplicateGroup) {
        let members = group.memberIds
        if session.isKeptAll(members) {
            session.setKeptAll(members, false)
            session.setCollapsed(members, false)
        } else {
            clearMarks(in: group)
            session.setKeptAll(members, true)
            foldLater(group)
        }
    }

    /// Reads edited / RAW / Live for the members of a group not read yet —
    /// once per member per screen, off the main thread, local resources only.
    func loadTraits(for group: DuplicateGroup) {
        let missing = group.members.map(\.assetId).filter { !traitsRequested.contains($0) }
        guard !missing.isEmpty else { return }
        traitsRequested.formUnion(missing)
        traitsQueue += missing.compactMap { assetsById[$0] }
        guard traitsFlush == nil else { return }
        // Cards appear one after another while the list scrolls: one read and
        // one merge per burst of them, so every visible card redraws once,
        // not once per card that scrolled in.
        traitsFlush = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self else { return }
            let assets = self.traitsQueue
            self.traitsQueue = []
            self.traitsFlush = nil
            let read = await Task.detached(priority: .userInitiated) {
                Self.readTraits(assets)
            }.value
            self.traits.merge(read) { _, new in new }
        }
    }

    /// Same as `loadTraits(for:)` for many groups at once, awaited — Merge
    /// needs the edited flag of every member before it picks keepers.
    private func loadAllTraits(_ groups: [DuplicateGroup]) async {
        let missing = groups.flatMap { $0.members.map(\.assetId) }.filter { traits[$0] == nil }
        guard !missing.isEmpty else { return }
        traitsRequested.formUnion(missing)
        let assets = missing.compactMap { assetsById[$0] }
        let read = await Task.detached(priority: .userInitiated) {
            Self.readTraits(assets)
        }.value
        traits.merge(read) { _, new in new }
    }

    /// Titles of the albums the user made that hold `asset` — not smart
    /// albums, not shared ones the user cannot edit.
    nonisolated private static func userAlbums(containing asset: PHAsset) -> [(id: String, title: String)] {
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        var found: [(id: String, title: String)] = []
        albums.enumerateObjects { album, _, _ in
            if album.assetCollectionSubtype == .albumRegular, let title = album.localizedTitle {
                found.append((album.localIdentifier, title))
            }
        }
        return found.sorted { $0.title < $1.title }
    }

    nonisolated private static func readTraits(_ assets: [PHAsset]) -> [String: DuplicateMemberTraits] {
        var result: [String: DuplicateMemberTraits] = [:]
        for asset in assets {
            let resources = PHAssetResource.assetResources(for: asset)
            let hasRAW = resources.contains { resource in
                UTType(resource.uniformTypeIdentifier)?.conforms(to: .rawImage) == true
            }
            let albums = userAlbums(containing: asset)
            // The original, as the index reads it: the photo resource, else
            // the first one. Local metadata, no download.
            let original = resources.first { $0.type == .photo } ?? resources.first
            result[asset.localIdentifier] = DuplicateMemberTraits(
                isEdited: resources.contains { $0.type == .adjustmentData },
                hasRAW: hasRAW,
                isLive: asset.mediaSubtypes.contains(.photoLive),
                isFavorite: asset.isFavorite,
                albums: albums.map(\.title),
                albumIds: albums.map(\.id),
                fileName: original?.originalFilename,
                fileSize: (original?.value(forKey: "fileSize") as? NSNumber)?.intValue
            )
        }
        return result
    }

    // MARK: Load

    /// First appearance: show the cache. Never starts a check by itself
    /// (user, 2026-11-10) — Check Library does.
    func loadIfNeeded() {
        guard !hasLoadedOnce else { return }
        loadCache()
    }

    /// Reads the cached groups, confirms them against the stored feature
    /// prints and folds in PhotoKit bursts — all off the main thread — then
    /// publishes once.
    /// - Parameter startsScoring: false after a cancelled check — Cancel
    ///   must not run straight into step 3.
    /// - Parameter regroups: false on the reload right after a regroup, so a
    ///   cache that still cannot be read never loops (round-1 review, D13).
    func loadCache(startsScoring: Bool = true, regroups: Bool = true) {
        guard !isScanning else { return }
        loadTask?.cancel()
        if !hasLoadedOnce { phase = .loading }
        let store = dependencies.perceptualHashStore
        let qualityStore = DuplicateQualityStore(database: dependencies.database)
        let retryingFailed = allowNetworkForScanning
        let knownBursts = burstGroups
        let sourceQueries = DuplicateSourceQueries(database: dependencies.database)
        #if DEBUG
        let keepsMissingAssets = Self.keepsGroupsWithoutAssets
        let demoIds = Self.demoGroupIds
        #else
        let keepsMissingAssets = false
        #endif
        loadTask = Task { [weak self] in
            let bursts = await self?.readBursts(known: knownBursts) ?? (groups: [], assets: [:])
            let result = await Task.detached(priority: .userInitiated) { () -> CacheSnapshot in
                let coverage = (try? store.coverage()) ?? PerceptualHashCoverage(hashedPhotos: 0, indexedPhotos: 0)
                let pending = (try? store.pendingCount(retryingFailed: retryingFailed)) ?? 0
                // Other sources' groups and their identical copies show
                // whether or not Photos was ever checked (FS-19.04 §4).
                let side = (try? sourceQueries.sourceSide()) ?? .empty
                guard let cached = try? store.cachedGroups() else {
                    // Never grouped (or a read failure): report the rest so
                    // the screen can decide what to show.
                    #if DEBUG
                    // The demo groups show on a library never checked too (row D13).
                    if !demoIds.isEmpty {
                        let demo = Self.addingDemoGroups(demoIds, to: [])
                        let assets = PhotoLibraryService.fetchAssets(ids: demo.flatMap { $0.members.map(\.assetId) })
                        return CacheSnapshot(groups: demo + side.groups,
                                             assetsById: Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first }),
                                             coverage: coverage, scanState: nil, pendingCount: pending, sourceSide: side,
                                             isNeverGrouped: true)
                    }
                    #endif
                    return CacheSnapshot(groups: side.groups.isEmpty ? nil : side.groups, assetsById: [:], coverage: coverage,
                                         scanState: nil, pendingCount: pending, sourceSide: side)
                }
                let ids = cached.flatMap { $0.members.map(\.assetId) }
                let prints = FeaturePrintDistances((try? qualityStore.featurePrints(for: ids)) ?? [:])
                var groups = DuplicateVerifier.verify(cached) { prints.distance($0, $1) }
                // A PhotoKit burst is a Burst group: its frames leave any other.
                if !bursts.groups.isEmpty {
                    let taken = Set(bursts.groups.flatMap { $0.members.map(\.assetId) })
                    groups = groups.compactMap { group in
                        let rest = group.members.filter { !taken.contains($0.assetId) }
                        return rest.count > 1 ? DuplicateGroup(members: rest, kind: group.kind, sourceSet: group.sourceSet) : nil
                    }
                }
                #if DEBUG
                groups = Self.addingDemoGroups(demoIds, to: groups)
                #endif
                let assets = PhotoLibraryService.fetchAssets(ids: groups.flatMap { $0.members.map(\.assetId) })
                var assetsById = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
                // Members whose PHAsset is gone (deleted outside the app) drop
                // out; groups that fall to one member vanish.
                groups = keepsMissingAssets ? groups : groups.compactMap { group in
                    let present = group.members.filter { assetsById[$0.assetId] != nil }
                    return present.count > 1 ? DuplicateGroup(members: present, kind: group.kind, sourceSet: group.sourceSet) : nil
                }
                assetsById.merge(bursts.assets) { old, _ in old }
                let memberIds = groups.flatMap { $0.members.map(\.assetId) } + bursts.groups.flatMap { $0.members.map(\.assetId) }
                return CacheSnapshot(
                    groups: groups + bursts.groups + side.groups,
                    assetsById: assetsById,
                    coverage: coverage,
                    scanState: try? store.scanState(),
                    pendingCount: pending,
                    scores: (try? qualityStore.scores(for: memberIds)) ?? [:],
                    cloudOnlyCount: (try? store.unreadableCount()) ?? 0,
                    sourceSide: side
                )
            }.value
            guard let self, !Task.isCancelled else { return }
            self.hasLoadedOnce = true
            self.apply(result)
            #if DEBUG
            self.showDebugBannerIfAsked()
            #endif
            if regroups, result.groups == nil || result.isNeverGrouped, result.coverage.hashedPhotos > 0 {
                // Hashes exist but were never grouped (a scan from before
                // kinds) — grouping is cheap, do it now.
                await self.regroupAndCache()
                // A check started meanwhile owns the phase now.
                guard !Task.isCancelled, !self.isScanning else { return }
                self.phase = .idle
                self.loadCache(startsScoring: startsScoring, regroups: false)
                return
            }
            if self.phase == .loading || self.phase == .grouping { self.phase = .idle }
            guard startsScoring else { return }
            // The groups may have changed under a running pass.
            self.stopScoring()
            self.startScoring()
        }
    }

    /// Built on a detached task and handed to the main actor once, never
    /// touched again off it: `PHAsset` is immutable, just not marked Sendable.
    private struct CacheSnapshot: @unchecked Sendable {
        var groups: [DuplicateGroup]?
        var assetsById: [String: PHAsset]
        var coverage: PerceptualHashCoverage
        var scanState: DuplicateScanState?
        var pendingCount: Int
        var scores: [String: DuplicateQualityScore] = [:]
        var cloudOnlyCount = 0
        var sourceSide = DuplicateSourceSide.empty
        /// No cache was ever written, whatever `groups` holds (DEBUG demo groups).
        var isNeverGrouped = false
    }


    #if DEBUG
    /// `-ShotDexDuplicatesBanner <state>` puts up, once per launch, a line no
    /// simulator can reach so it can be photographed (row 13b):
    /// `markedNone` / `markedSome` / `markedUnread` — the R notes; `keptDetails` — the delete
    /// banner of AC-D12, whose extra line needs iOS 27 Photos to refuse a
    /// caption write. Add `-ShotDexStickyBanner` to keep it up.
    private static var hasShownDebugBanner = false

    private func showDebugBannerIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        guard !Self.hasShownDebugBanner, let index = arguments.firstIndex(of: "-ShotDexDuplicatesBanner"),
              arguments.indices.contains(index + 1) else { return }
        Self.hasShownDebugBanner = true
        switch arguments[index + 1] {
        case "markedNone":
            DuplicateMarkOthersNote.text(marked: 0, kept: 2, others: 2).map(dependencies.showDuplicatesNote)
        case "markedUnread":
            DuplicateMarkOthersNote.text(marked: 0, kept: 0, unread: 2, others: 2).map(dependencies.showDuplicatesNote)
        case "markedSome":
            DuplicateMarkOthersNote.text(marked: 2, kept: 1, others: 3).map(dependencies.showDuplicatesNote)
        case "keptDetails":
            showDeletedBanner(count: 2, bytes: 9_400_000, missedAlbums: 0, missedDetails: 1)
        default:
            break
        }
    }

    /// The Mac demo library (`-ShotDexDemoLibrary -ShotDexSection
    /// duplicates`): its photos are no PHAssets, so their seeded groups stay
    /// on screen to be photographed. Set once before the first load.
    nonisolated(unsafe) static var keepsGroupsWithoutAssets = false

    /// `-ShotDexDemoDuplicates` (iOS, `DuplicatesDemoSeed`): generated photos
    /// shown as Similar groups, which a simulator cannot find for real. Set
    /// before the model is made.
    nonisolated(unsafe) static var demoGroupIds: [[String]] = []
    /// `-ShotDexDemoDuplicatesProgress`: a comparing step that never ends,
    /// until Stop.
    nonisolated(unsafe) static var isDemoProgressStopped = false
    static var showsDemoProgress: Bool {
        !isDemoProgressStopped && ProcessInfo.processInfo.arguments.contains("-ShotDexDemoDuplicatesProgress")
    }

    /// The demo groups as Similar, built from the assets alone — as for a
    /// photo the index has not read yet: no file name, no file size.
    nonisolated private static func addingDemoGroups(_ demoIds: [[String]], to groups: [DuplicateGroup]) -> [DuplicateGroup] {
        guard !demoIds.isEmpty else { return groups }
        let demo = Set(demoIds.flatMap { $0 })
        var result = groups.compactMap { group -> DuplicateGroup? in
            let rest = group.members.filter { !demo.contains($0.assetId) }
            return rest.count > 1 ? DuplicateGroup(members: rest, kind: group.kind, sourceSet: group.sourceSet) : nil
        }
        let assets = PhotoLibraryService.fetchAssets(ids: Array(demo))
        let byId = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        for ids in demoIds {
            let members = ids.compactMap { byId[$0] }.map { asset in
                HashedPhoto(assetId: asset.localIdentifier, hash: PerceptualHash(bits: 0),
                            width: asset.pixelWidth, height: asset.pixelHeight, fileSize: nil,
                            creationDate: asset.creationDate.map { Int($0.timeIntervalSince1970) },
                            isFavorite: asset.isFavorite)
            }
            if members.count > 1 { result.append(DuplicateGroup(members: members, kind: .similar)) }
        }
        return result
    }
    #endif

    private func apply(_ snapshot: CacheSnapshot) {
        if sourceSide != snapshot.sourceSide { sourceSide = snapshot.sourceSide }
        // A source with no group left: back to All Sources.
        if let chosen = sourceFilter, !sourceSide.sources.contains(where: { $0.id == chosen }) { sourceFilter = nil }
        // Not duplicates (§9): hidden for good, unless a new photo joined.
        let fresh = (snapshot.groups ?? []).filter { !isHidden($0) }
        if fresh != groups { groups = fresh }
        // Opening on an empty kind while another has groups: show that one.
        // A tap on an empty segment later is the user's choice and stays.
        let kinds = Set(fresh.map(\.kind))
        if case .kind(let chosen) = chosenFilter, !kinds.contains(chosen),
           let first = DuplicateKind.allCases.first(where: kinds.contains) {
            chosenFilter = .kind(first)
        }
        assetsById = snapshot.assetsById
        coverage = snapshot.coverage
        scanState = snapshot.scanState
        pendingCount = snapshot.pendingCount
        if scores != snapshot.scores { scores = snapshot.scores }
        cloudOnlyCount = snapshot.cloudOnlyCount
        // Marks are not cut on reload (§1): marks are per photo, and a regroup
        // that moves a photo keeps its mark.
        UserDefaults.standard.set(groups.count, forKey: SettingsKeys.duplicateGroupCount)
        UserDefaults.standard.set(totalFreeBytes, forKey: SettingsKeys.duplicateFreeBytes)
    }

    /// Cheap refresh after the library changed: how many photos a rescan
    /// would cover. Never triggers a scan by itself.
    func refreshPendingCount() {
        guard hasLoadedOnce, !isScanning else { return }
        let store = dependencies.perceptualHashStore
        let retryingFailed = allowNetworkForScanning
        Task { [weak self] in
            let count = await Task.detached(priority: .utility) {
                (try? store.pendingCount(retryingFailed: retryingFailed)) ?? 0
            }.value
            if self?.pendingCount != count { self?.pendingCount = count }
        }
    }

    // MARK: Scan

    /// The check the user asked for: hash what is new or edited, regroup,
    /// confirm with Vision, reload. Three steps, one progress bar each
    /// (`checkStep`). The list on screen stays as it was until the end.
    func startScan() {
        guard scanTask == nil, !isDeleting else { return }
        stoppedCheck = nil
        holdsScoring = false
        loadTask?.cancel()
        stopScoring()
        let pipeline = dependencies.duplicateScanPipeline
        let allowNetwork = allowNetworkForScanning
        phase = .scanning(DuplicateScanProgress(processed: 0, total: 0))
        // Throttled: one main-actor hop per batch at most every 250 ms, so
        // progress never floods the screen it is drawn on.
        let throttle = OSAllocatedUnfairLock(initialState: ContinuousClock.now - .seconds(1))
        let report: @Sendable (DuplicateScanProgress) -> Void = { [weak self] progress in
            let due = throttle.withLock { last -> Bool in
                let now = ContinuousClock.now
                guard progress.processed >= progress.total || now - last >= .milliseconds(250) else { return false }
                last = now
                return true
            }
            guard due else { return }
            Task { @MainActor in
                guard let self, self.isScanning else { return }
                self.phase = .scanning(progress)
            }
        }
        let autoCheck = dependencies.duplicateAutoCheck
        scanTask = Task { [weak self] in
            defer { self?.scanTask = nil }
            do {
                // The automatic check (§14.3) gives the pipeline up first.
                await autoCheck?.cancel()
                let summary = try await pipeline.run(allowNetwork: allowNetwork, onProgress: report)
                guard let self else { return }
                if summary.didNotStart || summary.wasCancelled {
                    self.phase = .idle
                    if summary.wasCancelled { self.loadCache(startsScoring: false, regroups: false) }
                    return
                }
                // A Stop that came after the last batch: Stop is final (D30) —
                // no grouping, no comparing; the note keeps where it stopped.
                if Task.isCancelled {
                    self.phase = .idle
                    self.loadCache(startsScoring: false, regroups: false)
                    return
                }
                await self.regroupAndCache()
                self.phase = .idle
                self.loadCache()
            } catch {
                guard let self else { return }
                self.phase = .idle
                // The raw error goes to the log; the alert says what happened
                // in plain words and offers Try Again (D22).
                Self.log.error("Duplicates check failed: \(error.localizedDescription, privacy: .private)")
                self.errorMessage = String(localized: "The check stopped before it finished. Photos already checked are kept.",
                                           comment: "Duplicates: alert message when the check failed")
            }
        }
    }

    func cancelScan() {
        // A second Stop while the first one winds down changes nothing:
        // the note keeps the count it stopped at (round-2 review).
        if scanTask?.isCancelled == true { return }
        let outcome = Self.stopOutcome(step: checkStep, isScoringRunning: scoringTask != nil, scoringPending: scoringPending)
        #if DEBUG
        Self.isDemoProgressStopped = true
        #endif
        // Stop is final (D30): nothing restarts on its own (`stopOutcome`).
        if outcome.holdsScoring { holdsScoring = true }
        scanTask?.cancel()
        stopScoring()
        guard let stopped = outcome.note else { return }
        stoppedCheck = stopped
        holdsCheckAgain = true
        checkAgainHold?.cancel()
        checkAgainHold = Task { [weak self] in
            try? await Task.sleep(for: DuplicatesStoppedCheck.checkAgainHold)
            guard !Task.isCancelled else { return }
            self?.holdsCheckAgain = false
        }
    }

    /// Leaving the Mac screen (its model lives as long as the app): the next
    /// visit starts without the note and with comparing free to run (D30).
    func endVisit() {
        stoppedCheck = nil
        holdsScoring = false
        checkAgainHold?.cancel()
        holdsCheckAgain = false
    }

    /// What a Stop does (D7, D30, round-2 review):
    /// - reading or comparing on screen: the note ("Stopped · n of m") and
    ///   the hold on comparing — the pass reports "0 of n" (its pending
    ///   photos) as soon as it knows n, so a stop before the first batch is
    ///   still said;
    /// - grouping (cannot stop): nothing — comparing follows it as before;
    /// - a comparing pass not yet reporting: the hold alone while its
    ///   pending count is unknown; nothing when it had nothing to do (0).
    nonisolated static func stopOutcome(step: DuplicatesCheckStep?, isScoringRunning: Bool,
                                        scoringPending: Int?) -> (holdsScoring: Bool, note: DuplicatesStoppedCheck?) {
        switch step {
        case .reading, .comparing: (true, stoppedCheck(at: step))
        case .grouping: (false, nil)
        case nil: (isScoringRunning && scoringPending != 0, nil)
        }
    }

    /// What Stop at `step` leaves in the bar; nil where nothing was cut short
    /// (grouping, nothing running, a step with no count).
    nonisolated static func stoppedCheck(at step: DuplicatesCheckStep?) -> DuplicatesStoppedCheck? {
        switch step {
        case .reading(let progress): DuplicatesStoppedCheck(stage: .reading, processed: progress.processed, total: progress.total)
        case .comparing(let progress): DuplicatesStoppedCheck(stage: .comparing, processed: progress.processed, total: progress.total)
        case .grouping, nil: nil
        }
    }

    /// Which step of a check runs now, for the band's progress bar; `nil`
    /// when nothing runs.
    var checkStep: DuplicatesCheckStep? {
        switch phase {
        case .scanning(let progress): return .reading(progress)
        case .grouping: return .grouping
        case .idle, .loading:
            if let scoring { return .comparing(scoring) }
            return nil
        }
    }

    // MARK: Scoring

    /// The group is waiting for the pass: its chip reads "Checking
    /// sharpness…" instead of a reason (§3 step 5).
    func isChecking(_ group: DuplicateGroup) -> Bool {
        scoring != nil && !group.members.allSatisfy(\.isScreenshot) && !DuplicateReview.isScored(group.members, scores)
    }

    /// Scores grouped photos that lack a score or a feature print. When the
    /// pass ends, the cache is read again so the new prints confirm or split
    /// groups and new exposure readings reveal brackets — one reload, at the
    /// end, not one per batch.
    func startScoring() {
        guard scoringTask == nil, !holdsScoring else { return }
        #if DEBUG
        if Self.showsDemoProgress {
            scoring = DuplicateScoringProgress(processed: 72, total: 21_096)
            return
        }
        #endif
        let store = dependencies.perceptualHashStore
        scoringGeneration += 1
        let token = scoringGeneration
        let pass = dependencies.duplicateQualityPass
        let allowNetwork = allowNetworkForScanning
        // The pass reads every *nominated* group — the cache before
        // verification — so a look-alike can be confirmed at all.
        // Records that change what the list shows: a print that can confirm
        // or split a group, an exposure reading that reveals a bracket. A
        // retried photo that is still unreadable changes nothing — reloading
        // for it would start the pass again, forever. Counted under a lock and
        // read right after the pass, not through a main-actor hop that may
        // land after it.
        let meaningful = OSAllocatedUnfairLock(initialState: 0)
        let report: @Sendable ([DuplicateQualityRecord], DuplicateScoringProgress) -> Void = { [weak self] records, progress in
            let count = records.filter { !($0.featurePrint ?? Data()).isEmpty || $0.exposureBias != nil }.count
            if count > 0 { meaningful.withLock { $0 += count } }
            Task { @MainActor in
                guard let self, self.scoringGeneration == token else { return }
                if self.scoringTask != nil, progress.total > 0 { self.scoring = progress }
            }
        }
        // The pass's own denominator, "0 of n", before its first batch: a
        // Stop that early is said like any other (round-2 review).
        let start: @Sendable (Int) -> Void = { [weak self] pending in
            Task { @MainActor in
                guard let self, self.scoringGeneration == token, self.scoringTask != nil else { return }
                self.scoringPending = pending
                if pending > 0, self.scoring == nil { self.scoring = DuplicateScoringProgress(processed: 0, total: pending) }
            }
        }
        scoringPending = nil
        scoringTask = Task { [weak self] in
            let nominated = await Task.detached(priority: .utility) {
                (try? store.cachedGroups()) ?? []
            }.value
            if nominated.isEmpty {
                if self?.scoringGeneration == token { self?.scoringPending = 0 }
            } else if !Task.isCancelled {
                try? await pass.run(groups: nominated, allowNetwork: allowNetwork, onStart: start, onBatch: report)
            }
            guard let self, self.scoringGeneration == token else { return }
            let reload = meaningful.withLock { $0 } > 0 && !Task.isCancelled
            // A pass that ran to its end compared everything: the stopped
            // note is no longer true. One cancelled again keeps it (D7).
            if !Task.isCancelled { self.stoppedCheck = nil }
            self.scoringTask = nil
            self.scoring = nil
            // The reload reads the new prints; the pass it starts finds
            // nothing new to write, so it does not reload again.
            if reload { self.loadCache() }
        }
    }

    /// Leaving the screen or cancelling: what was scored is kept (AC-Q5).
    func stopScoring() {
        scoringTask?.cancel()
        scoringTask = nil
        scoringPending = nil
        scoring = nil
    }

    /// Same policy as indexing (`LibraryModel.allowNetworkForIndexing`): an
    /// unmetered path always, a metered one only on the cellular opt-in.
    private var allowNetworkForScanning: Bool {
        !dependencies.networkStatus.isExpensivePath
            || UserDefaults.standard.bool(forKey: SettingsKeys.allowCellularIndexing)
    }

    /// Groups every stored hash once, into kinds, and writes the cache.
    private func regroupAndCache() async {
        phase = .grouping
        // One regroup at a time across the app; cancelling this task (Cancel)
        // stops the checksum reads and the download in flight.
        await dependencies.duplicateScanPipeline.regroup(allowNetwork: allowNetworkForScanning, priority: .userInitiated)
    }

    /// The automatic check (§14.3) rewrote the cache: read it again, unless
    /// a check or a delete owns the list. Marks are per photo and survive.
    func reloadAfterAutomaticCheck() {
        guard hasLoadedOnce, !isScanning, !isDeleting, scanTask == nil else { return }
        loadCache()
    }

    // MARK: Marks

    func isMarked(_ assetId: String) -> Bool {
        markedForDeletion.contains(assetId)
    }

    /// Marks or unmarks one tile. Every photo of a group can be marked —
    /// the whole group goes when the user wants it gone (2026-10-24).
    func toggleMark(_ assetId: String, in group: DuplicateGroup) {
        if session.isMarked(assetId) {
            session.setMarked([assetId], false)
            if markedCount(in: group) == 0 { session.setCollapsed(group.memberIds, false) }
            return
        }
        session.setMarked([assetId], true)
        session.setKeptAll(group.memberIds, false)
    }

    /// Keep Only This: the picked member becomes the group's keeper and every
    /// other member is marked — the fast path for "this is the one I keep".
    func keepOnly(_ assetId: String, in group: DuplicateGroup) {
        let ids = group.members.map(\.assetId)
        session.setKeeper(assetId, groupMembers: ids)
        session.setMarks(of: ids, to: group.memberIds.subtracting([assetId]))
        session.setKeptAll(group.memberIds, false)
    }

    #if os(iOS)
    /// Merge to HDR / Focus Stack on a source set (§5, AC-G5).
    var stackPresentation: PhotoStackPresentation?

    /// Opens the merge a source set is material for, on exactly its frames
    /// in capture order. Nothing is marked; cancelling there leaves the card
    /// as it was.
    func merge(_ group: DuplicateGroup) {
        guard let set = group.sourceSet else { return }
        let ids = group.members.map(\.assetId)
        let assets = ids.compactMap { assetsById[$0] }
        guard assets.count >= CombinePurpose.minimumPhotoCount else { return }
        stackPresentation = PhotoStackPresentation(assets: assets, purpose: set.kind == .bracket ? .hdr : .focusStack)
    }
    #endif

    /// Not duplicates (§9): the group leaves the list and every count, for
    /// good — until a new photo joins it.
    func dismiss(_ group: DuplicateGroup) {
        clearMarks(in: group)
        session.dismiss(group.memberIds)
        groups.removeAll { $0.id == group.id }
    }

    /// Undo of Not duplicates right after it (the Mac's footer): the group is
    /// back in the list; its marks, cleared by the dismissal, are not.
    func undoDismiss(_ group: DuplicateGroup) {
        if let set = session.notDuplicates.first(where: { $0.members == group.memberIds }) {
            session.undismiss(setId: set.id)
        }
        guard !groups.contains(where: { $0.id == group.id }) else { return }
        groups.append(group)
    }

    /// A group shown again because a photo joined it after Not duplicates.
    func hasNewPhotoSinceDismissal(_ group: DuplicateGroup) -> Bool {
        if case .newPhotoSince = session.dismissal(of: group.memberIds) { return true }
        return false
    }

    #if os(iOS)
    // MARK: Frame picker

    /// The shared frame picker on screen (§8).
    var framePicker: BurstFramesRequest?

    /// Opens the frame picker on `group`, keeping its unmarked frames when
    /// some are marked — the picker's keeps **are** the group's marks.
    func openFrames(_ group: DuplicateGroup, at assetId: String? = nil) {
        let ids = group.members.map(\.assetId)
        var request = BurstFramesRequest(frames: ids, startFrameId: assetId ?? keeper(of: group)?.assetId)
        let marked = group.memberIds.intersection(session.marks)
        if !marked.isEmpty { request.initiallyKept = group.memberIds.subtracting(marked) }
        let sharpest = group.members.compactMap { scores[$0.assetId]?.sharpness }.max()
        let scored = DuplicateReview.isScored(group.members, scores)
        for member in group.members {
            guard let score = scores[member.assetId] else { continue }
            if let face = score.faceRect { request.faceRects[member.assetId] = face }
            let soft = scored && (sharpest ?? 0) > 0 && (score.sharpness ?? 0) <= (sharpest ?? 0) * DuplicateQuality.softRatio
            if score.hasEyesClosed || soft { request.weakFrameIds.insert(member.assetId) }
            var chips: [String] = []
            if score.hasEyesClosed { chips.append(String(localized: "Eyes closed", comment: "Duplicates: caption — someone in this photo has their eyes closed")) }
            if soft { chips.append(String(localized: "Soft", comment: "Duplicates: caption — this photo is noticeably less sharp than the sharpest")) }
            if scored, chips.isEmpty, score.sharpness == sharpest {
                chips.append(String(localized: "Sharpest", comment: "Duplicates: reason chip — the kept photo is the sharpest of the group"))
            }
            request.chips[member.assetId] = chips
        }
        request.title = group.sourceSet?.title ?? group.kind.title
        framePicker = request
    }

    /// Done in the frame picker: the keeps become the group's marks (nothing
    /// kept → marks unchanged). Its delete runs `delete(ids:)` directly, so
    /// the kept frame inherits like any other keeper.
    func didChooseFrames(_ request: BurstFramesRequest, kept: [String]) {
        guard case .frames(let ids) = request.source, !kept.isEmpty else { return }
        let present = ids.filter { assetsById[$0] != nil }
        session.setMarks(of: present, to: Set(present).subtracting(kept))
    }
    #endif

    // MARK: Bursts

    /// PhotoKit bursts are Burst groups (§4), read once per screen. The
    /// PhotoKit reads run detached inside `BurstLibrary`; only the small
    /// assembly happens here.
    private func readBursts(known: [DuplicateGroup]?) async -> (groups: [DuplicateGroup], assets: [String: PHAsset]) {
        let library = dependencies.bursts
        if let known {
            var assets: [String: PHAsset] = [:]
            for member in known.flatMap(\.members) { assets[member.assetId] = library.asset(for: member.assetId) }
            return (known, assets)
        }
        var groups: [DuplicateGroup] = []
        var assets: [String: PHAsset] = [:]
        for row in await library.bursts() {
            let frames = await library.frames(ofBurst: row.id)
            let members: [HashedPhoto] = frames.compactMap { frame in
                guard let asset = library.asset(for: frame.id) else { return nil }
                assets[frame.id] = asset
                return HashedPhoto(
                    assetId: frame.id, hash: PerceptualHash(bits: 0),
                    width: asset.pixelWidth, height: asset.pixelHeight, fileSize: nil,
                    creationDate: asset.creationDate.map { Int($0.timeIntervalSince1970) },
                    isFavorite: asset.isFavorite
                )
            }
            guard members.count >= 2 else { continue }
            groups.append(DuplicateGroup(members: members, kind: .burst))
        }
        burstGroups = groups
        return (groups, assets)
    }

    private func isHidden(_ group: DuplicateGroup) -> Bool {
        if case .hidden = session.dismissal(of: group.memberIds) { return true }
        return false
    }

    /// What Compare's *What differs* reads (FS-06.06 §14.7).
    var factsLoader: PhotoFactsLoader {
        PhotoFactsLoader(database: dependencies.database, marks: dependencies.photoMarks)
    }

    func clearMarks(in group: DuplicateGroup) {
        session.setMarked(group.members.map(\.assetId), false)
    }

    /// Wide-screen card's *All Trash*: every photo of the group marked, the
    /// group no longer kept whole (FS-06.06 §7.4a).
    func markAll(in group: DuplicateGroup) {
        session.setKeptAll(group.memberIds, false)
        session.setMarked(group.members.map(\.assetId), true)
    }

    /// Wide-screen card's *All Keep*: no photo of the group marked.
    func keepEvery(in group: DuplicateGroup) {
        clearMarks(in: group)
    }

    func markedCount(in group: DuplicateGroup) -> Int {
        group.members.filter { session.marks.contains($0.assetId) }.count
    }

    // MARK: Compare

    func canCompare(_ group: DuplicateGroup) -> Bool {
        // Compare reads Photos assets: a source's files are judged on the card.
        group.count >= CompareSession.minimumCount && !isSourceGroup(group)
    }

    /// Opens the group side by side, `assetId` first: every photo pinches
    /// together, and a pane's trash button is the tile's mark (§7.6).
    func compare(_ group: DuplicateGroup, from assetId: String? = nil) {
        guard canCompare(group) else { return }
        let start = assetId ?? keeper(of: group)?.assetId ?? group.members[0].assetId
        comparePresentation = DuplicateComparePresentation(groupId: group.id, startId: start, memberIds: group.memberIds, kind: group.kind)
    }

    // MARK: Delete

    /// Deletes the marked photos through PhotoKit (system confirmation, then
    /// Recently Deleted) and prunes the local rows — metadata, hash and group
    /// cache — so the groups update at once. A cancelled system dialog keeps
    /// the marks. Returns whether anything was deleted.
    @discardableResult
    func deleteMarked() async -> Bool {
        await delete(ids: scopedMarks)
    }

    /// Deletes a subset of the marks and leaves the rest marked.
    ///
    /// The selected sheet deletes what it lists, which may be fewer than
    /// every mark.
    ///
    /// One system dialog. Then each group's kept photo takes what its deleted
    /// copies had (06b §2) — **after** the delete went through, so a Don't
    /// Allow changes nothing at all (PhotoKit's atomicity across the dialog is
    /// unmeasured; this is the order the user chose for that case). Then the
    /// banner says where the photos went.
    func delete(ids: Set<String>) async -> Bool {
        guard !isDeleting else { return false }
        // Files and server copies first, through the sources' confirmation;
        // the Photos part follows once they are done (FS-19.04 §2).
        let files = sourceSide.members.filter { ids.contains($0.key) }
        if !files.isEmpty {
            return await requestSourceDeletion(files, then: ids.subtracting(files.keys))
        }
        let assets = ids.compactMap { assetsById[$0] }
        guard !assets.isEmpty else {
            // Marks on photos Photos no longer returns: say so, never a silent no-op.
            if !ids.isEmpty {
                notice = DuplicateNotice(
                    title: String(localized: "Nothing to Delete", comment: "Duplicates: the marked photos are not Photos assets"),
                    message: String(localized: "The marked photos aren't in your Photos library any more, so nothing was deleted.",
                                    comment: "Duplicates: the marked photos are not Photos assets")
                )
            }
            return false
        }
        isDeleting = true
        defer { isDeleting = false }
        let affected = groups.filter { !$0.memberIds.isDisjoint(with: ids) }
        await loadAllTraits(affected)
        // Stars are read before the delete: a deleted copy's rating is gone
        // from Photos once it sits in Recently Deleted.
        let ratings = await dependencies.photoMarks.ratings(for: affected.flatMap(\.memberIds))
        let plans = DuplicateInheritance.plan(groups: affected, deleting: ids, traits: traits, ratings: ratings)
        // Captions and keywords too, read live before the copies go (iOS 27).
        let captionChanges = await captionKeywordChanges(for: plans)
        let donors = Dictionary(uniqueKeysWithValues: assets.map { ($0.localIdentifier, $0) })
        let keepers = Dictionary(uniqueKeysWithValues: plans.compactMap { plan in
            assetsById[plan.keeperId].map { (plan.keeperId, $0) }
        })
        // What actually goes: only marks that are Photos assets (a mark with
        // no asset stays in the library and in its group), less what the
        // server check keeps.
        var deleted = Set(assets.map(\.localIdentifier))
        var keptNotice: DuplicateNotice?
        do {
            try await photoLibrary.deleteAssetsCheckingServer(assets)
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return false
        } catch let kept as PhotoDeletionGate.Kept {
            // The rest was deleted; those on a server that didn't answer stay.
            deleted.formIntersection(kept.outcome.deletable)
            keptNotice = DuplicateNotice(
                title: String(localized: "Some Photos Weren't Deleted", comment: "Duplicates: the server check kept some photos"),
                message: kept.errorDescription ?? ""
            )
            if deleted.isEmpty {
                notice = keptNotice
                return false
            }
        } catch {
            notice = DuplicateNotice(
                title: assets.count == 1
                    ? String(localized: "Couldn't Delete 1 Photo", comment: "Duplicates: the system delete failed")
                    : String(localized: "Couldn't Delete \(assets.count) Photos", comment: "Duplicates: the system delete failed"),
                message: error.localizedDescription + " "
                    + String(localized: "Nothing was deleted; your selection is kept.", comment: "Duplicates: after a failed delete")
            )
            return false
        }
        let goingMembers = groups.flatMap(\.members).filter { deleted.contains($0.assetId) }
        // A frame the index never read has no size: say nothing rather than
        // a number that is too low.
        let bytes = goingMembers.contains { $0.fileSize == nil } ? 0 : goingMembers.reduce(0) { $0 + ($1.fileSize ?? 0) }
        didDelete(ids: deleted)
        recordFreed(bytes)
        if let keptNotice { notice = keptNotice }
        let missedAlbums = await inherit(plans, keepers: keepers, donors: donors)
        var missedDetails = await DuplicateInheritance.applyRatings(plans, marks: dependencies.photoMarks)
        missedDetails.formUnion(captionChanges.unread)
        if let service = dependencies.captionKeywords, !captionChanges.changes.isEmpty {
            // The keeper's caption was read before the system dialog: one the
            // user changed meanwhile is not overwritten.
            let snapshot = captionChanges.keepers
            let ids = Array(captionChanges.changes.keys)
            let now = await Task.detached(priority: .userInitiated) { service.read(ids: ids) }.value
            let current = captionChanges.changes.filter { now[$0.key] == snapshot[$0.key] }
            missedDetails.formUnion(Set(captionChanges.changes.keys).subtracting(current.keys))
            missedDetails.formUnion(await DuplicateInheritance.applyCaptionKeywords(current) {
                try await service.apply($0, recount: false)
            })
        }
        showDeletedBanner(count: deleted.count, bytes: bytes, missedAlbums: missedAlbums, missedDetails: missedDetails.count)
        if let service = dependencies.captionKeywords, !captionChanges.changes.isEmpty {
            // The keyword vocabulary recount waits until the banner is up.
            Task { _ = await service.keywordCatalog(true) }
        }
        deleteSuccessCount += 1
        return true
    }

    /// Each kept photo's caption and keyword change from its deleted copies
    /// (06b §2), read live from Photos off the main actor, a page of 1,000 at
    /// a time. `keepers` is what each keeper held when read; `unread` the
    /// keepers whose own text or a copy's could not be read (limited access,
    /// shared) — no change is made for an unread keeper, and both count on
    /// the banner. Empty below iOS 27.
    private func captionKeywordChanges(
        for plans: [DuplicateInheritance]
    ) async -> (changes: [String: CaptionKeywordChange], keepers: [String: CaptionKeywords], unread: Set<String>) {
        guard let service = dependencies.captionKeywords, !plans.isEmpty else { return ([:], [:], []) }
        let ids = plans.flatMap { [$0.keeperId] + $0.donorIds }
        let live = await Task.detached(priority: .userInitiated) {
            stride(from: 0, to: ids.count, by: 1_000).reduce(into: [String: CaptionKeywords]()) { result, start in
                result.merge(service.read(ids: Array(ids[start..<min(start + 1_000, ids.count)]))) { $1 }
            }
        }.value
        var changes: [String: CaptionKeywordChange] = [:]
        var keepers: [String: CaptionKeywords] = [:]
        var unread: Set<String> = []
        for plan in plans {
            guard let keeper = live[plan.keeperId] else { unread.insert(plan.keeperId); continue }
            if plan.donorIds.contains(where: { live[$0] == nil }) { unread.insert(plan.keeperId) }
            let change = DuplicateInheritance.captionKeywordChange(
                keeper: keeper, donors: plan.donorIds.compactMap { live[$0] })
            if !change.isEmpty {
                changes[plan.keeperId] = change
                keepers[plan.keeperId] = keeper
            }
        }
        return (changes, keepers, unread)
    }

    /// Writes the plans in one change block; returns how many photos' albums
    /// could not be updated (an album outside a limited selection, a refusal).
    private func inherit(
        _ plans: [DuplicateInheritance],
        keepers: [String: PHAsset],
        donors: [String: PHAsset]
    ) async -> Int {
        let work = plans.filter { !$0.isEmpty && keepers[$0.keeperId] != nil }
        guard !work.isEmpty else { return 0 }
        var missed = 0
        var writes: [(PHAsset, DuplicateInheritance, CLLocation?, Date?, [PHAssetCollection])] = []
        // Facts read now, not when the cards appeared: the user may have
        // changed a favorite or an album in Photos since.
        let fresh = Dictionary(uniqueKeysWithValues: PhotoLibraryService.fetchAssets(ids: work.map(\.keeperId)).map { ($0.localIdentifier, $0) })
        for plan in work {
            guard let keeper = fresh[plan.keeperId] ?? keepers[plan.keeperId] else { continue }
            var plan = plan
            if keeper.isFavorite { plan.favorite = false }
            let givers = plan.donorIds.compactMap { donors[$0] }
            let location = keeper.location == nil ? givers.compactMap(\.location).first : nil
            let earliest = plan.takesEarliestDate ? givers.compactMap(\.creationDate).min() : nil
            let date = earliest.flatMap { $0 < (keeper.creationDate ?? .distantFuture) ? $0 : nil }
            let found = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: plan.albumIds, options: nil)
            var albums: [PHAssetCollection] = []
            found.enumerateObjects { album, _, _ in albums.append(album) }
            if albums.count < plan.albumIds.count { missed += 1 }
            writes.append((keeper, plan, location, date, albums))
        }
        // One block per keeper: an album the app may no longer edit must not
        // sink every other keeper's favorite and location with it.
        var written: [(PHAsset, DuplicateInheritance, CLLocation?, Date?, [PHAssetCollection])] = []
        for write in writes {
            let (keeper, plan, location, date, albums) = write
            do {
                var refused = false
                try await PHPhotoLibrary.shared().performChanges {
                    if plan.favorite || location != nil || date != nil {
                        let request = PHAssetChangeRequest(for: keeper)
                        if plan.favorite { request.isFavorite = true }
                        if let location { request.location = location }
                        if let date { request.creationDate = date }
                    }
                    for album in albums {
                        if let request = PHAssetCollectionChangeRequest(for: album) {
                            request.addAssets([keeper] as NSArray)
                        } else {
                            refused = true
                        }
                    }
                }
                if refused, albums.count == plan.albumIds.count { missed += 1 }
                written.append(write)
            } catch {
                missed += 1
            }
        }
        writes = written
        for (keeper, plan, location, date, _) in writes {
            let id = keeper.localIdentifier
            if plan.favorite { try? dependencies.metadataStore.updateFavorite(assetId: id, isFavorite: true) }
            if let location {
                try? dependencies.metadataStore.updateLocation(
                    assetIds: [id], latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            }
            if let date { try? dependencies.metadataStore.updateCreationDate(assetIds: [id], date: date) }
            traits[id] = nil
            traitsRequested.remove(id)
        }
        return missed
    }

    /// Bytes deleted from Duplicates today, for "All reviewed · 1.4 GB freed
    /// today" (06b §3). Kept per calendar day in user defaults.
    var freedToday: Int {
        let stored = UserDefaults.standard.dictionary(forKey: SettingsKeys.duplicateFreedToday)
        guard stored?["day"] as? String == Self.today else { return 0 }
        return stored?["bytes"] as? Int ?? 0
    }

    private func recordFreed(_ bytes: Int) {
        UserDefaults.standard.set(["day": Self.today, "bytes": freedToday + bytes], forKey: SettingsKeys.duplicateFreedToday)
    }

    private static var today: String {
        Date().formatted(.iso8601.year().month().day())
    }

    /// "37 photos moved to Recently Deleted · 210 MB freed · kept for 30
    /// days" + Open Photos (06b §3). No Undo: an app cannot read Recently
    /// Deleted back.
    private func showDeletedBanner(count: Int, bytes: Int, missedAlbums: Int, missedDetails: Int = 0) {
        let size = Self.byteFormatter.string(fromByteCount: Int64(bytes))
        var text = count == 1
            ? String(localized: "1 photo moved to Recently Deleted", comment: "Duplicates: banner after deleting")
            : String(localized: "\(count) photos moved to Recently Deleted", comment: "Duplicates: banner after deleting")
        if bytes > 0 {
            text += "\n" + String(localized: "\(size) freed · kept for 30 days", comment: "Duplicates: banner after deleting, space and how long Photos keeps them")
        }
        if missedAlbums > 0 {
            text += "\n" + (missedAlbums == 1
                ? String(localized: "1 kept photo couldn't take its copies' albums or favorite",
                         comment: "Duplicates: banner, inheritance could not be written for one kept photo")
                : String(localized: "\(missedAlbums) kept photos couldn't take their copies' albums or favorite",
                         comment: "Duplicates: banner, inheritance could not be written for several kept photos"))
        }
        if missedDetails > 0 {
            // The stars, caption or keywords lived only on the deleted copy:
            // say so, the banner must not promise more than happened (06b §2).
            text += "\n" + (missedDetails == 1
                ? String(localized: "1 kept photo couldn't take its copies' rating, caption or keywords",
                         comment: "Duplicates: banner, the inherited star rating, caption or keywords could not be written for one kept photo")
                : String(localized: "\(missedDetails) kept photos couldn't take their copies' rating, caption or keywords",
                         comment: "Duplicates: banner, the inherited star rating, caption or keywords could not be written for several kept photos"))
        }
        lastDeleteSummary = text.replacingOccurrences(of: "\n", with: " · ")
        dependencies.showDuplicatesDeleted(text)
    }

    /// The last delete's summary, for a screen with no app banner (the Mac
    /// shows it in its footer).
    private(set) var lastDeleteSummary: String?

    /// Sizes on this screen ("1.8 MB"), file-style.
    static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// Prunes photos that are gone — deleted here or from Compare — from the
    /// rows, the hash cache and the groups, so the screen updates at once.
    func didDelete(ids: Set<String>) {
        let idList = Array(ids)
        try? dependencies.metadataStore.deleteAssets(ids: idList)
        try? dependencies.perceptualHashStore.delete(assetIds: idList)
        try? dependencies.perceptualHashStore.removeFromGroups(assetIds: idList)
        for id in ids {
            assetsById.removeValue(forKey: id)
        }
        groups = groups.compactMap { group in
            let remaining = group.members.filter { !ids.contains($0.assetId) }
            return remaining.count > 1
                ? DuplicateGroup(members: remaining, kind: group.kind, sourceSet: DuplicateSourceSet.detect(remaining))
                : nil
        }
        session.forget(ids)
        UserDefaults.standard.set(groups.count, forKey: SettingsKeys.duplicateGroupCount)
        UserDefaults.standard.set(totalFreeBytes, forKey: SettingsKeys.duplicateFreeBytes)
    }
}

extension DuplicateInheritance {
    /// Gives each kept photo the rating it inherits (06b §2), through the same
    /// store as a rating the user sets — Photos on iOS 27, the pending queue
    /// below it — in **one** write. Returns how many kept photos did not get
    /// their stars (a failed write, a shared-library photo), for the banner.
    @MainActor
    static func applyRatings(_ plans: [DuplicateInheritance], marks: PhotoMarks) async -> Set<String> {
        var ratings: [String: Int] = [:]
        for plan in plans { if let rating = plan.rating { ratings[plan.keeperId] = rating } }
        guard !ratings.isEmpty else { return [] }
        return await marks.setRatings(ratings)
    }
}

// MARK: - Sources (FS-19.04 §4)

extension DuplicatesModel {
    /// A group of a file or server source, or one photo's identical copies
    /// in one source — not Photos Library's.
    func isSourceGroup(_ group: DuplicateGroup) -> Bool {
        sourceSide.sourceOfGroup[group.id] != nil
    }

    func isInSourceFilter(_ group: DuplicateGroup) -> Bool {
        guard let sourceFilter else { return true }
        return sourceSide.sourceId(ofGroup: group.id) == sourceFilter
    }

    /// The popup shows once a second source has groups or copies.
    var showsSourcePopup: Bool { sourceSide.sources.count > 1 }

    var sourceOptions: [DuplicateSourceOption] { sourceSide.sources }

    /// "All Sources", or the chosen source's name.
    var sourceFilterTitle: String {
        sourceFilter.flatMap(sourceSide.sourceName) ?? DuplicateSourceQueries.allSources
    }

    /// The line over a card outside Photos Library: "2 identical copies of
    /// DSC04512.ARW · both on T7 RAW Archive", or the source's name. Photos
    /// Library's groups carry none.
    func sourceTitle(of group: DuplicateGroup) -> String? {
        if let title = sourceSide.titles[group.id] { return title }
        guard let id = sourceSide.sourceOfGroup[group.id] else { return nil }
        return sourceSide.sourceName(id)
    }

    /// Every member is a file of an Exact copies group: what is marked goes
    /// to the Trash (a server copy is only hidden).
    func goesToTrash(_ group: DuplicateGroup) -> Bool {
        group.members.allSatisfy { sourceSide.members[$0.assetId]?.copy?.kind == "file" }
    }

    /// Some marks are files or server copies: their Delete goes through
    /// the sources' confirmation, not only Recently Deleted.
    var marksReachSources: Bool {
        scopedMarks.contains { sourceSide.members[$0] != nil }
    }

    /// The photo a member stands for — a copy's photo, a source member's
    /// photo — for its thumbnail and facts.
    func photoId(ofMember id: String) -> String {
        sourceSide.members[id]?.photoId ?? id
    }

    /// Asks to delete `files` (members of source groups) through the
    /// sources: the targets are read again with each volume's Trash, the
    /// screen shows the ShotDex confirmation, and `photos` — Photos
    /// Library's marks of the same Delete — follow once the files are done.
    func requestSourceDeletion(_ files: [String: DuplicateFileMember], then photos: Set<String>) async -> Bool {
        // One at a time: busy from the request until the run is done or cancelled.
        guard sourceDeletionRequest == nil, pendingSourceDeletion == nil else { return false }
        isDeleting = true
        let queries = dependencies.sourceDeletion.makeQueries()
        let ordered = files.sorted { $0.key < $1.key }
        let read = await Task.detached(priority: .userInitiated) { () -> Result<[[DeletionTarget]], Error> in
            Result {
                let all = try queries.copies(photoIds: Array(Set(ordered.map(\.value.photoId))))
                return ordered.compactMap { _, member in
                    let here = (all[member.photoId] ?? []).filter { $0.sourceId == member.sourceId }
                    if let copy = member.copy { return here.first { $0.copyId == copy.copyId }.map { [$0] } }
                    return here.isEmpty ? nil : here
                }
            }
        }.value
        let targets: [[DeletionTarget]]
        switch read {
        case .success(let found): targets = found
        case .failure(let error):
            isDeleting = false
            notice = DuplicateNotice(
                title: String(localized: "Couldn't Delete Photos", comment: "Deletion through sources: a file stayed"),
                message: error.localizedDescription + " "
                    + String(localized: "Nothing was deleted; your selection is kept.", comment: "Duplicates: after a failed delete"))
            return false
        }
        guard !targets.isEmpty else {
            isDeleting = false
            notice = DuplicateNotice(
                title: String(localized: "Nothing to Delete", comment: "Duplicates: the marked photos are not Photos assets"),
                message: String(localized: "The marked files are no longer in their sources, so nothing was deleted.",
                                comment: "Duplicates: the marked files or server copies are gone already"))
            return false
        }
        var request = DeletionTargetQueries.Request(
            photoIds: Array(Set(targets.compactMap(\.first?.photoId))), targets: targets, photosOnly: [],
            plan: MixedDeletionPlan(photos: targets.map { $0.map(\.destination) }, selection: .photos))
        #if os(macOS)
        request.plan.trashName = MixedDeletionPlan.macTrashName
        #endif
        pendingSourceDeletion = (files, photos)
        sourceDeletionRequest = request
        return false
    }

    /// The files' part ran: the members whose copy went leave their groups
    /// and their marks; each kept file takes the stars, flag and keywords of
    /// its deleted copies (AC-60), into the database and its sidecar; then
    /// the Photos part of the same Delete, if any, behind the system dialog.
    func sourceDeletionFinished(_ summary: DeletionService.Summary) async {
        guard let pending = pendingSourceDeletion else { return }
        pendingSourceDeletion = nil
        defer { isDeleting = false }
        let members = pending.members
        let plans = DuplicateFileMergePlan.plans(groups: groups, deleting: Set(members.keys), members: sourceSide.members) { self.keeper(of: $0) }
        let all = sourceSide.members
        let database = dependencies.database
        let queries = DuplicateSourceQueries(database: database)
        let gone = await Task.detached(priority: .userInitiated) { (try? queries.goneMembers(members)) ?? [] }.value
        let merges = plans.map { ($0.keeperPhotoId, $0.donorPhotoIds(gone: gone, members: all)) }.filter { !$1.isEmpty }
        if !merges.isEmpty {
            let now = Int(Date().timeIntervalSince1970)
            let written = await Task.detached(priority: .userInitiated) { () -> Bool in
                do {
                    try database.writer.write { db -> Void in
                        for (keeper, donors) in merges { try FileMerge.inherit(db, keeper: keeper, from: donors, at: now) }
                    }
                    return true
                } catch {
                    return false
                }
            }.value
            if written {
                await dependencies.sidecarQueue.schedule(merges.map(\.0))
                await dependencies.photoMarks.reload()
            } else {
                notice = DuplicateNotice(
                    title: String(localized: "Couldn't Merge Details", comment: "Duplicates: the kept file did not take its copies' stars, flag and keywords"),
                    message: String(localized: "The files were deleted, but the kept photos didn't get the stars, flags and keywords of their copies.",
                                    comment: "Duplicates: FileMerge failed after a delete"))
            }
        }
        session.setMarked(Array(gone), false)
        if !gone.isEmpty { deleteSuccessCount += 1 }
        isDeleting = false
        loadCache()
        // A file the Trash refused stops the rest: the Photos part waits
        // for the user to try again (the failure alert said what stayed).
        if !pending.photos.isEmpty, summary.failure == nil { _ = await delete(ids: pending.photos) }
    }

    /// Cancel in the sources' dialog: nothing ran, the marks stay.
    func sourceDeletionCancelled() {
        pendingSourceDeletion = nil
        isDeleting = false
    }
}
