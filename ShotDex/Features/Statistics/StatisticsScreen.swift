import SwiftUI

/// Route to the Statistics dashboard, pushed from Collections › Utilities.
/// Not a tab: gear stats are something a photographer looks at now and then,
/// not every time the app opens.
struct StatisticsDestination: Hashable {}

/// Statistics: a customizable dashboard of charts. Charts are
/// user-defined (type + X-axis dimension + Y-axis metric + condition filter),
/// reorderable and editable; a first-run install is seeded with defaults.
struct StatisticsScreen: View {
    @Environment(\.theme) private var theme
    @Environment(AppDependencies.self) private var dependencies
    @Environment(AppNavigation.self) private var navigation
    @Environment(PhotoLibraryService.self) private var photoLibrary

    /// The library index is still running — the Insights card says its
    /// sentences describe only what has been read so far.
    var isIndexing = false

    @AppStorage(SettingsKeys.showsInsights) private var showsInsights = true

    @State private var model: StatisticsModel?
    @State private var editMode: EditMode = .inactive
    @State private var editorTarget: EditorTarget?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Which editor to present: a brand-new chart or an existing one.
    private enum EditorTarget: Identifiable {
        case new
        case edit(ChartSpec)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let spec): spec.id
            }
        }

        var existing: ChartSpec? {
            switch self {
            case .new: nil
            case .edit(let spec): spec
            }
        }
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Statistics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // iPad: the Source popup in the bar, as on the Mac (board
            // `IP_Statistics`); phones carry it above the cards.
            if Self.sourceInToolbar, let model, model.showsSourcePopup {
                ToolbarItem(placement: .topBarTrailing) {
                    StatisticsSourceMenu(model: model, style: .toolbar)
                }
                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
            }
            // Reorder first, then a spacer, so "+" sits on its own Liquid Glass
            // capsule at the trailing edge instead of sharing one with it.
            ToolbarItem(placement: .topBarTrailing) {
                if !(model?.charts.isEmpty ?? true) {
                    Button {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    } label: {
                        Image(systemName: editMode.isEditing ? "checkmark" : "arrow.up.arrow.down")
                            .font(.callout)
                    }
                    .tint(.primary)
                    .accessibilityLabel(editMode.isEditing ? "Done" : "Reorder charts")
                }
            }
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorTarget = .new
                } label: {
                    Image(systemName: "plus")
                }
                .tint(.primary)
                .accessibilityLabel("Add chart")
            }
        }
        .environment(\.editMode, $editMode)
        .formSheet(item: $editorTarget) { target in
            if let model {
                ChartEditorSheet(
                    existing: target.existing,
                    dependencies: dependencies,
                    earliestDate: model.earliestDate
                ) { spec in
                    switch target {
                    case .new: model.addChart(spec)
                    case .edit: model.updateChart(spec)
                    }
                }
            }
        }
        .task {
            if model == nil {
                model = StatisticsModel(dependencies: dependencies)
            }
            model?.load()
        }
    }

    /// Narrowest a chart card may be: below this a bar chart's labels start
    /// truncating. Three columns are the ceiling — wider than that and a card
    /// is a label at one edge and a number at the other.
    static let minimumCardWidth: CGFloat = 320
    static let maximumColumnCount = 3

    static let cardSpacing: CGFloat = 16

    /// Air below the last card, so the dashboard does not end against the
    /// floating tab bar.
    private static let bottomClearance: CGFloat = 48

    /// Columns that fit `width` at `minimumCardWidth`, clamped to 2...3 —
    /// `usesColumns` already guarantees a regular-width screen, which is
    /// always wide enough for two.
    static func columnCount(forWidth width: CGFloat) -> Int {
        // Both outer margins: with one, 1008–1023pt dealt three cards of
        // 315 (StatisticsLayoutTests).
        let usable = width - cardSpacing * 2
        let fits = Int((usable + cardSpacing) / (minimumCardWidth + cardSpacing))
        return min(maximumColumnCount, max(2, fits))
    }

    /// One column's card in `width` of content: the 16pt margins and gutters
    /// out, the rest shared (FS-21 AC-43: 328 at 1048, under a 1016 Insights).
    static func cardWidth(forWidth width: CGFloat) -> CGFloat {
        let count = CGFloat(columnCount(forWidth: width))
        return (width - cardSpacing * 2 - cardSpacing * (count - 1)) / count
    }

    /// Charts lay out in columns on a wide screen, and in a reorderable list
    /// everywhere else. Edit mode falls back to the list on every size class:
    /// drag-to-reorder and the red delete minus are `List` affordances, and
    /// reordering a grid by eye is worse than reordering a column anyway.
    private var usesColumns: Bool {
        horizontalSizeClass == .regular && !editMode.isEditing
    }

    @ViewBuilder
    private func content(_ model: StatisticsModel) -> some View {
        Group {
            if model.hasLoaded && model.totalPhotos == 0 {
                ThemeEmptyState(
                    "No Indexed Photos",
                    systemImage: "chart.bar.xaxis",
                    description: Text("Statistics appear after your library has been indexed.")
                )
            } else if model.hasLoaded && model.charts.isEmpty {
                noCharts(model)
            } else if usesColumns {
                columns(model)
            } else {
                rows(model)
            }
        }
        .background(theme.page)
    }

    /// Every chart deleted: "No Charts", with the Insights card kept above it
    /// — the card is not a chart, and deleting charts does not hide it.
    private func noCharts(_ model: StatisticsModel) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Self.cardSpacing) {
                    sourceHeader(model)
                        .padding(.horizontal, Self.cardSpacing)
                        .padding(.top, 8)
                    if showsInsightsCard(model) {
                        insightsCard(model, columns: usesColumns ? Self.columnCount(forWidth: proxy.size.width) : 1)
                            .padding(.horizontal, Self.cardSpacing)
                            .padding(.top, 8)
                    }
                    ThemeEmptyState(
                        "No Charts",
                        systemImage: "chart.bar.doc.horizontal",
                        description: Text("Tap + to add a chart to your dashboard.")
                    )
                    .frame(maxHeight: .infinity)
                }
                .frame(minHeight: proxy.size.height)
            }
            .scrollContentBackground(.hidden)
        }
    }

    /// iPad keeps the popup in the bar; everything else (iPhone, the Duo on
    /// either display) above the cards.
    static let sourceInToolbar = UIDevice.current.userInterfaceIdiom == .pad

    /// Phones: the popup, plus the caption while it says All Sources. iPad:
    /// only that caption — the popup is in the bar.
    private func hasSourceHeader(_ model: StatisticsModel) -> Bool {
        model.showsSourcePopup && (!Self.sourceInToolbar || model.sourceId == nil)
    }

    /// The Source popup (phones) and, while it says All Sources, the caption
    /// under it; picking one source hides the caption (FS-19.04 §5, AC-71;
    /// boards `PH_Statistics`, `DI_Statistics`, `DC_Statistics`; iPad
    /// `IP_Statistics` shows only the caption here).
    @ViewBuilder
    private func sourceHeader(_ model: StatisticsModel) -> some View {
        if hasSourceHeader(model) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                if !Self.sourceInToolbar {
                    StatisticsSourceMenu(model: model, style: .pill)
                }
                if model.sourceId == nil {
                    Text(StatisticsQueries.sourceFootnote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A chart bar or an Insights sentence opens the Library with its
    /// filter — under the source the popup names, so the grid holds the
    /// photos the card counted (FS-19.04 §5).
    private func drill(_ model: StatisticsModel, _ criteria: FilterCriteria) {
        navigation.openLibrary(with: model.libraryFilter(criteria))
    }

    private func showsInsightsCard(_ model: StatisticsModel) -> Bool {
        showsInsights && model.insights != .loaded(.hidden)
    }

    private func insightsCard(_ model: StatisticsModel, columns: Int) -> some View {
        InsightsCard(
            state: model.insights,
            isIndexing: isIndexing,
            columns: columns,
            onOpen: { drill(model, $0) },
            onHide: { withAnimation { showsInsights = false } },
            onRetry: { model.loadInsights() },
            onUnknownCameras: { navigation.openSettings(at: .unknownCameras) }
        )
    }

    private func columns(_ model: StatisticsModel) -> some View {
        GeometryReader { proxy in
            let count = Self.columnCount(forWidth: proxy.size.width)
            ScrollView {
                sourceHeader(model)
                    .padding(.horizontal, Self.cardSpacing)
                    .padding(.top, 8)
                // Insights spans the content width above the columns — it is
                // one card, never dealt into a column (FS-07.01 §6).
                if showsInsightsCard(model) {
                    insightsCard(model, columns: count)
                        .padding(.horizontal, Self.cardSpacing)
                        .padding(.top, 8)
                }
                // Independent columns, not a `LazyVGrid`: a grid gives every
                // row the height of its tallest card, so a KPI next to a bar
                // chart leaves a hole the height of the bar chart. Charts are
                // dealt round-robin, which keeps reading order and lets each
                // column close up behind a short card.
                HStack(alignment: .top, spacing: Self.cardSpacing) {
                    ForEach(0..<count, id: \.self) { column in
                        LazyVStack(spacing: Self.cardSpacing) {
                            ForEach(Self.charts(model.charts, inColumn: column, of: count)) { spec in
                                card(spec, model: model)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .padding(.horizontal, Self.cardSpacing)
                .padding(.top, 8)
                floatingChromeSpacer
                Color.clear.frame(height: Self.bottomClearance)
            }
            .scrollContentBackground(.hidden)
        }
    }

    /// The charts dealt to one column, round-robin.
    private static func charts(
        _ charts: [ChartSpec], inColumn column: Int, of count: Int
    ) -> [ChartSpec] {
        charts.enumerated().compactMap { $0.offset % count == column ? $0.element : nil }
    }

    private func rows(_ model: StatisticsModel) -> some View {
        List {
            if hasSourceHeader(model) {
                sourceHeader(model)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 0, trailing: 16))
            }
            // Above the charts and outside their ForEach: it neither drags
            // nor deletes in edit mode.
            if showsInsightsCard(model) {
                insightsCard(model, columns: 1)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            ForEach(model.charts) { spec in
                card(spec, model: model)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    // Empty trailing swipe suppresses the synthesized swipe-to-delete;
                    // onDelete still drives the edit-mode red minus button.
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {}
            }
            .onMove { model.moveCharts(from: $0, to: $1) }
            .onDelete { model.deleteCharts(at: $0) }

            // Air below the last card plus, pre-iOS 26, the custom bar's own
            // height — the list's bottom inset stops at the tab bar, so
            // without this the last chart sits against it.
            floatingChromeSpacer
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
            Color.clear.frame(height: Self.bottomClearance)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func card(_ spec: ChartSpec, model: StatisticsModel) -> some View {
        ChartCard(
            spec: spec,
            data: model.results[spec.id] ?? [],
            isLoading: model.isLoading,
            onEdit: { editorTarget = .edit(spec) },
            onDuplicate: { model.addChart(duplicate(of: spec)) },
            onDelete: { model.deleteChart(id: spec.id) },
            onDrill: { drill(model, $0) },
            onRestyle: { style in
                if let restyled = spec.styled(style) { model.updateChart(restyled) }
            }
        )
    }

    /// Space for the floating chrome (custom bar, pre-iOS 26).
    @ViewBuilder
    private var floatingChromeSpacer: some View {
        if #unavailable(iOS 26.0) {
            Color.clear.frame(height: 60)
        }
    }

    /// A copy of a spec with a fresh id and a "Copy" suffix.
    private func duplicate(of spec: ChartSpec) -> ChartSpec {
        ChartSpec(
            id: UUID().uuidString,
            title: "\(spec.title) Copy",
            kind: spec.kind,
            dimension: spec.dimension,
            metric: spec.metric,
            filter: spec.filter,
            seriesSplit: spec.seriesSplit,
            topN: spec.topN,
            scope: spec.scope
        )
    }
}

#Preview {
    let dependencies = AppDependencies.preview()
    return NavigationStack {
        StatisticsScreen()
    }
    .environment(dependencies)
    .environment(dependencies.photoLibrary)
    .environment(AppNavigation())
}

/// The Statistics Source popup (FS-19.04 §5, AC-71): All Sources counts each
/// photo once; a source counts the photos with a copy there. The Duplicates
/// popup's pill on phones, a bar item on iPad.
struct StatisticsSourceMenu: View {
    @Environment(\.theme) private var theme
    @Bindable var model: StatisticsModel

    enum Style { case pill, toolbar }
    let style: Style

    var body: some View {
        Menu {
            Picker(String(localized: "Source", comment: "Statistics: the Source popup"), selection: $model.sourceId) {
                Text(DuplicateSourceQueries.allSources).tag(String?.none)
                Divider()
                ForEach(model.sources) { source in
                    Text(source.name).tag(Optional(source.id))
                }
            }
        } label: {
            switch style {
            case .pill:
                HStack(spacing: AppTheme.Spacing.xs) {
                    Text(model.sourceTitle)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, AppTheme.Spacing.md)
                .frame(height: DuplicatesSourceMenu.height)
                .background(theme.fill, in: Capsule())
                .minimumHitTarget(drawnHeight: DuplicatesSourceMenu.height)
            case .toolbar:
                // An HStack, not a Label: a bar item drops a Label's title,
                // and the board shows which source is counted.
                HStack(spacing: AppTheme.Spacing.sm) {
                    Image(systemName: AddToCollectionSheet.shotDexAlbumSymbol)
                    Text(model.sourceTitle)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tint(.primary)
        .accessibilityLabel(String(localized: "Source", comment: "VoiceOver: the Statistics Source popup"))
        .accessibilityValue(model.sourceTitle)
        .accessibilityHint(String(localized: "Counts the photos with a copy in one source", comment: "VoiceOver hint: the Statistics Source popup"))
    }
}
