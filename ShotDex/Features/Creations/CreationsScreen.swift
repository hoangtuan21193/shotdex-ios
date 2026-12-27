import Photos
import SwiftUI
import UIKit

/// Route to the collages ShotDex has made, pushed from Utilities.
struct CreationsDestination: Hashable {}

/// The collages ShotDex has made, most recently edited first, and each one
/// openable back into the editor that made it.
///
/// The exported photo already sits in the library, so this list is not another
/// way to look at it. It is the only way back to the *recipe*: which photos
/// went in and where the caption sat. Without it a collage you want to change
/// by one photo is a collage you make again from the start.
///
/// Video projects saved by an older version are not listed: nothing opens
/// them any more.
struct CreationsScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(AppNavigation.self) private var navigation

    @State private var creations: [Creation] = []
    @State private var isLoading = true
    @State private var reopening: ReopenRequest?
    /// A brand-new collage, opened on the photos just picked.
    @State private var starting: NewProject?
    @State private var isPickerPresented = false
    /// A creation whose recipe no longer decodes, or whose source photos are
    /// all gone — named in an alert rather than failing silently on tap.
    @State private var unopenableMessage: String?
    /// The photos a new project starts from, wrapped so `fullScreenCover`
    /// has something identifiable to present on.
    private struct NewProject: Identifiable {
        let assets: [PHAsset]
        let id = UUID()
    }

    /// A creation being reopened, with its source assets already fetched.
    private struct ReopenRequest: Identifiable {
        let creation: Creation
        let assets: [PHAsset]
        var id: String { creation.id }
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView().progressTint().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if creations.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .navigationTitle(String(localized: "Collages", comment: "Title of the list of collages this app made"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isPickerPresented = true
                } label: {
                    Image(systemName: "plus")
                }
                .tint(.primary)
                .accessibilityLabel(newLabel)
            }
        }
        .task(id: photoLibrary.assetChangeToken) { load() }
        .fullScreenCover(item: $reopening) { request in
            // The export promises "Opens the new photo when done": it does,
            // from here as from a selection.
            CollageScreen(assets: request.assets, onSaved: { navigation.openPhoto(assetId: $0) }, restoring: request.creation)
        }
        .fullScreenCover(item: $starting) { project in
            CollageScreen(assets: project.assets, onSaved: { navigation.openPhoto(assetId: $0) })
        }
        .sheet(isPresented: $isPickerPresented) {
            VideoMediaPicker(
                selectionLimit: CollageEditorModel.slotRange.upperBound,
                filter: .images
            ) { picks in
                start(with: picks.map(\.assetID))
            }
            .mediaPickerPresentation()
        }
        .alert(
            "Can't Reopen This",
            isPresented: Binding(
                get: { unopenableMessage != nil },
                set: { if !$0 { unopenableMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(unopenableMessage ?? "")
        }
    }

    private var list: some View {
        ScrollView {
            // Columns rather than one very wide row, for the reason the
            // Collections lists use a grid: a wide window gets more content,
            // not a row stretched across it.
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: CreationCardMetrics.minimumWidth), spacing: AppTheme.Spacing.md)],
                alignment: .leading,
                spacing: AppTheme.Spacing.md
            ) {
                ForEach(creations) { creation in
                    Button {
                        reopen(creation)
                    } label: {
                        CreationCard(creation: creation)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        // Named after the list it removes from: the
                        // exported photo stays in the library.
                        Button(role: .destructive) {
                            delete(creation)
                        } label: {
                            Label(
                                String(localized: "Remove from Collages", comment: "Removes a saved collage from the Collages list — the exported photo stays in the library"),
                                systemImage: "trash"
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, AppTheme.Size.screenMargin)
            .padding(.vertical, AppTheme.Spacing.lg)
        }
    }

    private var emptyState: some View {
        ThemeEmptyState {
            Label(String(localized: "No Collages Yet"), systemImage: "square.grid.2x2")
        } description: {
            Text(String(localized: "Collages you export show up here, with the photos and layout that made them — so you can open one again and change it."))
        } actions: {
            Button(newLabel) { isPickerPresented = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
    }

    private var newLabel: String {
        String(localized: "New Collage", comment: "Button that starts a new collage")
    }

    private func start(with ids: [String]) {
        isPickerPresented = false
        guard !ids.isEmpty else { return }
        let found = PhotoLibraryService.fetchAssets(ids: ids)
        guard !found.isEmpty else { return }
        let byId = Dictionary(uniqueKeysWithValues: found.map { ($0.localIdentifier, $0) })
        starting = NewProject(assets: ids.compactMap { byId[$0] })
    }

    private func load() {
        creations = (try? dependencies.creations.fetchOrdered(kind: .collage)) ?? []
        isLoading = false
    }

    /// Fetches the recipe's source photos, then opens the editor on them.
    ///
    /// The sources are fetched rather than stored: a `PHAsset` cannot be
    /// persisted, and an id that no longer resolves means the user deleted
    /// that photo — which has to be said, not silently worked around with a
    /// collage that comes back a photo short.
    private func reopen(_ creation: Creation) {
        let ids = creation.sourceAssetIds
        guard !ids.isEmpty else {
            unopenableMessage = String(
                localized: "This was made by an older version of ShotDex and its settings can't be read. Remove it from the list, or make a new one.",
                comment: "Alert when a saved creation's stored recipe cannot be decoded"
            )
            return
        }
        let found = PhotoLibraryService.fetchAssets(ids: ids)
        guard found.count == ids.count else {
            unopenableMessage = String(
                localized: "Some of the photos this was made from are no longer in your library. Remove it from the list, or start a new one with the photos you still have.",
                comment: "Alert when reopening a creation whose source photos were deleted"
            )
            return
        }
        // Back into the editor in the recipe's own order, not PhotoKit's.
        let byId = Dictionary(uniqueKeysWithValues: found.map { ($0.localIdentifier, $0) })
        reopening = ReopenRequest(
            creation: creation,
            assets: ids.compactMap { byId[$0] }
        )
    }

    /// Removes the row only: this list holds recipes, and the exported photo
    /// stays in the library.
    private func delete(_ creation: Creation) {
        try? dependencies.creations.delete(id: creation.id)
        load()
    }
}

/// One creation: the exported picture, what it is, and when it was last
/// changed.
private struct CreationCard: View {
    @Environment(\.theme) private var theme
    let creation: Creation

    @Environment(PhotoLibraryService.self) private var photoLibrary

    @State private var thumbnail: UIImage?

    /// The date is the title: a column of rows all saying "Collage" says
    /// nothing. No year this year, to leave the row room.
    private var dateLabel: String {
        let date = Date(timeIntervalSince1970: TimeInterval(creation.updatedAt))
        let isThisYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day().hour().minute()
        return date.formatted(isThisYear ? style : style.year())
    }

    private var subtitle: String {
        String(
            localized: "\(creation.sourceAssetIds.count) photos",
            comment: "How many photos a saved collage or video was made from"
        )
    }

    private var accessibilityText: String {
        let kind = String(localized: "Collage", comment: "Kind of thing in the Creations list")
        return "\(kind), \(dateLabel), \(subtitle)"
    }

    var body: some View {
        HStack(spacing: AppTheme.Spacing.md) {
            cover

            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                Text(dateLabel)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            DisclosureChevron()
        }
        .padding(AppTheme.Spacing.md)
        .panelBox()
        .task(id: creation.assetId) { await loadThumbnail() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(Text("Opens in the editor", comment: "VoiceOver hint on a row in the Creations list"))
        .accessibilityAddTraits(.isButton)
    }

    private var cover: some View {
        RoundedRectangle.app(AppTheme.Radius.sm)
            .fill(theme.fill)
            .frame(width: CreationCardMetrics.coverSide, height: CreationCardMetrics.coverSide)
            .overlay {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    // No cover once the export has been deleted from Photos —
                    // the recipe is still here, and that is what the row is
                    // for, so it shows what it is rather than an error.
                    Image(systemName: "square.grid.2x2")
                        .font(.title3)
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
    }

    private func loadThumbnail() async {
        guard let assetId = creation.assetId,
              let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first
        else {
            thumbnail = nil
            return
        }
        let side = CreationCardMetrics.coverSide * ActiveDisplay.scale
        thumbnail = await withCheckedContinuation { continuation in
            var resumed = false
            _ = photoLibrary.requestThumbnail(
                for: asset,
                targetSize: CGSize(width: side, height: side)
            ) { image, delivery in
                guard !resumed, !delivery.isDegraded else { return }
                resumed = true
                continuation.resume(returning: image)
            }
        }
    }
}

enum CreationCardMetrics {
    /// Square cover, the same idea as an album token's well but big enough
    /// that a collage's layout is readable in it.
    static let coverSide: CGFloat = 64
    /// Narrowest a card may be, and so how many columns a window gets. Wider
    /// than a Collections row because this card carries a date and a count on
    /// its second line.
    /// The same breakpoint `StatisticsScreen` uses for "how wide before this
    /// gets its own column" (`DESIGN.md` §10.1c). One number for one
    /// question, rather than a second one that reads like a typo later.
    static let minimumWidth: CGFloat = 320
}
