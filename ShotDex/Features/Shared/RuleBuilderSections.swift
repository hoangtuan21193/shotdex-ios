import SwiftUI

/// The shared rule-builder body: a match-mode picker plus a grow-as-you-go
/// list of conditions (each a `SmartAlbumRuleRow`), with a live match-count
/// footer. Rendered as `Section`s, so the parent embeds it inside its own
/// `List`. Used by both the smart-album editor (`SmartAlbumEditorSheet`) and
/// the Library advanced search (`AdvancedSearchSheet`) so the two stay in sync.
struct RuleBuilderSections: View {
    @Environment(\.theme) private var theme
    @Binding var query: SmartAlbumQuery
    let brands: [String]
    let bodies: [String]
    let lenses: [String]
    var places: [String] = []
    /// Live count of matching photos; nil hides the footer.
    var matchCount: Int?
    /// False when the host shows the count itself — the smart album sheet's
    /// bottom bar (FS-06.08 §3c D3) — so the Conditions footer has none.
    var showsMatchCountFooter = true
    /// Which sections to draw. A wide sheet puts the scope (media type and
    /// match mode) in one column and the conditions in the other.
    var parts: Parts = .all
    /// Absent in previews and tests; then the Keyword field suggests nothing.
    @Environment(AppDependencies.self) private var dependencies: AppDependencies?
    @State private var keywords: [String] = []
    @State private var sources: [(value: String, label: String)] = []
    @State private var servers: [(value: String, label: String)] = []
    /// Server sources by id → their connection, for the Folder row.
    @State private var serverConnections: [String: String] = [:]
    /// Hosts the Folder row's browser; without one the row is not offered.
    @Environment(SourceFolderPicker.self) private var folderPicker: SourceFolderPicker?

    /// Rows on screen without enough to compile — dropped on Save.
    private var incompleteCount: Int {
        visibleRuleBindings.filter { !$0.wrappedValue.isValid }.count
    }

    /// An Original condition while the check has photos left.
    private var uncheckedOriginals: Bool {
        guard query.usesOriginal, let check = dependencies?.originalPresenceCheck else { return false }
        return check.progress.checked < check.progress.total
    }

    /// Photo-vs-video as a scope control instead of a condition row. Backed by a
    /// single `.mediaType` rule so it compiles through the same SQL builder as
    /// everything else; "All" simply removes it.
    private var mediaKind: Binding<MediaKind?> {
        Binding(
            get: {
                query.rules
                    .first { $0.field == .mediaType && $0.op == .isExactly }
                    .flatMap { MediaKind(rawValue: $0.text) }
            },
            set: { kind in
                query.rules.removeAll { $0.field == .mediaType && $0.op == .isExactly }
                guard let kind else { return }
                query.rules.insert(
                    SmartAlbumRule(field: .mediaType, op: .isExactly, text: kind.rawValue),
                    at: 0
                )
            }
        )
    }

    /// Editable bindings for the conditions shown as rows.
    private var visibleRuleBindings: [Binding<SmartAlbumRule>] {
        Array($query.rules).filter { $0.wrappedValue.field != .mediaType }
    }

    /// The connection's browser in choose-folder mode, opened at the
    /// condition's folder; the answer is kept from the source's root.
    private func chooseFolder(for rule: SmartAlbumRule) {
        guard let dependencies, let connectionId = serverConnections[rule.text],
              let server = try? dependencies.fileServers.fetch(id: connectionId) else { return }
        let session = ServerBrowseSession(server: server, client: RemoteFileClientFactory.make(
            for: server, password: dependencies.fileServers.password(for: server.id) ?? ""
        ))
        let start = SourceFolderPath.absolute(rule.folder, root: server.folder)
        let picker = ServerBrowserModel(session: session, start: start, mode: .chooseFolder) { folder in
            ServerFolderModel(
                session: session, folder: folder, cache: dependencies.serverThumbnails,
                downloads: dependencies.serverDownloads,
                existingAssetIds: { PhotoKitAssetCreator.existingAssetIds($0) }
            )
        }
        folderPicker?.pick = .init(ruleId: rule.id, root: server.folder, route: FolderPickerRoute(model: picker))
    }

