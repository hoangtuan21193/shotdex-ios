import Foundation
import Testing
@testable import ShotDex

/// The Donut · Bars switch on a Statistics card (DUO_LOOP 13b): offered only
/// where both kinds draw the same data, and a switch changes the kind alone.
struct ChartKindSwitchTests {
    @Test func countedCategoricalChartsSwitchBothWays() throws {
        let donut = ChartSpec(title: "Top Camera", kind: .donut, dimension: .cameraBody)
        #expect(donut.switchesBetweenDonutAndBars)

        let bars = try #require(donut.switched(to: .bar))
        #expect(bars.kind == .bar)
        #expect(bars.id == donut.id)
        #expect(bars.title == donut.title)
        #expect(bars.dimension == donut.dimension)
        #expect(bars.topN == donut.topN)
        #expect(bars.scope == donut.scope)

        #expect(bars.switched(to: .donut)?.kind == .donut)
    }

    @Test func barsWithNoDonutShapeHaveNoSwitch() {
        // An average has no share to draw.
        let average = ChartSpec(
            title: "Average ISO by lens", kind: .bar, dimension: .lens,
            metric: ChartMetric(aggregation: .average, field: .iso)
        )
        #expect(!average.switchesBetweenDonutAndBars)
        #expect(average.switched(to: .donut) == nil)

        // Binned and cyclic axes are not shares of a whole either.
        #expect(!ChartSpec(title: "ISO", kind: .bar, dimension: .iso).switchesBetweenDonutAndBars)
        #expect(!ChartSpec(title: "Hours", kind: .bar, dimension: .hourOfDay).switchesBetweenDonutAndBars)
    }

    @Test func otherKindsHaveNoSwitch() {
        #expect(!ChartSpec(title: "Total", kind: .kpi, dimension: nil).switchesBetweenDonutAndBars)
        let donut = ChartSpec(title: "Top Lens", kind: .donut, dimension: .lens)
        #expect(donut.switched(to: .line) == nil)
        #expect(donut.switched(to: .kpi) == nil)
    }

    /// FS-21 Q6, AC-56: a chart over time switches Columns · Line on its
    /// card; the look is all that changes, and the Donut · Bars card offers
    /// the same two-way switch through the same API.
    @Test func chartsOverTimeSwitchBetweenColumnsAndLine() throws {
        let line = ChartSpec(title: "Photos per Month", kind: .line, dimension: .dateMonth,
                             seriesSplit: .cameraBody, topN: 3, scope: .last12Months)
        #expect(line.cardStyles == [.columns, .line])
        #expect(line.cardStyle == .line)

        let columns = try #require(line.styled(.columns))
        #expect(columns.cardStyle == .columns)
        #expect(columns.kind == .line)
        #expect(columns.drawsColumns == true)
        #expect(columns.id == line.id && columns.dimension == line.dimension)
        #expect(columns.seriesSplit == line.seriesSplit && columns.scope == line.scope)
        #expect(columns.styled(.line)?.cardStyle == .line)
        #expect(columns.styled(.line)?.drawsColumns == nil)
        // Not one of its two.
        #expect(line.styled(.donut) == nil)
        #expect(line.styled(.bars) == nil)

        let donut = ChartSpec(title: "Top Lens", kind: .donut, dimension: .lens)
        #expect(donut.cardStyles == [.donut, .bars])
        #expect(donut.cardStyle == .donut)
        #expect(donut.styled(.bars)?.kind == .bar)
        #expect(donut.styled(.columns) == nil)

        #expect(ChartSpec(title: "Total", kind: .kpi, dimension: nil).cardStyles.isEmpty)
        #expect(ChartSpec(title: "ISO", kind: .bar, dimension: .iso).cardStyle == nil)
    }

    /// AC-56 "còn sau khi mở lại app": the switched look is saved with the
    /// chart and read back.
    @Test func aSwitchedLookSurvivesTheStore() throws {
        let database = try AppDatabase.makeEmpty()
        let store = ChartStore(database: database)
        let line = ChartSpec(id: "per-month", title: "Photos per Month", kind: .line, dimension: .dateMonth)
        let donut = ChartSpec(id: "top-camera", title: "Top Camera", kind: .donut, dimension: .cameraBody)
        try store.upsert(StatChart(spec: try #require(line.styled(.columns)), position: 0))
        try store.upsert(StatChart(spec: try #require(donut.styled(.bars)), position: 1))

        let loaded = try store.fetchAllOrdered().map(\.spec)
        #expect(loaded.first { $0.id == "per-month" }?.cardStyle == .columns)
        #expect(loaded.first { $0.id == "top-camera" }?.cardStyle == .bars)
    }

    /// Every look the switch can show is named for VoiceOver and drawn.
    @Test func everyStyleIsNamedAndDrawn() {
        for style in ChartCardStyle.allCases {
            #expect(!style.title.isEmpty)
            #expect(!style.systemImage.isEmpty)
        }
    }
}
