import SwiftUI

/// Creates or edits a smart album with a macOS-Photos-style rule builder: a
/// name, a match mode (all / any), and a list of conditions grown one at a
/// time. Each condition picks a field, an operator (contains / is / greater
/// than / …), and a value. Saving persists a `SmartAlbum` (JSON-encoded
/// `SmartAlbumQuery`) via `SmartAlbumStore`.
struct SmartAlbumEditorSheet: View {
    @Environment(\.theme) private var theme
    /// Non-nil when editing an existing album (reuses its id + createdAt).
    var existing: SmartAlbum?
    let dependencies: AppDependencies
    /// Called after a successful save so the caller can reload.
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var name: String
    @State private var query: SmartAlbumQuery
    @State private var folderPicker = SourceFolderPicker()
    @State private var availableBrands: [String] = []
    @State private var availableBodies: [String] = []
    @State private var availableLenses: [String] = []
    /// Live count of photos the current rules match (nil until first compute).
    @State private var matchCount: Int?
    /// A recount is under way: the last count stays, dimmed (FS-06.08 §3c A2).
    @State private var isCounting = false
    /// The last save failed; the alert offers to try again (§3c A3).
    @State private var saveError: String?
    /// Lowercased names of the *other* smart albums, for the uniqueness check.
    @State private var takenNames: Set<String> = []
    /// Show in Photos App (FS-06.12): the switch as loaded, and as set now.
    @State private var keepsInPhotos = false
    @State private var keptInPhotos = false