    enum Parts {
        case all, scope, conditions
        /// Media Type and Match as labelled rows, no sections — the iPad
        /// editor's Mac-style form puts them under Name (board
        /// `IP_SmartAlbumEditor`, row 22i8).
        case labelledScope
    }

    /// The label column of the labelled rows; the host's Name row uses it too.
    static let labelWidth: CGFloat = 118
    /// Media Type's three segments and Match's two, at the board's widths
    /// (`IP_SmartAlbumEditor`): Match leaves room for its caption beside it.
    static let mediaTypeSegmentedWidth: CGFloat = 328
    static let matchSegmentedWidth: CGFloat = 218

    var body: some View {
        switch parts {
        case .all:
            scopeSections
            conditionsSection
        case .scope: scopeSections
        case .conditions: conditionsSection
        case .labelledScope: labelledScopeRows
        }
    }

    /// One row of the labelled form: the label right-aligned in its column,
    /// the control after it. The control carries the name for VoiceOver.
    static func labelledRow<Content: View>(_ label: Text, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.md) {
            label
                .foregroundStyle(.secondary)
                .frame(width: labelWidth, alignment: .trailing)
                .accessibilityHidden(true)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var labelledScopeRows: some View {
        Self.labelledRow(Text("Media Type")) {
            Picker("Media Type", selection: mediaKind) {
                Text("All").tag(MediaKind?.none)
                ForEach(MediaKind.allCases) { kind in
                    Text(kind.displayName).tag(MediaKind?.some(kind))
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: Self.mediaTypeSegmentedWidth)
        }
        Self.labelledRow(Text("Match")) {
            if query.conditionCount(excluding: []) > 1 {
                HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.md) {
                    Picker("Match", selection: $query.matchMode) {
                        Text("All").tag(RuleMatchMode.all)
                        Text("Any").tag(RuleMatchMode.any)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: Self.matchSegmentedWidth)
                    Text(query.matchMode == .all
                        ? "Photos must match every condition below."
                        : "Photos must match at least one condition below.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                // The row's label is hidden from VoiceOver: name it here.
                Text("Match the following condition")
                    .accessibilityLabel("Match")
                    .accessibilityValue(Text("Match the following condition"))
            }
        }
        if query.matchMode == .any, mediaKind.wrappedValue != nil {
            Self.labelledRow(Text(verbatim: "")) {
                Text("Counts as one of the conditions, so it widens the match rather than narrowing it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var scopeSections: some View {
        Section {
            Picker("Media Type", selection: mediaKind) {
                Text("All").tag(MediaKind?.none)
                ForEach(MediaKind.allCases) { kind in
                    Text(kind.displayName).tag(MediaKind?.some(kind))
                }
            }
            .pickerStyle(.segmented)
        } header: {
            ListSectionHeader(Text("Media Type"))
        } footer: {
            if query.matchMode == .any, mediaKind.wrappedValue != nil {
                Text("Counts as one of the conditions, so it widens the match rather than narrowing it.")
            }
        }

        Section {
            // One condition has nothing to join: Photos says "Match the
            // following condition" and offers no all / any (FS-06.08 §3c D1).
            // The media type counts — it is a condition in the SQL.
            if query.conditionCount(excluding: []) > 1 {
                Picker("Match", selection: $query.matchMode) {
                    Text("All").tag(RuleMatchMode.all)
                    Text("Any").tag(RuleMatchMode.any)
                }
                .pickerStyle(.segmented)
                Text(query.matchMode == .all
                    ? "Photos must match every condition below."
                    : "Photos must match at least one condition below.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Match the following condition")
                    .accessibilityAddTraits(.isStaticText)
            }
        }
    }

    private var conditionsSection: some View {
        Section {
            // The media-type rule has its own control above, so it is filtered
            // out of the rows rather than skipped inside the `ForEach` — swipe
            // offsets have to line up with what is actually on screen.
            ForEach(visibleRuleBindings, id: \.wrappedValue.id) { $rule in
                SmartAlbumRuleRow(
                    rule: $rule,
                    brands: brands,
                    bodies: bodies,
                    lenses: lenses,
                    places: places,
                    keywords: keywords,
                    sources: sources,
                    servers: servers,
                    folderSources: folderPicker == nil ? [] : Set(serverConnections.keys),
                    onChooseFolder: { chooseFolder(for: rule) },
                    onAddBelow: { query.insertRule(after: rule.id) },
                    onDelete: { query.rules.removeAll { $0.id == rule.id } }
                )
            }
            .onDelete { offsets in
                let deleted = Set(offsets.map { visibleRuleBindings[$0].wrappedValue.id })
                query.rules.removeAll { deleted.contains($0.id) }
            }

            // Nested groups are built on the Mac (FS-06.08 §2b): shown whole
            // here, kept on Save, and removable.
            ForEach(query.groups) { group in
                HStack {
                    Text(group.displaySummary())
                        .font(.subheadline)
                    Spacer(minLength: 8)
                    Button(role: .destructive) {
                        query.groups.removeAll { $0.id == group.id }
                    } label: {
                        Image(systemName: "minus.circle.fill").font(.title3).foregroundStyle(theme.danger)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete condition")
                }
            }

            Button {
                query.rules.append(SmartAlbumRule())
            } label: {
                Label("Add Condition", systemImage: "plus.circle.fill")
            }
        } header: {
            ListSectionHeader(Text("Conditions"))
        } footer: {
            if showsMatchCountFooter, let matchCount {
                // Unchecked photos match neither value (FS-06.10 §3): the
                // count grows as the check goes on. Two keys, so the count
                // keeps its plural forms.
                // A half-filled row is dropped on Save; say so rather than
                // lose the NAS condition without a word (UX review).
                (incompleteCount > 0 ? Text("\(incompleteCount) incomplete condition won’t be saved.") + Text(" ") : Text(""))
                + Text("Matches \(matchCount) photo.")
                    + (uncheckedOriginals ? Text(" ") + Text("Photos not checked yet aren’t counted.") : Text(""))
            }
        }
        .task {
            if let database = dependencies?.database {
                // A server is not a place a photo lives here; it is a question
                // asked of a Photos item — Also on Server (FS-19.07 §7).
                let choices = (try? SourceStore(database: database).ruleChoices()) ?? .init()
                sources = choices.sources.map { ($0.id, $0.name) }
                servers = choices.servers.map { ($0.id, $0.name) }
                serverConnections = choices.connections
            }
        }
        .task {
            // The Keyword field's suggestions, from the same catalog as the
            // Add Keyword field (FS-02.07 §7).
            guard ExtendedMetadataSupport.isAvailable, let cache = dependencies?.filterSuggestions else { return }
            keywords = await cache.load().keywords.map(\.keyword)
        }
    }
}

/// The Folder row's browser (FS-19.07 §7), presented by the sheet that
/// hosts the rule builder: a sheet attached inside the builder's `List`
/// section is copied onto every row, and presenting one took the whole
/// editor down with it.
@MainActor
@Observable
final class SourceFolderPicker {
    struct Pick: Identifiable {
        let id = UUID()
        let ruleId: UUID
        /// The source's root on the server — the connection's Folder.
        let root: String
        let route: FolderPickerRoute
    }

    var pick: Pick?
}

extension View {
    /// Presents `picker`'s browser over this view and writes the chosen
    /// folder into the condition, relative to the source's root.
    func sourceFolderPicker(_ picker: SourceFolderPicker, query: Binding<SmartAlbumQuery>) -> some View {
        environment(picker)
            .sheet(item: Binding(get: { picker.pick }, set: { picker.pick = $0 })) { pick in
                NavigationStack {
                    ServerBrowserScreen(model: pick.route.model) { chosen in
                        if let folder = SourceFolderPath.relative(chosen: chosen, root: pick.root),
                           let index = query.wrappedValue.rules.firstIndex(where: { $0.id == pick.ruleId }) {
                            query.wrappedValue.rules[index].folder = folder.isEmpty ? nil : folder
                        }
                        picker.pick = nil
                    }
                }
                .onDisappear { Task { await pick.route.model.session.close() } }
            }
    }
}
