import Foundation
import os

/// Owns the Statistics dashboard: the user's chart specs, their computed
/// data (each chart scoped by its own date range), and the edit operations
/// that persist changes. All aggregate queries run off the main thread.
@MainActor
@Observable
final class StatisticsModel {
    private let baseQueries: StatisticsQueries
    private let chartStore: ChartStore
    private let sourceStore: SourceStore

    /// The Source popup (FS-19.04 §5, AC-71): a passing filter of the screen,
    /// never written into a chart. Nil is All Sources — each photo counted
    /// once however many copies it has.
    var sourceId: String? {
        didSet {
            guard sourceId != oldValue else { return }
            // The last source's sentences must not stand under the new one.
            insights = .loading
            reload(reloadCharts: false)
            loadInsights()
        }
    }

    /// What the popup offers, Photos Library first. The popup shows only once
    /// there is more than one: a Photos-only library reads as before.
    private(set) var sources: [SourceChoice] = []

    var showsSourcePopup: Bool { sources.count > 1 }

    /// What a drill opens in the Library: the card's filter under the source
    /// the popup names (nil keeps All Sources), so the grid holds the photos
    /// the card counted.
    func libraryFilter(_ criteria: FilterCriteria) -> FilterCriteria {
        var filter = criteria
        filter.sourceId = sourceId
        return filter
    }

    var sourceTitle: String {
        sourceId.flatMap { id in sources.first { $0.id == id }?.name } ?? DuplicateSourceQueries.allSources
    }

    private var statisticsQueries: StatisticsQueries {
        var queries = baseQueries
        queries.sourceId = sourceId
        return queries
    }

    /// The dashboard's charts, in display order.
    private(set) var charts: [ChartSpec] = []
    /// Computed points per chart id (empty until first load completes).
    private(set) var results: [String: [ChartDatum]] = [:]
    /// Total indexed items (all time) — drives the "no indexed photos" empty
    /// state; the dashboard has no global scope, so this is unscoped.
    private(set) var totalPhotos = 0
    /// Oldest capture date in the index — bounds each chart's custom range picker.
    private(set) var earliestDate: Date?
    private(set) var isLoading = false
    /// True once the initial load (charts + data) has finished at least once.
    private(set) var hasLoaded = false

    /// The Insights card (FS-07.02), computed on its own task so the charts
    /// never wait for it — and it never waits for them.
    private(set) var insights: InsightsLoad = .loading
    private var insightsTask: Task<Void, Never>?

    enum InsightsLoad: Equatable {
        /// Before the first result; a reload keeps the last result on screen.
        case loading
        case loaded(InsightsCardState)
        /// The queries threw: "Couldn't compute insights." + Try Again.
        case failed
    }