    init(
        existing: SmartAlbum?,
        dependencies: AppDependencies,
        initialQuery: SmartAlbumQuery? = nil,
        onSaved: @escaping () -> Void
    ) {
        self.existing = existing
        self.dependencies = dependencies
        self.onSaved = onSaved
        _name = State(initialValue: existing?.name ?? "")
        // New albums open with one blank condition so there is a row to fill;
        // existing albums load their saved rules. `initialQuery` seeds a new
        // album from elsewhere (e.g. "Save as Smart Album" in advanced search).
        var initial = existing?.query ?? initialQuery ?? .empty
        if initial.rules.isEmpty {
            initial.rules = [SmartAlbumRule()]
        }
        _query = State(initialValue: initial)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A non-empty name already used by another smart album (case-insensitive).
    private var isDuplicateName: Bool {
        !trimmedName.isEmpty && takenNames.contains(trimmedName.lowercased())
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !query.isEmpty && !isDuplicateName
    }

    /// The iPad: a 700pt sheet with Mac-style labelled rows — Name, Media
    /// Type, Match — over the conditions (board `IP_SmartAlbumEditor`, row
    /// 22i8). The Duo's inner display and accessibility sizes keep the
    /// grouped columns; the phone its full-height form.
    /// iOS 18 and later: before it the sheet cannot be sized, and the
    /// labelled rows would fold in the 580pt default.
    private var usesLabelledLayout: Bool {
        guard #available(iOS 18.0, *) else { return false }
        return sizeClass == .regular && !isDuoInner && !dynamicTypeSize.isAccessibilitySize
            && UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        NavigationStack {
            Group {
                if usesLabelledLayout {
                    labelledForm
                } else {
                    groupedForm
                }
            }
            .themedList()
            .safeAreaInset(edge: .bottom, spacing: 0) { countBar }
            .navigationTitle(existing == nil ? "New Smart Album" : "Edit Smart Album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton("Cancel") { dismiss() }
                }
                .prefersVerticalBar()
                ToolbarItem(placement: .confirmationAction) {
                    ToolbarConfirmButton("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
                .prefersVerticalBar()
            }
        }
        .modifier(SmartAlbumEditorSizing(isLabelled: usesLabelledLayout))
        .alert(
            String(localized: "Couldn’t Save Smart Album", comment: "Alert title: saving a smart album failed"),
            isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
        ) {
            Button(String(localized: "Try Again", comment: "Alert button: save the smart album again")) {
                saveError = nil
                save()
            }
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
        .sourceFolderPicker(folderPicker, query: $query)
        .task { await prepare() }
        .task(id: query) { await recomputeCount(for: query) }
    }

    /// Name, Media Type and Match as labelled rows on the sheet's ground,
    /// then the conditions and Show in Photos App as cards.
    private var labelledForm: some View {
        Form {
            Section {
                RuleBuilderSections.labelledRow(Text("Name")) {
                    TextField("Smart Album Name", text: $name)
                        .themedTextField()
                        .accessibilityLabel("Name")
                        .accessibilityHint(isDuplicateName ? SmartAlbumStore.NameError.takenMessage(trimmedName) : "")
                        .onChange(of: isDuplicateName) { _, isTaken in
                            if isTaken { announceTakenName() }
                        }
                }
                if isDuplicateName {
                    RuleBuilderSections.labelledRow(Text(verbatim: "")) {
                        Text(SmartAlbumStore.NameError.takenMessage(trimmedName))
                            .font(.footnote)
                            .foregroundStyle(theme.danger)
                    }
                }
                rules(.labelledScope)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: AppTheme.Spacing.sm, leading: 0, bottom: AppTheme.Spacing.sm, trailing: 0))

            rules(.conditions)
            keepInPhotosSection
        }
        .formStyle(.grouped)
    }

    private func announceTakenName() {
        // High priority: a default one is dropped under the echo of the key just typed.
        var message = AttributedString(SmartAlbumStore.NameError.takenMessage(trimmedName))
        message.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(message).post()
    }

    private var groupedForm: some View {
            // Wide: name and scope on a 320pt leading column, the conditions
            // beside them (board `DI_SmartAlbumEditor`).
            AdaptiveFormColumns(leadingWidth: 320) {
                Section {
                    TextField("Smart Album Name", text: $name)
                    // The red line is a footer VoiceOver reaches only by
                    // swiping past the field: say it when it appears.
                    // Read again on focus, whatever the announcement lost to the typing echo.
                    .accessibilityHint(isDuplicateName ? SmartAlbumStore.NameError.takenMessage(trimmedName) : "")
                    .onChange(of: isDuplicateName) { _, isTaken in
                        if isTaken { announceTakenName() }
                    }
                } header: {
                    ListSectionHeader(Text("Name"))
                } footer: {
                    if isDuplicateName {
                        Text(SmartAlbumStore.NameError.takenMessage(trimmedName))
                            .foregroundStyle(theme.danger)
                    }
                }

                rules(.scope)
            } trailing: {
                rules(.conditions)
            } closing: {
                keepInPhotosSection
            }
    }

    /// Show in Photos App — last in one column, under Match in two (FS-06.12 §6).
    /// Needs Full Access: an album of photos ShotDex cannot all see would
    /// not be "exactly these photos".
    private var keepInPhotosSection: some View {
        let isFullAccess = dependencies.photoLibrary.authorizationState == .authorized
        return Section {
            // On without Full Access can still be turned off (UX review).
            Toggle("Show in Photos App", isOn: $keepsInPhotos)
                .disabled(!isFullAccess && !keepsInPhotos)
        } footer: {
            if isFullAccess {
                Text("This album also appears in the Photos app and stays up to date.")
            } else {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                    Text(keepsInPhotos ? "Show in Photos App needs Full Photos Access. The album in Photos isn’t updating." : "Show in Photos App needs Full Photos Access.")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .font(.footnote)
                }
            }
        }
    }

    private func rules(_ parts: RuleBuilderSections.Parts) -> some View {
        RuleBuilderSections(
            query: $query,
            brands: availableBrands,
            bodies: availableBodies,
            lenses: availableLenses,
            matchCount: matchCount,
            showsMatchCountFooter: false,
            parts: parts
        )
    }

    /// Rows on screen without enough to compile — dropped on Save.
    private var incompleteCount: Int {
        query.rules.filter { $0.field != .mediaType && !$0.isValid }.count
    }

    /// An Original condition while the check has photos left.
    private var uncheckedOriginals: Bool {
        guard query.usesOriginal else { return false }
        let check = dependencies.originalPresenceCheck
        return check.progress.checked < check.progress.total
    }

    /// The count, always in view at the bottom of the sheet, as Photos keeps
    /// "N items matched" by its OK button (FS-06.08 §3c D3). While a recount
    /// runs the last number stays, dimmed — never blank.
    private var countBar: some View {
        VStack(spacing: 2) {
            Group {
                if let matchCount {
                    Text(matchCount == 1
                        ? String(localized: "1 photo matches", comment: "Smart album sheet count bar, one photo")
                        : String(localized: "\(matchCount.formatted()) photos match", comment: "Smart album sheet count bar, e.g. 1,284 photos match"))
                } else {
                    Text(String(localized: "Counting…", comment: "Smart album sheet count bar before the first count"))
                        .foregroundStyle(.secondary)
                }
            }
            // Darkroom (DESIGN.md §2a): the match count is a readout.
            .font(theme.label(.subheadline))
            .opacity(isCounting && matchCount != nil ? 0.5 : 1)
            .contentTransition(.numericText())
            ForEach(countNotes, id: \.self) { note in
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, AppTheme.Spacing.sm)
        .frame(minHeight: 48)
        .background(theme.page)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var countNotes: [String] {
        var notes: [String] = []
        // Save is off without a name: say so, or the condition note below
        // reads as the reason (22i8 R2).
        if trimmedName.isEmpty {
            notes.append(String(localized: "Name the album to save it.", comment: "Smart album count bar note: Save is off until the album has a name"))
        }
        if incompleteCount > 0 {
            notes.append(incompleteCount == 1
                ? String(localized: "1 incomplete condition won’t be saved.", comment: "Smart album count bar note")
                : String(localized: "\(incompleteCount) incomplete conditions won’t be saved.", comment: "Smart album count bar note"))
        }
        if uncheckedOriginals {
            notes.append(String(localized: "Photos not checked yet aren’t counted.", comment: "Smart album count bar note: the Original check is still running"))
        }
        return notes
    }

    /// Loads autocomplete suggestion sources and the initial match count.
    @MainActor
    private func prepare() async {
        let suggestionCache = dependencies.filterSuggestions
        let smartAlbumStore = dependencies.smartAlbumStore
        async let suggestionLoad = suggestionCache.load()
        let all = await Task.detached(priority: .utility) {
            (try? smartAlbumStore.fetchAllOrdered()) ?? []
        }.value
        let links = SmartAlbumPhotosAlbumStore(database: dependencies.database)
        let albumId = existing?.id
        let kept = await Task.detached(priority: .utility) {
            // On unless turned off, a new album included (user 2026-11-08).
            albumId.flatMap { try? links.link($0) }?.isEnabled ?? SmartAlbumPhotosAlbumStore.isOnByDefault
        }.value
        let catalog = await suggestionLoad
        guard !Task.isCancelled else { return }
        // The switch as the person left it if they touched it while this loaded.
        if keepsInPhotos == keptInPhotos { keepsInPhotos = kept }
        keptInPhotos = kept
        availableBrands = catalog.brands
        availableBodies = catalog.bodies
        availableLenses = catalog.lenses
        // Names of every *other* album, so renaming to an existing name is
        // blocked while keeping this album's own name valid when editing.
        takenNames = Set(
            all.filter { $0.id != existing?.id }
                .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        )
    }

    /// Recomputes the live match count off the main thread; a `COUNT(*)` over
    /// the compiled rules, after 300ms of quiet, the previous run cancelled.
    /// No valid condition yet counts the whole library — what an album with
    /// no condition would show (FS-06.08 §3c D3). The old number stays up,
    /// dimmed, until the new one lands (A2).
    @MainActor
    private func recomputeCount(for snapshot: SmartAlbumQuery) async {
        isCounting = true
        let queries = dependencies.libraryQueries
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let count = try? await queries.count(matching: snapshot.cleaned)
        guard !Task.isCancelled, query == snapshot else { return }
        if let count { matchCount = count }
        isCounting = false
    }

    private func save() {
        guard canSave else { return }
        // Persist only the compilable rules — blank rows are dropped.
        let cleaned = query.cleaned
        let album = SmartAlbum(
            id: existing?.id ?? UUID().uuidString,
            name: trimmedName,
            query: cleaned,
            createdAt: existing?.createdAt ?? Int(Date().timeIntervalSince1970)
        )
        do {
            try dependencies.smartAlbumStore.upsert(album)
        } catch {
            // Say so and keep the sheet — the conditions are still here (§3c A3).
            // A database error's own text ("attempt to write a readonly
            // database") means nothing to a photographer.
            saveError = String(localized: "Your changes are still here. Try again in a moment.",
                               comment: "Smart album editor: save failed; the sheet stays open with the conditions")
            return
        }
        // Only after the album row exists: a link to no album is never cleaned up.
        if keepsInPhotos != keptInPhotos {
            try? SmartAlbumPhotosAlbumStore(database: dependencies.database).setEnabled(keepsInPhotos, smartAlbumId: album.id)
            // The album's line shows the change now, not after the next pass.
            dependencies.photosAlbumSync.linksChanged()
        }
        // A rename or new conditions change the album in Photos too.
        dependencies.photosAlbumSync.setNeedsSync()
        onSaved()
        dismiss()
    }
}

/// The iPad editor is a 700pt form sheet over the frame (board
/// `IP_SmartAlbumEditor`): the default 580pt sheet folded Match's caption and
/// left Show in Photos App below the fold. Up to 940pt tall; a shorter window
/// fits it. Elsewhere the sheet is the presenter's.
private struct SmartAlbumEditorSizing: ViewModifier {
    let isLabelled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), isLabelled {
            content
                .frame(idealWidth: Self.width, maxWidth: Self.width, idealHeight: Self.height, maxHeight: Self.height)
                .presentationSizing(.fitted)
        } else {
            content
        }
    }

    private static let width: CGFloat = 700
    private static let height: CGFloat = 940
}
