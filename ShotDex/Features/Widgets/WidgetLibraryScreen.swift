import SwiftUI

/// Utilities › Widgets.
struct WidgetLibraryDestination: Hashable {}

/// The editor of one saved widget.
struct WidgetEditorDestination: Hashable, Identifiable {
    let id: String
    /// Just made with a Photo on it: the editor opens on the photo picker.
    var picksPhoto = false
}

/// The widgets the user has made (FS-08.04 §2, boards `*_WidgetLibrary`).
///
/// One row per widget, each with settings of its own. Which one a placed
/// widget shows is answered on the Home Screen, in Edit Widget — iOS lets no
/// app place or choose one — so the steps for that are on this screen too.
struct WidgetLibraryScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.theme) private var theme
    @Environment(\.isInShellFrame) private var isInShellFrame
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    @State private var isChoosingParts = false
    /// Made in the sheet, opened once the sheet is gone.
    @State private var created: WidgetEditorDestination?
    @State private var opened: WidgetEditorDestination?
    /// The widget being renamed; nil means no alert.
    @State private var renaming: PhotoWidgetDesign?
    @State private var draftName = ""
    /// The widget Delete was tapped on, while the alert asks.
    @State private var deleting: PhotoWidgetDesign?
    @State private var contents: [String: WidgetFaceContent] = [:]

    private var store: PhotoWidgetSettingsStore { dependencies.photoWidgetSettings }
    private var title: String { String(localized: "Widgets", comment: "Title of the list of widgets the user made") }

    var body: some View {
        List {
            Section {
                ForEach(store.designs) { design in
                    NavigationLink(value: WidgetEditorDestination(id: design.id)) {
                        row(for: design)
                    }
                    .listRowInsets(EdgeInsets(
                        top: AppTheme.Spacing.sm, leading: AppTheme.Spacing.lg,
                        bottom: AppTheme.Spacing.sm, trailing: AppTheme.Spacing.lg
                    ))
                    .swipeActions(edge: .trailing) { deleteButton(design) }
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") {
                            draftName = design.name
                            renaming = design
                        }
                        Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicateDesign(id: design.id) }
                        deleteButton(design)
                    }
                }
                .onMove { store.moveDesigns(fromOffsets: $0, toOffset: $1) }
            }
            Section {
                step(1, Text("Touch and hold the Home Screen, tap Edit, then Add Widget, and choose ShotDex.", comment: "Widgets: step 1 of putting a widget on the Home Screen. Edit and Add Widget are iOS's own words"))
                step(2, Text("Add it once for each widget you want to show.", comment: "Widgets: step 2 of putting a widget on the Home Screen"))
                step(3, Text("Touch and hold each one, tap Edit Widget, and choose a widget from this list.", comment: "Widgets: step 3 of putting a widget on the Home Screen. Edit Widget is iOS's own words"))
            } header: {
                ListSectionHeader(Text("Put on the Home Screen", comment: "Widgets: header over the steps for placing a widget"))
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, AppTheme.Spacing.sm, for: .scrollContent)
        .widgetEditorColumn()
        .themedList()
        .navigationTitle(isInShellFrame ? "" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isInShellFrame {
                ToolbarItem(placement: .topBarLeading) {
                    ShellToolbarTitle(title: title, subtitle: "")
                        .padding(.horizontal, AppTheme.Spacing.sm)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { isChoosingParts = true } label: {
                    Label { Text("New Widget", comment: "Title of the sheet that makes a widget") } icon: { Image(systemName: "plus") }
                }
                // Monochrome like every chrome glyph (DESIGN.md §10.6).
                .tint(.primary)
            }
        }
        .formSheet(isPresented: $isChoosingParts, onDismiss: {
            opened = created
            created = nil
        }) {
            NewWidgetSheet { parts in
                created = WidgetEditorDestination(id: store.addDesign(parts: parts).id, picksPhoto: parts.contains(.photo))
            }
        }
        .navigationDestination(item: $opened) { destination in
            PhotoWidgetSettingsScreen(designId: destination.id, picksPhotoAtFirst: destination.picksPhoto)
        }
        .alert(
            Text("Rename Widget", comment: "Alert title: give a saved widget another name"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { design in
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { store.renameDesign(id: design.id, to: draftName) }
                .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert(
            Text("Delete Widget?", comment: "Alert title: delete a saved widget"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { design in
            Button("Delete", role: .destructive) { store.removeDesign(id: design.id) }
            Button("Cancel", role: .cancel) {}
        } message: { design in
            if let next = store.designs.first(where: { $0.id != design.id }) {
                Text("If “\(design.name)” is on your Home Screen, “\(next.name)” will show there instead. You can’t undo this.", comment: "Alert message: deleting a saved widget; the arguments are its name and the name of the one shown in its place")
            }
        }
        // Loaded again whenever what a face draws may have changed: settings,
        // the photos copied for it, and coming back to the app.
        .task(id: ContentKey(designs: store.designs, rendering: store.renderingDesignIds, isActive: scenePhase == .active)) {
            for design in store.designs {
                let content = await WidgetFaceContent.load(for: design)
                guard !Task.isCancelled else { return }
                contents[design.id] = content
            }
        }
        .onDisappear { store.saveNow() }
    }

    private struct ContentKey: Equatable {
        let designs: [PhotoWidgetDesign]
        let rendering: Set<String>
        let isActive: Bool
    }

    private func row(for design: PhotoWidgetDesign) -> some View {
        HStack(spacing: AppTheme.Spacing.md) {
            WidgetFaceThumbnail(
                settings: design.settings,
                content: contents[design.id] ?? WidgetFaceContent(),
                width: isInShellFrame ? Self.frameThumbnailWidth : Self.thumbnailWidth
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(design.name)
                    .font(.body)
                    .foregroundStyle(theme.textPrimary)
                if let summary = design.partsSummary {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    private static let thumbnailWidth: CGFloat = 120
    private static let frameThumbnailWidth: CGFloat = 140

    /// Not offered for the last one: a placed widget has to have something to
    /// show.
    @ViewBuilder
    private func deleteButton(_ design: PhotoWidgetDesign) -> some View {
        if store.designs.count > 1 {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = design }
        }
    }

    private func step(_ number: Int, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.lg) {
            Text(number, format: .number)
                .font(theme.label(.subheadline))
                .foregroundStyle(theme.textSecondary)
            text
                .font(.subheadline)
                .foregroundStyle(theme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}
