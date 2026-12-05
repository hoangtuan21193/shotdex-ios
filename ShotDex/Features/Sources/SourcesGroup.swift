import SwiftUI

/// The Sources group at the top of Collections on iPhone and the Duo cover
/// (board `PH_Sources`): every source with its count, Offline for one that
/// is away, and + to add one.
struct SourcesGroup: View {
    @Environment(AppDependencies.self) private var dependencies
    @State private var isAddingSource = false
    /// The card whose Import from Card screen is up (FS-20 §4).
    @State private var openCard: RememberedCard?

    var body: some View {
        let rows = dependencies.sources.rows
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            DarkroomSectionHeader(
                title: Text("Sources", comment: "Collections: the group of places photos come from"),
                count: rows.count
            ) {
                Button { isAddingSource = true } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add a Source", comment: "Collections: + beside Sources"))
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { DarkroomTheme.hairline.frame(height: DarkroomTheme.hairlineWidth).padding(.leading, 52) }
                    rowView(row)
                }
                // A card plugged in shows here within 2 s and opens nothing
                // until tapped (FS-20 AC-19).
                ForEach(dependencies.cards.connectedCards) { card in
                    DarkroomTheme.hairline.frame(height: DarkroomTheme.hairlineWidth).padding(.leading, 52)
                    Button { openCard = card } label: { cardRow(card) }
                        .buttonStyle(.plain)
                }
            }
            .darkroomPanel()
            Text("Photos stay where they are. Nothing is copied or moved. Rename, re-index or remove a source in Settings › Sources.",
                 comment: "Collections: footer under the Sources group")
                .font(.footnote)
                .foregroundStyle(Color(.secondaryLabel))
        }
        .padding(.horizontal)
        .onAppear {
            dependencies.sources.refresh()
            #if DEBUG
            dependencies.cards.seedIfAsked()
            #endif
            dependencies.cards.startWatching()
        }
        .fullScreenCover(item: $openCard) { card in
            // A run keeps its own reader to the end; otherwise the card must be here.
            if let running = dependencies.ingest.models[card.id], running.isRunning {
                IngestScreen(model: running).environment(dependencies)
            } else if let source = dependencies.cards.source(for: card.id) {
                IngestScreen(model: dependencies.ingest.model(for: card, source: source, dependencies: dependencies))
                    .environment(dependencies)
            } else {
                // Pulled out mid-run, and the run has now ended: what it did, and a way out.
                NavigationStack {
                    ContentUnavailableView(String(localized: "\(card.name) isn't connected.", table: IngestCopy.table,
                                                  comment: "Import from Card: the card or camera was pulled out"),
                                           systemImage: "sdcard",
                                           description: Text(verbatim: dependencies.ingest.models[card.id]?.endingMessage ?? ""))
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(String(localized: "Done", table: IngestCopy.table, comment: "Import from Card: close a card that was pulled out")) {
                                    openCard = nil
                                }
                            }
                        }
                }
            }
        }
        // A card or camera pulled out with nothing running: its screen goes
        // with it, back here, instead of a blank cover.
        .onChange(of: openCard.map { dependencies.cards.isConnected($0.id) }) { _, isConnected in
            guard let card = openCard, isConnected == false, dependencies.ingest.models[card.id]?.isRunning != true else { return }
            openCard = nil
        }
        .sheet(isPresented: $isAddingSource) {
            AddSourceSheet()
        }
    }

    /// Board `PH_Sources`: the card's name, and under it what it holds —
    /// how many photos are new once its screen has read it, or how far the
    /// import has got.
    private func cardRow(_ card: RememberedCard) -> some View {
        let model = dependencies.ingest.models[card.id]
        let isCamera = dependencies.cards.isCameraDevice(card.id)
        return HStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: isCamera ? "camera" : "sdcard")
                .frame(width: 24)
                .foregroundStyle(Color(.secondaryLabel))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.name).lineLimit(1)
                Text(cardDetail(model, isCamera: isCamera))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color(.secondaryLabel))
                    .lineLimit(1)
            }
            Spacer(minLength: AppTheme.Spacing.sm)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.tertiaryLabel))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("Import from Card", tableName: IngestCopy.table, comment: "VoiceOver hint of a card's row in Sources"))
    }

    private func cardDetail(_ model: IngestModel?, isCamera: Bool) -> String {
        let kind = isCamera
            ? String(localized: "Camera", table: IngestCopy.table, comment: "Collections: what a camera row is (a camera on the USB cable)")
            : String(localized: "Memory card", table: IngestCopy.table, comment: "Collections: what a card row is")
        guard let model else { return kind }
        if model.isRunning {
            return String(localized: "Importing \(model.progress.fraction.formatted(.percent.precision(.fractionLength(0))))",
                          table: IngestCopy.table, comment: "Collections: a card being imported, with its progress")
        }
        guard model.phase != .loading else { return kind }
        return kind + " · " + String(localized: "\(model.newCount) new photos", table: IngestCopy.table,
                                     comment: "Collections: new photos on a card")
    }

    private func rowView(_ row: SourcesModel.Row) -> some View {
        HStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: SourceRowView.systemImage(row.text.kind))
                .frame(width: 24)
                .foregroundStyle(Color(.secondaryLabel))
                .accessibilityHidden(true)
            Text(row.name)
                .foregroundStyle(row.text.isOffline ? Color(.secondaryLabel) : Color(.label))
                .lineLimit(1)
            Spacer(minLength: AppTheme.Spacing.sm)
            if row.text.isOffline {
                Label(String(localized: "Offline", comment: "Collections: a source that is unplugged or unreachable"), systemImage: "bolt.horizontal.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(.secondaryLabel))
                    .padding(.horizontal, AppTheme.Spacing.sm)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            } else if row.text.holdingSync(dependencies.access.holdsPaidWork).isNotSyncing {
                // FS-27 §5: browsable as ever, nothing new comes in. The row
                // still opens the source; Settings › Sources opens Unlock.
                Label(SourceRowText.notSyncing, systemImage: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(.secondaryLabel))
                    .padding(.horizontal, AppTheme.Spacing.sm)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .accessibilityLabel(Text(verbatim: SourceRowText.notSyncingSpoken))
            } else {
                Text(row.text.count.formatted())
                    .font(DarkroomTheme.label(.subheadline))
                    .foregroundStyle(Color(.secondaryLabel))
            }
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}