    nonisolated private static let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "statistics")

    init(dependencies: AppDependencies) {
        self.baseQueries = dependencies.statisticsQueries
        self.chartStore = dependencies.chartStore
        self.sourceStore = SourceStore(database: dependencies.database)
    }

    /// Re-reads the sources; a chosen source that is gone falls back to All
    /// Sources rather than counting a source that is not there.
    func refreshSources() {
        sources = (try? sourceStore.choices()) ?? []
        if let sourceId, !sources.contains(where: { $0.id == sourceId }) { self.sourceId = nil }
    }

    /// Loads the chart list (seeding defaults on first ever run) and then every
    /// chart's data, each within its own scope.
    func load() {
        refreshSources()
        reload(reloadCharts: true)
        loadInsights()
    }

    /// Recomputes the Insights card, cancelling a run still in flight so a
    /// slow earlier one can never land after a newer one.
    func loadInsights() {
        insightsTask?.cancel()
        let statisticsQueries = self.statisticsQueries
        #if DEBUG
        // UI driver: shows the failure state, which no real library produces on demand.
        let forcesFailure = ProcessInfo.processInfo.arguments.contains("-ShotDexFailInsights")
        #else
        let forcesFailure = false
        #endif
        insightsTask = Task.detached(priority: .userInitiated) { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            let result: InsightsLoad
            do {
                if forcesFailure { throw CancellationError() }
                let inputs = try statisticsQueries.insightInputs()
                let indexedRows = try statisticsQueries.totalPhotos(scope: .allTime)
                result = .loaded(InsightSelector.cardState(indexedRows: indexedRows, inputs: inputs))
            } catch {
                result = .failed
            }
            let elapsed = clock.now - start
            let milliseconds = Int(Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15)
            Self.log.log("insights computed in \(milliseconds, privacy: .public)ms")
            guard !Task.isCancelled else { return }
            await self?.applyInsights(result)
        }
    }

    private func applyInsights(_ result: InsightsLoad) {
        insights = result
    }

    /// Bumped by every pass: a pass for an earlier Source choice that lands
    /// late is dropped, so the numbers always match the popup.
    @ObservationIgnored private var generation = 0

    private func reload(reloadCharts: Bool) {
        generation &+= 1
        let generation = self.generation
        isLoading = true
        let statisticsQueries = self.statisticsQueries
        let chartStore = self.chartStore
        let baseQueries = self.baseQueries
        let knownCharts = self.charts
        let seededGeneration = Self.seededGeneration(in: .standard)

        Task.detached(priority: .userInitiated) { [weak self] in
            // Resolve the spec list, seeding what this install has not had.
            var hasSeeded = false
            let charts: [ChartSpec]
            if reloadCharts {
                if let loaded = try? chartStore.loadCharts(seededGeneration: seededGeneration) {
                    charts = loaded.charts.map(\.spec)
                    hasSeeded = loaded.seededGeneration > seededGeneration
                } else {
                    charts = []
                }
            } else {
                charts = knownCharts
            }

            // Aggregate every chart within its own scope.
            var results: [String: [ChartDatum]] = [:]
            for spec in charts {
                results[spec.id] = (try? statisticsQueries.chartData(for: spec, scope: spec.scope)) ?? []
            }
            // Unfiltered: a source with nothing in it must not swap the
            // dashboard (and its Source popup) for "No Indexed Photos".
            let total = (try? baseQueries.totalPhotos(scope: .allTime)) ?? 0
            let earliest = try? statisticsQueries.earliestCreationDate()

            await self?.apply(
                charts: charts, results: results, total: total,
                earliest: earliest, hasSeeded: hasSeeded, generation: generation
            )
        }
    }

    private func apply(
        charts: [ChartSpec],
        results: [String: [ChartDatum]],
        total: Int,
        earliest: Date?,
        hasSeeded: Bool,
        generation: Int
    ) {
        guard generation == self.generation else { return }
        self.charts = charts
        self.results = results
        self.totalPhotos = total
        self.earliestDate = earliest
        if hasSeeded {
            UserDefaults.standard.set(true, forKey: SettingsKeys.hasSeededStatCharts)
            UserDefaults.standard.set(true, forKey: SettingsKeys.hasSeededStatChartsV2)
        }
        self.isLoading = false
        self.hasLoaded = true
    }

    /// Which seed generation this install has been through (see
    /// `ChartStore.loadCharts(seededGeneration:)`): the v2 flag means the six,
    /// the original flag alone the old two, neither a fresh install.
    nonisolated static func seededGeneration(in defaults: UserDefaults) -> Int {
        if defaults.bool(forKey: SettingsKeys.hasSeededStatChartsV2) { return 2 }
        if defaults.bool(forKey: SettingsKeys.hasSeededStatCharts) { return 1 }
        return 0
    }

    // MARK: Editing

    /// Appends a new chart at the end and reloads its data.
    func addChart(_ spec: ChartSpec) {
        try? chartStore.upsert(StatChart(spec: spec, position: charts.count))
        reload(reloadCharts: true)
    }

    /// Replaces an existing chart in place (keeping its position) and reloads.
    func updateChart(_ spec: ChartSpec) {
        let position = charts.firstIndex { $0.id == spec.id } ?? charts.count
        try? chartStore.upsert(StatChart(spec: spec, position: position))
        reload(reloadCharts: true)
    }

    func deleteChart(id: String) {
        try? chartStore.delete(id: id)
        results[id] = nil
        charts.removeAll { $0.id == id }
        try? chartStore.updatePositions(charts.map(\.id))
    }

    func deleteCharts(at offsets: IndexSet) {
        let ids = offsets.map { charts[$0].id }
        for id in ids { try? chartStore.delete(id: id) }
        charts.remove(atOffsets: offsets)
        for id in ids { results[id] = nil }
        try? chartStore.updatePositions(charts.map(\.id))
    }

    /// Reorders charts in place and persists the new positions.
    func moveCharts(from offsets: IndexSet, to destination: Int) {
        charts.move(fromOffsets: offsets, toOffset: destination)
        try? chartStore.updatePositions(charts.map(\.id))
    }
}
