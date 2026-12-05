import Charts
import SwiftUI

/// The chart body for a spec (no surrounding `Section`), reused by both the
/// dashboard card and the editor's live preview. Tapping a categorical/binned
/// row drills into a filtered Library via `onDrill` (nil disables drilling).
struct ChartContentView: View {
    let spec: ChartSpec
    let data: [ChartDatum]
    var isLoading: Bool = false
    var onDrill: ((FilterCriteria) -> Void)?

    private var known: [ChartDatum] { data.filter { !$0.isUnknown } }
    private var knownTotal: Double { known.reduce(0) { $0 + $1.value } }

    var body: some View {
        if isLoading && data.isEmpty {
            ProgressView().frame(maxWidth: .infinity)
        } else if known.isEmpty && spec.kind != .kpi {
            Text("No data for this range.")
                .foregroundStyle(.secondary)
        } else {
            switch spec.kind {
            case .kpi: kpiBody
            case .bar: spec.dimension?.axisKind == .cyclic ? AnyView(cyclicBody) : AnyView(barBody)
            case .donut: donutBody
            case .line: spec.cardStyle == .columns ? AnyView(columnsOverTimeBody) : AnyView(lineBody)
            }
        }
    }

    // MARK: KPI

    @ViewBuilder
    private var kpiBody: some View {
        if let datum = known.first {
            let value = ChartValueFormatter.string(datum.value, metric: spec.metric)
            drillButton(key: datum.drillKey) {
                VStack(alignment: .leading, spacing: 2) {
                    // A readout (DESIGN.md §2a).
                    Text(value)
                        .font(DarkroomTheme.figure(.largeTitle))
                        .foregroundStyle(Color(.label))
                        // Mono runs wider than the old rounded face.
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if spec.dimension != nil {
                        Text(datum.label)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("No data for this range.").foregroundStyle(.secondary)
        }
    }

    // MARK: Bar

    private var barBody: some View {
        let largest = known.map(\.value).max()
        return VStack(alignment: .leading, spacing: 8) {
            Chart(known) { datum in
                BarMark(
                    x: .value("Value", datum.value),
                    y: .value("Category", datum.label)
                )
                .foregroundStyle(datum.value == largest ? ChartPalette.emphasis : ChartPalette.quiet)
                .cornerRadius(4)
            }
            .chartYAxis(.hidden)
            .chartXAxis { valueAxisMarks(isHorizontal: true) }
            .countScale(countDomain, axis: .horizontal)
            .frame(height: CGFloat(known.count) * 28 + 20)
            .padding(.vertical, 4)
            .accessibilityLabel("\(spec.title) bar chart")

            drillRows
        }
    }

    // MARK: Hour / weekday

    /// Every hour or weekday as an upright column in clock order — the axis
    /// is the point, so no bucket is dropped, sorted or listed below.
    private var cyclicBody: some View {
        let largest = known.map(\.value).max()
        let isHours = spec.dimension == .hourOfDay
        return Chart(known) { datum in
            BarMark(
                x: .value("Bucket", datum.label),
                y: .value("Value", datum.value)
            )
            .foregroundStyle(datum.value == largest && datum.value > 0 ? ChartPalette.emphasis : ChartPalette.quiet)
            .cornerRadius(2)
        }
        .chartXAxis {
            AxisMarks(values: isHours ? known.map(\.label).enumerated().filter { $0.offset % 6 == 0 }.map(\.element) : known.map(\.label)) {
                AxisValueLabel()
                    .font(DarkroomTheme.label(.caption2))
            }
        }
        .chartYAxis { valueAxisMarks(position: .leading) }
        .countScale(countDomain, axis: .vertical)
        .frame(height: 160)
        .padding(.vertical, 4)
        .accessibilityLabel("\(spec.title) column chart")
    }

    // MARK: Donut

    private var donutBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart(known) { datum in
                SectorMark(
                    angle: .value("Value", datum.value),
                    innerRadius: .ratio(0.68),
                    angularInset: 1.5
                )
                .foregroundStyle(by: .value("Category", datum.label))
                .cornerRadius(3)
            }
            .chartForegroundStyleScale(range: ChartPalette.range(count: known.count))
            .chartLegend(.hidden)
            // The whole a count's slices add up to, in the ring's hole
            // (board PH_Statistics). An average has no whole to show.
            .chartBackground { proxy in
                GeometryReader { geometry in
                    if spec.metric.aggregation == .count, let plot = proxy.plotFrame {
                        let frame = geometry[plot]
                        VStack(spacing: 2) {
                            Text("Total", comment: "Statistics: caption in the middle of a donut chart, over the count of all its slices")
                                .font(DarkroomTheme.label(.caption2))
                                .tracking(DarkroomTheme.labelTracking)
                                .textCase(.uppercase)
                                .foregroundStyle(.secondary)
                            Text(ChartValueFormatter.string(knownTotal, metric: spec.metric))
                                .font(DarkroomTheme.figure(.title3))
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                        .frame(maxWidth: frame.width * 0.55)
                        .position(x: frame.midX, y: frame.midY)
                        .accessibilityHidden(true)
                    }
                }
            }
            .frame(height: 220)
            .padding(.vertical, 4)
            .accessibilityLabel("\(spec.title) donut chart")

            drillRows
        }
    }

    // MARK: Line

    private var lineBody: some View {
        Chart(known) { datum in
            LineMark(
                x: .value("Period", datum.label),
                y: .value("Value", datum.value)
            )
            .foregroundStyle(by: .value("Series", datum.series ?? spec.title))
        }
        .chartForegroundStyleScale(range: ChartPalette.range(count: Set(known.compactMap(\.series)).count))
        .chartLegend(known.contains { $0.series != nil } ? .visible : .hidden)
        // Every period labelled overlaps past four or five; label a spread
        // of them, so ten months read "2025-12 … 2026-09" and not "202…".
        .chartXAxis {
            let periods = Self.axisPeriods(known.map(\.label), maxLabels: 4)
            AxisMarks(values: periods) { value in
                AxisGridLine()
                // The end labels hang inwards; centred on the plot's edge
                // they are cut to "202…".
                let period = value.as(String.self)
                AxisValueLabel(anchor: period == periods.first && periods.count > 1
                    ? .topLeading
                    : period == periods.last && periods.count > 1 ? .topTrailing : .top)
                    .font(DarkroomTheme.label(.caption2))
            }
        }
        .chartYAxis { valueAxisMarks() }
        .countScale(countDomain, axis: .vertical)
        .frame(height: 200)
        .padding(.vertical, 4)
        .accessibilityLabel("\(spec.title) line chart")
    }

    /// A chart over time drawn as columns (the card's Columns · Line switch,
    /// FS-21 AC-56): one column per period, stacked by series, on the same
    /// axis labels as the line.
    /// One series follows the palette's rule (FS-07.01b): every column
    /// quiet, the largest in the full accent.
    private var columnsOverTimeBody: some View {
        let hasSeries = known.contains { $0.series != nil }
        let largest = known.map(\.value).max()
        return Chart(known) { datum in
            if hasSeries {
                BarMark(
                    x: .value("Period", datum.label),
                    y: .value("Value", datum.value)
                )
                .foregroundStyle(by: .value("Series", datum.series ?? spec.title))
                .cornerRadius(2)
            } else {
                BarMark(
                    x: .value("Period", datum.label),
                    y: .value("Value", datum.value)
                )
                .foregroundStyle(datum.value == largest ? ChartPalette.emphasis : ChartPalette.quiet)
                .cornerRadius(2)
            }
        }
        .chartForegroundStyleScale(range: ChartPalette.range(count: Set(known.compactMap(\.series)).count))
        .chartLegend(hasSeries ? .visible : .hidden)
        .chartXAxis {
            let periods = Self.axisPeriods(known.map(\.label), maxLabels: 4)
            AxisMarks(values: periods) { value in
                let period = value.as(String.self)
                AxisValueLabel(anchor: period == periods.first && periods.count > 1
                    ? .topLeading
                    : period == periods.last && periods.count > 1 ? .topTrailing : .top)
                    .font(DarkroomTheme.label(.caption2))
            }
        }
        .chartYAxis { valueAxisMarks() }
        .countScale(countDomain, axis: .vertical)
        .frame(height: 200)
        .padding(.vertical, 4)
        .accessibilityLabel("\(spec.title) column chart")
    }

    /// The value axis. A count is a whole number of photos, so its ticks
    /// are too — Charts' automatic ticks put "0.5" and "1.5" under a chart
    /// whose largest bar is 2. Averages and sums keep the automatic ticks.
    /// On a horizontal axis the last tick sits on the plot's trailing edge,
    /// where a centred label is dropped; it hangs inwards instead.
    private func valueAxisMarks(position: AxisMarkPosition = .automatic, isHorizontal: Bool = false) -> some AxisContent {
        let ticks = countTicks
        let values: AxisMarkValues = ticks.map { AxisMarkValues.stride(by: $0.count > 1 ? $0[1] : 1) } ?? .automatic
        return AxisMarks(position: position, values: values) { value in
            AxisGridLine()
            AxisTick()
            if isHorizontal, let ticks, let last = ticks.last, ticks.count > 1, value.as(Double.self) == last {
                // Axis figures are readouts (DESIGN.md §2a).
                AxisValueLabel(anchor: .topTrailing)
                    .font(DarkroomTheme.label(.caption2))
            } else {
                AxisValueLabel()
                    .font(DarkroomTheme.label(.caption2))
            }
        }
    }

    /// Whole-number ticks from 0 past the largest count, or nil when the
    /// metric is not a count.
    private var countTicks: [Double]? {
        guard spec.metric.aggregation == .count else { return nil }
        return Self.countTicks(largest: largestPlotted)
    }

    /// The tallest mark the chart draws: a stacked column is the sum of
    /// its series, every other mark one datum.
    private var largestPlotted: Double {
        let isStacked = spec.kind == .line && spec.cardStyle == .columns && known.contains { $0.series != nil }
        guard isStacked else { return known.map(\.value).max() ?? 0 }
        return Dictionary(grouping: known, by: \.label).values.map { $0.reduce(0) { $0 + $1.value } }.max() ?? 0
    }

    /// The value scale for a count: 0 to the last tick, so the ticks and
    /// the plot end together.
    private var countDomain: ClosedRange<Double>? {
        countTicks.flatMap { ticks in ticks.last.map { 0...$0 } }
    }

    static func countTicks(largest: Double) -> [Double] {
        let step = countTickStep(largest: largest)
        let end = max(step, (largest / step).rounded(.up) * step)
        return Array(stride(from: 0, through: end, by: step))
    }

    /// A whole-number tick step — 1, 2 or 5 times a power of ten — that
    /// puts at most five ticks under `largest`.
    static func countTickStep(largest: Double) -> Double {
        guard largest > 4 else { return 1 }
        let raw = largest / 4
        let magnitude = pow(10, (log10(raw)).rounded(.down))
        let nice = [1.0, 2, 5, 10].first { $0 * magnitude >= raw } ?? 10
        return nice * magnitude
    }

    /// At most `maxLabels` of the distinct periods, evenly spaced, first and
    /// last included.
    static func axisPeriods(_ labels: [String], maxLabels: Int) -> [String] {
        let periods = Array(Set(labels)).sorted()
        guard periods.count > maxLabels, maxLabels > 1 else { return periods }
        let step = Double(periods.count - 1) / Double(maxLabels - 1)
        return (0..<maxLabels).map { periods[Int((Double($0) * step).rounded())] }
    }

    // MARK: Drill helpers (bar / donut rows)

    @ViewBuilder
    private var drillRows: some View {
        ForEach(Array(known.enumerated()), id: \.element.id) { index, datum in
            drillButton(key: datum.drillKey) {
                HStack {
                    if spec.kind == .donut {
                        Circle()
                            .fill(ChartPalette.color(at: index))
                            .frame(width: 10, height: 10)
                    }
                    // A body + lens pair often starts with the same body twice
                    // over (a phone's modules); one line would cut both to the
                    // same "iPhone 13 Pro · iPhone 13 Pro…".
                    Text(datum.label)
                        .font(.subheadline)
                        .foregroundStyle(Color(.label))
                        .lineLimit(spec.dimension == .cameraLensPair ? 2 : 1)
                    Spacer()
                    // The count and its share are readouts (DESIGN.md §2a).
                    Text(ChartValueFormatter.string(datum.value, metric: spec.metric))
                        .darkroomValue(.subheadline)
                    if spec.metric.aggregation == .count, knownTotal > 0 {
                        Text(String(format: "%.0f%%", datum.value / knownTotal * 100))
                            .darkroomValue(.footnote)
                            .lineLimit(1)
                            .fixedSize()
                            // A column at the default size; grows with Dynamic Type.
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                }
            }
        }
    }

    /// Wraps content in a drill button when the bucket maps to a Library
    /// filter; otherwise renders it plainly (temporal buckets, "Unknown").
    @ViewBuilder
    private func drillButton<Content: View>(key: String?, @ViewBuilder content: () -> Content) -> some View {
        let criteria = key.flatMap { spec.dimension?.drillCriteria(key: $0) }
        if let criteria, let onDrill {
            Button { onDrill(criteria) } label: { content() }
                .buttonStyle(.plain)
        } else {
            content()
        }
    }
}

/// One dashboard chart as a single `List` row: a title/menu header, the chart
/// body, and an "Unknown" footnote when metadata is missing. A row (not a
/// Section) so the parent `ForEach` can drag-reorder and swipe-delete it.
struct ChartCard: View {
    let spec: ChartSpec
    let data: [ChartDatum]
    let isLoading: Bool
    var onEdit: () -> Void
    var onDuplicate: () -> Void
    var onDelete: () -> Void
    /// Opens the Library with a bar's filter, under the Source popup's choice.
    var onDrill: (FilterCriteria) -> Void
    /// Redraws the chart as the other of its two looks (Donut · Bars,
    /// Columns · Line), saved with it.
    var onRestyle: ((ChartCardStyle) -> Void)?

    private var unknownCount: Int { data.first { $0.isUnknown }.map { Int($0.value) } ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ChartContentView(spec: spec, data: data, isLoading: isLoading, onDrill: onDrill)
            if unknownCount > 0 {
                Text("\(unknownCount) photos without this info.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .darkroomPanel()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                // The card's name in the section-label face (DESIGN.md §2a):
                // a caption over a readout, not a second page title.
                Text(spec.title)
                    .font(DarkroomTheme.label())
                    .tracking(DarkroomTheme.labelTracking)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    // The user's own title as typed, not spelled out in capitals.
                    .accessibilityLabel(Text(verbatim: spec.title))
                    .accessibilityAddTraits(.isHeader)
                Text(spec.scope.title)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            if let style = spec.cardStyle, let onRestyle {
                styleSwitch(current: style, onRestyle)
            }
            Menu {
                Button("Edit", systemImage: "pencil", action: onEdit)
                Button("Duplicate", systemImage: "plus.square.on.square", action: onDuplicate)
                Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .tint(.primary)
            .accessibilityLabel("\(spec.title) options")
        }
    }

    /// Donut · Bars or Columns · Line on the card itself, as the boards draw
    /// it: the same data read another way is a glance, not a trip to the
    /// editor.
    private func styleSwitch(current: ChartCardStyle, _ onRestyle: @escaping (ChartCardStyle) -> Void) -> some View {
        Picker(
            "Chart style",
            selection: Binding(get: { current }, set: { onRestyle($0) })
        ) {
            ForEach(spec.cardStyles, id: \.self) { style in
                Label(style.title, systemImage: style.systemImage)
                    .labelStyle(.iconOnly)
                    // An image segment can read as the symbol's name.
                    .accessibilityLabel(style.title)
                    .tag(style)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }
}

private extension View {
    /// Pins a chart's value scale to a count's whole-number domain; nil
    /// leaves Charts' automatic scale.
    @ViewBuilder
    func countScale(_ domain: ClosedRange<Double>?, axis: Axis) -> some View {
        if let domain {
            switch axis {
            case .horizontal: chartXScale(domain: domain)
            case .vertical: chartYScale(domain: domain)
            }
        } else {
            self
        }
    }
}
